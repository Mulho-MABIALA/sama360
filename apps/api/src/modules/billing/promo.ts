import { sql } from 'drizzle-orm';
import type { Tx } from '../../shared/db/db.service';
import { AppError } from '../../shared/http/app-error';
import { newId } from '../../shared/ids';
import { PRO_PRICES } from '../../shared/plans';

type Row = Record<string, unknown>;

export interface PromoResult {
  code: string;
  label: string;
  kind: 'days' | 'discount';
  days: number | null;
  percent: number | null;
}

/** Commercial de terrain dont c'est le code (actif), sinon null. */
export async function agentByCode(tx: Tx, code: string): Promise<string | null> {
  const r = (
    await tx.execute(sql`SELECT id FROM core.sales_agents WHERE upper(code) = ${code.trim().toUpperCase()} AND active`)
  ).rows[0] as Row | undefined;
  return (r?.id as string) ?? null;
}

/** Code promo valable (actif, pas expiré, pas épuisé), sinon null. */
export async function promoByCode(tx: Tx, code: string): Promise<Row | null> {
  const r = (
    await tx.execute(sql`
      SELECT p.*, (SELECT count(*) FROM core.promo_redemptions r WHERE r.code = p.code)::int AS uses
      FROM core.promo_codes p WHERE p.code = ${code.trim().toUpperCase()}`)
  ).rows[0] as Row | undefined;
  return r ?? null;
}

/**
 * Applique un code promo à une boutique : jours de Pro ajoutés tout de suite, ou remise gardée
 * pour son prochain paiement. Un code ne sert qu'une fois par boutique.
 */
export async function redeemPromo(tx: Tx, businessId: string, raw: string): Promise<PromoResult> {
  const p = await promoByCode(tx, raw);
  const code = raw.trim().toUpperCase();
  if (!p || p.active !== true) throw new AppError('PROMO_INVALID', 'Ce code promo n’existe pas', 404);
  if (p.ends_at && new Date(p.ends_at as string) <= new Date()) {
    throw new AppError('PROMO_INVALID', 'Ce code promo a expiré', 410);
  }
  if (p.max_uses != null && Number(p.uses) >= Number(p.max_uses)) {
    throw new AppError('PROMO_INVALID', 'Ce code promo a déjà été utilisé autant de fois que prévu', 410);
  }
  const done = await tx.execute(sql`
    INSERT INTO core.promo_redemptions (code, business_id) VALUES (${code}, ${businessId})
    ON CONFLICT DO NOTHING RETURNING code`);
  if (!done.rows.length) throw AppError.conflict('Vous avez déjà utilisé ce code promo');

  if (p.kind === 'days') {
    const days = Number(p.days);
    // Ajouté à la fin de l'essai ou du Pro en cours ; sinon, Pro à partir d'aujourd'hui
    await tx.execute(sql`
      INSERT INTO core.subscriptions (id, business_id, plan, status, current_period_end)
      VALUES (${newId()}, ${businessId}, 'pro', 'active', now() + make_interval(days => ${days}))
      ON CONFLICT (business_id) DO UPDATE SET
        plan = 'pro',
        status = CASE WHEN core.subscriptions.status = 'trialing' AND core.subscriptions.current_period_end > now()
                      THEN 'trialing' ELSE 'active' END,
        current_period_end = greatest(coalesce(core.subscriptions.current_period_end, now()), now())
                             + make_interval(days => ${days})`);
    await tx.execute(
      sql`UPDATE core.promo_redemptions SET used_at = now() WHERE code = ${code} AND business_id = ${businessId}`,
    );
  } else {
    await tx.execute(sql`UPDATE core.businesses SET promo_code = ${code} WHERE id = ${businessId}`);
  }
  return {
    code,
    label: p.label as string,
    kind: p.kind as 'days' | 'discount',
    days: p.days == null ? null : Number(p.days),
    percent: p.percent == null ? null : Number(p.percent),
  };
}

/** Remise en attente de la boutique (code promo « remise » pas encore utilisé), sinon null. */
export async function pendingDiscount(
  tx: Tx,
  businessId: string,
): Promise<{ code: string; label: string; percent: number } | null> {
  const r = (
    await tx.execute(sql`
      SELECT p.code, p.label, p.percent FROM core.businesses b JOIN core.promo_codes p ON p.code = b.promo_code
      WHERE b.id = ${businessId} AND p.kind = 'discount'`)
  ).rows[0] as Row | undefined;
  return r ? { code: r.code as string, label: r.label as string, percent: Number(r.percent) } : null;
}

/** Prix après remise (arrondi à 50 F près, jamais en dessous de 0). */
export function discounted(percent: number | null | undefined) {
  const p = Math.min(Math.max(percent ?? 0, 0), 90);
  const off = (v: number) => Math.max(0, Math.round((v * (100 - p)) / 100 / 50) * 50);
  return { weekly: off(PRO_PRICES.weekly), monthly: off(PRO_PRICES.monthly), yearly: off(PRO_PRICES.yearly) };
}

/** Premier paiement après une remise : la remise est consommée. */
export async function consumeDiscount(tx: Tx, businessId: string) {
  await tx.execute(sql`
    UPDATE core.promo_redemptions r SET used_at = now() FROM core.businesses b
    WHERE b.id = ${businessId} AND r.business_id = b.id AND r.code = b.promo_code AND r.used_at IS NULL`);
  await tx.execute(sql`UPDATE core.businesses SET promo_code = NULL WHERE id = ${businessId}`);
}
