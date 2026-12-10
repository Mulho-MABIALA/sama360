# Publier XIM sur le Play Store

Tout ce qu'il faut, dans l'ordre : le compte Play Console, la clé de signature, le fichier à
envoyer, la fiche (français et anglais) et les questionnaires. Les visuels (icône, bannière,
8 captures) sont prêts dans `apps/mobile/store/playstore/` (français) et
`apps/mobile/store/playstore/en/` (anglais) ; pour les refaire après un changement d'écran :

```bash
cd apps/mobile
SAMA_SCREENSHOTS=1 flutter test test/store_screenshots_test.dart --update-goldens
python3 store/compose_store.py
SAMA_LANG=en SAMA_SCREENSHOTS=1 flutter test test/store_screenshots_test.dart --update-goldens
python3 store/compose_store.py en
```

---

## 0. Le compte développeur (une seule fois)

play.google.com/console → créer un compte **personnel** : **25 $ une seule fois**, pièce
d'identité et numéro de téléphone vérifiés par Google (quelques jours).

Pour un compte personnel récent, Google exige avant la mise en ligne publique un **test fermé
avec au moins 12 testeurs inscrits pendant 14 jours d'affilée** (voir l'étape 6). Le compte
« organisation » n'a pas cette obligation mais demande un numéro D-U-N-S pour Zolaa Tech
(jusqu'à 30 jours d'attente) : le compte personnel est le plus simple pour commencer.

## 1. La clé de signature (une seule fois, sur le PC)

La clé « upload » signe chaque version envoyée à Google. **Si elle est perdue, on ne peut
plus mettre l'app à jour** (sauf démarche auprès de Google) : la garder en lieu sûr,
avec son mot de passe, hors du dépôt git (copie sur clé USB + mot de passe dans un coffre).

