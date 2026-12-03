import { Injectable } from '@nestjs/common';
import { sql } from 'drizzle-orm';
import { DbService } from '../../shared/db/db.service';
import { AppError } from '../../shared/http/app-error';
import { newId } from '../../shared/ids';
import { normalizePhone } from '../../shared/phone';
import { adminPhones } from '../billing/billing.service';
import { NotificationsService } from '../notifications/notifications.service';
import { AdminService, PlanState } from './admin.service';

type Row = Record<string, unknown>;

export interface AnnounceInput {
  title: string;
  body: string;
  country?: string | null;
  plan?: PlanState | null;
  category?: string | null;
  inactiveDays?: number | null;
}

export const EXPENSE_CATEGORIES = ['hosting', 'sms', 'marketing', 'salaries', 'tools', 'fees', 'other'] as const;
export type ExpenseCategory = (typeof EXPENSE_CATEGORIES)[number];

/** Une valeur pour un tableur (Excel en français : « ; » et guillemets si besoin). */
function cell(v: unknown): string {
  const s = v == null ? '' : String(v);
  return /[;"\n\r]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
}

/** CSV lisible directement par Excel (BOM UTF-8, séparateur « ; »). */
export function toCsv(header: string[], rows: unknown[][]): string {
  return '﻿' + [header, ...rows].map((r) => r.map(cell).join(';')).join('\r\n') + '\r\n';
}

/** Back office : annonces, commandes en ligne, équipe XIM, exports et finances de la plateforme. */
@Injectable()
export class AdminPlusService {
  constructor(
    private readonly dbs: DbService,
    private readonly admin: AdminService,
    private readonly notifications: NotificationsService,
  ) {}

  // ─────────────────────────────── annonces

  async announcements() {
    const rows = (
      await this.dbs.transaction((tx) =>
        tx.execute(sql`
          SELECT a.*, u.full_name AS author FROM core.announcements a JOIN core.users u ON u.id = a.created_by
          ORDER BY a.created_at DESC LIMIT 50`),
      )
    ).rows as Row[];
    return rows.map((r) => ({
      id: r.id as string,
      title: r.title as string,
      body: r.body as string,
      country: (r.country as string | null) ?? null,
      plan: (r.plan as string | null) ?? null,
      category: (r.category as string | null) ?? null,
      inactiveDays: r.inactive_days == null ? null : Number(r.inactive_days),
      recipients: Number(r.recipients),
      author: (r.author as string | null) ?? null,
      createdAt: new Date(r.created_at as string).toISOString(),
    }));
  }

  /**
   * Boutiques visées par une annonce : pays, formule (essai, Pro, gratuit, expiré), métier,
   * et « sans vente depuis N jours » (pour relancer celles qui décrochent).
   */
  async audience(a: Omit<AnnounceInput, 'title' | 'body'>) {
    const { items } = await this.admin.listBusinesses({
      all: true,
      status: 'active',
      country: a.country ?? undefined,
      plan: a.plan ?? undefined,
    });
    const limit = a.inactiveDays ? Date.now() - a.inactiveDays * 86_400_000 : null;
    return items.filter(
      (b) =>
        (!a.category || b.category === a.category) &&
        (limit == null || !b.stats.lastSaleAt || new Date(b.stats.lastSaleAt).getTime() < limit),
    );
  }

  /** Envoie une annonce dans les notifications (et sur le téléphone) de chaque boutique visée. */
  async announce(adminId: string, a: AnnounceInput) {
    const id = newId();
    const targets = (await this.audience(a)).map((b) => b.id);
    let sent = 0;
    for (const businessId of targets) {
      const ok = await this.dbs.withTenant(businessId, (tx) =>
        this.notifications.push(tx, businessId, {
          kind: 'announcement',
          title: a.title,
          body: a.body,
          audience: 'sales:read',
          actorId: adminId,
          dedupeKey: `announcement:${id}`,
        }),
      );
      if (ok) sent++;
    }
    await this.dbs.transaction((tx) =>
      tx.execute(sql`
        INSERT INTO core.announcements (id, title, body, country, plan, category, inactive_days, created_by, recipients)
        VALUES (${id}, ${a.title}, ${a.body}, ${a.country ?? null}, ${a.plan ?? null}, ${a.category ?? null},
                ${a.inactiveDays ?? null}, ${adminId}, ${sent})`),
    );
    return { id, recipients: sent };
  }

  // ─────────────────────────────── commandes en ligne de toutes les boutiques

  async orders(q: { status?: string; days?: number }) {
    const days = q.days ?? 30;
    const shops = (
      await this.dbs.transaction((tx) =>
        tx.execute(sql`SELECT id, name, country FROM core.businesses WHERE deleted_at IS NULL`),
      )
    ).rows as Row[];
    const items: Record<string, unknown>[] = [];
    const counts: Record<string, number> = {};
    let total = 0;
    for (const b of shops) {
      const businessId = b.id as string;
      const { rows, byStatus } = await this.dbs.withTenant(businessId, async (tx) => ({
        rows: (
          await tx.execute(sql`
            SELECT id, number, status, customer_name, mode, total, created_at
            FROM shop.orders
            WHERE created_at > now() - make_interval(days => ${days}) ${q.status ? sql`AND status = ${q.status}` : sql``}
            ORDER BY created_at DESC LIMIT 100`)
        ).rows as Row[],
        byStatus: (
          await tx.execute(sql`
            SELECT status, count(*)::int AS n, coalesce(sum(total), 0)::bigint AS amount FROM shop.orders
            WHERE created_at > now() - make_interval(days => ${days}) GROUP BY status`)
        ).rows as Row[],
      }));
      for (const s of byStatus) {
        counts[s.status as string] = (counts[s.status as string] ?? 0) + Number(s.n);
        if (s.status !== 'cancelled') total += Number(s.amount);
      }
      for (const r of rows) {
        items.push({
          id: r.id,
          number: r.number,
          status: r.status,
          customer: r.customer_name,
          mode: r.mode,
          total: Number(r.total),
          createdAt: new Date(r.created_at as string).toISOString(),
          businessId,
          business: b.name,
          country: b.country,
        });
      }
    }
    items.sort((x, y) => String(y.createdAt).localeCompare(String(x.createdAt)));
    return { days, counts, amount: total, items: items.slice(0, 100) };
  }

  // ─────────────────────────────── équipe XIM

  async team() {
    const fixed = adminPhones();
    const rows = (
      await this.dbs.transaction((tx) =>
        tx.execute(sql`
          SELECT u.id, u.phone, u.full_name, a.created_at, b.full_name AS added_by
          FROM core.platform_admins a
          JOIN core.users u ON u.id = a.user_id
          JOIN core.users b ON b.id = a.added_by
          ORDER BY a.created_at`),
      )
    ).rows as Row[];
    const known = fixed.length
      ? ((
          await this.dbs.transaction((tx) =>
            tx.execute(
              sql`SELECT id, phone, full_name FROM core.users WHERE phone IN (${sql.join(
                fixed.map((f) => sql`${f}`),
                sql`, `,
              )}) AND deleted_at IS NULL`,
            ),
          )
        ).rows as Row[])
      : [];
    return [
      ...fixed.map((phone) => {
        const u = known.find((k) => k.phone === phone);
        return {
          id: (u?.id as string) ?? null,
          phone,
          name: (u?.full_name as string) ?? null,
          fixed: true,
          addedBy: null,
          addedAt: null,
        };
      }),
      ...rows
        .filter((r) => !fixed.includes(r.phone as string))
        .map((r) => ({
          id: r.id as string,
          phone: r.phone as string,
          name: (r.full_name as string | null) ?? null,
          fixed: false,
          addedBy: (r.added_by as string | null) ?? null,
          addedAt: new Date(r.created_at as string).toISOString(),
        })),
    ];
  }

  async addAdmin(adminId: string, rawPhone: string) {
    const phone = normalizePhone(rawPhone);
    if (!phone) throw new AppError('VALIDATION_FAILED', 'Numéro invalide', 400);
    const u = (
      await this.dbs.transaction((tx) =>
        tx.execute(sql`SELECT id FROM core.users WHERE phone = ${phone} AND deleted_at IS NULL`),
      )
    ).rows[0] as Row | undefined;
    if (!u)
      throw new AppError(
        'NOT_FOUND',
        'Aucun compte XIM avec ce numéro : la personne doit d’abord se connecter une fois',
        404,
      );
    await this.dbs.transaction(async (tx) => {
      await tx.execute(sql`
        INSERT INTO core.platform_admins (user_id, added_by) VALUES (${u.id as string}, ${adminId})
        ON CONFLICT (user_id) DO NOTHING`);
      await tx.execute(sql`
        INSERT INTO core.admin_actions (id, admin_id, business_id, action, details)
        VALUES (${newId()}, ${adminId}, NULL, 'admin_add', ${JSON.stringify({ phone })}::jsonb)`);
    });
    return this.team();
  }

  async removeAdmin(adminId: string, userId: string) {
    if (userId === adminId) throw AppError.conflict('Vous ne pouvez pas vous retirer vous-même');
    await this.dbs.transaction(async (tx) => {
      const r = await tx.execute(sql`DELETE FROM core.platform_admins WHERE user_id = ${userId} RETURNING user_id`);
      if (r.rows.length === 0) {
        throw AppError.conflict('Ce membre est fixé dans ADMIN_PHONES (Render) : il ne peut pas être retiré ici');
      }
      await tx.execute(sql`
        INSERT INTO core.admin_actions (id, admin_id, business_id, action, details)
        VALUES (${newId()}, ${adminId}, NULL, 'admin_remove', ${JSON.stringify({ userId })}::jsonb)`);
    });
    return this.team();
  }

  // ─────────────────────────────── exports (Excel)

  async export(kind: 'businesses' | 'payments' | 'users'): Promise<string> {
    if (kind === 'businesses') {
      const all = await this.admin.listBusinesses({ all: true });
      return toCsv(
        [
          'Boutique',
          'Pays',
          'Propriétaire',
          'Téléphone',
          'Abonnement',
          'État',
          'Inscrite le',
          'Ventes 30 j',
          'CA 30 j (F)',
          'Produits',
          'Dernière vente',
        ],
        all.items.map((b) => [
          b.name,
          b.country,
          b.owner.name ?? '',
          b.owner.phone,
          b.plan.state,
          b.status,
          b.createdAt.slice(0, 10),
          b.stats.sales30,
          b.stats.revenue30,
          b.stats.products,
          b.stats.lastSaleAt?.slice(0, 10) ?? '',
        ]),
      );
    }
    if (kind === 'payments') {
      const rows = (
        await this.dbs.transaction((tx) =>
          tx.execute(sql`
            SELECT * FROM (
              SELECT 'en ligne' AS source, o.created_at, o.paid_at AS settled_at, o.cycle, coalesce(o.amount, 0) AS amount,
                     'chariow' AS method, o.status, b.name, b.country
              FROM core.online_payments o JOIN core.businesses b ON b.id = o.business_id
              UNION ALL
              SELECT 'transfert', r.created_at, r.decided_at, r.cycle, r.amount, r.method, r.status, b.name, b.country
              FROM core.subscription_requests r JOIN core.businesses b ON b.id = r.business_id
            ) p ORDER BY created_at DESC`),
        )
      ).rows as Row[];
      return toCsv(
        ['Date', 'Boutique', 'Pays', 'Source', 'Moyen', 'Formule', 'Montant (F)', 'État', 'Réglé le'],
        rows.map((r) => [
          new Date(r.created_at as string).toISOString().slice(0, 10),
          r.name,
          r.country,
          r.source,
          r.method,
          r.cycle,
          Number(r.amount),
          r.status,
          r.settled_at ? new Date(r.settled_at as string).toISOString().slice(0, 10) : '',
        ]),
      );
    }
    const rows = (
      await this.dbs.transaction((tx) =>
        tx.execute(sql`
          SELECT u.full_name, u.phone, u.status, u.created_at,
                 (SELECT max(t.created_at) FROM core.refresh_tokens t WHERE t.user_id = u.id) AS last_seen,
                 (SELECT string_agg(b.name || ' (' || r.key || ')', ', ')
                  FROM core.memberships m JOIN core.businesses b ON b.id = m.business_id
                  JOIN core.roles r ON r.id = m.role_id WHERE m.user_id = u.id AND m.status = 'active') AS shops
          FROM core.users u WHERE u.deleted_at IS NULL ORDER BY u.created_at DESC`),
      )
    ).rows as Row[];
    return toCsv(
      ['Nom', 'Téléphone', 'État', 'Inscrit le', 'Dernière connexion', 'Boutiques'],
      rows.map((r) => [
        r.full_name ?? '',
        r.phone,
        r.status,
        new Date(r.created_at as string).toISOString().slice(0, 10),
        r.last_seen ? new Date(r.last_seen as string).toISOString().slice(0, 10) : '',
        r.shops ?? '',
      ]),
    );
  }

  // ─────────────────────────────── finances de la plateforme

  async finances(months = 12) {
    const r = await this.dbs.transaction(async (tx) => ({
      revenue: (
        await tx.execute(sql`
          SELECT to_char(date_trunc('month', at), 'YYYY-MM') AS month, method, cycle, country, sum(amount)::bigint AS amount, count(*)::int AS n
          FROM (
            SELECT o.paid_at AS at, 'en ligne' AS method, o.cycle, b.country, coalesce(o.amount, 0) AS amount
            FROM core.online_payments o JOIN core.businesses b ON b.id = o.business_id WHERE o.status = 'paid'
            UNION ALL
            SELECT r.decided_at, r.method, r.cycle, b.country, r.amount
            FROM core.subscription_requests r JOIN core.businesses b ON b.id = r.business_id WHERE r.status = 'approved'
          ) p
          WHERE at > date_trunc('month', now()) - make_interval(months => ${months - 1})
          GROUP BY 1, 2, 3, 4`)
      ).rows as Row[],
      expenses: (
        await tx.execute(sql`
          SELECT to_char(date_trunc('month', spent_on), 'YYYY-MM') AS month, category, sum(amount)::bigint AS amount
          FROM core.platform_expenses
          WHERE spent_on > date_trunc('month', now()) - make_interval(months => ${months - 1})
          GROUP BY 1, 2`)
      ).rows as Row[],
      renewals: (
        await tx.execute(sql`
          SELECT s.billing_cycle AS cycle, count(*)::int AS n
          FROM core.subscriptions s JOIN core.businesses b ON b.id = s.business_id AND b.deleted_at IS NULL
          WHERE s.status = 'active' AND s.current_period_end BETWEEN now() AND now() + interval '30 days'
          GROUP BY 1`)
      ).rows as Row[],
      allTime: (
        await tx.execute(sql`
          SELECT
            (SELECT coalesce(sum(coalesce(amount, 0)), 0) FROM core.online_payments WHERE status = 'paid')::bigint
              + (SELECT coalesce(sum(amount), 0) FROM core.subscription_requests WHERE status = 'approved')::bigint AS revenue,
            (SELECT coalesce(sum(amount), 0) FROM core.platform_expenses)::bigint AS expenses`)
      ).rows[0] as Row,
    }));

    const now = new Date();
    const keys: string[] = [];
    for (let i = months - 1; i >= 0; i--) {
      const d = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() - i, 1));
      keys.push(d.toISOString().slice(0, 7));
    }
    const sumBy = (rows: Row[], key: string) => {
      const m = new Map<string, number>();
      for (const x of rows) m.set(x[key] as string, (m.get(x[key] as string) ?? 0) + Number(x.amount));
      return [...m].map(([k, amount]) => ({ key: k, amount })).sort((a, b) => b.amount - a.amount);
    };
    const byMonth = keys.map((month) => {
      const revenue = r.revenue.filter((x) => x.month === month).reduce((s, x) => s + Number(x.amount), 0);
      const expenses = r.expenses.filter((x) => x.month === month).reduce((s, x) => s + Number(x.amount), 0);
      return { month, revenue, expenses, profit: revenue - expenses };
    });
    const ov = await this.admin.overview(30);
    const price = { weekly: 1500, monthly: 5000, yearly: 50000 } as Record<string, number>;
    const renewalAmount = r.renewals.reduce((s, x) => s + (price[x.cycle as string] ?? 0) * Number(x.n), 0);
    const thisMonth = byMonth[byMonth.length - 1];
    const payingShops = ov.plans.active ?? 0;
    return {
      months: byMonth,
      thisMonth,
      allTime: {
        revenue: Number(r.allTime.revenue),
        expenses: Number(r.allTime.expenses),
        profit: Number(r.allTime.revenue) - Number(r.allTime.expenses),
      },
      mrr: ov.revenue.mrr,
      arr: ov.revenue.mrr * 12,
      payingShops,
      arpu: payingShops ? Math.round(ov.revenue.mrr / payingShops) : 0,
      renewals30: { count: r.renewals.reduce((s, x) => s + Number(x.n), 0), amount: renewalAmount },
      byMethod: sumBy(r.revenue, 'method'),
      byCycle: sumBy(r.revenue, 'cycle'),
      byCountry: sumBy(r.revenue, 'country'),
      expensesByCategory: sumBy(r.expenses, 'category'),
    };
  }

  async expenses(month?: string) {
    const rows = (
      await this.dbs.transaction((tx) =>
        tx.execute(sql`
          SELECT e.*, u.full_name AS author FROM core.platform_expenses e JOIN core.users u ON u.id = e.created_by
          ${month ? sql`WHERE to_char(e.spent_on, 'YYYY-MM') = ${month}` : sql``}
          ORDER BY e.spent_on DESC, e.created_at DESC LIMIT 200`),
      )
    ).rows as Row[];
    return rows.map((r) => ({
      id: r.id as string,
      label: r.label as string,
      category: r.category as ExpenseCategory,
      amount: Number(r.amount),
      spentOn: String(r.spent_on).slice(0, 10),
      note: (r.note as string | null) ?? null,
      author: (r.author as string | null) ?? null,
    }));
  }

  async addExpense(
    adminId: string,
    e: { label: string; category: ExpenseCategory; amount: number; spentOn: string; note?: string | null },
  ) {
    const id = newId();
    await this.dbs.transaction((tx) =>
      tx.execute(sql`
        INSERT INTO core.platform_expenses (id, label, category, amount, spent_on, note, created_by)
        VALUES (${id}, ${e.label}, ${e.category}, ${e.amount}, ${e.spentOn}::date, ${e.note ?? null}, ${adminId})`),
    );
    return { id };
  }

  async deleteExpense(id: string) {
    const r = await this.dbs.transaction((tx) =>
      tx.execute(sql`DELETE FROM core.platform_expenses WHERE id = ${id} RETURNING id`),
    );
    if (r.rows.length === 0) throw AppError.notFound('Dépense');
    return { ok: true };
  }
}
