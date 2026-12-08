-- Anciennes adresses de boutique (…/s/ancien-nom) : réservées à leur boutique et toujours valables
-- (QR codes imprimés, liens partagés). Personne d'autre ne peut les reprendre.
CREATE TABLE IF NOT EXISTS core.business_old_slugs (
  slug        varchar(80) PRIMARY KEY,
  business_id uuid NOT NULL REFERENCES core.businesses(id) ON DELETE CASCADE,
  changed_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS business_old_slugs_business_idx ON core.business_old_slugs (business_id);

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'sama_app') AND current_user <> 'sama_app' THEN
    GRANT SELECT, INSERT, UPDATE, DELETE ON core.business_old_slugs TO sama_app;
  END IF;
END $$;
