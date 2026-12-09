import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/permissions.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../catalog/product_photo.dart';
import '../catalog/scan_lookup.dart';
import '../../core/i18n.dart';

/// Stock (maquette « Stock ») : valeur, stock bas, liste des produits, entrées et nouveaux produits.
class StockScreen extends ConsumerStatefulWidget {
  const StockScreen({super.key, this.lowOnly = false, this.expiringOnly = false});
  final bool lowOnly;

  /// Filtre « bientôt périmés » (notification de péremption).
  final bool expiringOnly;
  @override
  ConsumerState<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends ConsumerState<StockScreen> {
  late bool _lowOnly = widget.lowOnly;

  /// Seulement les produits sans prix d'achat (bénéfices faux tant qu'il manque)
  bool _noCostOnly = false;

  /// Alimentation : seulement ce qui est périmé ou le sera dans les 30 jours.
  late bool _expiringOnly = widget.expiringOnly;
  String _search = '';
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant StockScreen old) {
    super.didUpdateWidget(old);
    if (old.lowOnly != widget.lowOnly) _lowOnly = widget.lowOnly;
    if (old.expiringOnly != widget.expiringOnly) _expiringOnly = widget.expiringOnly;
  }

  @override
  Widget build(BuildContext context) {
    final stock = ref.watch(stockProvider);
    final canWrite = ref.can('inventory:write');
    final canCatalog = ref.can('catalog:write');
    final costs = seesCosts(ref.watch(currentBusinessProvider).value?.permissions ?? const []);

    return AuroraScaffold(
      appBar: AppBar(
        title: Text(tr('Stock'), style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (canWrite && (ref.watch(locationsProvider).value?.several ?? false))
            IconButton(
              key: const Key('stock_transfer'),
              tooltip: tr('Transférer entre points de vente'),
              onPressed: () => context.push('/stock/transfer'),
              icon: const Icon(Icons.swap_horiz_rounded),
            ),
          if (ref.can('purchasing:read'))
            ToolAction(
              key: const Key('stock_purchases'),
              icon: Icons.local_shipping_rounded,
              label: tr('Achats'),
              color: const Color(0xFFE07A10),
              onPressed: () => context.push('/purchases'),
            ),
          // Beaucoup d'articles d'un coup, depuis Excel
          if (canCatalog)
            MediaQuery.sizeOf(context).width < 600
                // Téléphone : l'icône seule, le titre garde sa place
                ? IconButton(
                    key: const Key('stock_import'),
                    tooltip: tr('Importer depuis Excel'),
                    onPressed: () => context.push('/products/import'),
                    icon: const Icon(Icons.upload_file_rounded, color: Color(0xFF0E7490)),
                  )
                : ToolAction(
                    key: const Key('stock_import'),
                    icon: Icons.upload_file_rounded,
                    label: tr('Importer'),
                    color: const Color(0xFF0E7490),
                    onPressed: () => context.push('/products/import'),
                  ),
          ToolAction(
            key: const Key('stock_categories'),
            icon: Icons.sell_rounded,
            label: tr('Catégories'),
            color: const Color(0xFF7C3AED),
            onPressed: () => context.push('/categories'),
          ),
          const SizedBox(width: 6),
        ],
      ),
      floatingActionButton: canCatalog
          ? FloatingActionButton.extended(
              onPressed: () => _openNewProduct(context),
              backgroundColor: AppColors.green,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: Text(tr('Nouveau produit'), style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : null,
      body: AsyncView<StockOverview>(
        value: stock,
        onRetry: () => ref.invalidate(stockRawProvider),
        data: (s) {
          final items = s.items
              .where((i) => !_lowOnly || i.low)
              .where((i) => !_noCostOnly || i.cost <= 0)
              .where((i) => !_expiringOnly || i.expiresWithin(30))
              .where((i) => _search.isEmpty || i.name.toLowerCase().contains(_search))
              .toList();
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(stockRawProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
              children: [
                // Les deux gestes du stock : recompter, recommander
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ActionChip(
                        key: const Key('stock_reorder'),
                        avatar: Icon(Icons.shopping_cart_checkout_rounded, size: 18, color: AppColors.green),
                        label: Text(tr('À commander')),
                        onPressed: () => context.push('/reorder'),
                      ),
                      if (ref.can('inventory:write'))
                        ActionChip(
                          key: const Key('stock_count'),
                          avatar: Icon(Icons.fact_check_rounded, size: 18, color: AppColors.green),
                          label: Text(tr('Faire l’inventaire')),
                          onPressed: () => context.push('/inventory/count'),
                        ),
                    ],
                  ),
                ),
                // Tuiles de même hauteur, même si un libellé passe sur deux lignes
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Valeur du stock (prix d'achat) : pas pour le vendeur
                      if (costs) ...[
                        Expanded(
                          child: StatTile(label: tr('Valeur du stock'), value: moneyShort(s.stockValue), money: true),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: StatTile(label: tr('Produits'), value: '${s.items.length}'),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StatTile(label: tr('Stock bas'), value: '${s.lowStock}', alert: s.lowStock > 0),
                      ),
                    ],
                  ),
                ),
                const FreeProductsBanner(),
                // Prix d'achat manquants : les bénéfices sont faux, on le dit et on mène aux produits
                if (costs && s.items.any((i) => i.cost <= 0))
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Material(
                      key: const Key('no_cost_banner'),
                      color: AppColors.orange.withValues(alpha: 0.12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(color: AppColors.orange.withValues(alpha: 0.6), width: 1.3),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => setState(() {
                          _noCostOnly = true;
                          _lowOnly = _expiringOnly = false;
                        }),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                          child: Row(
                            children: [
                              Icon(Icons.info_rounded, color: AppColors.orange),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(() {
                                  final n = s.items.where((i) => i.cost <= 0).length;
                                  return plural(
                                    n,
                                    '{0} produit sans prix d’achat : vos bénéfices sont faux. Touchez pour le compléter.',
                                    tr(
                                      '{0} produits sans prix d’achat : vos bénéfices sont faux. Touchez pour les compléter.',
                                    ),
                                  );
                                }(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                              ),
                              Icon(Icons.chevron_right_rounded, color: AppColors.orange),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: tr('Rechercher'),
                    prefixIcon: const Icon(Icons.search),
                    isDense: true,
                    suffixIcon: IconButton(
                      tooltip: tr('Scanner un article'),
                      onPressed: () => _scan(context, s),
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                    ),
                  ),
                  onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      Pill(
                        label: tr('Tous'),
                        selected: !_lowOnly && !_expiringOnly && !_noCostOnly,
                        onTap: () => setState(() => _lowOnly = _expiringOnly = _noCostOnly = false),
                      ),
                      const SizedBox(width: 8),
                      Pill(
                        label: tr('Stock bas'),
                        selected: _lowOnly,
                        onTap: () => setState(() {
                          _lowOnly = true;
                          _expiringOnly = _noCostOnly = false;
                        }),
                      ),
                      if (_noCostOnly) ...[
                        const SizedBox(width: 8),
                        Pill(
                          key: const Key('filter_no_cost'),
                          label: tr('Sans prix d’achat'),
                          selected: true,
                          onTap: () => setState(() => _noCostOnly = false),
                        ),
                      ],
                      if (s.items.any((i) => i.expiresOn != null)) ...[
                        const SizedBox(width: 8),
                        Pill(
                          key: const Key('filter_expiring'),
                          label: tr('Bientôt périmés ({0})', [s.items.where((i) => i.expiresWithin(30)).length]),
                          selected: _expiringOnly,
                          onTap: () => setState(() {
                            _expiringOnly = true;
                            _lowOnly = false;
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_lowOnly && s.lowStock > 0 && ref.can('inventory:write')) ...[
                  const SizedBox(height: 10),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                    onPressed: () => context.push('/purchases/new?low=1'),
                    icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                    label: Text(tr('Commander les produits en stock bas')),
                  ),
                ],
                const SizedBox(height: 12),
                if (items.isEmpty && s.items.isEmpty)
                  EmptyHint(
                    key: const Key('stock_empty'),
                    icon: Icons.inventory_2_rounded,
                    title: tr('Votre stock est vide'),
                    text: tr(
                      'Ajoutez les articles que vous vendez : leur prix, leur quantité. '
                      'XIM vous prévient avant la rupture et calcule vos bénéfices.',
                    ),
                    actions: [
                      if (canCatalog) ...[
                        FilledButton.icon(
                          onPressed: () => _openNewProduct(context),
                          icon: const Icon(Icons.add),
                          label: Text(tr('Ajouter un article')),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => context.push('/products/import'),
                          icon: const Icon(Icons.upload_file_rounded),
                          label: Text(tr('Importer depuis Excel')),
                        ),
                      ],
                    ],
                  )
                else if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      tr('Aucun produit ne correspond.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.muted),
                    ),
                  ),
                // Ordinateur, grande tablette : un tableau qu'on trie d'un clic
                if (items.isNotEmpty && MediaQuery.sizeOf(context).width >= 900)
                  _StockTable(items: items, costs: costs, onTap: canWrite ? (it) => _openEntry(context, it) : null)
                else
                  for (final it in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _StockRow(item: it, onTap: canWrite ? () => _openEntry(context, it) : null),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openEntry(BuildContext context, StockItem item) async {
    final done = await showModalBottomSheet<bool>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _StockEntrySheet(item: item),
    );
    if (done == true && context.mounted) {
      refreshBusinessData(ref);
      showInfo(context, tr('Stock mis à jour'));
    }
  }

  Future<void> _openNewProduct(BuildContext context) => context.push('/products/new');

  /// Scan en réserve : ouvre l'entrée de stock de l'article (ou le retrouve dans la liste).
  Future<void> _scan(BuildContext context, StockOverview overview) async {
    final product = await scanForProduct(context, ref);
    if (product == null || !context.mounted) return;
    final item = overview.items.where((i) => i.productId == product.id).firstOrNull;
    if (item != null && ref.read(canProvider('inventory:write'))) {
      await _openEntry(context, item);
      return;
    }
    // Pas de droit d'écriture, ou produit absent de la liste : on le montre via la recherche
    _searchCtrl.text = product.name;
    setState(() {
      _search = product.name.toLowerCase();
      _lowOnly = false;
    });
    if (item == null) showInfo(context, tr('{0} n’est pas suivi en stock', [product.name]));
  }
}

class _StockRow extends ConsumerWidget {
  const _StockRow({required this.item, this.onTap});
  final StockItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Tous les points de vente regardés : le détail par point de vente sous le nom
    final locs = ref.watch(locationsProvider).value;
    final breakdown = locs != null && locs.several && locs.currentId == null
        ? [
            for (final l in locs.list)
              if ((item.byLocation[l.id] ?? 0) != 0) '${l.name} ${qty(item.byLocation[l.id]!)}',
          ].join(' · ')
        : '';
    final costs = seesCosts(ref.watch(currentBusinessProvider).value?.permissions ?? const []);
    return _card(context, breakdown, costs);
  }

  Widget _card(BuildContext context, String breakdown, bool costs) => Card(
    // Stock bas : liseré rouge autour de la carte
    shape: item.low
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: AppColors.danger.withValues(alpha: 0.6), width: 1.5),
          )
        : null,
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            ProductThumb(name: item.name, fileId: item.imageFileId, size: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: moneyShort(item.price),
                          style: TextStyle(color: AppColors.green, fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                        if (costs) TextSpan(text: tr(' · marge {0} %', [item.margin])),
                      ],
                    ),
                    style: TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
                  if (breakdown.isNotEmpty)
                    Text(
                      breakdown,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600),
                    ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  qty(item.onHand),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: item.low ? AppColors.danger : AppColors.ink,
                  ),
                ),
                if (item.expiresOn != null && item.onHand > 0)
                  Container(
                    margin: const EdgeInsets.only(top: 3),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: item.expiresWithin(0)
                          ? AppColors.danger.withValues(alpha: 0.12)
                          : item.expiresWithin(30)
                          ? AppColors.warnBg
                          : AppColors.greenSoft,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      item.expiresWithin(0) ? tr('Périmé') : tr('Périme le {0}', [shortDate(item.expiresOn!)]),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: item.expiresWithin(0)
                            ? AppColors.danger
                            : item.expiresWithin(30)
                            ? AppColors.warnText
                            : AppColors.greenDark,
                      ),
                    ),
                  ),
                if (item.low)
                  Container(
                    margin: const EdgeInsets.only(top: 3),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: AppColors.danger, borderRadius: BorderRadius.circular(6)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.warning_rounded, size: 12, color: Colors.white),
                        const SizedBox(width: 3),
                        Text(
                          tr('Alerte à {0}', [item.threshold]),
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

int? _parseInt(String v) => int.tryParse(v.replaceAll(RegExp(r'\s'), ''));

class _StockEntrySheet extends ConsumerStatefulWidget {
  const _StockEntrySheet({required this.item});
  final StockItem item;
  @override
  ConsumerState<_StockEntrySheet> createState() => _StockEntrySheetState();
}

class _StockEntrySheetState extends ConsumerState<_StockEntrySheet> {
  final _qty = TextEditingController();
  late final _cost = TextEditingController(text: widget.item.cost > 0 ? '${widget.item.cost}' : '');
  bool _busy = false;

  @override
  void dispose() {
    _qty.dispose();
    _cost.dispose();
    super.dispose();
  }

  Future<void> _changePhoto() async {
    final photo = await choosePhoto(context, ref);
    if (photo == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(repoProvider).uploadProductImage(widget.item.productId, photo.bytes, filename: photo.filename);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
      setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final q = double.tryParse(_qty.text.replaceAll(',', '.')) ?? 0;
    if (q <= 0) return;
    setState(() => _busy = true);
    try {
      await ref.read(repoProvider).addStock(widget.item.productId, q, unitCost: _parseInt(_cost.text));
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
        Row(
          children: [
            ProductThumb(name: widget.item.name, fileId: widget.item.imageFileId, size: 56),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Entrée de stock'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  Text(
                    tr('{0} · actuellement {1}', [widget.item.name, qty(widget.item.onHand)]),
                    style: TextStyle(color: AppColors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (ref.can('catalog:write'))
          Wrap(
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: _busy ? null : _changePhoto,
                icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                label: Text(widget.item.imageFileId == null ? tr('Ajouter une photo') : tr('Changer la photo')),
              ),
              TextButton.icon(
                onPressed: _busy
                    ? null
                    : () {
                        Navigator.pop(context);
                        GoRouter.of(context).push('/products/${widget.item.productId}');
                      },
                icon: const Icon(Icons.edit_note_rounded, size: 20),
                label: Text(tr('Modifier la fiche')),
              ),
            ],
          ),
        const SizedBox(height: 16),
        TextField(
          controller: _qty,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: tr('Quantité reçue')),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _cost,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: tr("Coût d'achat unitaire"), suffixText: 'F'),
        ),
        const SizedBox(height: 16),
        BusyButton(label: tr('Ajouter au stock'), busy: _busy, onPressed: _save),
      ],
    ),
  );
}

/// Version gratuite : jauge des produits quand on approche de la limite, pour que Pro ne tombe pas par surprise.
class FreeProductsBanner extends ConsumerWidget {
  const FreeProductsBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(isProProvider)) return const SizedBox.shrink();
    final products = ref.watch(catalogProductsProvider).value;
    if (products == null) return const SizedBox.shrink();
    final count = products.where((p) => p.parentId == null).length;
    if (count < kFreeProducts - 10) return const SizedBox.shrink();
    final full = count >= kFreeProducts;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Glass(
        key: const Key('free_products_banner'),
        radius: 18,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        onTap: () => context.push('/pro?feature=catalog'),
        child: Row(
          children: [
            const Icon(Icons.workspace_premium_rounded, color: Color(0xFFFF7A00)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    full
                        ? tr('Limite gratuite atteinte : {0} produits', [count])
                        : tr('{0} produits sur {1} gratuits', [count, kFreeProducts]),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (count / kFreeProducts).clamp(0, 1).toDouble(),
                      minHeight: 6,
                      color: full ? AppColors.danger : const Color(0xFFFF7A00),
                      backgroundColor: AppColors.glassLine,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(tr('Produits illimités avec Pro'), style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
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

/// Stock en tableau (grand écran) : article, prix, prix d'achat, marge, quantité, valeur ; tri au clic.
class _StockTable extends StatefulWidget {
  const _StockTable({required this.items, required this.costs, this.onTap});
  final List<StockItem> items;
  final bool costs;
  final void Function(StockItem)? onTap;

  @override
  State<_StockTable> createState() => _StockTableState();
}

class _StockTableState extends State<_StockTable> {
  String _sort = 'default';
  bool _asc = true;

  void _sortBy(String key) => setState(() {
    if (_sort == key) {
      _asc = !_asc;
    } else {
      _sort = key;
      // Stock : le plus bas d'abord ; prix, marge, valeur : le plus grand d'abord
      _asc = key == 'name' || key == 'stock';
    }
  });

  @override
  Widget build(BuildContext context) {
    final rows = List.of(widget.items);
    int cmp(StockItem a, StockItem b) => switch (_sort) {
      'name' => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      'price' => a.price.compareTo(b.price),
      'cost' => a.cost.compareTo(b.cost),
      'margin' => a.margin.compareTo(b.margin),
      'stock' => a.onHand.compareTo(b.onHand),
      'value' => (a.onHand * a.cost).compareTo(b.onHand * b.cost),
      _ => 0,
    };
    if (_sort != 'default') rows.sort((a, b) => _asc ? cmp(a, b) : cmp(b, a));
    final costs = widget.costs;

    Widget head(String label, String key, {int flex = 2, bool end = true}) => Expanded(
      flex: flex,
      child: InkWell(
        key: Key('stock_sort_$key'),
        onTap: () => _sortBy(key),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            mainAxisAlignment: end ? MainAxisAlignment.end : MainAxisAlignment.start,
            children: [
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                    color: _sort == key ? AppColors.green : AppColors.muted,
                  ),
                ),
              ),
              if (_sort == key)
                Icon(
                  _asc ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                  size: 14,
                  color: AppColors.green,
                ),
            ],
          ),
        ),
      ),
    );

    Widget cell(String text, {int flex = 2, Color? color, FontWeight weight = FontWeight.w600}) => Expanded(
      flex: flex,
      child: Text(
        text,
        textAlign: TextAlign.end,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontWeight: weight, color: color, fontSize: 14),
      ),
    );

    return Card(
      key: const Key('stock_table'),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                head(tr('Article'), 'name', flex: 6, end: false),
                head(tr('Prix'), 'price'),
                if (costs) ...[head(tr('Prix d’achat'), 'cost'), head(tr('Marge'), 'margin')],
                head(tr('En stock'), 'stock'),
                if (costs) head(tr('Valeur'), 'value'),
              ],
            ),
          ),
          Divider(height: 1, color: AppColors.line),
          for (final it in rows)
            InkWell(
              key: Key('stock_row_${it.productId}'),
              onTap: widget.onTap == null ? null : () => widget.onTap!(it),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: it.low ? AppColors.danger.withValues(alpha: 0.05) : null,
                  border: Border(bottom: BorderSide(color: AppColors.line.withValues(alpha: 0.6))),
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 6,
                      child: Row(
                        children: [
                          ProductThumb(name: it.name, fileId: it.imageFileId, size: 34),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              it.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (it.low) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.danger,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                tr('Stock bas'),
                                style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    cell(moneyShort(it.price), color: AppColors.green, weight: FontWeight.w800),
                    if (costs) ...[
                      cell(it.cost > 0 ? moneyShort(it.cost) : '—', color: AppColors.muted),
                      cell(it.cost > 0 ? '${it.margin} %' : '—', color: AppColors.muted),
                    ],
                    cell(qty(it.onHand), color: it.low ? AppColors.danger : AppColors.ink, weight: FontWeight.w800),
                    if (costs) cell(it.cost > 0 ? moneyShort((it.onHand * it.cost).round()) : '—'),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
