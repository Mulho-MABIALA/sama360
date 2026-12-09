import { Injectable } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import { sql } from 'drizzle-orm';
import { env } from '../../shared/config/env';
import { DbService, Tx } from '../../shared/db/db.service';
import { AppError } from '../../shared/http/app-error';
import { newId } from '../../shared/ids';
import { normalizePhone } from '../../shared/phone';
import { NotificationsService } from '../notifications/notifications.service';
import { AdminService } from './admin.service';
import { msg } from '../../shared/i18n/i18n';

type Row = Record<string, unknown>;
const n = (v: unknown) => Number(v ?? 0);

/**
 * Coût estimé d'un code de connexion, en F CFA (Twilio Verify : frais de vérification + message).
 * À ajuster quand les vraies factures Twilio arrivent.
 */
export const OTP_COST = { sms: 75, whatsapp: 45, call: 90 } as const;

/** Indicatif → pays. */
const DIAL: [string, string][] = [
  ['+221', 'SN'],
  ['+225', 'CI'],
  ['+242', 'CG'],
];
export const countryOfPhone = (phone: string) => DIAL.find(([d]) => phone.startsWith(d))?.[1] ?? 'autre';

/** Durée d'une vue support (jeton). */
const SUPPORT_TTL = '30m';

/**
 * Back office, croissance et sécurité : coût des codes et fraude, commerciaux de terrain,
 * codes promo, vue support.
 */
@Injectable()
export class AdminGrowthService {
  constructor(
    private readonly dbs: DbService,
    private readonly admin: AdminService,
    private readonly notifications: NotificationsService,
    private readonly jwt: JwtService,
  ) {}

  // ─────────────────────────────── codes de connexion : coût et fraude

  async otp(days = 30) {
    return this.dbs.transaction(async (tx) => {
      const rows = (
        await tx.execute(sql`
          SELECT to_char(created_at, 'YYYY-MM-DD') AS day, coalesce(channel, 'sms') AS channel,
                 CASE WHEN phone LIKE '+221%' THEN 'SN' WHEN phone LIKE '+225%' THEN 'CI'
                      WHEN phone LIKE '+242%' THEN 'CG' ELSE 'autre' END AS country,
                 count(*)::int AS sent, count(consumed_at)::int AS used
          FROM core.otp_codes WHERE created_at > now() - make_interval(days => ${days})
          GROUP BY 1, 2, 3 ORDER BY 1`)
      ).rows as Row[];
      const cost = (r: Row) => n(r.sent) * (OTP_COST[r.channel as keyof typeof OTP_COST] ?? OTP_COST.sms);
      const byDay = new Map<string, { day: string; sent: number; used: number; cost: number }>();
      const byChannel: Record<string, { sent: number; used: number; cost: number }> = {};
      const byCountry: Record<string, { sent: number; used: number; cost: number }> = {};
      for (const r of rows) {
        const d = byDay.get(r.day as string) ?? { day: r.day as string, sent: 0, used: 0, cost: 0 };
        d.sent += n(r.sent);
        d.used += n(r.used);
        d.cost += cost(r);
        byDay.set(d.day, d);
        for (const [map, key] of [
          [byChannel, r.channel as string],
          [byCountry, r.country as string],
        ] as const) {
          const x = (map[key] ??= { sent: 0, used: 0, cost: 0 });
          x.sent += n(r.sent);
          x.used += n(r.used);
          x.cost += cost(r);
        }
      }
      const total = [...byDay.values()].reduce(
        (t, d) => ({ sent: t.sent + d.sent, used: t.used + d.used, cost: t.cost + d.cost }),
        { sent: 0, used: 0, cost: 0 },
      );
      // Débuts de numéro suspects sur 24 h : beaucoup de codes, presque jamais utilisés
      const suspects = (
        await tx.execute(sql`
          SELECT left(phone, 8) AS prefix, count(*)::int AS sent, count(consumed_at)::int AS used,
                 count(DISTINCT phone)::int AS numbers
          FROM core.otp_codes WHERE created_at > now() - interval '24 hours'
          GROUP BY 1 HAVING count(*) >= 8 AND count(consumed_at)::float / count(*) < 0.3
          ORDER BY 2 DESC LIMIT 20`)
      ).rows as Row[];
      const blocks = (
        await tx.execute(sql`
          SELECT b.*, u.full_name AS by_name FROM core.otp_blocks b LEFT JOIN core.users u ON u.id = b.created_by
          WHERE b.expires_at IS NULL OR b.expires_at > now() ORDER BY b.created_at DESC`)
      ).rows as Row[];
      return {
        days,
        costs: OTP_COST,
        total: { ...total, usedRate: total.sent ? Math.round((total.used / total.sent) * 100) : 0 },
        byDay: [...byDay.values()],
        byChannel,
        byCountry,
        suspects: suspects.map((s) => ({
          prefix: s.prefix as string,
          sent: n(s.sent),
          used: n(s.used),
          numbers: n(s.numbers),
        })),
        blocks: blocks.map((b) => ({
          prefix: b.prefix as string,
          reason: b.reason as string,
          auto: b.auto === true,
          byName: (b.by_name as string) ?? null,
          createdAt: b.created_at,
          expiresAt: b.expires_at ?? null,
        })),
      };
    });
  }

