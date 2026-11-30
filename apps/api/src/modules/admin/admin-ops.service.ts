import { Injectable } from '@nestjs/common';
import { sql } from 'drizzle-orm';
import { DbService } from '../../shared/db/db.service';
import { createRedis } from '../../shared/events/queue';
import { AppError } from '../../shared/http/app-error';
import { newId } from '../../shared/ids';

type Row = Record<string, unknown>;

export type ActivityKind = 'shop' | 'user' | 'payment' | 'team' | 'feedback' | 'closed';

/**
 * Supervision du back office : fil d'activité de toute la plateforme,
 * comptes utilisateurs et santé technique.
 */
@Injectable()
export class AdminOpsService {
  constructor(private readonly dbs: DbService) {}

  // ─────────────────────────────── fil d'activité

  async activity(q: { kind?: ActivityKind; before?: string; limit?: number }) {
    const limit = Math.min(Math.max(q.limit ?? 40, 1), 100);
    const before = q.before ? sql`AND a.at < ${q.before}::timestamptz` : sql``;
    const kind = q.kind ? sql`AND a.kind = ${q.kind}` : sql``;
    const rows = (
      await this.dbs.transaction((tx) =>
        tx.execute(sql`
          SELECT * FROM (
            SELECT 'shop' AS kind, b.created_at AS at, b.id AS business_id, b.name AS business,
                   'Nouvelle boutique' AS title, coalesce(b.city, b.country) AS detail, u.full_name AS who
            FROM core.businesses b JOIN core.users u ON u.id = b.owner_id
            UNION ALL
            SELECT 'closed', b.deleted_at, b.id, b.name, 'Boutique fermée', NULL, NULL
            FROM core.businesses b WHERE b.deleted_at IS NOT NULL
            UNION ALL
            SELECT 'user', u.created_at, NULL, NULL, 'Nouveau compte', NULL, u.full_name
            FROM core.users u
            UNION ALL
            SELECT 'payment', o.paid_at, o.business_id, b.name, 'Abonnement payé en ligne',
                   (CASE o.cycle WHEN 'weekly' THEN 'Semaine' WHEN 'monthly' THEN 'Mois' WHEN 'yearly' THEN 'Année' ELSE o.cycle END) || ' · ' || coalesce(o.amount, 0)::text || ' F', NULL
            FROM core.online_payments o JOIN core.businesses b ON b.id = o.business_id
            WHERE o.status = 'paid' AND o.paid_at IS NOT NULL
            UNION ALL
            SELECT 'payment', r.created_at, r.business_id, b.name, 'Paiement par transfert à vérifier',
                   (CASE r.cycle WHEN 'weekly' THEN 'Semaine' WHEN 'monthly' THEN 'Mois' WHEN 'yearly' THEN 'Année' ELSE r.cycle END) || ' · ' || r.amount::text || ' F · ' || r.method, NULL
            FROM core.subscription_requests r JOIN core.businesses b ON b.id = r.business_id
            UNION ALL
            SELECT 'team', x.created_at, x.business_id, b.name,
                   CASE x.action
                     WHEN 'gift' THEN 'Mois offert'
                     WHEN 'suspend' THEN 'Boutique suspendue'
                     WHEN 'unsuspend' THEN 'Boutique réactivée'
                     WHEN 'restore' THEN 'Boutique restaurée'
                     WHEN 'user_suspend' THEN 'Compte suspendu'
                     WHEN 'user_unsuspend' THEN 'Compte réactivé'
                     ELSE x.action END,
                   x.details->>'reason', a.full_name
            FROM core.admin_actions x
            JOIN core.users a ON a.id = x.admin_id
            LEFT JOIN core.businesses b ON b.id = x.business_id
            UNION ALL
            SELECT 'feedback', f.created_at, f.business_id, b.name,
                   CASE f.kind WHEN 'problem' THEN 'Problème signalé' ELSE 'Suggestion' END,
                   left(f.message, 140), u.full_name
            FROM core.feedback f
            LEFT JOIN core.users u ON u.id = f.user_id
            LEFT JOIN core.businesses b ON b.id = f.business_id
          ) a
          WHERE a.at IS NOT NULL ${before} ${kind}
          ORDER BY a.at DESC
          LIMIT ${limit + 1}`),
      )
    ).rows as Row[];
    const items = rows.slice(0, limit).map((r) => ({
      kind: r.kind as ActivityKind,
      at: new Date(r.at as string).toISOString(),
      title: r.title as string,
      detail: (r.detail as string | null) ?? null,
      who: (r.who as string | null) ?? null,
      businessId: (r.business_id as string | null) ?? null,
      business: (r.business as string | null) ?? null,
    }));
    return { items, next: rows.length > limit ? items[items.length - 1].at : null };
  }

  // ─────────────────────────────── comptes utilisateurs

