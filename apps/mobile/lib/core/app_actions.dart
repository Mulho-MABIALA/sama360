import 'package:material_ui/material_ui.dart';

import 'trades.dart';

/// Une chose qu'on peut faire dans XIM, trouvable par la recherche de l'accueil
/// (« facture », « dépense », « crédit »…) et par les raccourcis de l'icône.
class AppAction {
  const AppAction(
    this.id,
    this.title,
    this.hint,
    this.icon,
    this.route, {
    this.words = '',
    this.perm,
    this.svc,
    this.color = const Color(0xFF0A8453),
  });
  final String id;
  final String title;
  final String hint;
  final IconData icon;

  /// Écran à ouvrir ; « expense » : la fiche dépense de l'accueil.
  final String route;

  /// Autres mots qui mènent à cette action (sans accents, en minuscules).
  final String words;
  final String? perm;
  final BizService? svc;
  final Color color;

  /// L'action correspond-elle à ce qu'on a tapé ? Chaque mot tapé est le début d'un de ses mots
  /// (« fac » → facture), accents et majuscules ignorés.
  bool matches(String query) {
    final hay = fold('$title $hint $words').split(RegExp(r"[^a-z0-9]+"));
    return fold(query).split(' ').where((w) => w.isNotEmpty).every((w) => hay.any((h) => h.startsWith(w)));
  }
}

