-- Idempotence des requêtes d'écriture : l'app envoie « Idempotency-Key » ; un renvoi de la même
-- requête (réseau coupé, double appui) reçoit la réponse déjà donnée au lieu de refaire l'opération.
CREATE TABLE core.idempotency_keys (
  user_id      uuid NOT NULL,
  key          varchar(100) NOT NULL,
  method       varchar(10) NOT NULL,
  path         text NOT NULL,
  status       integer,          -- null : requête en cours
  body         jsonb,
  created_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, key)
);
CREATE INDEX idempotency_keys_created_idx ON core.idempotency_keys (created_at);