  async block(adminId: string, prefix: string, reason: string) {
    const p = prefix.replace(/\s/g, '');
    if (!/^\+\d{3,14}$/.test(p))
      throw new AppError('VALIDATION_FAILED', 'Début de numéro invalide (ex. +2217712)', 422);
    if (DIAL.some(([d]) => d === p)) {
      // Un pays entier où XIM vend : on n'interdit pas d'un geste tous les commerçants
      throw new AppError(
        'VALIDATION_FAILED',
        'Bloquer tout un pays de XIM coupe tous ses commerçants : visez un début de numéro plus précis',
        422,
      );
    }
    await this.dbs.transaction((tx) =>
      tx.execute(sql`
        INSERT INTO core.otp_blocks (prefix, reason, auto, created_by)
        VALUES (${p}, ${reason}, false, ${adminId})
        ON CONFLICT (prefix) DO UPDATE SET reason = excluded.reason, auto = false, created_by = excluded.created_by,
          created_at = now(), expires_at = NULL`),
    );
    return { prefix: p };
  }

  async unblock(prefix: string) {
    await this.dbs.transaction((tx) => tx.execute(sql`DELETE FROM core.otp_blocks WHERE prefix = ${prefix}`));
    return { prefix };
  }

  // ─────────────────────────────── commerciaux de terrain

  async agents() {
    const rows = (
      await this.dbs.transaction((tx) =>
        tx.execute(sql`
          SELECT a.*, coalesce((SELECT sum(amount) FROM core.agent_payouts p WHERE p.agent_id = a.id), 0)::int AS paid,
                 (SELECT json_agg(json_build_object('id', b.id, 'name', b.name, 'createdAt', b.created_at)
                                  ORDER BY b.created_at DESC)
                  FROM core.businesses b WHERE b.agent_id = a.id AND b.deleted_at IS NULL) AS shops
          FROM core.sales_agents a ORDER BY a.active DESC, a.created_at DESC`),
      )
    ).rows as Row[];
    const stats = await this.admin.allStats();
    const payers = new Set(await this.payingShops());
    return rows.map((a) => {
      const shops = ((a.shops as { id: string; name: string; createdAt: string }[] | null) ?? []).map((s) => ({
        ...s,
        sold: !!stats.get(s.id)?.lastSaleAt,
        pro: payers.has(s.id),
      }));
      const active = shops.filter((s) => s.sold).length;
      const pro = shops.filter((s) => s.pro).length;
      const earned = active * n(a.per_active) + pro * n(a.per_pro);
      return {
        id: a.id as string,
        name: a.name as string,
        phone: (a.phone as string) ?? null,
        code: a.code as string,
        zone: (a.zone as string) ?? null,
        perActive: n(a.per_active),
        perPro: n(a.per_pro),
        active: a.active === true,
        shops,
        signups: shops.length,
        selling: active,
        pro,
        earned,
        paid: n(a.paid),
        due: Math.max(0, earned - n(a.paid)),
        createdAt: a.created_at,
      };
    });
  }

  /** Boutiques qui ont déjà payé XIM Pro (virement validé ou paiement en ligne). */
  private async payingShops(): Promise<string[]> {
    const rows = (
      await this.dbs.transaction((tx) =>
        tx.execute(sql`
          SELECT business_id FROM core.subscription_requests WHERE status = 'approved'
          UNION SELECT business_id FROM core.online_payments WHERE status = 'paid'`),
      )
    ).rows as Row[];
    return rows.map((r) => r.business_id as string);
  }

