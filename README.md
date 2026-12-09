# XIM (anciennement Sama360)

App de gestion pour commerçants, prestataires et petites entreprises d'Afrique de l'Ouest et centrale
(Sénégal, Côte d'Ivoire, Congo). Un seul compte, plusieurs services : caisse, stock, clients et crédits,
factures et devis, achats fournisseurs, livraisons, réservation en ligne, boutique en ligne, fidélité,
rapports, équipe, documents. Abonnement **XIM Pro** payé en ligne (Chariow).

**Gratuit** : vendre, caisse, stock (50 produits), clients et crédits, dépenses, factures, rapports des
30 derniers jours, **un vendeur**. **XIM Pro** : produits illimités, tout l'historique, gérants,
comptables et vendeurs en plus, boutique en ligne, livraisons, réservation en ligne, assistant…
(limites dans `apps/api/src/shared/plans.ts`).

**Compte de démonstration** (`REVIEW_PHONE` / `REVIEW_CODE`) : boutique « Boutique Awa » déjà
remplie, créée à la première connexion, ventes complétées à chaque connexion — voir `PLAYSTORE.md`.

L'app et le serveur existent en **français et en anglais** (choix à la connexion ou dans Profil → Langue) ;
voir [Langues](#langues).

Ce dépôt est un monorepo :

| Dossier | Contenu |
| --- | --- |
| `apps/api` | API NestJS + worker d'événements (TypeScript), page publique des boutiques (`/s/<adresse>`) |
| `apps/mobile` | App Flutter : Android, iPhone et web (`/app`), plus le back office XIM (`lib/admin_main.dart`, servi sur `/admin`) — voir `apps/mobile/README.md` |
| `packages/contracts` | Types partagés : événements de domaine, permissions, rôles |
| `infra` | docker-compose local (Redis, PostgreSQL optionnel) |

Une seule image Docker (`Dockerfile`) contient l'API, l'app web et le back office : tout est hébergé
sur **Render**. Firebase ne sert qu'aux **notifications push** (Firebase Cloud Messaging).


> **Mise en ligne** (Render, SMS Orange, fichiers sur Cloudflare R2, ou serveur à soi) : voir [DEPLOY.md](DEPLOY.md).

## Démarrage rapide

Prérequis : Node 22, pnpm 10, un projet [Neon](https://neon.tech) et Redis.

```bash
pnpm install
cp apps/api/.env.example apps/api/.env   # puis renseigner les URL Neon et les secrets
docker compose -f infra/docker-compose.yml up -d redis
pnpm db:migrate                          # crée les schémas core, contacts, catalog
pnpm dev                                 # API sur http://localhost:3000
pnpm worker                             # dans un 2e terminal : relais outbox + abonnés
```

En développement, le code OTP s'affiche dans les logs de l'API (`OTP_PROVIDER=console`).
Les photos envoyées sont rangées dans `apps/api/storage/` (ignoré par Git ; dossier réglable avec `STORAGE_DIR`).
En production sur un serveur sans disque persistant, brancher un stockage S3 / Cloudflare R2
(une seule classe à ajouter : `FileStorage` dans `src/modules/files/storage.ts`).

### Configurer Neon

1. Créer un projet Neon (région la plus proche : `aws-eu-central-1`).
2. `DATABASE_URL_DIRECT` = chaîne **directe** du propriétaire `neondb_owner`, utilisée **uniquement** par `pnpm db:migrate`.
3. Créer le **rôle applicatif** `sama_app` (le propriétaire Neon a `BYPASSRLS`, l'API ne doit donc pas l'utiliser) :
   ```sql
   CREATE ROLE sama_app WITH LOGIN NOSUPERUSER NOBYPASSRLS PASSWORD '<mot de passe fort>';
   ```
   puis lancer `pnpm db:migrate` : la migration `0003` lui accorde les droits de lecture/écriture.
4. `DATABASE_URL` = chaîne **pooled** (hôte en `-pooler`) avec l'utilisateur `sama_app`, utilisée par l'API.
5. Créer des branches Neon `dev` et `staging` pour ne jamais tester sur la production.

> **Important — RLS.** L'isolation des entreprises repose sur la Row Level Security de PostgreSQL.
> Un rôle `SUPERUSER` ou `BYPASSRLS` l'ignore. Vérifier avec :
> `SELECT rolsuper, rolbypassrls FROM pg_roles WHERE rolname = current_user;` → les deux doivent être `false`.
> Les tests e2e refusent de tourner avec un tel rôle.

## Architecture du socle

- **Monolithe modulaire** : chaque module (`apps/api/src/modules/*`) possède ses tables et ses routes.
  Entre modules métier, on ne communique que par **événements**.
- **Multi-tenant** : chaque requête métier porte l'en-tête `X-Business-Id`. Le `TenantGuard` vérifie
  l'adhésion et les permissions ; `DbService.withTenant()` positionne `app.business_id` et les politiques
  RLS filtrent les lignes dans PostgreSQL.
- **Événements (pattern outbox)** : un événement est écrit dans `core.outbox_events` *dans la même
  transaction* que la donnée. Le worker le relaie vers BullMQ (Redis), puis exécute chaque abonné
  (`@OnDomainEvent`) une seule fois grâce à `core.processed_events`.
- **Identifiants** UUID v7 (triables, générables hors ligne par le mobile) ; **montants** en entiers FCFA.

## API (v1)

Toutes les erreurs : `{ "error": { "code", "message", "details?" } }`.

| Méthode | Route | Accès |
| --- | --- | --- |
| POST | `/v1/auth/otp/request` | public — `{ phone }` |
| POST | `/v1/auth/otp/verify` | public — `{ phone, code, deviceId? }` → jetons |
| POST | `/v1/auth/refresh` | public — rotation du jeton de rafraîchissement |
| POST | `/v1/auth/logout` | public |
| GET / PATCH | `/v1/me` | connecté — profil + entreprises |
| POST / DELETE | `/v1/business/logo` | `business:update` — logo de l'entreprise (factures, devis) |
| POST / DELETE | `/v1/me/avatar` | connecté — photo de profil (multipart, champ `file`) |
| POST | `/v1/me/logout-all` | connecté — déconnecte tous les appareils |
| POST | `/v1/businesses` | connecté — crée une entreprise (devient propriétaire) |
| GET / PATCH | `/v1/business` | `business:read` / `business:update` |
| GET | `/v1/roles` | connecté |
| GET / POST | `/v1/members` | `members:read` / `members:invite` |
| PATCH / DELETE | `/v1/members/:id` | `members:manage` — rôle, suspension, retrait |
| GET / POST | `/v1/contacts` | `contacts:read` / `contacts:write` — `creditLimit` (plafond de crédit) réservé à `sales:void` |
| GET / PATCH / DELETE | `/v1/contacts/:id` | idem ; suppression refusée (409) tant que le client doit de l'argent |
| GET | `/v1/customers` | `contacts:read` — annuaire avec soldes et achats (`?search=&filter=all\|debt\|over_limit&sort=name\|balance\|recent&limit=&offset=`) et totaux |
| GET | `/v1/customers/:id` | `contacts:read` — fiche client : solde, plafond et crédit disponible, plus ancienne dette impayée, statistiques, achats, top produits, relevé avec solde après chaque mouvement |
| POST | `/v1/customers/:id/adjustments` | `sales:void` — reprise d'ancienne dette (montant positif) ou remise de dette (négatif) |
| POST | `/v1/customers/:id/reminders` | `contacts:write` — note l'envoi d'un rappel de paiement |
| GET / POST | `/v1/catalog/categories` | `catalog:read` / `catalog:write` |
| GET | `/v1/catalog/products/by-code/:code` | `catalog:read` — produit par code-barres ou référence (scan) |
| PATCH / DELETE | `/v1/catalog/categories/:id` | `catalog:write` — renommer, supprimer (les produits restent, sans catégorie) |
| GET / POST | `/v1/catalog/products` | idem (`?search=&categoryId=&cursor=&limit=`) |
| GET / PATCH / DELETE | `/v1/catalog/products/:id` | idem |
| POST / DELETE | `/v1/catalog/products/:id/image` | `catalog:write` — photo (multipart, champ `file`, JPEG/PNG/WebP, 5 Mo max) |
| GET | `/v1/files/:id` | public — sert une photo (cache long, l'identifiant change à chaque nouvelle photo) |
| POST | `/v1/sales` | `sales:create` — encaisser (idempotent si `id` fourni par le mobile) ; vente à crédit refusée au-delà du plafond du client (422 `CREDIT_LIMIT_EXCEEDED`), sauf vente hors ligne (`soldAt`) |
| GET | `/v1/sales` · `/v1/sales/:id` | `sales:read` (`?from=&to=&customerId=&cashierId=&mine=true&status=`) |
| POST | `/v1/sales/:id/void` | `sales:void` — annule : stock remis, dette annulée |
| GET | `/v1/sales/summary` | `reports:read` — CA, coût, bénéfice, dépenses, encaissé, crédit, ventes par vendeur (`?from=&to=`) |
| GET | `/v1/reports/overview` | `reports:read` — rapport d'une période (`?from=&to=`, 400 jours max) : totaux, évolution vs période précédente, série jour/mois, moyens de paiement, top produits, vendeurs, dépenses, factures |
| GET | `/v1/sales/my-day` | `sales:create` — ma journée de vendeur (nombre, montant) |
| GET | `/v1/sales/debtors` | `sales:read` — clients qui doivent de l'argent |
| GET | `/s/:slug` · `/s/:slug/c/:id` | public — page web de la boutique (catalogue, panier, commande) et suivi de commande |
| GET | `/v1/public/shops/:slug` | public — vitrine : réglages, catégories, produits publiés et disponibilité (sans coût ni stock exact) |
| POST | `/v1/public/shops/:slug/orders` | public, 10/min — commande d'un client sans compte (idempotente sur `id`), prix calculés par le serveur, fiche client créée |
| GET | `/v1/public/shops/:slug/orders/:id` | public — suivi de la commande par le client |
| GET | `/v1/shop` | `sales:read` — adresse, réglages et chiffres de la boutique |
| PUT | `/v1/shop/settings` | `catalog:write` — ouverture, présentation, WhatsApp, retrait, livraison (frais, zone), minimum |
| POST | `/v1/shop/publish` | `catalog:write` — mettre en ligne ou retirer des produits (tous si `productIds` absent) |
| GET | `/v1/shop/orders` · `/v1/shop/orders/:id` | `sales:read` — commandes reçues (`?filter=new\|open\|done\|all`) |
| POST | `/v1/shop/orders/:id/status` | `sales:create` — confirmée → prête → en livraison → livrée (vente enregistrée avec le paiement reçu, reste au carnet) ou annulée |
| GET / POST | `/v1/purchases` | `inventory:read` / `inventory:write` — bons de commande BC-… (`?filter=open\|unpaid\|received\|all&supplierId=`), totaux ; création idempotente si `id` fourni, `draft`, achat direct `receive: true` + `payment` |
| GET / PATCH | `/v1/purchases/:id` | détail (lignes commandées / reçues, réceptions, paiements) ; modification tant que rien n'est reçu ni payé |
| POST | `/v1/purchases/:id/confirm` · `/cancel` | `inventory:write` — brouillon → commandé ; annulation si rien reçu ni payé |
| POST | `/v1/purchases/:id/receive` | `inventory:write` — réception (tout le reste par défaut, ou `lines` avec quantité et prix réel) : entrée en stock, coût moyen pondéré recalculé, paiement au livreur facultatif |
| POST | `/v1/purchases/:id/payments` | `inventory:write` — paiement fournisseur (avance possible jusqu'au montant commandé) |
| GET | `/v1/suppliers` · `/v1/suppliers/:id` | `inventory:read` — fournisseurs avec dette, achats, commandes en cours ; fiche avec commandes, paiements et produits achetés (dernier prix) |
| POST | `/v1/suppliers/:id/payments` | `inventory:write` — paiement global réparti sur les bons impayés, du plus ancien au plus récent |
| GET / POST | `/v1/invoicing/documents` | `invoicing:read` / `invoicing:write` — devis (DEV-…) et factures (FAC-…), idempotent si `id` fourni |
| GET / PATCH | `/v1/invoicing/documents/:id` | lecture ; modification d'un devis tant qu'il n'est pas facturé |
| POST | `/v1/invoicing/documents/:id/accept` · `/decline` · `/reopen` | `invoicing:write` — réponse du client à un devis |
| POST | `/v1/invoicing/documents/:id/convert` | `invoicing:write` — devis → facture (une seule fois) |
| POST | `/v1/invoicing/documents/:id/payments` | `invoicing:write` — paiement (idempotent, sans dépasser le reste dû) |
| POST | `/v1/invoicing/documents/:id/cancel` | `invoicing:write` — annule une facture sans paiement (retour en stock) |
| GET | `/v1/invoicing/summary` | `invoicing:read` — à encaisser, en retard, devis en cours, facturé ce mois |
| GET | `/v1/cash/current` | `sales:create` — ma caisse ouverte (`session: null` sinon) avec l'attendu par moyen de paiement, en direct |
| POST | `/v1/cash/open` | `sales:create` — ouvre la caisse (Z-AAAA-NNNN) avec un fond ; une seule caisse ouverte par vendeur |
| POST | `/v1/cash/current/movements` | `sales:create` — entrée ou sortie d'espèces (refusée au-delà des espèces attendues) |
| POST | `/v1/cash/current/close` | `sales:create` — clôture avec le comptage par moyen ; le rapport Z est figé |
| POST | `/v1/cash/sessions/:id/close` | `sales:void` — un gérant clôture la caisse d'un vendeur |
| GET | `/v1/cash/sessions` · `/v1/cash/sessions/:id` | `sales:create` — historique (le gérant voit toutes les caisses) et rapport Z |
| GET | `/v1/reminders` | `contacts:read` — file des relances : crédits clients et factures impayées, jours de retard, à relancer aujourd'hui (en retard et pas relancé depuis 7 jours), historique des 30 derniers rappels |
| POST | `/v1/reminders` | `contacts:read` — note un rappel (`kind` credit ou invoice, `id`, `channel` whatsapp, sms ou call) |
| GET | `/v1/notifications` | membre — notifications visibles pour son rôle (30 derniers jours) et nombre de non lues ; crée au passage les rappels du jour (caisse restée ouverte, factures en retard, crédits sans remboursement depuis 30 jours, produits qui périment sous 7 jours, marchandise attendue aujourd'hui…). Les mêmes rappels partent chaque heure en notification push |
| GET | `/v1/notifications/unread-count` | membre — pastille de la cloche |
| POST | `/v1/notifications/:id/read` · `/v1/notifications/read-all` | membre — marquer lue(s), pour soi seulement |
| GET | `/v1/sales/customers/:id/ledger` | `sales:read` — carnet de crédit d'un client |
| POST | `/v1/sales/customers/:id/repayments` | `sales:create` — remboursement |
| GET / POST | `/v1/sales/expenses` | `reports:read` / `sales:create` |
| GET | `/v1/inventory/stock` | `inventory:read` (`?search=&lowOnly=true`) |
| POST | `/v1/inventory/movements` | `inventory:write` — entrée, retour, correction |
| POST | `/v1/inventory/counts` | `inventory:write` — inventaire physique |
| GET | `/v1/inventory/products/:id/movements` | `inventory:read` |
| GET | `/health` | public |

Rôles système : `owner` (tout), `manager`, `cashier`, `accountant` — voir `migrations/0001_core.sql`.

## Notifications

Chaque notification a un `kind` ; celles de `PUSH_KINDS` (`apps/api/src/modules/notifications/push-queue.ts`)
sonnent aussi sur le téléphone (Firebase Cloud Messaging), les autres restent dans la cloche.
Principales alertes au patron et au gérant :

- **Argent** : écart à la clôture d'une caisse, demande d'annulation d'un vendeur, vente annulée, prix changé
  par un vendeur, grosse remise du gérant (≥ 20 % et ≥ 1 000 F, au propriétaire), argent resté chez un livreur
  plus d'un jour, factures en retard, crédits qui traînent, dettes fournisseurs de plus de 15 jours.
- **Marchandise** : stock bas, rupture (dernière unité vendue), produits qui périment sous 7 jours,
  marchandise attendue aujourd'hui, manques à l'inventaire.
- **Clients** : commande en ligne, commande en ligne pas confirmée après 30 min, rendez-vous du jour, anniversaires.
- **Activité** : résumé du jour (20 h), rapport de la semaine, bilan du mois (les 3 premiers jours),
  pas encore de vente à 14 h un jour où l'on vend d'habitude.
- **Compte** : invitation acceptée, offre gratuite presque pleine (80 % puis 100 % des produits), fin d'essai ou de Pro,
  documents qui expirent.
Sécurité : **connexion sur un nouvel appareil** (l'app envoie un identifiant d'appareil `android:…`, `ios:…` ou
`web:…` à la connexion ; alerte si le compte était déjà ouvert ailleurs). Les rappels calculés
(péremption, livraison attendue) ne partent pas la nuit (avant 7 h).

## Langues

- **App** (`apps/mobile`) : français et anglais. Le texte français du code sert de clé :
  `tr('Recevoir le code')`, `tr('Bonjour {0}', [nom])`, `plural(n, '{0} vente', '{0} ventes')`.
  La traduction anglaise est dans `lib/l10n/en_core.dart` ; une phrase sans traduction s'affiche en français.
  Détails et outils : `apps/mobile/README.md`, section « Langues ».
- **Back office** : reste en français.
- **Serveur** (`apps/api`) : français et anglais, même principe (texte français = clé).
  - Langue d'une requête : en-tête `X-Lang` (l'app l'envoie à chaque appel), sinon `Accept-Language`
    (navigateur), sinon français.
  - Traduits : messages d'erreur, liste des notifications, rapport de la semaine (WhatsApp), assistant IA,
    SMS du code de connexion, page de la boutique en ligne et page de réservation (`?lang=en` pour forcer).
  - Notifications push : envoyées dans la langue du compte (`users.locale`), mise à jour quand l'app
    s'abonne aux notifications et quand on change de langue. Chaque notification garde son texte à
    traduire (colonne `i18n`) : la liste s'affiche dans la langue de celui qui la lit.
  - Restent en français : pages légales et annonces du back office.
  - Code : `src/shared/i18n/` — `msg('{0} introuvable', [msg('Produit')])` pour un texte traduit à
    l'affichage, `t(texte, lang)` pour l'afficher, `money(n)` pour un montant.
  - Traductions : `apps/api/tools/i18n_en.json` (clé française → anglais). Après modification :
    `python3 apps/api/tools/i18n_build.py` (régénère `src/shared/i18n/en.ts`).
    `python3 apps/api/tools/i18n_keys.py` liste les textes du serveur à traduire.

## Tests

```bash
pnpm test        # unitaires
pnpm test:e2e    # bout en bout : TEST_DATABASE_URL (base vide, rôle non superutilisateur) + REDIS_URL
```

La CI GitHub Actions lance build, typecheck, tests unitaires et e2e (PostgreSQL 16 + Redis).

## Où en est le projet

Fait : caisse et clôture, stock et inventaire, clients et crédits, relances, factures et devis, achats
fournisseurs et facture en photo, livraisons, réservation en ligne, boutique en ligne complète, fidélité,
rapports et analyses, équipe et points de vente, documents, assistant IA, XIM Pro (Chariow), codes de
connexion Twilio Verify, notifications push, mode hors ligne des ventes, back office XIM,
présentation de bienvenue et tutoriels, app en français et en anglais.

À venir :
1. Serveur en anglais : langue de chaque utilisateur gardée sur le serveur, erreurs, notifications,
   reçus PDF et page de la boutique traduits.
2. Publication Play Store (voir [PLAYSTORE.md](PLAYSTORE.md)) et App Store.
3. Passage de Render en offre payante (« Starter ») avant les premiers vrais clients.
