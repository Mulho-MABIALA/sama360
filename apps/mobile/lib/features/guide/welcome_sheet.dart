import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth_controller.dart';
import '../../core/i18n.dart';

/// Une page de la présentation : ce que XIM fait, en trois points.
class WelcomePage {
  const WelcomePage(this.title, this.text, this.icon, this.color, this.points);
  final String title;
  final String text;
  final IconData icon;
  final Color color;
  final List<(IconData, String)> points;
}

/// Boutique tout juste créée sur ce téléphone : la présentation s'ouvre en arrivant sur l'accueil.
class WelcomePending extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool v) => state = v;
}

final welcomePendingProvider = NotifierProvider<WelcomePending, bool>(WelcomePending.new);

String _seenKey(String userId, String businessId) => 'welcome.seen.$userId.$businessId';

/// Pages adaptées à ce que la personne peut faire (un vendeur ne voit pas la gestion de l'équipe).
List<WelcomePage> welcomePages(WidgetRef ref) {
  final auth = ref.read(authProvider).value;
  final owner = auth?.business?.role == 'owner';
  final first = (auth?.me?.fullName ?? '').split(' ').first;
  final shop = auth?.business?.name ?? tr('votre boutique');
  return [
    WelcomePage(
      first.isEmpty ? tr('Bienvenue sur XIM') : tr('Bienvenue sur XIM, {0}', [first]),
      owner
          ? tr('L’application pour gérer tout votre commerce depuis votre téléphone. Voici ce qu’elle fait pour vous.')
          : tr('Vous avez rejoint {0}. Voici ce que XIM vous permet de faire.', [shop]),
      Icons.waving_hand_rounded,
      const Color(0xFF0A8453),
      [
        (Icons.phone_android_rounded, tr('Tout dans votre téléphone, même sans internet')),
        (Icons.lock_rounded, tr('Vos données sont protégées et sauvegardées')),
        (Icons.storefront_rounded, tr('Pensé pour tous les commerçants, où que vous soyez')),
      ],
    ),
    if (ref.can('sales:create'))
      WelcomePage(
        tr('Vendre et encaisser'),
        tr('Une vente en quelques secondes, et l’argent du jour toujours juste.'),
        Icons.point_of_sale_rounded,
        Color(0xFF0A8453),
        [
          (Icons.qr_code_scanner_rounded, tr('Touchez ou scannez les articles, encaissez')),
          (Icons.receipt_long_rounded, tr('Reçu sur WhatsApp ou imprimé')),
          (Icons.handshake_rounded, tr('Ventes à crédit et caisse du jour sans écart')),
        ],
      ),
    if (ref.can('inventory:read'))
      WelcomePage(
        tr('Votre stock, toujours à jour'),
        tr('Chaque vente retire du stock. XIM vous prévient avant la rupture.'),
        Icons.inventory_2_rounded,
        Color(0xFFD9822B),
        [
          (Icons.upload_file_rounded, tr('Ajoutez vos produits un par un ou avec Excel')),
          (Icons.warning_amber_rounded, tr('Alerte stock bas et liste « À commander »')),
          (Icons.local_shipping_rounded, tr('Commandes fournisseurs et inventaire')),
        ],
      ),
    if (ref.can('invoicing:read') || ref.can('contacts:read'))
      WelcomePage(
        tr('Factures, clients et crédits'),
        tr('Des documents propres et un carnet qui n’oublie personne.'),
        Icons.receipt_long_rounded,
        Color(0xFF7A5AF8),
        [
          (Icons.description_rounded, tr('Devis et factures en PDF, envoyés sur WhatsApp')),
          (Icons.people_alt_rounded, tr('Qui achète quoi, et qui vous doit combien')),
          (Icons.campaign_rounded, tr('Relances polies pour récupérer votre argent')),
        ],
      ),
    if (ref.can('business:update'))
      WelcomePage(
        tr('Votre boutique en ligne'),
        tr('Vos clients commandent depuis leur téléphone, vous recevez la commande.'),
        Icons.shopping_bag_rounded,
        Color(0xFFDB2777),
        [
          (Icons.link_rounded, tr('Une page avec votre lien, à partager en statut')),
          (Icons.delivery_dining_rounded, tr('Livraison par zone, paiement Wave ou Orange Money')),
          (Icons.event_available_rounded, tr('Rendez-vous en ligne pour les prestations')),
        ],
      ),
    if (ref.can('reports:read'))
      WelcomePage(
        tr('Suivre votre activité'),
        tr('Savoir chaque soir ce que vous avez vraiment gagné.'),
        Icons.insights_rounded,
        const Color(0xFF2F6FDB),
        [
          (Icons.today_rounded, tr('« Ma journée » : le résumé à 20 h')),
          (Icons.bar_chart_rounded, tr('Bénéfice, dépenses, meilleurs articles')),
          if (owner)
            (Icons.groups_rounded, tr('Votre équipe, chacun avec son accès'))
          else
            (Icons.auto_awesome_rounded, tr('L’assistant répond à vos questions')),
        ],
      ),
  ];
}

