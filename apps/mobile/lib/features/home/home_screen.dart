import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/responsive.dart';
import '../../core/theme.dart';
import '../../core/trades.dart';
import '../../core/widgets.dart';
import '../auth/auth_controller.dart';
import '../../core/offline/pending_sales.dart';
import '../offline/offline_ui.dart';
import '../profile/profile_screen.dart';
import '../notifications/notifications_screen.dart' show tabRoutes;
import '../../core/charts.dart';
import '../../core/display.dart';
import 'onboarding_card.dart';
import '../guide/welcome_sheet.dart' show maybeShowWelcome;
import '../../core/privacy.dart';
import '../../core/skeleton.dart';
import '../../core/op_key.dart';
import '../locations/locations_screen.dart';
import '../cash/cash_screen.dart' show hourOf;
import '../catalog/scan_lookup.dart';
import 'monument.dart';
import 'promo_carousel.dart';
import '../../core/i18n.dart';

class _Service {
  const _Service(
    this.name,
    this.icon,
    this.color, {
    this.route,
    this.art,
    this.pro,
    this.perm,
    this.svc,
    this._desc = '',
  });

  /// Nom français : sert aussi d'identifiant (raccourcis gardés, clés de test).
  final String name;

  /// Nom affiché, dans la langue choisie.
  String get label => tr(name);

  /// À quoi sert le service, en une phrase (liste « Tous les services »).
  final String _desc;
  String get desc => tr(_desc);
  final IconData icon;
  final Color color;

  /// Icône en relief (`assets/icons3d/<art>.png`, Fluent Emoji 3D de Microsoft, licence MIT).
  final String? art;
  final String? route;

  /// Fonction XIM Pro : sans Pro, la tuile mène à l'offre.
  final ProFeature? pro;

  /// Droit nécessaire pour voir la tuile sur l'accueil (sinon une autre prend sa place).
  final String? perm;

  /// Service qu'on peut masquer selon le métier (null : toujours là).
  final BizService? svc;
}

// ---------- Catalogue des services ----------
const _sales = _Service(
  'Ventes',
  Icons.point_of_sale_rounded,
  Color(0xFF0A8453),
  route: '/pos',
  art: 'ventes',
  perm: 'sales:create',
  desc: 'Encaisser une vente : articles, client, paiement, reçu',
);
const _cash = _Service(
  'Caisse',
  Icons.point_of_sale_rounded,
  Color(0xFF13241C),
  route: '/cash',
  art: 'caisse',
  perm: 'sales:create',
  desc: 'Ouvrir la caisse le matin, la compter et la fermer le soir',
);
const _invoices = _Service(
  'Factures',
  Icons.receipt_long_rounded,
  Color(0xFF7A5AF8),
  route: '/invoices',
  art: 'factures',
  perm: 'invoicing:read',
  svc: BizService.invoices,
  desc: 'Faire un devis ou une facture à envoyer au client',
);
const _customers = _Service(
  'Clients',
  Icons.people_alt_rounded,
  Color(0xFF2F6FDB),
  route: '/customers',
  art: 'clients',
  perm: 'contacts:read',
  desc: 'Votre carnet de clients : leurs achats et ce qu’ils vous doivent',
);
const _reminders = _Service(
  'Relances',
  Icons.campaign_rounded,
  Color(0xFFE5484D),
  route: '/reminders',
  art: 'relances',
  perm: 'contacts:read',
  svc: BizService.reminders,
  desc: 'Rappeler leurs dettes aux clients, par WhatsApp',
);
const _loyalty = _Service(
  'Fidélité',
  Icons.stars_rounded,
  Color(0xFFE0A100),
  route: '/loyalty',
  art: 'fidelite',
  perm: 'contacts:read',
  svc: BizService.loyalty,
  desc: 'Des points à chaque achat pour faire revenir vos clients',
);
const _stock = _Service(
  'Stock',
  Icons.inventory_2_rounded,
  Color(0xFFD9822B),
  route: '/stock',
  art: 'stock',
  perm: 'inventory:read',
  desc: 'Vos articles, quantités et prix ; alertes avant la rupture',
);
const _purchases = _Service(
  'Achats',
  Icons.local_shipping_rounded,
  Color(0xFF8A5A2B),
  route: '/purchases',
  art: 'achats',
  perm: 'purchasing:read',
  svc: BizService.purchases,
  desc: 'Commander aux fournisseurs et recevoir la marchandise',
);
const _delivery = _Service(
  'Livraison',
  Icons.local_shipping_rounded,
  Color(0xFFD9822B),
  route: '/deliveries',
  art: 'livraison',
  pro: ProFeature.delivery,
  perm: 'sales:read',
  svc: BizService.delivery,
  desc: 'Suivre les livraisons jusqu’au client',
);
const _shop = _Service(
  'Boutique',
  Icons.storefront_rounded,
  Color(0xFF0E9384),
  route: '/shop',
  art: 'boutique',
  pro: ProFeature.shop,
  perm: 'sales:read',
  svc: BizService.shop,
  desc: 'Votre boutique sur internet : les clients commandent en ligne',
);
const _booking = _Service(
  'Réservation',
  Icons.event_available_rounded,
  Color(0xFF2F6FDB),
  route: '/booking',
  art: 'reservation',
  perm: 'sales:read',
  svc: BizService.booking,
  desc: 'Vos clients prennent rendez-vous en ligne',
);
const _expenses = _Service(
  'Dépenses',
  Icons.account_balance_wallet_rounded,
  Color(0xFFE0533D),
  route: 'expense',
  art: 'depenses',
  perm: 'sales:create',
  desc: 'Noter une dépense : transport, loyer, électricité…',
);
const _day = _Service(
  'Ma journée',
  Icons.today_rounded,
  Color(0xFF0B7A75),
  route: '/day',
  perm: 'reports:read',
  desc: 'Le résumé du jour : encaissé, bénéfice, crédits, caisse, stock',
);
const _inventory = _Service(
  'Inventaire',
  Icons.fact_check_rounded,
  Color(0xFF7C3AED),
  route: '/inventory/count',
  perm: 'inventory:write',
  desc: 'Compter le stock et voir ce qui manque, en francs',
);
const _reorder = _Service(
  'À commander',
  Icons.shopping_cart_checkout_rounded,
  Color(0xFFB45309),
  route: '/reorder',
  perm: 'inventory:read',
  desc: 'Ce qui va manquer cette semaine, et combien en reprendre',
);
const _reports = _Service(
  'Rapports',
  Icons.insights_rounded,
  Color(0xFF0E9384),
  route: '/reports',
  art: 'rapports',
  perm: 'reports:read',
  desc: 'Ventes, bénéfices et meilleurs articles sur la période',
);
const _team = _Service(
  'Équipe',
  Icons.groups_rounded,
  Color(0xFFDB2777),
  route: '/team',
  art: 'equipe',
  pro: ProFeature.team,
  perm: 'members:read',
  svc: BizService.team,
  desc: 'Ajouter vos vendeurs et gérants, choisir ce qu’ils peuvent faire',
);
const _documents = _Service(
  'Documents',
  Icons.folder_rounded,
  Color(0xFF6B7280),
  route: '/documents',
  art: 'documents',
  pro: ProFeature.documents,
  perm: 'documents:read',
  svc: BizService.documents,
  desc: 'Ranger vos papiers : factures fournisseurs, contrats, reçus',
);
const _settings = _Service(
  'Ma boutique',
  Icons.tune_rounded,
  Color(0xFF0E9384),
  route: '/business/settings',
  art: 'boutique',
  desc: 'Nom, logo, couleurs, moyens de paiement, reçus',
);
const _assistant = _Service(
  'Assistant IA',
  Icons.auto_awesome_rounded,
  Color(0xFF7A5AF8),
  route: '/assistant',
  art: 'assistant',
  pro: ProFeature.assistant,
  svc: BizService.assistant,
  desc: 'Posez une question sur votre activité, en français',
);

