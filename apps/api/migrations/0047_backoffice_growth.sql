-- =====================================================================
-- XIM — 0047 : coûts des codes et fraude, réponses aux suggestions,
-- commerciaux de terrain, codes promo, annonces ciblées, vue support.
-- =====================================================================

-- Numéros bloqués pour l'envoi de codes (pays ou début de numéro), à la main ou automatiquement
CREATE TABLE IF NOT EXISTS core.otp_blocks (
  prefix      varchar(16) PRIMARY KEY,          -- ex. « +2217712 » ou « +225 »
  reason      varchar(200) NOT NULL,
  auto        boolean NOT NULL DEFAULT false,
  created_by  uuid REFERENCES core.users(id),
  created_at  timestamptz NOT NULL DEFAULT now(),
  expires_at  timestamptz                         -- blocage automatique : levé tout seul
);
CREATE INDEX IF NOT EXISTS otp_codes_created_idx ON core.otp_codes (created_at DESC);

-- Réponse de l'équipe XIM à une suggestion
ALTER TABLE core.feedback ADD COLUMN IF NOT EXISTS reply text;
ALTER TABLE core.feedback ADD COLUMN IF NOT EXISTS replied_by uuid REFERENCES core.users(id);
ALTER TABLE core.feedback ADD COLUMN IF NOT EXISTS replied_at timestamptz;

-- Commerciaux de terrain : un code à donner à l'inscription, des commissions
CREATE TABLE IF NOT EXISTS core.sales_agents (
  id              uuid PRIMARY KEY,
  name            varchar(120) NOT NULL,
  phone           varchar(20),
  code            varchar(12) NOT NULL UNIQUE,
  zone            varchar(120),
  per_active      integer NOT NULL DEFAULT 0 CHECK (per_active >= 0),  -- par boutique qui a vendu
  per_pro         integer NOT NULL DEFAULT 0 CHECK (per_pro >= 0),     -- par boutique passée à Pro
  active          boolean NOT NULL DEFAULT true,
  created_by      uuid NOT NULL REFERENCES core.users(id),
  created_at      timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE core.businesses ADD COLUMN IF NOT EXISTS agent_id uuid REFERENCES core.sales_agents(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS businesses_agent_idx ON core.businesses (agent_id) WHERE agent_id IS NOT NULL;
CREATE TABLE IF NOT EXISTS core.agent_payouts (
  id          uuid PRIMARY KEY,
  agent_id    uuid NOT NULL REFERENCES core.sales_agents(id) ON DELETE CASCADE,
  amount      integer NOT NULL CHECK (amount > 0),
  note        varchar(200),
  created_by  uuid NOT NULL REFERENCES core.users(id),
  created_at  timestamptz NOT NULL DEFAULT now()
);

-- Codes promo : des jours de Pro offerts, ou une remise sur l'abonnement
CREATE TABLE IF NOT EXISTS core.promo_codes (
  code        varchar(20) PRIMARY KEY,
  label       varchar(120) NOT NULL,
  kind        varchar(10) NOT NULL CHECK (kind IN ('days', 'discount')),
  days        integer CHECK (days BETWEEN 1 AND 366),
  percent     integer CHECK (percent BETWEEN 1 AND 90),
  max_uses    integer CHECK (max_uses > 0),
  ends_at     timestamptz,
  active      boolean NOT NULL DEFAULT true,
  created_by  uuid NOT NULL REFERENCES core.users(id),
  created_at  timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT promo_kind_chk CHECK ((kind = 'days' AND days IS NOT NULL) OR (kind = 'discount' AND percent IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS core.promo_redemptions (
  code         varchar(20) NOT NULL REFERENCES core.promo_codes(code) ON DELETE CASCADE,
  business_id  uuid NOT NULL REFERENCES core.businesses(id) ON DELETE CASCADE,
  created_at   timestamptz NOT NULL DEFAULT now(),
  used_at      timestamptz,                       -- remise : quand le paiement remisé a été validé
  PRIMARY KEY (code, business_id)
);
-- Une remise en attente par boutique : appliquée au prochain abonnement payé
ALTER TABLE core.businesses ADD COLUMN IF NOT EXISTS promo_code varchar(20) REFERENCES core.promo_codes(code) ON DELETE SET NULL;

-- Annonces ciblées
ALTER TABLE core.announcements ADD COLUMN IF NOT EXISTS plan varchar(10);
ALTER TABLE core.announcements ADD COLUMN IF NOT EXISTS category varchar(40);
ALTER TABLE core.announcements ADD COLUMN IF NOT EXISTS inactive_days integer;

-- Vue support : le propriétaire autorise l'équipe XIM à voir sa boutique (lecture seule) jusqu'à …
ALTER TABLE core.businesses ADD COLUMN IF NOT EXISTS support_access_until timestamptz;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'sama_app') AND current_user <> 'sama_app' THEN
    GRANT SELECT, INSERT, UPDATE, DELETE ON core.otp_blocks, core.sales_agents, core.agent_payouts,
      core.promo_codes, core.promo_redemptions TO sama_app;
  END IF;
END $$;