  async users(q: { q?: string; status?: 'active' | 'suspended'; page?: number }) {
    const size = 30;
    const page = Math.max(q.page ?? 1, 1);
    const search = q.q ? `%${q.q.replace(/[%_]/g, '')}%` : null;
    const digits = q.q?.replace(/\D/g, '') ?? '';
    const filter = sql`
      WHERE u.deleted_at IS NULL
      ${q.status === 'suspended' ? sql`AND u.status = 'suspended'` : q.status === 'active' ? sql`AND u.status <> 'suspended'` : sql``}
      ${search ? sql`AND (u.full_name ILIKE ${search} ${digits.length >= 3 ? sql`OR u.phone LIKE ${`%${digits}%`}` : sql``})` : sql``}`;
    const [rows, total] = await this.dbs.transaction(async (tx) => [
      (
        await tx.execute(sql`
          SELECT u.id, u.phone, u.full_name, u.status, u.created_at,
                 (SELECT max(t.created_at) FROM core.refresh_tokens t WHERE t.user_id = u.id) AS last_seen,
                 coalesce((
                   SELECT json_agg(json_build_object('id', b.id, 'name', b.name, 'role', r.key) ORDER BY m.created_at)
                   FROM core.memberships m
                   JOIN core.businesses b ON b.id = m.business_id AND b.deleted_at IS NULL
                   JOIN core.roles r ON r.id = m.role_id
                   WHERE m.user_id = u.id AND m.status = 'active'), '[]'::json) AS businesses
          FROM core.users u ${filter}
          ORDER BY u.created_at DESC
          LIMIT ${size} OFFSET ${(page - 1) * size}`)
      ).rows as Row[],
      Number(((await tx.execute(sql`SELECT count(*)::int AS n FROM core.users u ${filter}`)).rows[0] as Row).n),
    ]);
    return {
      total,
      page,
      pageSize: size,
      items: rows.map((r) => ({
        id: r.id as string,
        phone: r.phone as string,
        name: (r.full_name as string | null) ?? null,
        status: r.status as string,
        createdAt: new Date(r.created_at as string).toISOString(),
        lastSeenAt: r.last_seen ? new Date(r.last_seen as string).toISOString() : null,
        businesses: r.businesses as { id: string; name: string; role: string }[],
      })),
    };
  }

  async setUserSuspended(adminId: string, userId: string, suspended: boolean, reason?: string) {
    if (userId === adminId) throw AppError.conflict('Vous ne pouvez pas suspendre votre propre compte');
    await this.dbs.transaction(async (tx) => {
      const u = (await tx.execute(sql`SELECT id, status FROM core.users WHERE id = ${userId} AND deleted_at IS NULL`))
        .rows[0] as Row | undefined;
      if (!u) throw AppError.notFound('Compte');
      await tx.execute(
        sql`UPDATE core.users SET status = ${suspended ? 'suspended' : 'active'}, updated_at = now() WHERE id = ${userId}`,
      );
      // Suspendu : toutes les sessions s'arrêtent tout de suite
      if (suspended) {
        await tx.execute(
          sql`UPDATE core.refresh_tokens SET revoked_at = now() WHERE user_id = ${userId} AND revoked_at IS NULL`,
        );
      }
      await tx.execute(sql`
        INSERT INTO core.admin_actions (id, admin_id, business_id, action, details)
        VALUES (${newId()}, ${adminId}, NULL, ${suspended ? 'user_suspend' : 'user_unsuspend'},
                ${JSON.stringify({ userId, reason: reason ?? null })}::jsonb)`);
    });
    return { ok: true };
  }

  // ─────────────────────────────── santé technique

  async system() {
    const t0 = Date.now();
    const r = (
      await this.dbs.transaction((tx) =>
        tx.execute(sql`
          SELECT
            (SELECT count(*)::int FROM core.otp_codes WHERE created_at > now() - interval '24 hours') AS otp24,
            (SELECT count(*)::int FROM core.otp_codes WHERE created_at > now() - interval '7 days') AS otp7,
            (SELECT count(*)::int FROM core.otp_codes WHERE created_at > now() - interval '24 hours' AND consumed_at IS NOT NULL) AS otp24_used,
            (SELECT count(*)::int FROM core.otp_codes WHERE created_at > now() - interval '24 hours' AND channel = 'whatsapp') AS otp24_wa,
            (SELECT count(DISTINCT user_id)::int FROM core.refresh_tokens WHERE created_at > now() - interval '24 hours') AS active24,
            (SELECT count(DISTINCT user_id)::int FROM core.refresh_tokens WHERE created_at > now() - interval '7 days') AS active7,
            (SELECT count(*)::int FROM core.push_tokens) AS push_devices,
            (SELECT count(*)::int FROM core.push_queue) AS push_backlog,
            (SELECT count(*)::int FROM core.outbox_events WHERE status <> 'published') AS outbox_backlog,
            (SELECT count(*)::int FROM core.outbox_events WHERE status = 'failed') AS outbox_failed,
            (SELECT count(*)::int FROM core.users WHERE status = 'suspended' AND deleted_at IS NULL) AS users_suspended`),
      )
    ).rows[0] as Row;
    const dbMs = Date.now() - t0;
    const redis = await this.redisPing();
    const n = (k: string) => Number(r[k] ?? 0);
    return {
      checkedAt: new Date().toISOString(),
      database: { ok: true, ms: dbMs },
      redis,
      server: {
        version: (process.env.RENDER_GIT_COMMIT ?? 'local').slice(0, 7),
        environment: process.env.NODE_ENV ?? 'development',
        uptimeMinutes: Math.round(process.uptime() / 60),
        node: process.version,
        crashReports: Boolean(process.env.SENTRY_DSN),
      },
      otp: { last24h: n('otp24'), last7d: n('otp7'), used24h: n('otp24_used'), whatsapp24h: n('otp24_wa') },
      sessions: { active24h: n('active24'), active7d: n('active7'), suspendedAccounts: n('users_suspended') },
      queues: { pushDevices: n('push_devices'), pushBacklog: n('push_backlog'), eventsBacklog: n('outbox_backlog'), eventsFailed: n('outbox_failed') },
    };
  }

  private async redisPing(): Promise<{ ok: boolean; ms: number | null }> {
    const redis = createRedis();
    const t0 = Date.now();
    try {
      await Promise.race([
        redis.ping(),
        new Promise((_, reject) => setTimeout(() => reject(new Error('timeout')), 2000)),
      ]);
      return { ok: true, ms: Date.now() - t0 };
    } catch {
      return { ok: false, ms: null };
    } finally {
      redis.disconnect();
    }
  }
}