/// Accueil : 7 tuiles + « Plus ». Ventes, Stock et Clients n'y sont pas : ils sont déjà dans la barre
/// du bas (un même accès à deux endroits fait hésiter). Une tuile sans le droit nécessaire laisse sa place.
const _homeOrder = [_cash, _invoices, _purchases, _reports, _expenses, _reminders, _loyalty, _delivery];

/// « Plus » : tous les services, par famille.
const _groups = <(String, List<_Service>)>[
  ('Vendre', [_sales, _cash, _invoices]),
  ('Clients', [_customers, _reminders, _loyalty]),
  ('Stock et achats', [_stock, _reorder, _inventory, _purchases, _delivery]),
  ('En ligne', [_shop, _booking]),
  ('Gestion', [_day, _settings, _expenses, _reports, _team, _documents, _assistant]),
];

/// Sous-titre de chaque famille : ce qu'on vient y faire.
const _groupHints = {
  'Vendre': 'Encaisser et suivre l’argent du jour',
  'Clients': 'Garder vos clients et récupérer vos crédits',
  'Stock et achats': 'Vos marchandises et vos fournisseurs',
  'En ligne': 'Vendre et prendre des rendez-vous sur internet',
  'Gestion': 'Suivre votre activité et organiser la boutique',
};

/// Raccourcis de l'accueil choisis par le commerçant (noms des services, dans l'ordre), gardés sur le téléphone.
/// null : choix automatique selon le métier.
class HomePinsController extends AsyncNotifier<List<String>?> {
  static const _k = 'home.pins';

  @override
  Future<List<String>?> build() async => (await SharedPreferences.getInstance()).getStringList(_k);

  Future<void> save(List<String>? names) async {
    final prefs = await SharedPreferences.getInstance();
    if (names == null) {
      await prefs.remove(_k);
    } else {
      await prefs.setStringList(_k, names);
    }
    state = AsyncData(names);
  }
}

final homePinsProvider = AsyncNotifierProvider<HomePinsController, List<String>?>(HomePinsController.new);

/// Ouvre la présentation de XIM une fois, à l'arrivée sur l'accueil (nouvelle boutique ou nouvel employé).
class _WelcomeOnce extends ConsumerStatefulWidget {
  const _WelcomeOnce();

  @override
  ConsumerState<_WelcomeOnce> createState() => _WelcomeOnceState();
}

