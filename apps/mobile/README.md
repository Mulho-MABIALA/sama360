# XIM — app mobile et web (Flutter)

Application des commerçants (Android, iPhone, web sur `/app`) et back office XIM (`lib/admin_main.dart`,
web sur `/admin`). Elle parle à l'API de `apps/api`. En français et en anglais (voir « Langues »).

| Accueil | Caisse | Stock | Carnet de crédit |
| --- | --- | --- | --- |
| ![](docs/screens/2_accueil.png) | ![](docs/screens/3_caisse.png) | ![](docs/screens/4_stock.png) | ![](docs/screens/6_fiche_client.png) |

## Prérequis

- **Flutter 3.47 ou plus récent** (`flutter --version` ; sinon `flutter upgrade`).
- L'API et le worker lancés (`pnpm dev` et `pnpm worker` à la racine du dépôt).
- Un émulateur Android, ou un téléphone Android en mode développeur.

## Lancer l'app

```bash
cd apps/mobile
flutter pub get

# Chrome ou émulateur Android : l'adresse de l'API est choisie automatiquement
# (localhost:3000 dans Chrome, 10.0.2.2:3000 depuis l'émulateur)
flutter run

# Vrai téléphone sur le même Wi-Fi que le PC : remplacer par l'IP du PC (ipconfig sous Windows)
flutter run --dart-define=API_URL=http://192.168.1.20:3000
```

En développement, le **code SMS s'affiche dans le terminal de l'API** (`Code de connexion pour +221… : 123456`).
Sous Windows, autoriser Node.js dans le pare-feu si le téléphone ne joint pas le PC.

## Organisation

```text
lib/
├── main.dart                 # point d'entrée, thème, langue (fr / en)
├── admin_main.dart           # back office XIM (web /admin), en français
├── router.dart               # navigation + redirections selon la session
├── core/
│   ├── api/api_client.dart   # Dio : jeton, X-Business-Id, rafraîchissement unique, erreurs
│   ├── api/session_store.dart# jetons dans le stockage chiffré du téléphone
│   ├── models.dart           # modèles alignés sur les réponses de l'API
│   ├── repositories.dart     # toutes les routes utilisées, typées
│   ├── providers.dart        # état Riverpod (entreprise, résumé, stock, crédits…)
│   ├── i18n.dart             # tr(), plural(), langue choisie (languageProvider)
│   ├── language_picker.dart  # choix FR · EN (connexion, Profil → Langue)
│   └── theme.dart, format.dart, widgets.dart
├── l10n/                     # dictionnaire anglais (en.dart, en_core.dart)
└── features/
    ├── auth/                 # téléphone → code → nom
    ├── business/             # choisir / créer une entreprise
    ├── home/                 # accueil : résumé du jour, raccourcis, services
    ├── sales/                # caisse et panier
    ├── inventory/            # stock, entrées, nouveaux produits
    ├── customers/            # carnet de crédit, fiche client, remboursements
    ├── guide/                # présentation de bienvenue et tutoriels pas à pas
    ├── admin/                # écrans du back office
    └── shell/                # barre du bas, compte, démarrage
```
(et les autres services : `invoicing/`, `purchasing/`, `delivery/`, `booking/`, `shop/`, `loyalty/`,
`reports/`, `cash/`, `team/`, `documents/`, `pro/`…)

Points importants :
- **Ventes sans doublon** : chaque panier reçoit un identifiant (UUID v7) au premier encaissement ;
  si le réseau coupe et que l'on réessaie, le serveur reconnaît la vente au lieu d'en créer une deuxième.
- **Session** : quand le jeton expire, un seul rafraîchissement est fait même si plusieurs écrans
  chargent en même temps (le serveur coupe la session si un jeton est réutilisé).
- **Photos produit** : prises ou choisies sur le téléphone, réduites à 1080 px et compressées avant l'envoi
  (rapide même en 3G). Affichées dans la caisse et le stock ; initiales du produit si pas de photo.
- **Droits** : l'accueil masque les bénéfices aux caissiers, le stock masque les modifications
  à ceux qui n'ont pas `inventory:write`.

## Monument du jour

L'en-tête de l'accueil affiche chaque jour la photo d'un monument (31 photos, majorité africaine),
embarquée dans l'app pour fonctionner hors ligne : `assets/monuments/`, liste dans
`lib/features/home/monuments_data.dart`. Les photos viennent de Wikimedia Commons sous licence libre
(CC0, CC BY, CC BY-SA, domaine public) ; un appui sur le nom du monument affiche l'auteur et la licence,
comme l'exigent ces licences.

