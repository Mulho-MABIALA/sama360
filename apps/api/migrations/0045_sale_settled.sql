-- Ventes à crédit : part de la dette déjà réglée (remboursements, remises de dette, retours).
-- Les remboursements vont aux plus anciennes ventes d'abord : la dette restante du client
-- est portée par ses ventes les plus récentes.
ALTER TABLE sales.sales ADD COLUMN IF NOT EXISTS settled bigint NOT NULL DEFAULT 0;

WITH bal AS (
  SELECT customer_id, greatest(sum(amount), 0) AS b FROM sales.customer_ledger GROUP BY customer_id
), s AS (
  SELECT x.id, x.total - x.paid AS due,
         sum(x.total - x.paid) OVER (PARTITION BY x.customer_id ORDER BY x.sold_at DESC, x.id DESC) AS cum,
         coalesce(bal.b, 0) AS b
  FROM sales.sales x LEFT JOIN bal ON bal.customer_id = x.customer_id
  WHERE x.customer_id IS NOT NULL AND x.status = 'completed' AND x.total > x.paid
)
UPDATE sales.sales x
SET settled = s.due - least(s.due, greatest(0, s.b - (s.cum - s.due)))
FROM s WHERE x.id = s.id;
