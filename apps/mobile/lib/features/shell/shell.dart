import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/splash_hold.dart';
import '../../core/display.dart' show sideNavOpenProvider;
import '../../core/glass.dart';
import '../offline/offline_ui.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/responsive.dart';
import '../../core/widgets.dart';
import '../profile/profile_screen.dart' show MeAvatar;
import '../auth/auth_controller.dart';
import '../sales/cart.dart';
import '../../core/i18n.dart';

/// Barre de navigation du bas : Accueil, Stock, gros bouton « Vendre » au centre, Clients, Ventes
/// (le profil s'ouvre depuis l'avatar). Vendre est l'action principale : toujours à un pouce.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  void _go(int branch) => shell.goBranch(branch, initialLocation: branch == shell.currentIndex);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    // Tablette, ordinateur, télé : menu sur le côté au lieu de la barre du bas.
    if (width >= Breakpoints.rail) {
      // Ouvert ou réduit au choix du commerçant ; sinon ouvert sur grand écran seulement
      final open = ref.watch(sideNavOpenProvider) ?? width >= Breakpoints.extended;
      return AuroraScaffold(
        padBottom: false,
        maxContentWidth: double.infinity,
        body: Row(
          children: [
            SideNav(
              extended: open,
              current: shell.currentIndex,
              onGo: _go,
              onToggle: () => ref.read(sideNavOpenProvider.notifier).set(!open),
            ),
            Expanded(child: SyncScheduler(child: shell)),
          ],
        ),
      );
    }
    return _phone(context);
  }

  Widget _phone(BuildContext context) => AuroraScaffold(
    // Les pages passent sous la barre : le verre floute leur fond.
    extendBody: true,
    padBottom: false,
    body: SyncScheduler(child: shell),
    // Barre flottante en verre dépoli, bouton Vendre en relief au centre.
    bottomNavigationBar: SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.bottomCenter,
          children: [
            Glass(
              radius: 30,
              blur: 24,
              child: SizedBox(
                height: 66,
                child: Row(
                  children: [
                    _Tab(
                      label: tr('Accueil'),
                      icon: Icons.home_outlined,
                      selectedIcon: Icons.home_rounded,
                      selected: shell.currentIndex == 0,
                      onTap: () => _go(0),
                    ),
                    _Tab(
                      label: tr('Stock'),
                      icon: Icons.inventory_2_outlined,
                      selectedIcon: Icons.inventory_2,
                      selected: shell.currentIndex == 2,
                      onTap: () => _go(2),
                    ),
                    const SizedBox(width: 78), // place du bouton Vendre
                    _Tab(
                      label: tr('Clients'),
                      icon: Icons.people_alt_outlined,
                      selectedIcon: Icons.people_alt,
                      selected: shell.currentIndex == 3,
                      onTap: () => _go(3),
                    ),
                    _Tab(
                      label: tr('Ventes'),
                      icon: Icons.receipt_long_outlined,
                      selectedIcon: Icons.receipt_long,
                      selected: false,
                      onTap: () => context.push('/sales'),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              bottom: 14,
              child: SellButton(selected: shell.currentIndex == 1, onTap: () => _go(1)),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Menu de côté (tablette, ordinateur, télé) : Vendre en tête, puis les mêmes onglets que la barre
/// du bas, et le compte en pied. Replié (icônes) sur tablette, avec les noms sur grand écran.
class SideNav extends ConsumerWidget {
  const SideNav({super.key, required this.extended, required this.current, required this.onGo, this.onToggle});
  final bool extended;
  final int current;
  final void Function(int branch) onGo;

  /// Réduire / ouvrir le menu.
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = <(String, IconData, IconData, bool, VoidCallback)>[
      (tr('Accueil'), Icons.home_outlined, Icons.home_rounded, current == 0, () => onGo(0)),
      (tr('Stock'), Icons.inventory_2_outlined, Icons.inventory_2, current == 2, () => onGo(2)),
      (tr('Clients'), Icons.people_alt_outlined, Icons.people_alt, current == 3, () => onGo(3)),
      (tr('Ventes'), Icons.receipt_long_outlined, Icons.receipt_long, false, () => context.push('/sales')),
    ];
    return SafeArea(
      right: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
        child: Glass(
          radius: 28,
          blur: 24,
          child: SizedBox(
            width: extended ? 232 : 96,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 14),
                if (extended)
                  Padding(
                    padding: const EdgeInsets.only(left: 18, right: 6),
                    child: Row(
                      children: [
                        const BrandMark(size: 34),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Align(alignment: Alignment.centerLeft, child: SamaLogo(size: 24)),
                        ),
                        if (onToggle != null)
                          IconButton(
                            key: const Key('side_nav_toggle'),
                            tooltip: tr('Réduire le menu'),
                            onPressed: onToggle,
                            icon: Icon(Icons.keyboard_double_arrow_left_rounded, color: AppColors.muted),
                          ),
                      ],
                    ),
                  )
                else ...[
                  if (onToggle != null)
                    Center(
                      child: IconButton(
                        key: const Key('side_nav_toggle'),
                        visualDensity: VisualDensity.compact,
                        tooltip: tr('Ouvrir le menu'),
                        onPressed: onToggle,
                        icon: Icon(Icons.keyboard_double_arrow_right_rounded, color: AppColors.muted),
                      ),
                    ),
                  const Center(child: BrandMark(size: 38)),
                ],
                SizedBox(height: extended ? 22 : 10),
                if (extended)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: _WideSellButton(selected: current == 1, onTap: () => onGo(1)),
                  )
                else
                  Center(
                    child: SellButton(selected: current == 1, onTap: () => onGo(1)),
                  ),
                const SizedBox(height: 18),
                for (final (label, icon, selectedIcon, selected, onTap) in items)
                  _SideItem(
                    label: label,
                    icon: icon,
                    selectedIcon: selectedIcon,
                    selected: selected,
                    extended: extended,
                    onTap: onTap,
                  ),
                const Spacer(),
                _SideItem(
                  label: tr('Mon compte'),
                  icon: Icons.person_outline_rounded,
                  selectedIcon: Icons.person_rounded,
                  selected: false,
                  extended: extended,
                  leading: const MeAvatar(size: 30),
                  onTap: () => context.push('/account'),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SideItem extends StatelessWidget {
  const _SideItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.extended,
    required this.onTap,
    this.leading,
  });
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final bool extended;
  final VoidCallback onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.green : AppColors.muted;
    final glyph = leading ?? Icon(selected ? selectedIcon : icon, color: color, size: 24);
    final bg = selected ? AppColors.green.withValues(alpha: 0.13) : Colors.transparent;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: extended ? 12 : 10, vertical: 3),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: extended ? 14 : 4, vertical: extended ? 12 : 10),
              child: extended
                  ? Row(
                      children: [
                        glyph,
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                              color: selected ? AppColors.green : AppColors.ink,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        glyph,
                        const SizedBox(height: 4),
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                            color: color,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// « Vendre » en grand bouton du menu de côté déplié, avec le nombre d'articles du panier.
class _WideSellButton extends ConsumerWidget {
  const _WideSellButton({required this.selected, required this.onTap});
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(cartProvider).itemCount.ceil();
    return Semantics(
      button: true,
      selected: selected,
      label: n > 0 ? plural(n, 'Vendre, {0} article au panier', 'Vendre, {0} articles au panier') : tr('Vendre'),
      excludeSemantics: true,
      child: Material(
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        elevation: selected ? 6 : 3,
        shadowColor: AppColors.green.withValues(alpha: 0.5),
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.leaf, AppColors.green],
            ),
          ),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Icon(Icons.point_of_sale_rounded, color: AppColors.onGreen, size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      tr('Vendre'),
                      style: TextStyle(color: AppColors.onGreen, fontWeight: FontWeight.w900, fontSize: 16),
                    ),
                  ),
                  if (n > 0)
                    Container(
                      key: const Key('cart_badge'),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: AppColors.orange, borderRadius: BorderRadius.circular(11)),
                      child: Text(
                        n > 99 ? '99+' : '$n',
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.green : AppColors.muted;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        child: InkResponse(
          onTap: onTap,
          radius: 34,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(
                  color: selected ? AppColors.green.withValues(alpha: 0.13) : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(selected ? selectedIcon : icon, color: color, size: 24),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Gros bouton rond « Vendre » : couleur de la boutique, relief, nombre d'articles du panier.
class SellButton extends ConsumerWidget {
  const SellButton({super.key, required this.selected, required this.onTap});
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(cartProvider).itemCount;
    final n = items.ceil();
    return Semantics(
      button: true,
      selected: selected,
      label: n > 0
          ? (n > 1 ? tr('Vendre, {0} articles au panier', [n]) : tr('Vendre, {0} article au panier', [n]))
          : tr('Vendre'),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [AppColors.leaf, AppColors.green],
                    ),
                    border: Border.all(color: AppColors.isDark ? AppColors.ground : Colors.white, width: 4),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.green.withValues(alpha: selected ? 0.55 : 0.4),
                        blurRadius: selected ? 22 : 16,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Icon(Icons.point_of_sale_rounded, color: AppColors.onGreen, size: 28),
                ),
                if (n > 0)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      key: const Key('cart_badge'),
                      constraints: const BoxConstraints(minWidth: 22),
                      height: 22,
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.orange,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: AppColors.isDark ? AppColors.ground : Colors.white, width: 2),
                      ),
                      child: Text(
                        n > 99 ? '99+' : '$n',
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              tr('Vendre'),
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: AppColors.green),
            ),
          ],
        ),
      ),
    );
  }
}

/// Démarrage : chargement de la session, ou erreur réseau avec « Réessayer ».
/// Démarrage : logo et nom XIM sur fond vert, au moins [splashMinimum] (voir splashRedirect).
/// Si le serveur ne répond pas, on propose de réessayer.
/// Barre de l'écran de démarrage : elle avance pendant la durée minimale de l'écran, puis attend
/// le serveur (« Connexion… ») s'il n'a pas encore répondu.
class SplashProgress extends StatefulWidget {
  const SplashProgress({super.key, required this.waiting});

  /// L'écran minimum est passé mais la session n'est pas encore prête.
  final bool waiting;

  @override
  State<SplashProgress> createState() => _SplashProgressState();
}

class _SplashProgressState extends State<SplashProgress> with SingleTickerProviderStateMixin {
  // Sur le web, la page a déjà rempli la barre jusqu'à 60 % (téléchargement de l'app)
  static const _start = kIsWeb ? 0.6 : 0.08;
  late final _c = AnimationController(vsync: this, duration: splashMinimum)..forward();
  late final _value = Tween(begin: _start, end: 0.94).chain(CurveTween(curve: Curves.easeOutCubic)).animate(_c);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 180,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: AnimatedBuilder(
              animation: _value,
              builder: (_, _) => LinearProgressIndicator(
                key: const Key('splash_progress'),
                // Toujours en attente du serveur après la durée minimale : la barre continue de bouger
                value: widget.waiting && _c.isCompleted ? null : _value.value,
                minHeight: 5,
                color: const Color(0xFF7DF0B5),
                backgroundColor: Colors.white.withValues(alpha: 0.18),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          widget.waiting && _c.isCompleted ? tr('Connexion au serveur…') : tr('Chargement…'),
          style: const TextStyle(color: Color(0xFFCDE9DD), fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
}

class SplashScreen extends ConsumerWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    return AuroraScaffold(
      tone: AuroraTone.deep,
      body: SafeArea(
        child: SizedBox(
          width: double.infinity,
          child: Column(
            children: [
              const Spacer(flex: 4),
              const BrandMark(size: 112),
              const SizedBox(height: 4),
              const SamaLogo(size: 44, onDark: true),
              const SizedBox(height: 8),
              Text(
                tr('Un seul compte. Plusieurs services.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFFCDE9DD), fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const Spacer(flex: 4),
              if (auth.hasError && !ref.watch(splashHoldProvider))
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: Glass(
                    padding: const EdgeInsets.all(16),
                    child: ErrorPanel(
                      message: errorMessage(auth.error!),
                      onRetry: () => ref.read(authProvider.notifier).reload(),
                    ),
                  ),
                )
              // Barre de chargement : sur le web, elle reprend là où s'est arrêtée celle de la page
              else
                SplashProgress(waiting: !ref.watch(splashHoldProvider)),
            ],
          ),
        ),
      ),
    );
  }
}
