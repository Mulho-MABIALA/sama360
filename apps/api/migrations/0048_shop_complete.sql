-- Boutique en ligne complète : zones de livraison, horaires, pause, paiements acceptés,
-- conditions, réseaux sociaux, bandeau d'annonce ; fiche produit (description, prix barré, mise en avant).

ALTER TABLE shop.settings
  ADD COLUMN IF NOT EXISTS zones              jsonb NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS free_delivery_from bigint CHECK (free_delivery_from IS NULL OR free_delivery_from > 0),
  ADD COLUMN IF NOT EXISTS delivery_delay     varchar(80),
  ADD COLUMN IF NOT EXISTS hours              jsonb,
  ADD COLUMN IF NOT EXISTS paused             boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS pause_message      varchar(200),
  ADD COLUMN IF NOT EXISTS pay_methods        jsonb NOT NULL DEFAULT '["cash"]'::jsonb,
  ADD COLUMN IF NOT EXISTS policy             text,
  ADD COLUMN IF NOT EXISTS socials            jsonb NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS announcement       varchar(160),
  ADD COLUMN IF NOT EXISTS hide_out_of_stock  boolean NOT NULL DEFAULT false;

ALTER TABLE shop.orders
  ADD COLUMN IF NOT EXISTS zone       varchar(80),
  ADD COLUMN IF NOT EXISTS pay_method varchar(20);

ALTER TABLE catalog.products
  ADD COLUMN IF NOT EXISTS description   text,
  ADD COLUMN IF NOT EXISTS compare_price bigint CHECK (compare_price IS NULL OR compare_price > 0),
  ADD COLUMN IF NOT EXISTS featured      boolean NOT NULL DEFAULT false;
