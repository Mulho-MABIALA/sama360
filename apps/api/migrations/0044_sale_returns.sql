-- Retours : un client rapporte une partie de ce qu'il a acheté. La marchandise revient en stock,
-- la dette de la vente baisse d'abord, le reste lui est rendu (sortie d'argent).
CREATE TABLE IF NOT EXISTS sales.sale_returns (
  id              uuid PRIMARY KEY,
  business_id     uuid NOT NULL REFERENCES core.businesses(id) ON DELETE CASCADE,
  sale_id         uuid NOT NULL REFERENCES sales.sales(id) ON DELETE CASCADE,
  number          varchar(40) NOT NULL,
  amount          bigint NOT NULL CHECK (amount >= 0),          -- valeur de la marchandise rendue
  cost            bigint NOT NULL DEFAULT 0,                     -- son coût d'achat
  debt_reduction  bigint NOT NULL DEFAULT 0 CHECK (debt_reduction >= 0),
  refund          bigint NOT NULL DEFAULT 0 CHECK (refund >= 0), -- argent rendu au client
  method          varchar(15),
  reason          text,
  warehouse_id    uuid,
  created_by      uuid NOT NULL REFERENCES core.users(id),
  created_at      timestamptz NOT NULL DEFAULT now(),
  UNIQUE (business_id, number),
  CONSTRAINT sale_returns_split_chk CHECK (debt_reduction + refund = amount)
);
CREATE INDEX IF NOT EXISTS sale_returns_sale_idx ON sales.sale_returns (sale_id);
CREATE INDEX IF NOT EXISTS sale_returns_created_idx ON sales.sale_returns (business_id, created_at);

CREATE TABLE IF NOT EXISTS sales.sale_return_items (
  id            uuid PRIMARY KEY,
  business_id   uuid NOT NULL REFERENCES core.businesses(id) ON DELETE CASCADE,
  return_id     uuid NOT NULL REFERENCES sales.sale_returns(id) ON DELETE CASCADE,
  sale_item_id  uuid NOT NULL REFERENCES sales.sale_items(id) ON DELETE CASCADE,
  product_id    uuid,
  name          varchar(160) NOT NULL,
  quantity      numeric(12,3) NOT NULL CHECK (quantity > 0),
  amount        bigint NOT NULL CHECK (amount >= 0),
  unit_cost     bigint NOT NULL DEFAULT 0,
  track_stock   boolean NOT NULL DEFAULT false
);
CREATE INDEX IF NOT EXISTS sale_return_items_item_idx ON sales.sale_return_items (sale_item_id);

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['sales.sale_returns', 'sales.sale_return_items'] LOOP
    EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('DROP POLICY IF EXISTS tenant_isolation ON %s', t);
    EXECUTE format(
      'CREATE POLICY tenant_isolation ON %s USING (business_id = core.current_business_id()) WITH CHECK (business_id = core.current_business_id())',
      t);
  END LOOP;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'sama_app') AND current_user <> 'sama_app' THEN
    GRANT SELECT, INSERT, UPDATE, DELETE ON sales.sale_returns, sales.sale_return_items TO sama_app;
  END IF;
END $$;
