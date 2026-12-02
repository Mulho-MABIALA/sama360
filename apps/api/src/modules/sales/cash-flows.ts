import { sql } from 'drizzle-orm';
import { Tx } from '../../shared/db/db.service';

type Row = Record<string, unknown>;
const byMethod = (rows: Row[]) =>
  Object.fromEntries(rows.map((r) => [r.method as string, Number(r.amount)])) as Record<string, number>;
const total = (m: Record<string, number>) => Object.values(m).reduce((s, v) => s + v, 0);

/** L'argent réellement entré et sorti de la boutique sur une période, par moyen de paiement. */
export interface DayCash {
  /** Ventes payées (y compris les avances des ventes à crédit), dettes remboursées, factures encaissées. */
  salesPaid: number;
  repayments: number;
  invoices: number;
  /** Dépenses, paiements fournisseurs, sorties de caisse (moins les entrées de caisse). */
  expenses: number;
  suppliers: number;
  /** Argent rendu aux clients pour des retours. */
  refunds: number;
  movements: number;
  received: number;
  spent: number;
  /** Ce qui reste : encaissé − sorti. C'est le chiffre « en caisse » de l'accueil. */
  net: number;
  /** Le même calcul en espèces seulement, avec les fonds de caisse des caisses ouvertes sur la période. */
  cashOnHand: number;
}

/**
 * Encaissé et sorti entre [start] et [end] pour toute la boutique. Une vente à crédit ne compte
 * que pour ce qui a été payé ; la dette compte le jour où le client la rembourse.
 */
export async function dayCash(tx: Tx, start: Date, end: Date): Promise<DayCash> {
  const sales = byMethod(
    (
      await tx.execute(sql`
        SELECT p.method, sum(p.amount)::bigint AS amount
        FROM sales.sale_payments p JOIN sales.sales s ON s.id = p.sale_id
        WHERE s.status = 'completed' AND s.sold_at >= ${start} AND s.sold_at < ${end}
        GROUP BY p.method`)
    ).rows as Row[],
  );
  const repayments = byMethod(
    (
      await tx.execute(sql`
        SELECT coalesce(method, 'cash') AS method, sum(-amount)::bigint AS amount FROM sales.customer_ledger
        WHERE entry_type = 'repayment' AND occurred_at >= ${start} AND occurred_at < ${end}
        GROUP BY 1`)
    ).rows as Row[],
  );
  const invoices = byMethod(
    (
      await tx.execute(sql`
        SELECT method, sum(amount)::bigint AS amount FROM invoicing.payments
        WHERE paid_at >= ${start} AND paid_at < ${end} GROUP BY method`)
    ).rows as Row[],
  );
  const expenses = byMethod(
    (
      await tx.execute(sql`
        SELECT coalesce(method, 'cash') AS method, sum(amount)::bigint AS amount FROM sales.expenses
        WHERE created_at >= ${start} AND created_at < ${end} GROUP BY 1`)
    ).rows as Row[],
  );
  const suppliers = byMethod(
    (
      await tx.execute(sql`
        SELECT method, sum(amount)::bigint AS amount FROM purchasing.payments
        WHERE paid_at >= ${start} AND paid_at < ${end} GROUP BY method`)
    ).rows as Row[],
  );
  const refunds = byMethod(
    (
      await tx.execute(sql`
        SELECT coalesce(method, 'cash') AS method, sum(refund)::bigint AS amount FROM sales.sale_returns
        WHERE refund > 0 AND created_at >= ${start} AND created_at < ${end} GROUP BY 1`)
    ).rows as Row[],
  );
  const [mv] = (
    await tx.execute(sql`
      SELECT coalesce(sum(amount) FILTER (WHERE direction = 'out'), 0)::bigint
           - coalesce(sum(amount) FILTER (WHERE direction = 'in'), 0)::bigint AS net_out
      FROM sales.cash_movements WHERE created_at >= ${start} AND created_at < ${end}`)
  ).rows as Row[];
  const [floats] = (
    await tx.execute(sql`
      SELECT coalesce(sum(opening_float), 0)::bigint AS amount FROM sales.cash_sessions
      WHERE opened_at >= ${start} AND opened_at < ${end}`)
  ).rows as Row[];

  const movements = Number(mv!.net_out);
  const received = total(sales) + total(repayments) + total(invoices);
  const spent = total(expenses) + total(suppliers) + total(refunds) + movements;
  const cash = (m: Record<string, number>) => m.cash ?? 0;
  return {
    salesPaid: total(sales),
    repayments: total(repayments),
    invoices: total(invoices),
    expenses: total(expenses),
    suppliers: total(suppliers),
    refunds: total(refunds),
    movements,
    received,
    spent,
    net: received - spent,
    cashOnHand:
      Number(floats!.amount) +
      cash(sales) +
      cash(repayments) +
      cash(invoices) -
      cash(expenses) -
      cash(suppliers) -
      cash(refunds) -
      movements,
  };
}
