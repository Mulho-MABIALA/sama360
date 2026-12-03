import { sql } from 'drizzle-orm';
import { Tx } from '../../shared/db/db.service';
import { dayCash, DayCash } from './cash-flows';

/** Résumé d'une journée pour le propriétaire (écran « Ma journée » et notification du soir). */
export interface DaySummaryData {
  salesCount: number;
  revenue: number;
  grossProfit: number;
  returns: number;
  newDebt: number;
  debtTotal: number;
  cash: DayCash;
  cashGaps: { name: string; difference: number | null; autoClosed: boolean }[];
  openCash: number;
  lowStock: { count: number; names: string[] };
  top: { name: string; quantity: number; revenue: number }[];
}

type Row = Record<string, unknown>;
const n = (v: unknown) => Number(v ?? 0);

export async function daySummary(tx: Tx, start: Date, end: Date): Promise<DaySummaryData> {
  const [s] = (
    await tx.execute(sql`
      SELECT count(*)::int AS count, coalesce(sum(s.total), 0)::bigint AS revenue,
             coalesce(sum(s.total - s.paid) FILTER (WHERE s.total > s.paid), 0)::bigint AS new_debt,
             coalesce((SELECT sum(round(i.quantity * i.unit_cost)) FROM sales.sale_items i
                       JOIN sales.sales x ON x.id = i.sale_id
                       WHERE x.status = 'completed' AND x.sold_at >= ${start} AND x.sold_at < ${end}), 0)::bigint AS cost
      FROM sales.sales s WHERE s.status = 'completed' AND s.sold_at >= ${start} AND s.sold_at < ${end}`)
  ).rows as Row[];
  const [r] = (
    await tx.execute(sql`
      SELECT coalesce(sum(amount), 0)::bigint AS amount, coalesce(sum(cost), 0)::bigint AS cost
      FROM sales.sale_returns WHERE created_at >= ${start} AND created_at < ${end}`)
  ).rows as Row[];
  const [d] = (
    await tx.execute(sql`
      SELECT coalesce(sum(b), 0)::bigint AS total FROM (
        SELECT greatest(sum(amount), 0) AS b FROM sales.customer_ledger GROUP BY customer_id) x`)
  ).rows as Row[];
  const gaps = (
    await tx.execute(sql`
      SELECT coalesce(u.full_name, u.phone) AS name, c.difference, c.closed_by IS NULL AS auto
      FROM sales.cash_sessions c LEFT JOIN core.users u ON u.id = c.user_id
      WHERE c.status = 'closed' AND c.closed_at >= ${start} AND c.closed_at <= ${end}
        AND (c.closed_by IS NULL OR coalesce(c.difference, 0) <> 0)
      ORDER BY c.closed_at`)
  ).rows as Row[];
  const [open] = (await tx.execute(sql`SELECT count(*)::int AS n FROM sales.cash_sessions WHERE status = 'open'`))
    .rows as Row[];
  const low = (
    await tx.execute(sql`
      SELECT p.name FROM catalog.products p
      JOIN inventory.stock_levels l ON l.product_id = p.id
      WHERE p.deleted_at IS NULL AND p.track_stock AND l.on_hand <= p.low_stock_threshold
      GROUP BY p.id, p.name ORDER BY min(l.on_hand), p.name`)
  ).rows as Row[];
  const top = (
    await tx.execute(sql`
      SELECT i.name, sum(i.quantity)::float AS quantity, sum(i.total)::bigint AS revenue
      FROM sales.sale_items i JOIN sales.sales s ON s.id = i.sale_id
      WHERE s.status = 'completed' AND s.sold_at >= ${start} AND s.sold_at < ${end}
      GROUP BY i.name ORDER BY revenue DESC LIMIT 3`)
  ).rows as Row[];
  const revenue = n(s.revenue) - n(r.amount);
  return {
    salesCount: n(s.count),
    revenue,
    grossProfit: revenue - (n(s.cost) - n(r.cost)),
    returns: n(r.amount),
    newDebt: n(s.new_debt),
    debtTotal: n(d.total),
    cash: await dayCash(tx, start, end),
    cashGaps: gaps.map((g) => ({
      name: String(g.name ?? ''),
      difference: g.auto ? null : n(g.difference),
      autoClosed: g.auto === true,
    })),
    openCash: n(open.n),
    lowStock: { count: low.length, names: low.slice(0, 5).map((l) => String(l.name)) },
    top: top.map((t) => ({ name: String(t.name), quantity: n(t.quantity), revenue: n(t.revenue) })),
  };
}

const money = (v: number) => `${new Intl.NumberFormat('fr-FR').format(v).replace(/ | /g, ' ')} F`;

/** Le résumé en quelques mots (notification du soir). */
export function summaryLine(d: DaySummaryData): { title: string; body: string } {
  const gap = d.cashGaps.reduce((t, g) => t + (g.difference ?? 0), 0);
  const parts = [
    `${d.salesCount} vente${d.salesCount > 1 ? 's' : ''}`,
    `bénéfice ${money(d.grossProfit)}`,
    d.newDebt > 0 ? `${money(d.newDebt)} à crédit` : null,
    gap !== 0 ? `caisse ${gap > 0 ? '+' : '−'}${money(Math.abs(gap))}` : null,
    d.cashGaps.some((g) => g.autoClosed) ? 'caisse non comptée' : null,
    d.lowStock.count > 0 ? `${d.lowStock.count} article${d.lowStock.count > 1 ? 's' : ''} en stock bas` : null,
  ].filter(Boolean);
  return { title: `Votre journée : ${money(d.cash.net)} encaissés`, body: parts.join(' · ') };
}