  async saveAgent(
    adminId: string,
    a: {
      name: string;
      phone?: string | null;
      zone?: string | null;
      perActive: number;
      perPro: number;
      code?: string | null;
    },
    id?: string,
  ) {
    const phone = a.phone ? normalizePhone(a.phone, 'SN') : null;
    if (a.phone && !phone) throw new AppError('PHONE_INVALID', 'Numéro invalide', 422);
    return this.dbs.transaction(async (tx) => {
      if (id) {
        const r = await tx.execute(sql`
          UPDATE core.sales_agents SET name = ${a.name}, phone = ${phone}, zone = ${a.zone ?? null},
            per_active = ${a.perActive}, per_pro = ${a.perPro}
          WHERE id = ${id} RETURNING id, code`);
        if (!r.rows.length) throw AppError.notFound('Commercial');
        return r.rows[0];
      }
      const code = (a.code?.trim().toUpperCase() || (await this.agentCode(tx, a.name))).slice(0, 12);
      if (!/^[A-Z0-9-]{3,12}$/.test(code))
        throw new AppError('VALIDATION_FAILED', 'Code : 3 à 12 lettres ou chiffres', 422);
      await this.assertCodeFree(tx, code);
      const newAgent = newId();
      await tx.execute(sql`
        INSERT INTO core.sales_agents (id, name, phone, code, zone, per_active, per_pro, created_by)
        VALUES (${newAgent}, ${a.name}, ${phone}, ${code}, ${a.zone ?? null}, ${a.perActive}, ${a.perPro}, ${adminId})`);
      return { id: newAgent, code };
    });
  }

  async setAgentActive(id: string, active: boolean) {
    await this.dbs.transaction((tx) =>
      tx.execute(sql`UPDATE core.sales_agents SET active = ${active} WHERE id = ${id}`),
    );
    return { id, active };
  }

  async payAgent(adminId: string, id: string, amount: number, note?: string | null) {
    await this.dbs.transaction((tx) =>
      tx.execute(sql`
        INSERT INTO core.agent_payouts (id, agent_id, amount, note, created_by)
        VALUES (${newId()}, ${id}, ${amount}, ${note ?? null}, ${adminId})`),
    );
    return { id, amount };
  }

  /** « AWA » + 3 chiffres : facile à dire au commerçant. */
  private async agentCode(tx: Tx, name: string) {
    const base =
      name
        .normalize('NFD')
        .replace(/[̀-ͯ]/g, '')
        .replace(/[^A-Za-z]/g, '')
        .toUpperCase()
        .slice(0, 4) || 'XIM';
    for (let i = 0; i < 20; i++) {
      const code = `${base}${100 + Math.floor(Math.random() * 900)}`;
      if (!(await this.codeTaken(tx, code))) return code;
    }
    return `${base}${Date.now() % 100000}`;
  }

  /** Un code (commercial, promo ou parrainage) ne doit servir qu'à une chose. */
  private async codeTaken(tx: Tx, code: string) {
    const r = await tx.execute(sql`
      SELECT 1 FROM core.sales_agents WHERE upper(code) = ${code}
      UNION ALL SELECT 1 FROM core.promo_codes WHERE upper(code) = ${code}
      UNION ALL SELECT 1 FROM core.businesses WHERE upper(referral_code) = ${code}`);
    return r.rows.length > 0;
  }

  private async assertCodeFree(tx: Tx, code: string) {
    if (await this.codeTaken(tx, code)) throw AppError.conflict(msg('Le code {0} est déjà utilisé', [code]));
  }

  // ─────────────────────────────── codes promo

