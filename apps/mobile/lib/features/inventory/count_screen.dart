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
import '../catalog/product_photo.dart' show ProductThumb;
import '../catalog/scan_lookup.dart' show scanForProduct;
import '../../core/i18n.dart';

final stockCountsProvider = FutureProvider.autoDispose<List<StockCount>>((ref) {
  ref.watch(scopeProvider);
  return ref.watch(repoProvider).stockCounts();
});

final stockCountProvider = FutureProvider.autoDispose.family<StockCount, String>(
  (ref, id) => ref.watch(repoProvider).stockCount(id),
);

/// Inventaire : on compte ce qu'il y a vraiment sur les étagères, XIM montre les écarts.
/// Le comptage est « à l'aveugle » : la quantité attendue n'apparaît qu'à la vérification.
class StockCountScreen extends ConsumerStatefulWidget {
  const StockCountScreen({super.key});

  @override
  ConsumerState<StockCountScreen> createState() => _StockCountScreenState();
}

class _StockCountScreenState extends ConsumerState<StockCountScreen> {
  final _counted = <String, double>{};
  final _ctrls = <String, TextEditingController>{};
  final _search = TextEditingController();
  bool _review = false;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    _search.dispose();
    super.dispose();
  }

  TextEditingController _ctrl(String id) => _ctrls.putIfAbsent(id, TextEditingController.new);

  void _set(String id, String text) {
    final v = double.tryParse(text.replaceAll(',', '.').trim());
    setState(() => v == null ? _counted.remove(id) : _counted[id] = v);
  }

  Future<void> _scan() async {
    final p = await scanForProduct(context, ref);
    if (p == null || !mounted) return;
    setState(() => _search.text = p.name);
  }

  Future<void> _save(List<StockItem> items) async {
    setState(() => _busy = true);
    try {
      final done = await ref.read(repoProvider).countStock(_counted);
      refreshBusinessData(ref);
      ref.invalidate(stockCountsProvider);
      if (!mounted) return;
      showInfo(context, tr('Inventaire {0} enregistré : stock corrigé', [done.number]));
      context.pushReplacement('/inventory/counts/${done.id}');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stock = ref.watch(stockProvider);
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(
          _review ? tr('Vérifier les écarts') : tr('Inventaire'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          if (!_review)
            IconButton(
              key: const Key('count_history'),
              tooltip: tr('Inventaires passés'),
              onPressed: () => context.push('/inventory/counts'),
              icon: const Icon(Icons.history_rounded),
            ),
        ],
      ),
      body: AsyncView(
        value: stock,
        onRetry: () => ref.invalidate(stockRawProvider),
        data: (s) {
          final items = s.items;
          return _review ? _reviewView(items) : _countView(items);
        },
      ),
    );
  }

  Widget _countView(List<StockItem> items) {
    final q = _search.text.trim().toLowerCase();
    final shown = q.isEmpty ? items : items.where((i) => i.name.toLowerCase().contains(q)).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  'Comptez ce qu’il y a vraiment sur vos étagères et tapez le nombre. '
                  'Vous pouvez ne compter qu’une partie (un rayon, une famille).',
                ),
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('count_search'),
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintText: tr('Chercher un article'),
                  suffixIcon: IconButton(
                    tooltip: tr('Scanner'),
                    onPressed: _scan,
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            itemCount: shown.length,
            itemBuilder: (_, i) {
              final it = shown[i];
              final done = _counted.containsKey(it.productId);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Glass(
                  radius: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      ProductThumb(name: it.name, fileId: it.imageFileId, size: 38),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(it.name, maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      if (done) Icon(Icons.check_circle_rounded, color: AppColors.green, size: 20),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 86,
                        child: TextField(
                          key: Key('count_${it.productId}'),
                          controller: _ctrl(it.productId),
                          textAlign: TextAlign.center,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          textInputAction: TextInputAction.next,
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                          onChanged: (t) => _set(it.productId, t),
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                          decoration: InputDecoration(
                            hintText: tr('Compté'),
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton(
                key: const Key('count_review'),
                onPressed: _counted.isEmpty ? null : () => setState(() => _review = true),
                child: Text(
                  _counted.isEmpty
                      ? tr('Tapez au moins une quantité')
                      : (_counted.length > 1
                            ? tr('Voir les écarts ({0} articles comptés)', [_counted.length])
                            : tr('Voir les écarts ({0} article compté)', [_counted.length])),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _reviewView(List<StockItem> items) {
    final byId = {for (final i in items) i.productId: i};
    final rows = [
      for (final e in _counted.entries)
        if (byId[e.key] != null) (item: byId[e.key]!, counted: e.value, delta: e.value - byId[e.key]!.onHand),
    ]..sort((a, b) => a.delta.compareTo(b.delta));
    final costs = seesCosts(ref.watch(currentBusinessProvider).value?.permissions ?? const []);
    final missing = rows.where((r) => r.delta < 0).fold<double>(0, (v, r) => v - r.delta * r.item.cost).round();
    final extra = rows.where((r) => r.delta > 0).fold<double>(0, (v, r) => v + r.delta * r.item.cost).round();
    final off = rows.where((r) => r.delta != 0).length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Glass(
          key: const Key('count_summary'),
          radius: 20,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                off == 0
                    ? tr('Tout est juste')
                    : '${plural(off, '{0} écart', '{0} écarts')} '
                          '${plural(rows.length, 'sur {0} article compté', 'sur {0} articles comptés')}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              if (costs && missing > 0)
                Text(
                  tr('Manque : {0} (au prix d’achat)', [money(missing)]),
                  key: const Key('count_missing'),
                  style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w800),
                ),
              if (costs && extra > 0)
                Text(
                  tr('En trop : {0}', [money(extra)]),
                  style: TextStyle(color: AppColors.green, fontWeight: FontWeight.w700),
                ),
              const SizedBox(height: 4),
              Text(
                tr('En validant, le stock de ces articles devient ce que vous avez compté.'),
                style: TextStyle(color: AppColors.muted, fontSize: 13),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(r.item.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                Text(
                  tr('attendu {0} · compté {1}  ', [qty(r.item.onHand), qty(r.counted)]),
                  style: TextStyle(color: AppColors.muted, fontSize: 13),
                ),
                SizedBox(
                  width: 56,
                  child: Text(
                    r.delta == 0 ? 'juste' : '${r.delta > 0 ? '+' : '−'}${qty(r.delta.abs())}',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: r.delta < 0
                          ? AppColors.danger
                          : r.delta > 0
                          ? AppColors.green
                          : AppColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        BusyButton(
          key: const Key('count_save'),
          label: tr('Valider l’inventaire'),
          busy: _busy,
          onPressed: () => _save(items),
        ),
        TextButton(
          onPressed: _busy ? null : () => setState(() => _review = false),
          child: Text(tr('Revenir au comptage')),
        ),
      ],
    );
  }
}

/// Inventaires passés.
class StockCountsScreen extends ConsumerWidget {
  const StockCountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AuroraScaffold(
    appBar: AppBar(
      title: Text(tr('Inventaires'), style: TextStyle(fontWeight: FontWeight.w800)),
    ),
    body: AsyncView(
      value: ref.watch(stockCountsProvider),
      onRetry: () => ref.invalidate(stockCountsProvider),
      data: (list) => list.isEmpty
          ? EmptyHint(
              icon: Icons.fact_check_rounded,
              title: tr('Pas encore d’inventaire'),
              text: tr('Comptez votre stock de temps en temps : XIM vous montre ce qui manque, en francs.'),
              actions: [
                if (ref.can('inventory:write'))
                  FilledButton.icon(
                    onPressed: () => context.push('/inventory/count'),
                    icon: const Icon(Icons.fact_check_rounded),
                    label: Text(tr('Faire un inventaire')),
                  ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                for (final c in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Glass(
                      key: Key('count_row_${c.id}'),
                      radius: 16,
                      padding: const EdgeInsets.all(14),
                      onTap: () => context.push('/inventory/counts/${c.id}'),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(c.number, style: const TextStyle(fontWeight: FontWeight.w800)),
                                Text(
                                  '${dateTime(c.createdAt)}${c.createdByName == null ? '' : ' · ${c.createdByName}'} · '
                                  '${plural(c.countedLines, '{0} compté', '{0} comptés')}, '
                                  '${plural(c.adjusted, '{0} écart', '{0} écarts')}',
                                  style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          if ((c.missingValue ?? 0) > 0)
                            Text(
                              '−${moneyShort(c.missingValue!)}',
                              style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w800),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    ),
  );
}

/// Un inventaire : chaque article compté et son écart.
class StockCountDetailScreen extends ConsumerWidget {
  const StockCountDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(stockCountProvider(id));
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(c.value?.number ?? tr('Inventaire'), style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: AsyncView(
        value: c,
        onRetry: () => ref.invalidate(stockCountProvider(id)),
        data: (c) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Text(
              '${dateTime(c.createdAt)}${c.createdByName == null ? '' : ' · par ${c.createdByName}'}',
              style: TextStyle(color: AppColors.muted),
            ),
            if ((c.missingValue ?? 0) > 0 || (c.extraValue ?? 0) > 0) ...[
              const SizedBox(height: 8),
              Text(
                [
                  if ((c.missingValue ?? 0) > 0) tr('Manque : {0}', [money(c.missingValue!)]),
                  if ((c.extraValue ?? 0) > 0) tr('En trop : {0}', [money(c.extraValue!)]),
                ].join(' · '),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ],
            const SizedBox(height: 12),
            for (final l in c.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(l.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    Text(
                      tr('attendu {0} · compté {1}  ', [qty(l.before), qty(l.counted)]),
                      style: TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                    SizedBox(
                      width: 56,
                      child: Text(
                        l.delta == 0 ? 'juste' : '${l.delta > 0 ? '+' : '−'}${qty(l.delta.abs())}',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: l.delta < 0 ? AppColors.danger : (l.delta > 0 ? AppColors.green : AppColors.muted),
                        ),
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
