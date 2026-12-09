-- Notifications traduisibles : texte français (title, body) + gabarit et valeurs pour les autres langues.
ALTER TABLE core.notifications ADD COLUMN IF NOT EXISTS i18n jsonb;