  async promos() {
    const rows = (
      await this.dbs.transaction((tx) =>
        tx.execute(sql`
          SELECT p.*, (SELECT count(*) FROM core.promo_redemptions r WHERE r.code = p.code)::int AS uses,
                 (SELECT count(*) FROM core.promo_redemptions r WHERE r.code = p.code AND r.used_at IS NOT NULL)::int AS converted
          FROM core.promo_codes p ORDER BY p.created_at DESC`),
      )
    ).rows as Row[];
    const payers = new Set(await this.payingShops());
    const users = (
      await this.dbs.transaction((tx) => tx.execute(sql`SELECT code, business_id FROM core.promo_redemptions`))
    ).rows as Row[];
    return rows.map((p) => ({
      code: p.code as string,
      label: p.label as string,
      kind: p.kind as string,
      days: p.days == null ? null : n(p.days),
      percent: p.percent == null ? null : n(p.percent),
      maxUses: p.max_uses == null ? null : n(p.max_uses),
      endsAt: p.ends_at ?? null,
      active: p.active === true && (!p.ends_at || new Date(p.ends_at as string) > new Date()),
      uses: n(p.uses),
      // Restés payants : boutiques qui ont utilisé le code et payé XIM Pro
      paying: users.filter((u) => u.code === p.code && payers.has(u.business_id as string)).length,
      createdAt: p.created_at,
    }));
  }

  async savePromo(
    adminId: string,
    p: {
      code: string;
      label: string;
      kind: 'days' | 'discount';
      days?: number | null;
      percent?: number | null;
      maxUses?: number | null;
      endsAt?: string | null;
    },
  ) {
    const code = p.code.trim().toUpperCase();
    if (!/^[A-Z0-9-]{3,20}$/.test(code))
      throw new AppError('VALIDATION_FAILED', 'Code : 3 à 20 lettres ou chiffres', 422);
    return this.dbs.transaction(async (tx) => {
      await this.assertCodeFree(tx, code);
      await tx.execute(sql`
        INSERT INTO core.promo_codes (code, label, kind, days, percent, max_uses, ends_at, created_by)
        VALUES (${code}, ${p.label}, ${p.kind}, ${p.kind === 'days' ? (p.days ?? null) : null},
                ${p.kind === 'discount' ? (p.percent ?? null) : null}, ${p.maxUses ?? null}, ${p.endsAt ?? null}, ${adminId})`);
      return { code };
    });
  }

  async setPromoActive(code: string, active: boolean) {
    await this.dbs.transaction((tx) =>
      tx.execute(sql`UPDATE core.promo_codes SET active = ${active} WHERE code = ${code}`),
    );
    return { code, active };
  }

  // ─────────────────────────────── vue support (lecture seule)

  /**
   * Ouvre la boutique « comme le commerçant », sans rien pouvoir modifier : seulement si le
   * propriétaire l'a autorisé (Ma boutique → Aide de XIM), pour 30 minutes. Tracé et signalé
   * au propriétaire.
   */
  async supportView(adminId: string, businessId: string) {
    const b = (
      await this.dbs.transaction((tx) =>
        tx.execute(sql`
          SELECT id, name, owner_id, support_access_until FROM core.businesses
          WHERE id = ${businessId} AND deleted_at IS NULL`),
      )
    ).rows[0] as Row | undefined;
    if (!b) throw AppError.notFound('Boutique');
    if (!b.support_access_until || new Date(b.support_access_until as string) <= new Date()) {
      throw new AppError(
        'SUPPORT_ACCESS_ENDED',
        'Le commerçant doit d’abord autoriser l’aide de XIM (Ma boutique → Autoriser l’aide de XIM)',
        403,
      );
    }
    const e = env();
    const accessToken = await this.jwt.signAsync(
      { sub: adminId, typ: 'access', sv: businessId },
      { secret: e.JWT_ACCESS_SECRET, algorithm: 'HS256', expiresIn: SUPPORT_TTL as unknown as number },
    );
    await this.dbs.transaction((tx) =>
      tx.execute(sql`
        INSERT INTO core.admin_actions (id, admin_id, business_id, action, details)
        VALUES (${newId()}, ${adminId}, ${businessId}, 'support_view', ${JSON.stringify({ minutes: 30 })}::jsonb)`),
    );
    await this.dbs.withTenant(businessId, (tx) =>
      this.notifications.push(tx, businessId, {
        kind: 'support_view',
        title: 'L’équipe XIM regarde votre boutique',
        body: 'Pour vous aider, en lecture seule : rien ne peut être modifié. Vous pouvez retirer l’accès dans Ma boutique.',
        audience: 'business:update',
        userId: b.owner_id as string,
        actorId: adminId,
        dedupeKey: `support_view:${businessId}:${new Date().toISOString().slice(0, 13)}`,
      }),
    );
    return { accessToken, businessId, businessName: b.name as string, expiresInMinutes: 30 };
  }
}