Dans PowerShell (le `keytool` d'Android Studio, peu gourmand en mémoire) :

```powershell
& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkeypair -v `
  -keystore "$env:USERPROFILE\xim-upload.jks" -storetype JKS `
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Il demande un mot de passe (deux fois), puis nom, organisation (Zolaa Tech), ville, pays (SN).
Utiliser **le même mot de passe** pour la clé si on le redemande.

## 2. Construire le fichier à envoyer (.aab) — sur GitHub

Le PC n'a pas assez de mémoire pour construire la version Play Store : GitHub le fait
(workflow `.github/workflows/android-release.yml`).

**Une seule fois**, transformer la clé en texte pour GitHub (PowerShell) :

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$env:USERPROFILE\xim-upload.jks")) | Set-Clipboard
```

(le texte est copié dans le presse-papiers), puis dans GitHub → **Settings → Secrets and
variables → Actions → New repository secret** :

| Secret | Valeur |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | coller le texte copié |
| `ANDROID_KEYSTORE_PASSWORD` | le mot de passe de la clé |
| `ANDROID_KEY_ALIAS` | `upload` (facultatif, c'est la valeur par défaut) |
| `GOOGLE_SERVICES_JSON` | tout le contenu de `apps/mobile/android/app/google-services.json` (notifications push) |
| `SENTRY_DSN_APP` | le DSN du projet Sentry `xim-app` (rapports de plantage) |

**À chaque version** : changer la version dans `apps/mobile/pubspec.yaml` si on veut
(`version: 1.0.0+1` → `1.0.1+1` ; le nombre après `+` est ignoré, GitHub le calcule et
l'augmente à chaque construction), pousser, puis **Actions → « Version Play Store » → Run
workflow**. Après 10 minutes environ, télécharger `xim-play-store-N` en bas de la page du
lancement : il contient `app-release.aab`.

Identifiant de l'app : **`tech.zolaa.xim`** (définitif une fois publiée).

> Construire sur le PC reste possible (avec `apps/mobile/android/key.properties`, ignoré par
> git) : `$env:SAMA_STORE="true"; flutter build appbundle --release --dart-define=STORE=true`.

## 3. Créer l'app dans la Play Console

play.google.com/console → **Créer une application** :

| Champ | Valeur |
|---|---|
| Nom | XIM |
| Langue par défaut | Français (France) – fr-FR |
| Application ou jeu | Application |
| Gratuite ou payante | Gratuite (l'abonnement Pro se paie hors de l'app, sur le web) |

Activer **la signature des applications par Google Play** (proposée par défaut) : Google garde
la clé de diffusion, nous gardons seulement la clé upload.

## 4. Fiche du Play Store

**Nom** (30 caractères max) :
> XIM : caisse, stock et boutique

**Description courte** (80 caractères max) :
> Caisse, stock, crédits clients et boutique en ligne pour les commerçants.

**Description complète** :

> XIM, c'est votre boutique dans la poche : vendez, suivez votre stock et vos crédits,
> et vendez en ligne, depuis votre téléphone.
>
> 💰 UNE CAISSE RAPIDE
> • Encaissez en quelques secondes : espèces, Wave, Orange Money, MTN MoMo, Moov, crédit.
> • Scannez les codes-barres avec l'appareil photo.
> • Montrez votre QR Wave au client avec le montant.
> • Vendez même sans internet : la vente part toute seule au retour du réseau.
> • Reçus envoyés par WhatsApp ou en PDF.
>
> 📦 UN STOCK TOUJOURS À JOUR
> • Le stock baisse à chaque vente, alerte avant la rupture.
> • Tailles et couleurs (habits, chaussures), vente au mètre, au kilo, au carton.
> • Commandes aux fournisseurs, réception de la marchandise, prix d'achat moyen.
> • Plusieurs points de vente, transferts entre boutiques.
>
> 📒 LES CRÉDITS SOUS CONTRÔLE
> • Qui vous doit combien, depuis quand.
> • Crédit maximum par client, rappels par WhatsApp ou SMS.
> • Programme de fidélité : points et récompenses.
>
> 🛍️ VOTRE BOUTIQUE EN LIGNE
> • Une page à votre nom, avec photo de couverture, à partager sur WhatsApp, Facebook, TikTok.
> • Vos clients commandent sans compte ; livraison ou retrait.
> • Statuts WhatsApp prêts à publier, avec le lien vers le produit.
>
> 📊 VOS CHIFFRES, CLAIRS
> • Vendu, gagné, ce qu'on vous doit, jour par jour.
> • Dépenses, fin de journée de caisse, produits qui dorment.
>
> 🧑‍🍳 POUR CHAQUE MÉTIER
> • Restaurant : suppléments et options.
> • Alimentation : dates de péremption.
> • Téléphonie : IMEI et garantie sur le reçu.
> • Salon et prestataires : rendez-vous en ligne.
>
> 🔔 PRÉVENU AU BON MOMENT
> • Stock bas ou épuisé, produits bientôt périmés, écart de caisse, caisse restée ouverte.
> • Nouvelle commande en ligne, client qui n'a pas remboursé, facture en retard.
> • Votre journée et votre bilan du mois, prêts à partager.
>
> 👥 EN ÉQUIPE
> • Invitez vos vendeurs avec leur rôle : chacun voit ce qu'il doit voir.
> • Code PIN et empreinte pour les actions sensibles.
>
> 🌍 En français et en anglais.
>
> Gratuit pour commencer, avec un vendeur. XIM Pro débloque la boutique en ligne,
> les gérants et vendeurs en plus, les livraisons et l'assistant.
> Disponible aujourd'hui au Sénégal, en Côte d'Ivoire et au Congo.

**Catégorie** : Entreprise · **Tags** : point de vente, gestion de stock, facturation.

**Coordonnées** : e-mail `imulhomabiala@gmail.com` (ou l'adresse pro), site
`https://sama360-api.onrender.com`.

**Règles de confidentialité** : `https://sama360-api.onrender.com/confidentialite`

**Visuels** :

| Élément | Fichier |
|---|---|
| Icône 512 × 512 | `icone-512.png` |
| Bannière 1024 × 500 | `banniere-1024x500.png` |
| Captures téléphone (8) | `capture-1.png` … `capture-8.png` (1080 × 1920) |

Fichiers anglais (fiche en-US) : les mêmes noms dans `store/playstore/en/`.

### Fiche en anglais (en-US)

Dans **Croissance → Présence sur le Store → Fiche principale → Gérer les traductions →
Ajouter ses propres traductions → Anglais (États-Unis) – en-US**, coller les textes ci-dessous et
envoyer les visuels de `store/playstore/en/`.

**Name** :
> XIM: POS, stock & online shop

**Short description** :
> Register, stock, customer credit and an online shop for small businesses.

**Full description** :

> XIM puts your whole shop in your pocket: sell, track your stock and customer credit,
> and sell online, all from your phone.
>
> 💰 A FAST REGISTER
> • Check out in seconds: cash, Wave, Orange Money, MTN MoMo, Moov, or on credit.
> • Scan barcodes with the camera.
> • Show your Wave QR code to the customer with the amount.
> • Sell even without internet: the sale is sent as soon as the network is back.
> • Receipts sent on WhatsApp or as PDF.
>
> 📦 STOCK ALWAYS UP TO DATE
> • Stock goes down with every sale, with an alert before you run out.
> • Sizes and colours (clothes, shoes), sell by the metre, by the kilo, by the carton.
> • Supplier orders, receiving goods, average purchase price.
> • Several outlets, transfers between shops.
>
> 📒 CUSTOMER CREDIT UNDER CONTROL
> • Who owes you how much, and since when.
> • Credit limit per customer, reminders on WhatsApp or SMS.
> • Loyalty programme: points and rewards.
>
> 🛍️ YOUR ONLINE SHOP
> • A page in your name, with a cover photo, to share on WhatsApp, Facebook, TikTok.
> • Customers order without an account; delivery or pickup.
> • WhatsApp statuses ready to post, with a link to the product.
>
> 📊 YOUR FIGURES, CLEAR
> • Sold, earned, owed to you, day by day.
> • Expenses, end-of-day register count, products that don't sell.
>
> 🔔 ALERTS AT THE RIGHT TIME
> • Low or out-of-stock items, products about to expire, register differences.
> • New online orders, customers who haven't repaid, overdue invoices.
> • Your day and your monthly report, ready to share.
>
> 🧑‍🍳 FOR EVERY TRADE
> • Restaurants: extras and options.
> • Food shops: expiry dates.
> • Phone shops: IMEI and warranty on the receipt.
> • Salons and service providers: online booking.
>
> 👥 AS A TEAM
> • Invite your sellers with their role: everyone sees what they need to see.
> • PIN code and fingerprint for sensitive actions.
>
> 🌍 In English and French.
>
> Free to start, with one seller. XIM Pro unlocks the online shop, managers and more sellers,
> deliveries and the assistant.
> Available today in Senegal, Côte d'Ivoire and Congo.

**Notes de version** (première version) :
> fr-FR : Première version de XIM : caisse, stock, crédits clients, boutique en ligne.
> en-US : First release of XIM: register, stock, customer credit, online shop.

## 5. Questionnaires de la Play Console

### Accès à l'application (validation par Google)
Toutes les fonctions demandent une connexion par code SMS. Donner le **compte de démonstration** :
dans Render, renseigner `REVIEW_PHONE` (ex. `+221700000777`, un numéro qui n'est à personne)
et `REVIEW_CODE` (6 chiffres). Ce numéro reçoit toujours ce code, sans SMS.
Dans la console : « Toutes ou certaines fonctionnalités sont limitées » →
identifiant = le numéro (77 000 07 77 avec le Sénégal choisi), mot de passe = le code,
instructions (en anglais, pour l'équipe de Google) :
« Choose Senegal, enter the number, then the 6-digit code. A demo shop (Boutique Awa) is already
filled with products, customers and four weeks of sales, with all Pro features on. The app can be
switched to English with the FR · EN toggle on the login screen. The app then asks you to choose a
4-digit PIN: any PIN works. »

À la première connexion de ce numéro, le serveur crée la **boutique de démonstration**
(« Boutique Awa », propriétaire « Awa Diop ») : 16 produits, 6 clients dont 2 avec un crédit,
un fournisseur, des dépenses, des ventes sur les 28 derniers jours, et XIM Pro activé.
À chaque connexion suivante, les jours sans vente sont complétés : le tableau de bord n'est jamais
vide. Pratique aussi pour faire une démonstration à un commerçant.

### Annonces
L'application ne contient **pas** d'annonces.

### Classification du contenu
Catégorie « Utilitaires, productivité, communication… » : répondre non à toutes les questions
(pas de violence, pas de contenu sexuel, pas de jeux d'argent…) → classé « Tout public ».

### Public cible
18 ans et plus (outil professionnel pour commerçants). L'app ne s'adresse pas aux enfants.

### Sécurité des données
- Données chiffrées en transit : **oui** (HTTPS).
- Les utilisateurs peuvent demander la suppression : **oui** — dans l'app (Profil → Supprimer mon
  compte) et sur le web : `https://sama360-api.onrender.com/suppression-compte`.
- Données collectées (aucune n'est vendue ni partagée à des fins publicitaires) :

| Type | Donnée | Pourquoi | Obligatoire |
|---|---|---|---|
| Infos personnelles | Numéro de téléphone | Compte, connexion | Oui |
| Infos personnelles | Nom, e-mail | Compte, reçus | Nom oui, e-mail non |
| Photos | Photos de produits, logo, couverture, factures | Fonctionnement de l'app | Non |
| Infos financières | Historique des ventes, achats, dépenses de la boutique | Fonctionnement de l'app | Oui |
| Contacts | Noms et téléphones des clients saisis par le commerçant | Fonctionnement (crédits, reçus) | Non |
| Identifiants de l'appareil | Jeton de notifications | Notifications | Non |
| Infos et performances de l'app | Rapports de plantage (Sentry), sans numéros de téléphone | Corriger les bugs | Non |

Partage : aux prestataires techniques seulement (hébergement Render et Neon, stockage des
fichiers, envoi des SMS, Firebase pour les notifications, Sentry pour les plantages), pour faire fonctionner le service.

### Autorisations demandées par l'app
- **Appareil photo** : scanner les codes-barres, photographier les produits et les factures.
- **Biométrie** : déverrouiller l'app avec l'empreinte (facultatif).
- **Internet**, **notifications**.

## 6. Envoyer la première version

1. **Tester et publier → Tests → Test interne** : créer une version, envoyer `app-release.aab`,
   s'ajouter comme testeur (son adresse Gmail), installer depuis le lien d'inscription.
   Pas d'examen Google ici : c'est pour vérifier que tout marche.
2. **Test fermé** (obligatoire pour un compte personnel récent) : créer une liste d'au moins
   **12 testeurs** (adresses Gmail, en prévoir 15 à 20 car certains se désinscrivent), envoyer la
   même version, partager le lien. Chaque testeur clique « Devenir testeur » puis installe l'app.
   Ils doivent **rester inscrits 14 jours d'affilée** : si on tombe sous 12, le compteur repart.
   Bons testeurs : commerçants de confiance, amis, famille, camarades de l'ISI. Leur demander
   d'ouvrir l'app de temps en temps et de laisser un avis dans le Play Store (privé pendant le test).
3. Après 14 jours : **Tableau de bord → Demander l'accès à la production**, répondre aux questions
   (comment le test s'est passé, ce qui a été corrigé, à qui s'adresse l'app).
4. **Production** : créer la version, notes de version (« Première version de XIM »),
   pays : Sénégal, Côte d'Ivoire, Congo (et autres au choix), envoyer pour examen (1 à 7 jours).
