-- =====================================================================
-- XIM — 0043 : back office complet
-- Annonces aux commerçants, équipe XIM gérée depuis le back office,
-- dépenses de la plateforme (gestion financière).
-- =====================================================================
CREATE TABLE IF NOT EXISTS core.announcements (
  id           uuid PRIMARY KEY,
  title        varchar(120) NOT NULL,
  body         varchar(400) NOT NULL,
  country      varchar(2),              -- null : tous les pays
  created_by   uuid NOT NULL REFERENCES core.users(id),
  recipients   integer NOT NULL DEFAULT 0,
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS announcements_created_idx ON core.announcements (created_at DESC);

-- Administrateurs ajoutés depuis le back office (en plus des numéros fixes de ADMIN_PHONES)
CREATE TABLE IF NOT EXISTS core.platform_admins (
  user_id      uuid PRIMARY KEY REFERENCES core.users(id) ON DELETE CASCADE,
  added_by     uuid NOT NULL REFERENCES core.users(id),
  created_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS core.platform_expenses (
  id           uuid PRIMARY KEY,
  label        varchar(120) NOT NULL,
  category     varchar(20) NOT NULL,
  amount       bigint NOT NULL CHECK (amount > 0),
  spent_on     date NOT NULL,
  note         text,
  created_by   uuid NOT NULL REFERENCES core.users(id),
  created_at   timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT platform_expenses_category_chk
    CHECK (category IN ('hosting', 'sms', 'marketing', 'salaries', 'tools', 'fees', 'other'))
);
CREATE INDEX IF NOT EXISTS platform_expenses_spent_idx ON core.platform_expenses (spent_on DESC);