/// Ouvre la présentation (aussi depuis Profil → Guide d'utilisation).
Future<void> showWelcome(BuildContext context, WidgetRef ref) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => WelcomeDialog(pages: welcomePages(ref)),
);

/// Après la création de la boutique (ou à l'arrivée d'un nouvel employé) : la présentation s'ouvre
/// une seule fois par personne et par boutique, en arrivant sur l'accueil.
Future<void> maybeShowWelcome(BuildContext context, WidgetRef ref) async {
  final auth = ref.read(authProvider).value;
  final me = auth?.me;
  final businessId = auth?.businessId;
  if (me == null || businessId == null) return;
  final recent = me.createdAt != null && DateTime.now().difference(me.createdAt!) < const Duration(days: 14);
  if (!ref.read(welcomePendingProvider) && !recent) return;
  final prefs = await SharedPreferences.getInstance();
  final key = _seenKey(me.id, businessId);
  if (prefs.getBool(key) ?? false) return;
  await prefs.setBool(key, true);
  ref.read(welcomePendingProvider.notifier).set(false);
  if (context.mounted) await showWelcome(context, ref);
}

class WelcomeDialog extends StatefulWidget {
  const WelcomeDialog({super.key, required this.pages});
  final List<WelcomePage> pages;

  @override
  State<WelcomeDialog> createState() => _WelcomeDialogState();
}

class _WelcomeDialogState extends State<WelcomeDialog> {
  final _pager = PageController();
  int _page = 0;

  int get _count => widget.pages.length + 1; // + la page « Tout est prêt »
  bool get _last => _page == _count - 1;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _next() => _pager.nextPage(duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      key: const Key('welcome'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 480, maxHeight: size.height < 640 ? size.height - 48 : 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: _last
                  ? const SizedBox(height: 48)
                  : TextButton(
                      key: const Key('welcome_skip'),
                      onPressed: () => Navigator.pop(context),
                      child: Text(tr('Passer')),
                    ),
            ),
            Expanded(
              child: PageView(
                controller: _pager,
                onPageChanged: (i) => setState(() => _page = i),
                children: [for (final p in widget.pages) _PageBody(p), const _ReadyPage()],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _count; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _page ? 20 : 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: i == _page ? AppColors.green : AppColors.green.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: _last
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton(
                          key: const Key('welcome_start'),
                          onPressed: () => Navigator.pop(context),
                          child: Text(tr('Commencer')),
                        ),
                        const SizedBox(height: 6),
                        TextButton.icon(
                          key: const Key('welcome_guide'),
                          onPressed: () {
                            Navigator.pop(context);
                            context.push('/guide');
                          },
                          icon: const Icon(Icons.menu_book_rounded, size: 18),
                          label: Text(tr('Voir les tutoriels')),
                        ),
                      ],
                    )
                  : SizedBox(
                      width: double.infinity,
                      child: FilledButton(key: const Key('welcome_next'), onPressed: _next, child: Text(tr('Suivant'))),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PageBody extends StatelessWidget {
  const _PageBody(this.p);
  final WelcomePage p;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: Column(
      children: [
        Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(color: p.color.withValues(alpha: 0.12), shape: BoxShape.circle),
          child: Icon(p.icon, size: 42, color: p.color),
        ),
        const SizedBox(height: 18),
        Text(
          p.title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        Text(
          p.text,
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.muted, height: 1.4),
        ),
        const SizedBox(height: 20),
        for (final (icon, text) in p.points)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: p.color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 18, color: p.color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _ReadyPage extends StatelessWidget {
  const _ReadyPage();

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: Column(
      children: [
        Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(color: AppColors.greenSoft, shape: BoxShape.circle),
          child: Icon(Icons.check_rounded, size: 46, color: AppColors.green),
        ),
        const SizedBox(height: 18),
        Text(tr('Tout est prêt'), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        Text(
          tr('Commencez par les étapes de l’accueil, ou suivez un tutoriel pas à pas pour chaque fonctionnalité.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.muted, height: 1.4),
        ),
        const SizedBox(height: 16),
        Text(
          tr('Le guide reste dans Profil → Guide d’utilisation.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.muted, fontSize: 12.5),
        ),
      ],
    ),
  );
}