class _WelcomeOnceState extends ConsumerState<_WelcomeOnce> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) maybeShowWelcome(context, ref);
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Tous les services qu'on peut mettre en raccourci, dans l'ordre du « Plus ».
List<_Service> get _allServices => [for (final (_, l) in _groups) ...l];

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider).value;
    final canReports = ref.can('reports:read');
    final canStock = ref.can('inventory:read');
    final lowStock = canStock ? ref.watch(stockProvider).value?.lowStock ?? 0 : 0;
    final hasShop = ref.watch(currentBusinessProvider).value?.modules.contains('shop') ?? false;
    final newShopOrders = hasShop && ref.can('sales:read') ? ref.watch(shopProvider).value?.newOrders ?? 0 : 0;

    final simple = ref.watch(displaySettingsProvider).simple;

    // Activité « services » : les rendez-vous passent devant le stock sur l'accueil
    final business = ref.watch(currentBusinessProvider).value;
    final services = business?.focus == 'services';
    // Seulement les outils du métier (ou ceux choisis dans « Mes services »)
    final enabled = enabledServices(business);
    bool visible(_Service s) => (s.svc == null || enabled.contains(s.svc)) && (s.perm == null || ref.can(s.perm!));
    final pins = ref.watch(homePinsProvider).value;
    final shown = pins != null
        ? [for (final name in pins) ..._allServices.where((s) => s.name == name && visible(s)).take(1)].take(7).toList()
        : [
            if (services && visible(_booking)) _booking,
            for (final s in [..._homeOrder, _shop, _booking, _team, _documents, _assistant])
              if (visible(s)) s,
          ].fold(<_Service>[], (l, s) => l.contains(s) ? l : (l..add(s))).take(7).toList();

    void open(_Service s) {
      if (s.pro != null && !ref.read(isProProvider)) {
        context.push('/pro?feature=${s.pro!.key}');
      } else if (s.route == '/documents' && !ref.can('documents:read')) {
        showInfo(context, tr('Documents : réservé au propriétaire, au gérant et au comptable'));
      } else if (s.route == 'expense') {
        _addExpense(context, ref);
      } else if (tabRoutes.contains(s.route)) {
        context.go(s.route!); // onglet de la barre du bas
      } else {
        context.push(s.route!); // écran empilé : retour à l'accueil possible
      }
    }

    return AuroraScaffold(
      // La photo du jour reste en pleine largeur ; le contenu est centré par [gutter].
      maxContentWidth: double.infinity,
      body: LayoutBuilder(
        builder: (context, box) {
          final gutter = sideGutter(box.maxWidth);
          // Raccourcis : 4 par ligne sur téléphone, jusqu'à 8 sur grand écran
          final perRow = ((box.maxWidth - 2 * gutter) / 116).floor().clamp(4, 8);
          return RefreshIndicator(
            onRefresh: () async {
              refreshBusinessData(ref);
              ref.invalidate(currentBusinessProvider);
            },
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _Hero(
                  gutter: gutter,
                  name: auth?.me?.fullName,
                  business: auth?.business?.name,
                  card: _CashCard(showFigures: canReports, onExpense: () => _addExpense(context, ref)),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(gutter, 40, gutter, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SyncBanner(padding: EdgeInsets.only(bottom: 14)),
                      const CloseCashBanner(),
                      if (newShopOrders > 0) ...[_ShopOrdersBanner(count: newShopOrders), const SizedBox(height: 12)],
                      if (lowStock > 0) ...[_LowStockBanner(count: lowStock), const SizedBox(height: 18)],
                      const _WelcomeOnce(),
                      const OnboardingCard(),
                      if (simple) ...[
                        _SimpleHome(onMore: () => _showMore(context, ref, open)),
                      ] else ...[
                        Row(
                          children: [
                            Expanded(child: _SectionTitle(tr('Vos raccourcis'))),
                            TextButton.icon(
                              key: const Key('edit_pins'),
                              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                              onPressed: () => _editPins(context, ref, shown, visible),
                              icon: const Icon(Icons.edit_rounded, size: 17),
                              label: Text(tr('Modifier')),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        // Comme Wave : une seule carte, des icônes dans des carrés doux, sans tuile autour.
                        Glass(
                          radius: 24,
                          blur: 14,
                          padding: const EdgeInsets.fromLTRB(6, 14, 6, 6),
                          child: GridView.count(
                            crossAxisCount: perRow,
                            shrinkWrap: true,
                            padding: EdgeInsets.zero,
                            physics: const NeverScrollableScrollPhysics(),
                            mainAxisSpacing: 6,
                            crossAxisSpacing: 4,
                            childAspectRatio: 1.0,
                            children: [
                              for (final s in shown) _ServiceTile(service: s, onTap: () => open(s)),
                              _ServiceTile(
                                service: _Service(tr('Plus'), Icons.apps_rounded, Color(0xFF5E6E66)),
                                onTap: () => _showMore(context, ref, open),
                              ),
                            ],
                          ),
                        ),
                        if (canReports) const LocationsOfDay(),
                        if (canReports) const _SellersOfDay(),
                        const SizedBox(height: 22),
                        _SectionTitle(tr('À la une')),
                        const SizedBox(height: 10),
                        const PromoCarousel(),
                        const SizedBox(height: 10),
                        Center(
                          child: TextButton.icon(
                            key: const Key('simple_mode_on'),
                            onPressed: () => ref.read(displaySettingsProvider.notifier).setSimple(true),
                            icon: const Icon(Icons.touch_app_rounded, size: 18),
                            label: Text(tr('Trop de choses ? Passer en mode simple')),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Choisir ses raccourcis (7 au plus) : les outils qu'on utilise vraiment.
  Future<void> _editPins(
    BuildContext context,
    WidgetRef ref,
    List<_Service> current,
    bool Function(_Service) visible,
  ) async {
    final picked = await showModalBottomSheet<List<String>?>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PinsSheet(all: _allServices.where(visible).toList(), current: [for (final s in current) s.name]),
    );
    if (picked == null) return;
    await ref.read(homePinsProvider.notifier).save(picked.isEmpty ? null : picked);
  }

  Future<void> _showMore(BuildContext context, WidgetRef ref, void Function(_Service) open) {
    final enabled = enabledServices(ref.read(currentBusinessProvider).value);
    bool visible(_Service s) => (s.svc == null || enabled.contains(s.svc)) && (s.perm == null || ref.can(s.perm!));
    return showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Tous les services'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              tr('Que voulez-vous faire ? Touchez un service pour l’ouvrir.'),
              style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('more_guide'),
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () {
                  Navigator.pop(context);
                  context.push('/guide');
                },
                icon: const Icon(Icons.menu_book_rounded, size: 18),
                label: Text(tr('Comment ça marche ? Voir les tutoriels')),
              ),
            ),
            for (final (title, list) in _groups)
              if (list.any(visible)) ...[
                const SizedBox(height: 18),
                Text(tr(title), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                Text(tr(_groupHints[title] ?? ''), style: TextStyle(color: AppColors.muted, fontSize: 13)),
                const SizedBox(height: 8),
                // Tablette, ordinateur : deux colonnes ; téléphone : une ligne par service
                LayoutBuilder(
                  builder: (context, box) {
                    final cols = box.maxWidth >= 640 ? 2 : 1;
                    final w = (box.maxWidth - (cols - 1) * 10) / cols;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        for (final s in list)
                          if (visible(s))
                            SizedBox(
                              width: w,
                              child: _ServiceRow(
                                service: s,
                                onTap: () {
                                  Navigator.pop(ctx);
                                  open(s);
                                },
                              ),
                            ),
                      ],
                    );
                  },
                ),
              ],
            if (ref.can('business:update')) ...[
              const SizedBox(height: 16),
              Glass(
                key: const Key('manage_services'),
                radius: 20,
                tint: AppColors.green,
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                onTap: () {
                  Navigator.pop(ctx);
                  context.push('/business/services');
                },
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(color: AppColors.green, borderRadius: BorderRadius.circular(14)),
                      child: const Icon(Icons.tune_rounded, color: Colors.white),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Ajouter ou retirer des services'),
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            tr('Réservation, livraison, factures… selon votre métier'),
                            style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: AppColors.green),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _addExpense(BuildContext context, WidgetRef ref) => addExpense(context, ref);
}

/// Accueil en mode simple : 4 grandes actions, puis « Plus d'outils ».
class _SimpleHome extends ConsumerWidget {
  const _SimpleHome({required this.onMore});
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = [
      if (ref.can('sales:create'))
        (
          key: 'simple_sell',
          icon: Icons.point_of_sale_rounded,
          color: const Color(0xFF0A8453),
          label: tr('Vendre'),
          hint: tr('Encaisser un client'),
          route: '/pos',
          tab: true,
        ),
      if (ref.can('catalog:write'))
        (
          key: 'simple_product',
          icon: Icons.add_box_rounded,
          color: const Color(0xFF7A5AF8),
          label: tr('Ajouter un produit'),
          hint: tr('Nom, prix, quantité'),
          route: '/products/new',
          tab: false,
        ),
      if (ref.can('contacts:read'))
        (
          key: 'simple_owed',
          icon: Icons.menu_book_rounded,
          color: const Color(0xFFD9822B),
          label: tr('Qui me doit ?'),
          hint: tr('Clients à crédit'),
          route: '/customers',
          tab: true,
        ),
      if (ref.can('reports:read'))
        (
          key: 'simple_day',
          icon: Icons.today_rounded,
          color: const Color(0xFF2563EB),
          label: tr('Ma journée'),
          hint: tr('Vendu et gagné'),
          route: '/reports',
          tab: false,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(tr('Que voulez-vous faire ?')),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, c) {
            final w = (c.maxWidth - 12) / 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final a in actions)
                  SizedBox(
                    width: w,
                    height: 132,
                    child: Glass(
                      key: Key(a.key),
                      radius: 24,
                      onTap: () => a.tab ? context.go(a.route) : context.push(a.route),
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: a.color.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(a.icon, color: a.color, size: 28),
                          ),
                          const Spacer(),
                          Text(
                            a.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                          ),
                          Text(
                            a.hint,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('simple_more'),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: onMore,
          icon: const Icon(Icons.apps_rounded),
          label: Text(tr('Plus d’outils')),
        ),
        const SizedBox(height: 6),
        Center(
          child: TextButton(
            key: const Key('simple_mode_off'),
            onPressed: () => ref.read(displaySettingsProvider.notifier).setSimple(false),
            child: Text(tr('Afficher tout l’accueil')),
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(text, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.2)),
  );
}

/// En-tête : photo du monument du jour (repli : aurora émeraude), salutation,
/// caisse du jour en verre et barre de recherche qui chevauche le bas.
class _Hero extends StatelessWidget {
  const _Hero({this.name, this.business, required this.card, this.gutter = 16});
  final String? name;

  /// Marge de côté : 16 sur téléphone, plus sur grand écran pour centrer le contenu.
  final double gutter;
  final String? business;
  final Widget card;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    const onDarkMuted = Color(0xFFCDE9DD);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        ClipRRect(
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(36)),
          child: AuroraBackground(
            tone: AuroraTone.deep,
            child: Stack(
              children: [
                const Positioned.fill(child: MonumentBackdrop()),
                Padding(
                  padding: EdgeInsets.fromLTRB(gutter, top + 12, gutter, 60),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          // Pas de logo ici : la photo du monument occupe l'en-tête.
                          const Spacer(),
                          const _Bell(),
                          const SizedBox(width: 8),
                          TapTarget(
                            onTap: () => context.push('/account'),
                            child: Semantics(
                              button: true,
                              label: tr('Mon compte'),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => context.push('/account'),
                                child: Container(
                                  padding: const EdgeInsets.all(2.5),
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(colors: [AppColors.glow, Color(0xFFFFC08A)]),
                                  ),
                                  child: const ExcludeSemantics(child: MeAvatar(size: 38)),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              name == null ? tr('Bonjour') : tr('Bonjour, {0}', [firstName(name!)]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: onDarkMuted,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                shadows: [Shadow(color: Color(0x99000000), blurRadius: 8)],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          const MonumentChip(),
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TapTarget(
                          onTap: () => context.push('/business'),
                          child: Glass(
                            tone: GlassTone.dark,
                            radius: 30,
                            blur: 12,
                            shadow: false,
                            onTap: () => context.push('/business'),
                            padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.storefront_rounded, size: 17, color: AppColors.glow),
                                const SizedBox(width: 7),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 220),
                                  child: Text(
                                    business ?? '',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                const Icon(Icons.expand_more_rounded, size: 19, color: Colors.white),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const LocationChip(),
                      const SizedBox(height: 10),
                      card,
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: gutter,
          right: gutter,
          bottom: -27,
          // Fond plein (pas de verre) : la photo et la carte du dessus ne transparaissent pas,
          // même sur iPhone où le flou est coupé.
          child: Material(
            key: const Key('home_search'),
            color: AppColors.surface(),
            elevation: 6,
            shadowColor: Colors.black.withValues(alpha: 0.25),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: AppColors.cardLine),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.push('/search'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                child: Row(
                  children: [
                    Icon(Icons.search_rounded, color: AppColors.green),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        tr('Rechercher un produit, un client…'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: AppColors.muted, fontSize: 14),
                      ),
                    ),
                    const _ScanButton(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Scanner un article depuis l'accueil : prix, stock, vendre ou ouvrir la fiche.
class _ScanButton extends ConsumerWidget {
  const _ScanButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Tooltip(
    message: tr('Scanner un article'),
    child: InkResponse(
      radius: 24,
      onTap: () => scanAndShowProduct(context, ref),
      child: Padding(
        padding: EdgeInsets.all(13),
        child: Icon(Icons.qr_code_scanner_rounded, color: AppColors.ink, size: 22),
      ),
    ),
  );
}

/// Cloche avec pastille du nombre de notifications non lues.
class _Bell extends ConsumerWidget {
  const _Bell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadNotificationsProvider).value ?? 0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        _GlassIcon(
          tooltip: unread == 0
              ? tr('Notifications')
              : (unread > 1
                    ? tr('Notifications : {0} non lues', [unread])
                    : tr('Notifications : {0} non lue', [unread])),
          icon: unread == 0 ? Icons.notifications_none_rounded : Icons.notifications_active_rounded,
          onTap: () async {
            await context.push('/notifications');
            if (context.mounted) ref.invalidate(unreadNotificationsProvider);
          },
        ),
        if (unread > 0)
          Positioned(
            right: -3,
            top: -3,
            child: IgnorePointer(
              child: Container(
                constraints: const BoxConstraints(minWidth: 20),
                height: 20,
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFE5484D),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white, width: 1.6),
                ),
                child: Text(
                  unread > 99 ? '99+' : '$unread',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, height: 1.1),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _GlassIcon extends StatelessWidget {
  const _GlassIcon({required this.tooltip, required this.icon, required this.onTap});
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      child: Glass(
        tone: GlassTone.dark,
        radius: 22,
        blur: 10,
        shadow: false,
        onTap: onTap,
        child: SizedBox(width: 44, height: 44, child: Icon(icon, color: Colors.white, size: 22)),
      ),
    ),
  );
}

/// Courbe des ventes des 7 derniers jours et tendance par rapport à la semaine d'avant.
class _WeekCurve extends StatelessWidget {
  const _WeekCurve({required this.summary});
  final DaySummary summary;

  @override
  Widget build(BuildContext context) {
    final t = weekTrend(summary.last7Days, summary.previous7DaysRevenue);
    final up = (t ?? 0) >= 0;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: SalesSparkline(values: summary.last7Days, color: AppColors.glow, height: 38),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(tr('7 jours'), style: TextStyle(fontSize: 11.5, color: _CashCard._muted)),
            const SizedBox(height: 2),
            Container(
              key: const Key('week_trend'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: (t == null ? Colors.white : (up ? AppColors.glow : const Color(0xFFFFB4A8))).withValues(
                  alpha: 0.18,
                ),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (t != null)
                    Icon(
                      up ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                      size: 14,
                      color: up ? AppColors.glow : const Color(0xFFFFB4A8),
                    ),
                  if (t != null) const SizedBox(width: 3),
                  Text(
                    t == null ? tr('Nouveau') : trendLabel(t),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: t == null ? Colors.white : (up ? AppColors.glow : const Color(0xFFFFB4A8)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Carte « Caisse du jour » en verre sombre, avec reflet miroir qui la traverse.
class _CashCard extends ConsumerWidget {
  const _CashCard({required this.showFigures, required this.onExpense});
  final bool showFigures;
  final VoidCallback onExpense;

  static const _muted = Color(0xFFCDE9DD);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(amountsHiddenProvider);
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _RoundAction(icon: Icons.add_rounded, label: tr('Vendre'), filled: true, onTap: () => context.go('/pos')),
        const SizedBox(width: 6),
        _RoundAction(icon: Icons.menu_book_rounded, label: tr('Crédits'), onTap: () => context.go('/customers?debt=1')),
        const SizedBox(width: 6),
        _RoundAction(icon: Icons.south_west_rounded, label: tr('Dépense'), onTap: onExpense),
      ],
    );

    return Sheen(
      radius: 28,
      child: Glass(
        tone: GlassTone.dark,
        radius: 28,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: AppColors.glow.withValues(alpha: 0.18), shape: BoxShape.circle),
                  child: const Icon(Icons.point_of_sale_rounded, size: 15, color: AppColors.glow),
                ),
                const SizedBox(width: 8),
                // Le titre passe avant l'espace libre : il ne se coupe que si l'écran est vraiment étroit
                Flexible(
                  flex: 6,
                  child: Text(
                    tr('En caisse aujourd’hui'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w800, color: Colors.white),
                  ),
                ),
                const SizedBox(width: 4),
                const AmountsEye(color: _muted, size: 19),
                const Spacer(),
                Text(shortDate(DateTime.now()), style: const TextStyle(fontSize: 12, color: _muted)),
              ],
            ),
            const SizedBox(height: 12),
            if (!showFigures)
              // Vendeur : sa propre journée, sans coûts ni bénéfices
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: switch (ref.watch(myDayProvider)) {
                      AsyncData(:final value) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('Mes ventes'), style: TextStyle(fontSize: 12.5, color: _muted)),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              maskMoney(hidden, moneyShort(value.revenue)),
                              style: const TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.8,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          Text(
                            (value.salesCount > 1
                                ? tr('{0} ventes aujourd’hui', [value.salesCount])
                                : tr('{0} vente aujourd’hui', [value.salesCount])),
                            style: const TextStyle(fontSize: 12.5, color: _muted),
                          ),
                          const _PendingNote(),
                        ],
                      ),
                      _ => Text(
                        tr('Prêt à encaisser ?'),
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white),
                      ),
                    },
                  ),
                  actions,
                ],
              )
            else
              AsyncView<DaySummary>(
                value: ref.watch(summaryProvider),
                onRetry: () => ref.invalidate(summaryProvider),
                loading: SizedBox(
                  height: 102,
                  child: Shimmer(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Bone(width: 150, height: 30),
                        SizedBox(height: 10),
                        Bone(width: 110, height: 12),
                        SizedBox(height: 14),
                        Bone(height: 36, width: double.infinity, radius: 14),
                      ],
                    ),
                  ),
                ),
                data: (s) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                // Ce qui est réellement entré (sans les dettes), moins les dépenses
                                child: CountUp(
                                  value: s.cashToday,
                                  builder: (context, shown) => Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(text: hidden ? hiddenAmount : moneyShort(shown).replaceAll(' F', '')),
                                        const TextSpan(
                                          text: ' F',
                                          style: TextStyle(fontSize: 17, color: _muted),
                                        ),
                                      ],
                                    ),
                                    style: const TextStyle(
                                      fontSize: 32,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.8,
                                      color: Colors.white,
                                      fontFeatures: [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ),
                              ),
                              Text(
                                plural(s.salesCount, '{0} vente', '{0} ventes') +
                                    tr(' · {0} vendus', [maskMoney(hidden, moneyShort(s.revenue))]),
                                key: const Key('home_sold'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5, color: _muted),
                              ),
                              if (s.cashRepayments > 0)
                                Text(
                                  tr('dont {0} de dettes remboursées', [
                                    maskMoney(hidden, moneyShort(s.cashRepayments)),
                                  ]),
                                  key: const Key('home_repaid'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12, color: Color(0xFFB8F5D0)),
                                ),
                              if (s.cashExpenses > 0)
                                Text(
                                  tr('− {0} de dépenses', [maskMoney(hidden, moneyShort(s.cashExpenses))]),
                                  key: const Key('home_spent'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12, color: Color(0xFFFFC28F)),
                                ),
                              if (s.cashRefunds > 0)
                                Text(
                                  tr('− {0} rendus (retours)', [maskMoney(hidden, moneyShort(s.cashRefunds))]),
                                  key: const Key('home_refunds'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12, color: Color(0xFFFFC28F)),
                                ),
                              const _PendingNote(),
                            ],
                          ),
                        ),
                        actions,
                      ],
                    ),
                    if (s.last7Days.length >= 2) ...[const SizedBox(height: 10), _WeekCurve(summary: s)],
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _Figure(
                              // Marge des ventes du jour : les dépenses sortent de la caisse, plus haut
                              label: tr('Bénéfice'),
                              value: maskMoney(hidden, moneyShort(s.grossProfit)),
                              color: AppColors.glow,
                            ),
                          ),
                          Container(width: 1, height: 28, color: Colors.white.withValues(alpha: 0.18)),
                          Expanded(
                            child: _Figure(
                              label: tr('On vous doit'),
                              value: maskMoney(hidden, moneyShort(s.receivables)),
                              color: const Color(0xFFFFC28F),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Classement des vendeurs du jour (dès qu'au moins deux personnes ont vendu).
class _SellersOfDay extends ConsumerWidget {
  const _SellersOfDay();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sellers = ref.watch(summaryProvider).value?.bySeller ?? const [];
    if (sellers.length < 2) return const SizedBox.shrink();
    final best = sellers.first.revenue == 0 ? 1 : sellers.first.revenue;
    final repo = ref.read(repoProvider);
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: _SectionTitle(tr('Vendeurs du jour'))),
              TextButton(onPressed: () => context.push('/team'), child: Text(tr('Équipe'))),
            ],
          ),
          const SizedBox(height: 6),
          Glass(
            radius: 22,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              children: [
                for (final (i, v) in sellers.take(4).indexed)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                    child: Row(
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Avatar(
                              name: v.name,
                              size: 40,
                              imageUrl: v.avatarFileId == null ? null : repo.fileUrl(v.avatarFileId!),
                            ),
                            if (i == 0)
                              const Positioned(
                                right: -4,
                                top: -6,
                                child: Icon(Icons.emoji_events_rounded, size: 18, color: AppColors.saffron),
                              ),
                          ],
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      // Vendeur sans nom : on ne montre pas son numéro entier en gros
                                      v.name.startsWith('+')
                                          ? tr('Vendeur (…{0})', [v.name.substring(v.name.length - 4)])
                                          : v.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  Text(moneyShort(v.revenue), style: const TextStyle(fontWeight: FontWeight.w800)),
                                ],
                              ),
                              const SizedBox(height: 5),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: v.revenue / best,
                                  minHeight: 6,
                                  backgroundColor: AppColors.line,
                                  color: i == 0 ? AppColors.green : AppColors.leaf.withValues(alpha: 0.7),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                (v.salesCount > 1 ? tr('{0} ventes', [v.salesCount]) : tr('{0} vente', [v.salesCount])),
                                style: TextStyle(fontSize: 12, color: AppColors.muted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// « + 7 500 F en attente d'envoi » : ventes faites hors ligne, pas encore dans le total du serveur.
class _PendingNote extends ConsumerWidget {
  const _PendingNote();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = ref.watch(pendingForBusinessProvider).where((p) => !p.failed);
    if (waiting.isEmpty) return const SizedBox.shrink();
    final total = waiting.fold(0, (s, p) => s + p.total);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_upload_rounded, size: 14, color: Color(0xFFFFC28F)),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              tr('+ {0} en attente d’envoi', [moneyShort(total)]),
              style: const TextStyle(fontSize: 12, color: Color(0xFFFFC28F), fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Column(
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: _CashCard._muted, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color),
        ),
      ],
    ),
  );
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon, required this.label, required this.onTap, this.filled = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 52),
        child: Column(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: filled
                    ? const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFB4F8D6), AppColors.glow, Color(0xFF34C987)],
                      )
                    : null,
                color: filled ? null : Colors.white.withValues(alpha: 0.14),
                border: Border.all(color: Colors.white.withValues(alpha: filled ? 0.7 : 0.3)),
                boxShadow: filled
                    ? [
                        BoxShadow(
                          color: AppColors.glow.withValues(alpha: 0.45),
                          blurRadius: 16,
                          offset: const Offset(0, 5),
                        ),
                      ]
                    : null,
              ),
              child: Icon(icon, size: 23, color: filled ? AppColors.deep : Colors.white),
            ),
            const SizedBox(height: 5),
            ExcludeSemantics(
              child: Text(
                label,
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Rappel permanent tant que ma caisse est ouverte : discret dans la journée, orange à partir de 18 h.
/// À minuit, une caisse oubliée se ferme d'elle-même (sans comptage) et la journée repart de zéro.
class CloseCashBanner extends ConsumerWidget {
  const CloseCashBanner({super.key});

  /// Horloge remplaçable dans les tests.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(cashCurrentProvider).value;
    if (s == null || !s.open) return const SizedBox.shrink();
    final now = clock();
    final evening = now.hour >= 18;
    final fg = evening ? Colors.white : AppColors.warnText;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        key: const Key('close_cash_banner'),
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            gradient: evening ? const LinearGradient(colors: [Color(0xFFF79009), Color(0xFFDC6803)]) : null,
            color: evening ? null : AppColors.warnBg,
            border: evening ? null : Border.all(color: AppColors.warnLine),
            borderRadius: BorderRadius.circular(18),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => context.push('/cash/close'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(evening ? Icons.alarm_rounded : Icons.lock_clock_rounded, color: fg, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          evening
                              ? tr('Clôturez votre caisse avant minuit')
                              : tr('Caisse ouverte depuis {0}', [hourOf(s.openedAt)]),
                          style: TextStyle(color: fg, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          evening
                              ? tr(
                                  'Comptez l’argent et fermez-la. Sinon elle se fermera seule à minuit, sans comptage.',
                                )
                              : tr('Pensez à la clôturer ce soir : elle se ferme seule à minuit.'),
                          style: TextStyle(color: fg, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    tr('Clôturer'),
                    style: TextStyle(color: fg, fontWeight: FontWeight.w800),
                  ),
                  Icon(Icons.chevron_right_rounded, color: fg),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShopOrdersBanner extends StatelessWidget {
  const _ShopOrdersBanner({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) => Glass(
    radius: 18,
    tint: AppColors.leaf,
    onTap: () => context.push('/shop'),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    child: Row(
      children: [
        const GlossyOrb(icon: Icons.shopping_bag_rounded, color: Color(0xFF0E9384), size: 34),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            count == 1 ? tr('1 nouvelle commande en ligne') : tr('{0} nouvelles commandes en ligne', [count]),
            style: TextStyle(color: AppColors.greenDark, fontWeight: FontWeight.w800),
          ),
        ),
        Text(
          tr('Voir'),
          style: TextStyle(color: AppColors.greenDark, fontWeight: FontWeight.w800),
        ),
        Icon(Icons.chevron_right_rounded, color: AppColors.greenDark),
      ],
    ),
  );
}

class _LowStockBanner extends StatelessWidget {
  const _LowStockBanner({required this.count});
  final int count;

  @override
  // Une alerte : rouge, pour qu'on ne la rate pas
  Widget build(BuildContext context) => Material(
    key: const Key('low_stock_banner'),
    color: Colors.transparent,
    child: Ink(
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFFE5484D), Color(0xFFC62A2F)]),
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [BoxShadow(color: Color(0x40C62A2F), blurRadius: 16, offset: Offset(0, 7))],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => context.go('/stock?low=1'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), shape: BoxShape.circle),
                child: const Icon(Icons.warning_rounded, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  count == 1 ? tr('1 produit en stock bas') : tr('{0} produits en stock bas', [count]),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                tr('Voir'),
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Tuile de service : verre givré, pastille brillante, libellé.
/// Ligne de « Tous les services » : icône, nom, à quoi ça sert.
class _ServiceRow extends ConsumerWidget {
  const _ServiceRow({required this.service, required this.onTap});
  final _Service service;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locked = service.pro != null && !ref.watch(isProProvider);
    final (bg, fg) = AppColors.tone(
      Color.alphaBlend(service.color.withValues(alpha: 0.14), Colors.white),
      service.color,
    );
    return Semantics(
      button: true,
      label: '${service.label}${locked ? tr(', fonction Pro') : ''}. ${service.desc}',
      excludeSemantics: true,
      child: Glass(
        key: Key('service_${service.name}'),
        radius: 18,
        padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
        onTap: onTap,
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(15)),
              child: service.art == null
                  ? Icon(service.icon, color: AppColors.isDark ? fg : service.color, size: 24)
                  : Image.asset(
                      'assets/icons3d/${service.art}.png',
                      width: 30,
                      height: 30,
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (_, _, _) =>
                          Icon(service.icon, color: AppColors.isDark ? fg : service.color, size: 24),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          service.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (locked) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(colors: [Color(0xFFB45309), Color(0xFF9A3412)]),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'PRO',
                            style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (service.desc.isNotEmpty)
                    Text(
                      service.desc,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.muted, fontSize: 12.5, height: 1.25),
                    ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: AppColors.muted),
          ],
        ),
      ),
    );
  }
}

class _ServiceTile extends ConsumerWidget {
  const _ServiceTile({required this.service, required this.onTap});
  final _Service service;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locked = service.pro != null && !ref.watch(isProProvider);
    final (bg, fg) = AppColors.tone(
      Color.alphaBlend(service.color.withValues(alpha: 0.14), Colors.white),
      service.color,
    );
    return Semantics(
      button: true,
      label: locked ? tr('{0}, fonction Pro', [service.label]) : service.label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(17)),
                  child: service.art == null
                      ? Icon(service.icon, color: AppColors.isDark ? fg : service.color, size: 26)
                      : Image.asset(
                          'assets/icons3d/${service.art}.png',
                          width: 34,
                          height: 34,
                          filterQuality: FilterQuality.medium,
                          errorBuilder: (_, _, _) =>
                              Icon(service.icon, color: AppColors.isDark ? fg : service.color, size: 26),
                        ),
                ),
                if (locked)
                  Positioned(
                    top: -6,
                    right: -10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        // Même ambre foncé que l'en-tête Pro : texte blanc lisible
                        gradient: const LinearGradient(colors: [Color(0xFFB45309), Color(0xFF9A3412)]),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'PRO',
                        style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                service.label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const _expenseCategories = ['Transport', 'Loyer', 'Électricité', 'Salaire', 'Achat divers', 'Autre'];

class _ExpenseSheet extends ConsumerStatefulWidget {
  const _ExpenseSheet();
  @override
  ConsumerState<_ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends ConsumerState<_ExpenseSheet> {
  final _amount = TextEditingController();
  String _category = _expenseCategories.first;
  PayMethod _method = PayMethod.cash;
  bool _busy = false;
  final _op = OpKey(); // une seule dépense si l'envoi est répété

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = int.tryParse(_amount.text.replaceAll(' ', '')) ?? 0;
    if (amount <= 0) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(repoProvider)
          .addExpense(
            category: _category.toLowerCase(),
            amount: amount,
            method: _method,
            key: _op.of([_category, amount, _method.api]),
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Nouvelle dépense'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        const SellingAtBanner(prefix: 'Dépense de '),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in _expenseCategories)
              Pill(label: tr(c), selected: _category == c, onTap: () => setState(() => _category = c)),
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _amount,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: tr('Montant'), suffixText: 'F'),
        ),
        const SizedBox(height: 12),
        // D'où sort l'argent : la caisse (espèces) ou un compte mobile
        Text(tr('Payée avec'), style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in [PayMethod.cash, ...?ref.watch(currentBusinessProvider).value?.country.mobileMoney])
              Pill(
                key: Key('expense_method_${m.api}'),
                label: m == PayMethod.cash ? tr('Espèces (caisse)') : m.label,
                selected: _method == m,
                onTap: () => setState(() => _method = m),
              ),
          ],
        ),
        const SizedBox(height: 16),
        BusyButton(label: tr('Enregistrer'), busy: _busy, onPressed: _save),
      ],
    ),
  );
}