## Tests

```bash
flutter analyze
flutter test                      # logique + écrans (données factices)

# Parcours réel contre une API de développement (journal de l'API = codes OTP)
SAMA_API_URL=http://localhost:3000 SAMA_OTP_LOG=chemin/vers/api.log flutter test test/integration

# Régénérer les captures de docs/screens
SAMA_SCREENSHOTS=1 flutter test test/screenshots_test.dart --update-goldens
```

## Langues

L'app est en **français** et en **anglais**. La langue se choisit dès la connexion (FR · EN en haut de
l'écran) ou dans Profil → Langue ; elle est gardée sur le téléphone. Au premier lancement, l'app prend
la langue du téléphone (anglais, sinon français). Le back office reste en français.

Chaque appel à l'API envoie la langue (`X-Lang`, dans `core/api/api_client.dart`) : les messages
d'erreur et la liste des notifications arrivent déjà traduits. Changer de langue met aussi à jour la
langue du compte (`PATCH /v1/me {locale}`), utilisée pour les notifications push.

**Écrire un texte affiché** : toujours en français, entouré de `tr()` ; les valeurs variables en `{0}`, `{1}`…

```dart
Text(tr('Recevoir le code'))
tr('Envoyé {0} au {1}', [canal, numero])
plural(n, '{0} vente', '{0} ventes')            // singulier / pluriel
```

- Le dictionnaire anglais est `lib/l10n/en_core.dart`, généré depuis `tool/i18n_en.json`
  (`{ "texte français": "English text" }`). Une phrase absente s'affiche en français : rien ne casse.
- Les valeurs **enregistrées** (unités, métiers, rôles, couleurs) restent en français sur le serveur ;
  on les traduit seulement à l'affichage (`tr(unit)`), pour qu'une même boutique serve des membres de langues différentes.
- Dates et nombres : `DateFormat(…, appLocale)` et les fonctions de `core/format.dart`.

**Outils** (`tool/`, Python 3) :

| Script | Rôle |
| --- | --- |
| `i18n_wrap.py fichiers…` | entoure les textes affichés de `tr()` et retire les `const` qui gênent (`--dry` pour voir) |
| `i18n_plurals.py`, `i18n_enums.py`, `i18n_fields.py` | pluriels `${n > 1 ? 's' : ''}`, libellés d'enums, champs de données const |
| `i18n_left.py fichiers…` | liste les textes français oubliés (`--data` : données const) |
| `i18n_keys.py fichiers…` | liste toutes les clés utilisées (JSON) |
| `i18n_build.py tool/i18n_en.json lib/l10n/en_core.dart enCore "…" [clés.json]` | régénère le dictionnaire |

Après un nouvel écran : `i18n_wrap.py` sur le fichier, ajouter les traductions dans `tool/i18n_en.json`,
`i18n_build.py`, puis `flutter test test/i18n_test.dart` (mêmes `{0}` en français et en anglais,
principaux écrans ouverts en anglais sans erreur).

## Prochaines étapes

- Serveur en anglais (erreurs, notifications, reçus PDF du serveur, page de la boutique).
- Publication Play Store et App Store.

## Mode hors ligne

- **Lecture** : les dernières réponses de l'API (profil, entreprise, catalogue, stock, clients,
  résumé du jour, ventes du jour, carnet de crédit) sont gardées sur le téléphone et réutilisées
  quand le serveur est injoignable. La recherche de produits et de clients fonctionne dans ces données.
- **Ventes** : sans réseau, l'encaissement est gardé dans une file sur le téléphone
  (`core/offline/pending_sales.dart`), avec l'heure de la vente. La file part toute seule
  (toutes les 30 s, au retour de l'app au premier plan, ou via « Envoyer »), dans l'ordre.
  Chaque vente garde son identifiant : un renvoi ne crée jamais de doublon côté serveur.
- **Refus du serveur** (produit supprimé…) : la vente est mise de côté « à vérifier » dans
  l'historique, avec le motif ; on peut la renvoyer ou la supprimer.
- Le stock affiché retire les ventes pas encore envoyées.
- La déconnexion efface le cache et prévient s'il reste des ventes non envoyées.
