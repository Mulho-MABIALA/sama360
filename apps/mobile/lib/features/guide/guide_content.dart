import 'package:material_ui/material_ui.dart';
import '../../core/i18n.dart';

/// Une étape d'un tutoriel.
class GuideStep {
  const GuideStep(this._title, this._text, [this.icon]);
  final String _title;
  String get title => tr(_title);
  final String _text;
  String get text => tr(_text);
  final IconData? icon;
}

/// Un tutoriel : une fonctionnalité expliquée étape par étape, avec l'écran où l'essayer.
class Guide {
  const Guide({
    required this.id,
    required this.family,
    required this._title,
    required this._summary,
    required this.icon,
    required this.color,
    required this.steps,
    this.route,
    this.perm,
    this._tip,
  });
  final String id;
  final String family;
  final String _title;
  String get title => tr(_title);

  /// À quoi ça sert, en une phrase.
  final String _summary;
  String get summary => tr(_summary);
  final IconData icon;
  final Color color;
  final List<GuideStep> steps;

  /// Écran où l'essayer (null : pas d'écran dédié).
  final String? route;

  /// Droit nécessaire : un vendeur ne voit pas le tutoriel de l'équipe.
  final String? perm;

  /// Le conseil en fin de tutoriel.
  final String? _tip;
  String? get tip => _tip == null ? null : tr(_tip);
}

/// Familles, dans l'ordre de « Tous les services ».
const guideFamilies = [
  ('Bien démarrer', 'Les premiers pas, dans l’ordre'),
  ('Vendre', 'Encaisser et suivre l’argent du jour'),
  ('Clients', 'Garder vos clients et récupérer vos crédits'),
  ('Stock et achats', 'Vos marchandises et vos fournisseurs'),
  ('En ligne', 'Vendre et prendre des rendez-vous sur internet'),
  ('Gestion', 'Suivre votre activité et organiser la boutique'),
];

