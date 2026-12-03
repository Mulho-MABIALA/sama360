import { sql } from 'drizzle-orm';
import { Tx } from '../../shared/db/db.service';

/**
 * Recalcule la part réglée de chaque vente à crédit d'un client, après tout mouvement de son carnet
 * (vente, remboursement, remise de dette, retour, annulation). Les remboursements vont aux plus
 * anciennes ventes d'abord : la dette restante est portée par les ventes les plus récentes.
 */
export async function resyncSettled(tx: Tx, customerId: string | null | undefined) {
  if (!customerId) return;
  await tx.execute(sql`
    WITH bal AS (
      SELECT greatest(coalesce(sum(amount), 0), 0) AS b FROM sales.customer_ledger WHERE customer_id = ${customerId}
    ), s AS (
      SELECT id, total - paid AS due,
             sum(total - paid) OVER (ORDER BY sold_at DESC, id DESC) AS cum
      FROM sales.sales WHERE customer_id = ${customerId} AND status = 'completed' AND total > paid
    )
    UPDATE sales.sales x
    SET settled = s.due - least(s.due, greatest(0, (SELECT b FROM bal) - (s.cum - s.due)))
    FROM s
    WHERE x.id = s.id AND x.settled <> s.due - least(s.due, greatest(0, (SELECT b FROM bal) - (s.cum - s.due)))`);
}