/// Minuscules sans accents : « Dépense » → « depense ».
String fold(String s) {
  const from = 'àâäáãçéèêëíìîïñóòôöõúùûüÿœæ';
  const to = 'aaaaaceeeeiiiinooooouuuuyoa';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    b.write(i < 0 ? ch : to[i]);
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

const appActions = <AppAction>[
  AppAction(
    'sell',
    'Nouvelle vente',
    'Encaisser un client',
    Icons.point_of_sale_rounded,
    '/pos',
    words: 'vendre caisse encaisser ticket panier',
    perm: 'sales:create',
  ),
  AppAction(
    'product',
    'Ajouter un produit',
    'Prix, prix d’achat, photo, stock',
    Icons.add_box_rounded,
    '/products/new',
    words: 'article catalogue nouveau creer',
    perm: 'catalog:write',
    color: Color(0xFFD9822B),
  ),
  AppAction(
    'customer',
    'Nouveau client',
    'Nom et téléphone',
    Icons.person_add_alt_1_rounded,
    '/customers/new',
    words: 'ajouter contact creer',
    perm: 'contacts:write',
    color: Color(0xFF2F6FDB),
  ),
  AppAction(
    'debts',
    'Crédits clients',
    'Qui vous doit, encaisser une dette',
    Icons.menu_book_rounded,
    '/customers?debt=1',
    words: 'dette doit credit remboursement impaye',
    perm: 'contacts:read',
    color: Color(0xFFE0533D),
  ),
  AppAction(
    'expense',
    'Ajouter une dépense',
    'Loyer, transport, électricité…',
    Icons.account_balance_wallet_rounded,
    'expense',
    words: 'depense sortie frais charge payer',
    perm: 'sales:create',
    color: Color(0xFFE0533D),
  ),
  AppAction(
    'sales',
    'Historique des ventes',
    'Retrouver un reçu, une vente passée',
    Icons.receipt_rounded,
    '/sales',
    words: 'ventes recu historique annuler',
    perm: 'sales:read',
  ),
  AppAction(
    'invoice',
    'Nouvelle facture',
    'Pour un client qui demande une facture',
    Icons.receipt_long_rounded,
    '/invoices/new',
    words: 'facturer facture',
    perm: 'invoicing:write',
    svc: BizService.invoices,
    color: Color(0xFF7A5AF8),
  ),
  AppAction(
    'quote',
    'Nouveau devis',
    'Proposition de prix à un client',
    Icons.request_quote_rounded,
    '/invoices/new?kind=quote',
    words: 'devis proforma proposition',
    perm: 'invoicing:write',
    svc: BizService.invoices,
    color: Color(0xFF7A5AF8),
  ),
  AppAction(
    'stock',
    'Stock',
    'Quantités, stock bas, valeur',
    Icons.inventory_2_rounded,
    '/stock',
    words: 'inventaire quantite rupture',
    perm: 'inventory:read',
    color: Color(0xFFD9822B),
  ),
  AppAction(
    'purchase',
    'Nouvel achat',
    'Arrivage de marchandise du fournisseur',
    Icons.local_shipping_rounded,
    '/purchases/new',
    words: 'achat fournisseur arrivage commande reapprovisionner',
    perm: 'purchasing:write',
    svc: BizService.purchases,
    color: Color(0xFF8A5A2B),
  ),
  AppAction(
    'cash',
    'Caisse du jour',
    'Ouvrir, compter, fermer la caisse',
    Icons.savings_rounded,
    '/cash',
    words: 'ouvrir fermer cloture fond especes',
    perm: 'sales:create',
    color: Color(0xFF13241C),
  ),
  AppAction(
    'reports',
    'Rapports',
    'Chiffre d’affaires, bénéfice, meilleurs produits',
    Icons.insights_rounded,
    '/reports',
    words: 'benefice statistiques chiffre marge',
    perm: 'reports:read',
    color: Color(0xFF0E9384),
  ),
  AppAction(
    'reminders',
    'Relances',
    'Rappeler les clients qui vous doivent',
    Icons.campaign_rounded,
    '/reminders',
    words: 'relancer rappel whatsapp dette',
    perm: 'contacts:read',
    svc: BizService.reminders,
    color: Color(0xFFE5484D),
  ),
  AppAction(
    'loyalty',
    'Fidélité',
    'Points et récompenses',
    Icons.stars_rounded,
    '/loyalty',
    words: 'points cadeau recompense',
    perm: 'contacts:read',
    svc: BizService.loyalty,
    color: Color(0xFFE0A100),
  ),
  AppAction(
    'shop',
    'Boutique en ligne',
    'Vos produits sur un lien WhatsApp',
    Icons.storefront_rounded,
    '/shop',
    words: 'en ligne commande lien statut',
    perm: 'sales:read',
    svc: BizService.shop,
    color: Color(0xFF0E9384),
  ),
  AppAction(
    'booking',
    'Nouveau rendez-vous',
    'Réservation d’un client',
    Icons.event_available_rounded,
    '/booking/new',
    words: 'rdv reservation agenda',
    perm: 'sales:read',
    svc: BizService.booking,
    color: Color(0xFF2F6FDB),
  ),
  AppAction(
    'delivery',
    'Livraisons',
    'Courses de vos livreurs',
    Icons.delivery_dining_rounded,
    '/deliveries',
    words: 'livreur livrer course',
    perm: 'sales:read',
    svc: BizService.delivery,
    color: Color(0xFFD9822B),
  ),
  AppAction(
    'team',
    'Équipe',
    'Ajouter un vendeur, un gérant',
    Icons.groups_rounded,
    '/team',
    words: 'vendeur employe gerant caissier membre',
    perm: 'members:read',
    svc: BizService.team,
    color: Color(0xFFDB2777),
  ),
  AppAction(
    'categories',
    'Catégories',
    'Ranger vos produits',
    Icons.category_rounded,
    '/categories',
    words: 'rayon famille',
    perm: 'catalog:write',
    color: Color(0xFFD9822B),
  ),
  AppAction(
    'settings',
    'Ma boutique',
    'Nom, logo, adresse, moyens de paiement',
    Icons.tune_rounded,
    '/business/settings',
    words: 'parametres reglages logo adresse wave orange money',
    perm: 'business:update',
    color: Color(0xFF0E9384),
  ),
  AppAction(
    'services',
    'Mes services',
    'Ajouter ou retirer des outils',
    Icons.apps_rounded,
    '/business/services',
    words: 'metier activer outils',
    perm: 'business:update',
    color: Color(0xFF5E6E66),
  ),
  AppAction(
    'guide',
    'Guide d’utilisation',
    'Tutoriels pas à pas pour chaque fonctionnalité',
    Icons.menu_book_rounded,
    '/guide',
    words: 'aide tutoriel comment faire apprendre utiliser expliquer',
  ),
  AppAction(
    'pro',
    'XIM Pro',
    'Abonnement, prix, avantages',
    Icons.workspace_premium_rounded,
    '/pro',
    words: 'abonnement payer pro premium',
    color: Color(0xFFE0A100),
  ),
  AppAction(
    'display',
    'Affichage',
    'Mode simple, taille du texte, thème sombre',
    Icons.text_fields_rounded,
    '/settings/display',
    words: 'simple sombre police taille',
    color: Color(0xFF5E6E66),
  ),
  AppAction(
    'account',
    'Mon profil',
    'Nom, code secret, déconnexion',
    Icons.account_circle_rounded,
    '/account',
    words: 'profil pin code deconnexion compte',
    color: Color(0xFF5E6E66),
  ),
  AppAction(
    'feedback',
    'Une idée ? Un souci ?',
    'Écrivez à l’équipe XIM',
    Icons.forum_rounded,
    '/feedback',
    words: 'suggestion aide probleme support contact',
    color: Color(0xFF5E6E66),
  ),
];