const guides = <Guide>[
  // ───────────────────────────── Bien démarrer
  Guide(
    id: 'start',
    family: 'Bien démarrer',
    title: 'Vos 5 premières minutes',
    summary: 'Préparer la boutique pour vendre dès aujourd’hui',
    icon: Icons.rocket_launch_rounded,
    color: Color(0xFF0A8453),
    route: '/business/settings',
    perm: 'business:update',
    steps: [
      GuideStep(
        'Ajoutez votre logo',
        'Ma boutique → logo. Il apparaît sur vos reçus, vos factures et votre boutique en ligne.',
        Icons.storefront_rounded,
      ),
      GuideStep(
        'Notez vos numéros Wave, Orange Money…',
        'Ma boutique → moyens de paiement. Le client voit où payer, sur le reçu et sur l’écran de vente.',
        Icons.account_balance_wallet_rounded,
      ),
      GuideStep(
        'Ajoutez vos produits',
        'Un par un, en scannant les codes-barres, ou d’un coup avec un fichier Excel.',
        Icons.inventory_2_rounded,
      ),
      GuideStep(
        'Ouvrez la caisse et faites une vente',
        'Le reçu part au client sur WhatsApp. Votre journée commence.',
        Icons.point_of_sale_rounded,
      ),
      GuideStep(
        'Invitez votre équipe',
        'Vos vendeurs se connectent avec leur propre numéro. Vous choisissez ce qu’ils peuvent faire.',
        Icons.groups_rounded,
      ),
    ],
    tip: 'La carte « Pour bien démarrer » de l’accueil vous guide pas à pas et se coche toute seule.',
  ),

  // ───────────────────────────── Vendre
  Guide(
    id: 'sale',
    family: 'Vendre',
    title: 'Faire une vente',
    summary: 'Encaisser des articles et envoyer le reçu',
    icon: Icons.point_of_sale_rounded,
    color: Color(0xFF0A8453),
    route: '/pos',
    perm: 'sales:create',
    steps: [
      GuideStep(
        'Ouvrez la caisse',
        'Le matin, touchez « Ouvrir ma caisse » et indiquez l’argent déjà dans le tiroir (le fond de caisse).',
        Icons.lock_open_rounded,
      ),
      GuideStep(
        'Ajoutez les articles',
        'Touchez un produit pour l’ajouter au panier, cherchez-le par son nom, ou « Scanner un article » avec l’appareil photo.',
        Icons.add_shopping_cart_rounded,
      ),
      GuideStep(
        'Ajustez si besoin',
        'Touchez une ligne pour changer la quantité ou le prix. « Faire une remise » réduit toute la vente.',
        Icons.tune_rounded,
      ),
      GuideStep(
        'Choisissez le client (facultatif)',
        'Utile pour ses points de fidélité, son historique, et obligatoire pour une vente à crédit.',
        Icons.person_add_alt_1_rounded,
      ),
      GuideStep(
        'Encaissez',
        'Touchez « Encaisser », choisissez espèces, Wave, Orange Money… Pour le mobile money, « Montrer le QR au client ».',
        Icons.payments_rounded,
      ),
      GuideStep(
        'Envoyez le reçu',
        'Sur WhatsApp au client, en PDF, ou « Imprimer le reçu » sur une imprimante Bluetooth.',
        Icons.receipt_long_rounded,
      ),
    ],
    tip: 'Sans internet, la vente est gardée sur le téléphone et envoyée toute seule au retour du réseau.',
  ),
  Guide(
    id: 'credit',
    family: 'Vendre',
    title: 'Vendre à crédit',
    summary: 'Le client paie plus tard, XIM s’en souvient',
    icon: Icons.handshake_rounded,
    color: Color(0xFFE5484D),
    route: '/pos',
    perm: 'sales:create',
    steps: [
      GuideStep('Ajoutez les articles au panier', 'Comme pour une vente normale.', Icons.add_shopping_cart_rounded),
      GuideStep(
        'Choisissez le client',
        'Une vente à crédit est toujours au nom d’un client. Créez sa fiche en 10 secondes s’il est nouveau.',
        Icons.person_search_rounded,
      ),
      GuideStep(
        'Touchez « Valider à crédit »',
        'S’il donne une partie tout de suite, indiquez « l’avance du client » : seul le reste est dû.',
        Icons.event_note_rounded,
      ),
      GuideStep(
        'Quand il rembourse',
        'Clients → sa fiche → « Encaisser un remboursement ». Les plus anciennes ventes sont soldées d’abord.',
        Icons.savings_rounded,
      ),
      GuideStep(
        'S’il tarde',
        'Relances → « Envoyer » : un message WhatsApp poli, avec le montant dû.',
        Icons.campaign_rounded,
      ),
    ],
    tip: 'Fixez un plafond de crédit en modifiant la fiche du client : XIM prévient avant de le dépasser.',
  ),
  Guide(
    id: 'return',
    family: 'Vendre',
    title: 'Retour ou annulation',
    summary: 'Le client rend un article, ou la vente était une erreur',
    icon: Icons.assignment_return_rounded,
    color: Color(0xFF8A5A2B),
    route: '/sales',
    perm: 'sales:read',
    steps: [
      GuideStep(
        'Retrouvez la vente',
        'Ventes → Reçus : cherchez par numéro, client ou date, puis ouvrez le reçu.',
        Icons.search_rounded,
      ),
      GuideStep(
        'Un ou quelques articles rendus',
        '« Le client rend des articles » : choisissez lesquels et combien. Le stock remonte, l’argent rendu sort de la caisse.',
        Icons.keyboard_return_rounded,
      ),
      GuideStep(
        'Toute la vente est une erreur',
        '« Annuler la vente » (gérant ou propriétaire). Une vente d’un autre jour devient un retour daté d’aujourd’hui.',
        Icons.cancel_rounded,
      ),
    ],
    tip: 'Les points de fidélité gagnés sur les articles rendus sont retirés automatiquement.',
  ),
  Guide(
    id: 'cash',
    family: 'Vendre',
    title: 'La caisse du jour',
    summary: 'Ouvrir, suivre et fermer la caisse sans écart',
    icon: Icons.account_balance_wallet_rounded,
    color: Color(0xFF13241C),
    route: '/cash',
    perm: 'sales:create',
    steps: [
      GuideStep(
        'Le matin : « Ouvrir ma caisse »',
        'Indiquez l’argent dans le tiroir. Sans caisse ouverte, on ne peut pas vendre.',
        Icons.wb_sunny_rounded,
      ),
      GuideStep(
        'Pendant la journée',
        'Les ventes s’ajoutent toutes seules. Notez un apport (« Entrée ») ou un retrait (« Sortie ») avec son motif.',
        Icons.swap_vert_rounded,
      ),
      GuideStep(
        'Le soir : « Fermer la caisse »',
        'Comptez les billets et pièces. XIM compare avec ce qu’il devrait y avoir et montre l’écart.',
        Icons.nightlight_round,
      ),
    ],
    tip: 'Oubliée ? La caisse se ferme toute seule à minuit, marquée « Auto · minuit » dans l’historique.',
  ),
  Guide(
    id: 'invoice',
    family: 'Vendre',
    title: 'Devis et factures',
    summary: 'Un document propre, en PDF, envoyé sur WhatsApp',
    icon: Icons.receipt_long_rounded,
    color: Color(0xFF7A5AF8),
    route: '/invoices',
    perm: 'invoicing:read',
    steps: [
      GuideStep(
        'Créez le document',
        'Factures → Nouveau : choisissez devis ou facture, puis « Choisir le client ».',
        Icons.note_add_rounded,
      ),
      GuideStep(
        'Ajoutez les lignes',
        'Un « Produit » de votre stock, ou une « Ligne libre » (service, main-d’œuvre…) avec son prix.',
        Icons.playlist_add_rounded,
      ),
      GuideStep(
        'Envoyez-le',
        '« Enregistrer », puis WhatsApp, PDF ou Imprimer. Votre logo et vos coordonnées sont dessus.',
        Icons.send_rounded,
      ),
      GuideStep(
        'Le devis est accepté',
        '« Transformer en facture » : rien à ressaisir.',
        Icons.published_with_changes_rounded,
      ),
      GuideStep(
        'Le client paie',
        '« Enregistrer un paiement », en une ou plusieurs fois. Les factures en retard sont signalées.',
        Icons.price_check_rounded,
      ),
    ],
  ),

  // ───────────────────────────── Clients
  Guide(
    id: 'customers',
    family: 'Clients',
    title: 'Votre carnet de clients',
    summary: 'Qui achète quoi, et qui vous doit combien',
    icon: Icons.people_alt_rounded,
    color: Color(0xFF2F6FDB),
    route: '/customers',
    perm: 'contacts:read',
    steps: [
      GuideStep(
        'Ajoutez un client',
        'Clients → « Nouveau client » : nom et numéro suffisent. Ou créez-le pendant une vente.',
        Icons.person_add_rounded,
      ),
      GuideStep(
        'Ouvrez sa fiche',
        'Total acheté, achat moyen, dernier achat, et ce qu’il vous doit. « Appeler » ou WhatsApp en un geste.',
        Icons.badge_rounded,
      ),
      GuideStep(
        'Une dette d’avant XIM ?',
        '« Ajouter une ancienne dette » : elle rejoint son carnet de crédit.',
        Icons.history_edu_rounded,
      ),
      GuideStep(
        'Faites le point avec lui',
        '« Relevé de compte (PDF) » : toutes ses ventes et ses remboursements, à lui envoyer.',
        Icons.picture_as_pdf_rounded,
      ),
    ],
  ),
  Guide(
    id: 'reminders',
    family: 'Clients',
    title: 'Relancer les dettes',
    summary: 'Récupérer votre argent sans gêne',
    icon: Icons.campaign_rounded,
    color: Color(0xFFE5484D),
    route: '/reminders',
    perm: 'contacts:read',
    steps: [
      GuideStep(
        'Ouvrez « Relances »',
        '« À relancer » liste les clients qui vous doivent de l’argent depuis un moment.',
        Icons.list_alt_rounded,
      ),
      GuideStep(
        'Touchez « Envoyer »',
        'WhatsApp s’ouvre avec un message poli et le montant exact. Vous pouvez le modifier avant d’envoyer.',
        Icons.send_rounded,
      ),
      GuideStep(
        'Suivez',
        '« Historique » garde la date de chaque relance, pour ne pas relancer deux fois le même jour.',
        Icons.history_rounded,
      ),
    ],
  ),
  Guide(
    id: 'loyalty',
    family: 'Clients',
    title: 'La fidélité',
    summary: 'Des points à chaque achat pour faire revenir vos clients',
    icon: Icons.stars_rounded,
    color: Color(0xFFE0A100),
    route: '/loyalty',
    perm: 'contacts:read',
    steps: [
      GuideStep(
        'Lancez le programme',
        'Fidélité → « Lancer le programme » : combien dépenser pour gagner 1 point, combien de points pour une réduction.',
        Icons.flag_rounded,
      ),
      GuideStep(
        'Vendez avec le client',
        'Choisissez le client à la vente : ses points s’ajoutent tout seuls.',
        Icons.add_card_rounded,
      ),
      GuideStep(
        'Il utilise ses points',
        'À l’encaissement, XIM propose d’utiliser ses points : la réduction s’applique.',
        Icons.redeem_rounded,
      ),
    ],
    tip: 'Offrez des points à un bon client depuis sa fiche : « Offrir des points ».',
  ),

  // ───────────────────────────── Stock et achats
  Guide(
    id: 'products',
    family: 'Stock et achats',
    title: 'Ajouter vos produits',
    summary: 'Un par un, au scanner, ou tous d’un coup avec Excel',
    icon: Icons.inventory_2_rounded,
    color: Color(0xFFD9822B),
    route: '/products/new',
    perm: 'catalog:write',
    steps: [
      GuideStep(
        'Un produit',
        'Stock → Ajouter : nom, prix de vente, prix d’achat (pour connaître votre bénéfice) et quantité en stock.',
        Icons.add_box_rounded,
      ),
      GuideStep(
        'La photo et le code-barres',
        '« Prendre une photo » pour la reconnaître vite. Scannez le code-barres : à la vente, un scan suffit.',
        Icons.photo_camera_rounded,
      ),
      GuideStep(
        'Beaucoup de produits à la suite',
        '« Ajouter et suivant » : Entrée enregistre et passe au produit suivant, sans quitter le clavier.',
        Icons.bolt_rounded,
      ),
      GuideStep(
        'Tout votre catalogue d’un coup',
        'Stock → « Importer depuis Excel » : « Télécharger le modèle Excel », remplissez-le, importez. XIM montre un aperçu avant.',
        Icons.upload_file_rounded,
      ),
      GuideStep(
        'Tailles, couleurs, prix de gros',
        'Sur la fiche : des variantes (taille, couleur) et un prix plus bas à partir d’une certaine quantité.',
        Icons.style_rounded,
      ),
    ],
  ),
  Guide(
    id: 'stock',
    family: 'Stock et achats',
    title: 'Suivre le stock',
    summary: 'Savoir ce qu’il reste, et être prévenu avant la rupture',
    icon: Icons.warehouse_rounded,
    color: Color(0xFFD9822B),
    route: '/stock',
    perm: 'inventory:read',
    steps: [
      GuideStep(
        'Les quantités bougent toutes seules',
        'Chaque vente retire du stock, chaque retour ou réception de marchandise en ajoute.',
        Icons.sync_alt_rounded,
      ),
      GuideStep(
        'Marchandise arrivée sans commande ?',
        '« Ajouter au stock » sur la fiche : la quantité, et le prix d’achat si il a changé.',
        Icons.add_rounded,
      ),
      GuideStep(
        'Surveillez « Stock bas »',
        'Les articles sous leur seuil d’alerte. XIM vous prévient aussi par notification.',
        Icons.warning_amber_rounded,
      ),
      GuideStep(
        'La valeur de votre stock',
        'Combien vaut la marchandise en magasin, au prix d’achat.',
        Icons.paid_rounded,
      ),
    ],
  ),
  Guide(
    id: 'inventory',
    family: 'Stock et achats',
    title: 'Faire l’inventaire',
    summary: 'Compter et voir ce qui manque, en francs',
    icon: Icons.fact_check_rounded,
    color: Color(0xFF0E7490),
    route: '/inventory/count',
    perm: 'inventory:read',
    steps: [
      GuideStep(
        'Lancez « Faire un inventaire »',
        'La liste de vos produits s’affiche, avec la quantité que XIM attend.',
        Icons.play_arrow_rounded,
      ),
      GuideStep(
        'Comptez article par article',
        'Tapez la quantité trouvée sur l’étagère, ou scannez l’article.',
        Icons.format_list_numbered_rounded,
      ),
      GuideStep(
        '« Valider l’inventaire »',
        'Le stock est corrigé et XIM montre les écarts : ce qui manque, et combien ça vous coûte.',
        Icons.check_circle_rounded,
      ),
    ],
    tip: 'Si un vendeur trouve des manques, le propriétaire est prévenu par notification.',
  ),
  Guide(
    id: 'reorder',
    family: 'Stock et achats',
    title: 'Savoir quoi commander',
    summary: 'Ce qui va manquer cette semaine, et combien en reprendre',
    icon: Icons.shopping_cart_checkout_rounded,
    color: Color(0xFF8A5A2B),
    route: '/reorder',
    perm: 'inventory:read',
    steps: [
      GuideStep(
        'Ouvrez « À commander »',
        'XIM regarde vos ventes des 30 derniers jours et ce qu’il vous reste.',
        Icons.insights_rounded,
      ),
      GuideStep(
        'Lisez les suggestions',
        'Les articles qui seront épuisés dans moins de 7 jours, avec la quantité pour tenir 2 semaines.',
        Icons.lightbulb_rounded,
      ),
      GuideStep(
        '« Créer la commande »',
        'La commande fournisseur est préremplie : vous n’avez plus qu’à l’envoyer.',
        Icons.local_shipping_rounded,
      ),
    ],
  ),
  Guide(
    id: 'purchases',
    family: 'Stock et achats',
    title: 'Commander aux fournisseurs',
    summary: 'De la commande à la réception de la marchandise',
    icon: Icons.local_shipping_rounded,
    color: Color(0xFF8A5A2B),
    route: '/purchases',
    perm: 'purchasing:read',
    steps: [
      GuideStep(
        'Enregistrez vos fournisseurs',
        'Achats → Fournisseurs → « Nouveau fournisseur » : nom et numéro.',
        Icons.contact_phone_rounded,
      ),
      GuideStep(
        'Faites la commande',
        '« Nouvel achat » : le fournisseur, puis les produits avec quantité et prix.',
        Icons.edit_note_rounded,
      ),
      GuideStep(
        'Envoyez-la',
        '« Envoyer au fournisseur » : par WhatsApp, avec la commande en PDF.',
        Icons.send_rounded,
      ),
      GuideStep(
        'La marchandise arrive',
        '« Marchandise arrivée » puis « Valider la réception » : le stock augmente et le prix de revient se met à jour.',
        Icons.inventory_rounded,
      ),
      GuideStep(
        'Payez',
        '« Payer » : tout ou une partie. XIM garde ce que vous devez encore au fournisseur.',
        Icons.payments_rounded,
      ),
    ],
  ),
  Guide(
    id: 'deliveries',
    family: 'Stock et achats',
    title: 'Les livraisons',
    summary: 'Suivre chaque colis jusqu’au client, et l’argent du livreur',
    icon: Icons.delivery_dining_rounded,
    color: Color(0xFF0EA5E9),
    route: '/deliveries',
    perm: 'sales:read',
    steps: [
      GuideStep(
        'Ajoutez vos livreurs',
        'Livraison → « Ajouter un livreur » : nom et numéro.',
        Icons.two_wheeler_rounded,
      ),
      GuideStep(
        'Créez la course',
        'Adresse, client, montant à encaisser, puis « Assigner » à un livreur.',
        Icons.add_location_alt_rounded,
      ),
      GuideStep(
        '« Envoyer la course »',
        'Le livreur reçoit tout sur WhatsApp : adresse, carte, client, montant.',
        Icons.send_rounded,
      ),
      GuideStep(
        'Suivez',
        '« Colis récupéré : en route », puis « Livrée » ou « Échec de livraison » avec la raison.',
        Icons.route_rounded,
      ),
      GuideStep(
        'Récupérez l’argent',
        'Quand le livreur vous remet l’argent encaissé : « Argent reçu ».',
        Icons.savings_rounded,
      ),
    ],
  ),

  // ───────────────────────────── En ligne
  Guide(
    id: 'shop',
    family: 'En ligne',
    title: 'Votre boutique en ligne',
    summary: 'Vos clients commandent depuis leur téléphone',
    icon: Icons.shopping_bag_rounded,
    color: Color(0xFFDB2777),
    route: '/shop',
    perm: 'business:update',
    steps: [
      GuideStep(
        'Ouvrez la boutique',
        'Boutique → « Ouvrir ma boutique ». Elle a sa propre adresse, à partager.',
        Icons.storefront_rounded,
      ),
      GuideStep(
        'Mettez vos produits en ligne',
        '« Mettre tous mes produits en ligne », ou un par un depuis leur fiche. Une photo par produit, c’est mieux.',
        Icons.cloud_upload_rounded,
      ),
      GuideStep(
        'Réglez-la',
        'Réglages : couverture, numéro WhatsApp, livraison (prix par zone, offerte dès un montant), paiements, horaires, conditions.',
        Icons.settings_rounded,
      ),
      GuideStep(
        'Faites-la connaître',
        '« Copier le lien » ou « Partager en statut » WhatsApp. Le QR code est aussi sur vos reçus.',
        Icons.share_rounded,
      ),
      GuideStep(
        'Traitez les commandes',
        'Elles arrivent dans « Nouvelles », avec une notification. Préparez, livrez, puis « Enregistrer la vente ».',
        Icons.inventory_rounded,
      ),
    ],
    tip: 'La carte « Boutique prête à X % » vous dit ce qui manque pour une boutique complète.',
  ),
  Guide(
    id: 'booking',
    family: 'En ligne',
    title: 'Les rendez-vous',
    summary: 'Coiffure, couture, réparation… vos clients réservent en ligne',
    icon: Icons.event_available_rounded,
    color: Color(0xFF7C3AED),
    route: '/booking',
    perm: 'sales:read',
    steps: [
      GuideStep(
        'Ajoutez vos prestations',
        'Stock → Ajouter une prestation : son prix et sa durée.',
        Icons.content_cut_rounded,
      ),
      GuideStep(
        'Notez un rendez-vous',
        'Réservation → nouveau : le client (« Choisir dans mes clients »), la prestation, le jour et l’heure.',
        Icons.edit_calendar_rounded,
      ),
      GuideStep(
        'Rappel au client',
        '« Rappel WhatsApp » : le client n’oublie pas son rendez-vous.',
        Icons.notifications_active_rounded,
      ),
      GuideStep(
        'Le jour J',
        '« Client venu : encaisser » crée la vente, ou « Client absent » pour le noter.',
        Icons.how_to_reg_rounded,
      ),
      GuideStep(
        'La réservation en ligne',
        'Partagez votre lien : les clients choisissent eux-mêmes un créneau libre.',
        Icons.link_rounded,
      ),
    ],
  ),

  // ───────────────────────────── Gestion
  Guide(
    id: 'day',
    family: 'Gestion',
    title: 'Ma journée',
    summary: 'Le résumé du jour en un coup d’œil',
    icon: Icons.today_rounded,
    color: Color(0xFF0A8453),
    route: '/day',
    perm: 'reports:read',
    steps: [
      GuideStep(
        'Ouvrez « Ma journée »',
        'Encaissé, bénéfice, crédits donnés, état de la caisse, articles à recommander.',
        Icons.dashboard_rounded,
      ),
      GuideStep(
        'Partagez-le',
        'Sur WhatsApp, à un associé ou à vous-même, pour garder une trace.',
        Icons.share_rounded,
      ),
    ],
    tip: 'À 20 h, XIM vous envoie ce résumé en notification.',
  ),
  Guide(
    id: 'expenses',
    family: 'Gestion',
    title: 'Noter une dépense',
    summary: 'Transport, loyer, électricité… pour un vrai bénéfice',
    icon: Icons.money_off_rounded,
    color: Color(0xFFE5484D),
    route: '/',
    perm: 'sales:create',
    steps: [
      GuideStep(
        'Accueil → « Dépenses »',
        'Le montant, le motif, et comment vous l’avez payée (espèces, Wave, Orange Money).',
        Icons.edit_rounded,
      ),
      GuideStep(
        'Payée avec l’argent de la caisse',
        'Choisissez « espèces » : elle sort de la caisse du jour.',
        Icons.point_of_sale_rounded,
      ),
      GuideStep('Le bénéfice tient compte de vos dépenses', 'Dans Rapports et Ma journée.', Icons.trending_up_rounded),
    ],
  ),
  Guide(
    id: 'reports',
    family: 'Gestion',
    title: 'Les rapports',
    summary: 'Ventes, bénéfices et meilleurs articles sur la période',
    icon: Icons.bar_chart_rounded,
    color: Color(0xFF2F6FDB),
    route: '/reports',
    perm: 'reports:read',
    steps: [
      GuideStep(
        'Choisissez la période',
        'Aujourd’hui, la semaine, le mois, ou des dates précises.',
        Icons.date_range_rounded,
      ),
      GuideStep(
        'Lisez l’essentiel',
        'Vendu, gagné sur les ventes, dépenses, bénéfice, vendu à crédit, ce qu’on vous doit.',
        Icons.analytics_rounded,
      ),
      GuideStep(
        'Vos meilleurs articles',
        'Ceux qui se vendent le plus et ceux qui rapportent le plus.',
        Icons.emoji_events_rounded,
      ),
      GuideStep('Partagez', '« Envoyer ce résumé sur WhatsApp ».', Icons.share_rounded),
    ],
  ),
  Guide(
    id: 'team',
    family: 'Gestion',
    title: 'Votre équipe',
    summary: 'Vos vendeurs, chacun avec son accès',
    icon: Icons.groups_rounded,
    color: Color(0xFF0F766E),
    route: '/team',
    perm: 'members:manage',
    steps: [
      GuideStep(
        'Invitez un employé',
        'Équipe → son numéro et son rôle : gérant, vendeur ou comptable. Puis « Envoyer l’invitation ».',
        Icons.person_add_alt_1_rounded,
      ),
      GuideStep(
        'Prévenez-le',
        '« Prévenir par WhatsApp » : il installe XIM et se connecte avec son propre numéro.',
        Icons.chat_rounded,
      ),
      GuideStep(
        'Un vendeur ne voit pas tout',
        'Il vend et encaisse, mais ne voit ni vos bénéfices ni vos prix d’achat. S’il change un prix, vous êtes prévenu.',
        Icons.visibility_off_rounded,
      ),
      GuideStep(
        'Plusieurs points de vente ?',
        'Rattachez chaque vendeur à son magasin.',
        Icons.store_mall_directory_rounded,
      ),
    ],
  ),
  Guide(
    id: 'documents',
    family: 'Gestion',
    title: 'Vos documents',
    summary: 'Ranger vos papiers : factures fournisseurs, contrats, reçus',
    icon: Icons.folder_rounded,
    color: Color(0xFF64748B),
    route: '/documents',
    perm: 'documents:read',
    steps: [
      GuideStep(
        '« Photographier un papier »',
        'Ou choisissez une photo ou un PDF déjà sur le téléphone.',
        Icons.document_scanner_rounded,
      ),
      GuideStep(
        'Retrouvez-le',
        'Rangé, nommé, consultable de n’importe quel téléphone, même si le papier se perd.',
        Icons.search_rounded,
      ),
      GuideStep('Partagez-le', 'Au comptable ou au fournisseur, en un geste.', Icons.share_rounded),
    ],
  ),
  Guide(
    id: 'settings',
    family: 'Gestion',
    title: 'Personnaliser Ma boutique',
    summary: 'Nom, logo, couleurs, paiements, reçus',
    icon: Icons.storefront_rounded,
    color: Color(0xFF13241C),
    route: '/business/settings',
    perm: 'business:update',
    steps: [
      GuideStep(
        'Logo et couleur',
        'Ils habillent vos reçus, factures et votre boutique en ligne.',
        Icons.palette_rounded,
      ),
      GuideStep(
        'Moyens de paiement',
        'Vos numéros Wave, Orange Money… : le client sait où payer.',
        Icons.account_balance_wallet_rounded,
      ),
      GuideStep(
        'Mes services',
        'Ajoutez ou retirez des outils selon votre métier : l’app reste simple.',
        Icons.apps_rounded,
      ),
      GuideStep(
        'L’imprimante',
        'Depuis un reçu : « Imprimer le reçu », puis choisissez votre imprimante et le rouleau (58 ou 80 mm).',
        Icons.print_rounded,
      ),
    ],
  ),
  Guide(
    id: 'offline',
    family: 'Gestion',
    title: 'Sans internet',
    summary: 'Continuer à vendre quand le réseau coupe',
    icon: Icons.wifi_off_rounded,
    color: Color(0xFF64748B),
    perm: 'sales:create',
    steps: [
      GuideStep(
        'Vendez normalement',
        'La vente est gardée sur le téléphone : « Vente gardée sur le téléphone ».',
        Icons.phone_android_rounded,
      ),
      GuideStep(
        'Au retour du réseau',
        'Les ventes partent toutes seules. Un bandeau sur l’accueil montre celles qui attendent.',
        Icons.cloud_sync_rounded,
      ),
    ],
    tip: 'Ne désinstallez pas l’app tant que des ventes attendent d’être envoyées.',
  ),
  Guide(
    id: 'assistant',
    family: 'Gestion',
    title: 'L’assistant XIM',
    summary: 'Posez une question sur votre activité, en français',
    icon: Icons.auto_awesome_rounded,
    color: Color(0xFF7A5AF8),
    route: '/assistant',
    perm: 'reports:read',
    steps: [
      GuideStep(
        'Posez votre question',
        'Par exemple : « Quel produit m’a rapporté le plus ce mois ? » ou « Qui me doit le plus ? »',
        Icons.question_answer_rounded,
      ),
      GuideStep(
        'Lisez la réponse',
        'Calculée à partir de vos vraies ventes, de votre stock et de vos clients.',
        Icons.insights_rounded,
      ),
    ],
  ),
  Guide(
    id: 'pro',
    family: 'Gestion',
    title: 'XIM Pro',
    summary: 'L’essai, les formules et les codes promo',
    icon: Icons.workspace_premium_rounded,
    color: Color(0xFFFF7A00),
    route: '/pro',
    perm: 'business:update',
    steps: [
      GuideStep(
        '15 jours d’essai offerts',
        'Toutes les fonctions Pro dès la création de la boutique.',
        Icons.card_giftcard_rounded,
      ),
      GuideStep(
        'Choisissez la formule',
        'À la semaine, au mois ou à l’année, payée en ligne.',
        Icons.calendar_month_rounded,
      ),
      GuideStep(
        'Un code promo ?',
        '« J’ai un code promo » : des jours offerts ou une remise.',
        Icons.local_offer_rounded,
      ),
      GuideStep(
        'Parrainez',
        'Un commerçant s’inscrit avec votre code et paie : un mois offert pour vous deux.',
        Icons.people_rounded,
      ),
    ],
  ),
];

Guide? guideById(String id) {
  for (final g in guides) {
    if (g.id == id) return g;
  }
  return null;
}
