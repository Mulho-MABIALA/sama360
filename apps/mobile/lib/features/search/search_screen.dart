import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_actions.dart';
import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/keyboard_shortcuts.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/trades.dart';
import '../../core/widgets.dart';
import '../catalog/product_photo.dart';
import '../home/home_screen.dart' show addExpense;
import '../notifications/notifications_screen.dart' show tabRoutes;
import '../sales/cart.dart';
import '../sales/stock_guard.dart';
import '../sales/sales_history_screen.dart' show saleSearchProvider;
import '../../core/i18n.dart';

/// Clients dont le nom ou le téléphone correspond (à partir de 2 lettres).
final _customerSearchProvider = FutureProvider.autoDispose.family<List<Contact>, String>(
  (ref, q) => ref.watch(repoProvider).customers(search: q),
);

/// Actions que la personne connectée peut faire (droits et services du métier).
List<AppAction> visibleActions(WidgetRef ref) {
  final enabled = enabledServices(ref.watch(currentBusinessProvider).value);
  return [
    for (final a in appActions)
      if ((a.perm == null || ref.can(a.perm!)) && (a.svc == null || enabled.contains(a.svc))) a,
  ];
}

/// Ouvre une action (écran, ou la fiche dépense).
void runAction(BuildContext context, WidgetRef ref, AppAction a) {
  if (a.route == 'expense') {
    addExpense(context, ref);
  } else if (tabRoutes.contains(a.route.split('?').first)) {
    context.go(a.route);
  } else {
    context.push(a.route);
  }
}

/// Recherche de l'accueil : « que voulez-vous faire ? », produits, clients, n° de reçu.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _ctrl = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _close(VoidCallback then) {
    if (context.canPop()) context.pop();
    then();
  }

  @override
  Widget build(BuildContext context) {
    final actions = visibleActions(ref);
    final q = _q.trim();
    final found = q.isEmpty ? actions.take(8).toList() : actions.where((a) => a.matches(q)).toList();
    final folded = fold(q);
    final products = q.isEmpty
        ? const <Product>[]
        : (ref.watch(productsProvider).value ?? const <Product>[])
              .where(
                (p) =>
                    !p.isVariant &&
                    (fold(p.name).contains(folded) ||
                        (p.sku != null && fold(p.sku!).contains(folded)) ||
                        (p.barcode != null && p.barcode!.contains(q))),
              )
              .take(8)
              .toList();
    final customers = q.length >= 2 && ref.can('contacts:read')
        ? ref.watch(_customerSearchProvider(q)).value ?? const <Contact>[]
        : const <Contact>[];
    final receipts = RegExp(r'\d').hasMatch(q) && ref.can('sales:read')
        ? ref.watch(saleSearchProvider(q)).value ?? const <SaleSummary>[]
        : const <SaleSummary>[];
    final nothing = q.isNotEmpty && found.isEmpty && products.isEmpty && customers.isEmpty && receipts.isEmpty;

    return AuroraScaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          key: const Key('global_search'),
          controller: _ctrl,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: tr('Produit, client, n° de reçu, action…'),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            suffixIcon: _q.isEmpty
                ? null
                : IconButton(
                    tooltip: tr('Effacer'),
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(() {
                      _ctrl.clear();
                      _q = '';
                    }),
                  ),
          ),
          onChanged: (v) => setState(() => _q = v),
          // Entrée : la première réponse
          onSubmitted: (_) {
            if (found.isNotEmpty) {
              _close(() => runAction(context, ref, found.first));
            } else if (products.isNotEmpty) {
              _close(() => context.push('/products/${products.first.id}'));
            }
          },
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (found.isNotEmpty) ...[
            _Title(q.isEmpty ? tr('Que voulez-vous faire ?') : tr('Actions')),
            for (final a in found)
              _Tile(
                key: Key('action_${a.id}'),
                leading: _Badge(icon: a.icon, color: a.color),
                title: a.title,
                subtitle: a.hint,
                onTap: () => _close(() => runAction(context, ref, a)),
              ),
          ],
          if (products.isNotEmpty) ...[
            _Title(tr('Produits')),
            for (final p in products)
              _Tile(
                key: Key('search_product_${p.id}'),
                leading: ProductThumb(name: p.name, fileId: p.imageFileId, size: 44),
                title: p.name,
                subtitle: moneyShort(p.price),
                onTap: () => _close(() => context.push('/products/${p.id}')),
                trailing: ref.can('sales:create') && p.variantAxes.isEmpty
                    ? TextButton(
                        key: Key('search_sell_${p.id}'),
                        onPressed: () {
                          if (!canSell(context, ref, p, 1)) return;
                          _close(() {
                            ref.read(cartProvider.notifier).add(p);
                            context.go('/pos');
                          });
                        },
                        child: Text(tr('Vendre')),
                      )
                    : null,
              ),
          ],
          if (customers.isNotEmpty) ...[
            _Title(tr('Clients')),
            for (final c in customers.take(6))
              _Tile(
                key: Key('search_customer_${c.id}'),
                leading: _Badge(icon: Icons.person_rounded, color: const Color(0xFF2F6FDB)),
                title: c.name,
                subtitle: [
                  if (c.phone != null) c.phone!,
                  if (c.balance > 0) 'doit ${moneyShort(c.balance)}',
                ].join(' · '),
                onTap: () => _close(() => context.push('/customers/${c.id}')),
              ),
          ],
          if (receipts.isNotEmpty) ...[
            _Title(tr('Reçus')),
            for (final s in receipts.take(6))
              _Tile(
                key: Key('search_receipt_${s.id}'),
                leading: _Badge(icon: Icons.receipt_rounded, color: AppColors.green),
                title: s.number,
                subtitle: '${moneyShort(s.total)} · ${s.customerName ?? 'client de passage'}',
                onTap: () => _close(() => context.push('/sales/${s.id}')),
              ),
          ],
          if (q.isEmpty && KeyboardShortcuts.enabled)
            Padding(
              padding: const EdgeInsets.only(top: 18),
              child: Text(
                tr('Au clavier : « / » pour rechercher, F2 pour vendre, F4 pour les ventes.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted, fontSize: 12.5),
              ),
            ),
          if (nothing)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Text(
                tr('Rien trouvé pour « {0} ».', [q]),
                key: const Key('search_nothing'),
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted),
              ),
            ),
        ],
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
    child: Text(
      text,
      style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.muted, fontSize: 13.5),
    ),
  );
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.color});
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    width: 44,
    height: 44,
    decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
    child: Icon(icon, color: color),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });
  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 6),
    child: ListTile(
      leading: leading,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: subtitle.isEmpty ? null : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: trailing ?? Icon(Icons.chevron_right_rounded, color: AppColors.muted),
      onTap: onTap,
    ),
  );
}
