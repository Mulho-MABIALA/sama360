-- Inventaires : chaque comptage est gardé (ce qui manquait, ce qui était en trop, en francs).
CREATE TABLE IF NOT EXISTS inventory.stock_counts (
  id             uuid PRIMARY KEY,
  business_id    uuid NOT NULL REFERENCES core.businesses(id) ON DELETE CASCADE,
  number         varchar(40) NOT NULL,
  warehouse_id   uuid,
  note           text,
  items          jsonb NOT NULL DEFAULT '[]',   -- [{productId, name, before, counted, delta, unitCost}]
  counted_lines  integer NOT NULL DEFAULT 0,
  missing_value  bigint NOT NULL DEFAULT 0,     -- valeur (prix d'achat) de ce qui manque
  extra_value    bigint NOT NULL DEFAULT 0,     -- valeur de ce qui était en trop
  created_by     uuid NOT NULL REFERENCES core.users(id),
  created_at     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (business_id, number)
);
CREATE INDEX IF NOT EXISTS stock_counts_created_idx ON inventory.stock_counts (business_id, created_at DESC);

ALTER TABLE inventory.stock_counts ENABLE ROW LEVEL SECURITY;
ALTER TABLE inventory.stock_counts FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS tenant_isolation ON inventory.stock_counts;
CREATE POLICY tenant_isolation ON inventory.stock_counts
  USING (business_id = core.current_business_id()) WITH CHECK (business_id = core.current_business_id());
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'sama_app') AND current_user <> 'sama_app' THEN
    GRANT SELECT, INSERT, UPDATE, DELETE ON inventory.stock_counts TO sama_app;
  END IF;
END $$;