/// Fiche « Ajouter une dépense » (accueil, recherche).
Future<void> addExpense(BuildContext context, WidgetRef ref) async {
  final saved = await showModalBottomSheet<bool>(
    useRootNavigator: true,
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _ExpenseSheet(),
  );
  if (saved == true && context.mounted) {
    // Accueil, caisse et rapports : la dépense compte partout tout de suite
    refreshBusinessData(ref);
    showInfo(context, tr('Dépense enregistrée'));
  }
}

/// Choix des raccourcis de l'accueil : on touche pour ajouter ou retirer ; l'ordre est celui des touches.
class _PinsSheet extends StatefulWidget {
  const _PinsSheet({required this.all, required this.current});
  final List<_Service> all;
  final List<String> current;

  @override
  State<_PinsSheet> createState() => _PinsSheetState();
}

class _PinsSheetState extends State<_PinsSheet> {
  late final _picked = [...widget.current];
  static const _max = 7;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Vos raccourcis'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            tr('Touchez les outils que vous utilisez le plus ({0} au plus). Les autres restent dans « Plus ».', [_max]),
            style: TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in widget.all)
                FilterChip(
                  key: Key('pin_${s.name}'),
                  avatar: Icon(s.icon, size: 18, color: s.color),
                  label: Text(_picked.contains(s.name) ? '${_picked.indexOf(s.name) + 1}. ${s.label}' : s.label),
                  selected: _picked.contains(s.name),
                  showCheckmark: false,
                  onSelected: (on) => setState(() {
                    if (!on) {
                      _picked.remove(s.name);
                    } else if (_picked.length < _max) {
                      _picked.add(s.name);
                    } else {
                      showInfo(context, tr('{0} raccourcis au plus : retirez-en un d’abord', [_max]));
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              TextButton(
                key: const Key('pins_reset'),
                onPressed: () => Navigator.pop(context, const <String>[]),
                child: Text(tr('Par défaut')),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  key: const Key('pins_save'),
                  onPressed: _picked.isEmpty ? null : () => Navigator.pop(context, _picked),
                  child: Text(tr('Enregistrer')),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
