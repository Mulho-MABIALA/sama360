import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../catalog/product_photo.dart' show ProductThumb;
import '../team/team_screen.dart' show openUrlProvider;
import '../../core/i18n.dart';

final reorderProvider = FutureProvider.autoDispose<({List<ReorderItem> items, int? estimatedCost})>((ref) {
  ref.watch(scopeProvider);
  return ref.watch(repoProvider).reorder();
});

/// À commander : ce qui va manquer d'après le rythme des ventes, et combien en reprendre.
class ReorderScreen extends ConsumerStatefulWidget {
  const ReorderScreen({super.key});

  @override
  ConsumerState<ReorderScreen> createState() => _ReorderScreenState();
}

class _ReorderScreenState extends ConsumerState<ReorderScreen> {
  /// Quantités choisies (par défaut la proposition) ; 0 = pas dans la commande.
  final _qty = <String, int>{};

  int _q(ReorderItem i) => _qty[i.productId] ?? i.suggested;

  String _why(ReorderItem i) {
    if (i.onHand <= 0) return tr('En rupture');
    if (i.daysLeft == null) return tr('Il en reste {0} (sous le seuil d’alerte)', [qty(i.onHand)]);
    final rate = i.perDay >= 1 ? tr('{0} par jour', [qty(i.perDay)]) : tr('{0} par semaine', [qty(i.perDay * 7)]);
    return tr('Il en reste {0} · vous en vendez {1} · {2}', [
      qty(i.onHand),
      rate,
      i.daysLeft == 0 ? tr('rupture aujourd’hui') : tr('rupture dans {0} j', [i.daysLeft]),
    ]);
  }

  void _whatsApp(List<ReorderItem> items) {
    final chosen = items.where((i) => _q(i) > 0).toList();
    final text = StringBuffer(tr('Bonjour, je voudrais commander :\n'));
    for (final i in chosen) {
      text.writeln('- ${i.name} : ${_q(i)}');
    }
    text.write(tr('Merci de me confirmer les prix et la livraison.'));
    ref.read(openUrlProvider)(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text.toString())}'));
  }

  void _order(List<ReorderItem> items) {
    context.push(
      '/purchases/new',
      extra: [
        for (final i in items)
          if (_q(i) > 0)
            PurchaseLineDraft(
              productId: i.productId,
              name: i.name,
              quantity: _q(i).toDouble(),
              unitCost: i.unitCost ?? 0,
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = ref.watch(reorderProvider);
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(tr('À commander'), style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: AsyncView(
        value: r,
        onRetry: () => ref.invalidate(reorderProvider),
        data: (d) {
          if (d.items.isEmpty) {
            return EmptyHint(
              key: Key('reorder_empty'),
              icon: Icons.inventory_rounded,
              title: tr('Rien à commander pour l’instant'),
              text: tr('XIM surveille vos ventes : les articles qui vont manquer dans la semaine apparaîtront ici.'),
            );
          }
          final chosen = d.items.where((i) => _q(i) > 0).toList();
          final cost = chosen.fold<int>(0, (t, i) => t + _q(i) * (i.unitCost ?? 0));
          final costs = d.estimatedCost != null;
          return Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  children: [
                    Text(
                      tr(
                        'D’après vos ventes des 30 derniers jours : ce qui va manquer cette semaine, '
                        'et de quoi tenir deux semaines. Ajustez les quantités si besoin.',
                      ),
                      style: TextStyle(color: AppColors.muted),
                    ),
                    const SizedBox(height: 12),
                    for (final i in d.items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Glass(
                          key: Key('reorder_${i.productId}'),
                          radius: 16,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          child: Row(
                            children: [
                              ProductThumb(name: i.name, fileId: i.imageFileId, size: 40),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(i.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                                    Text(
                                      _why(i),
                                      style: TextStyle(
                                        color: (i.daysLeft ?? 99) <= 2 || i.onHand <= 0
                                            ? AppColors.danger
                                            : AppColors.muted,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                key: Key('reorder_minus_${i.productId}'),
                                visualDensity: VisualDensity.compact,
                                onPressed: _q(i) > 0 ? () => setState(() => _qty[i.productId] = _q(i) - 1) : null,
                                icon: const Icon(Icons.remove_circle_outline_rounded),
                              ),
                              SizedBox(
                                width: 34,
                                child: Text(
                                  '${_q(i)}',
                                  key: Key('reorder_qty_${i.productId}'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                                ),
                              ),
                              IconButton(
                                key: Key('reorder_plus_${i.productId}'),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => setState(() => _qty[i.productId] = _q(i) + 1),
                                icon: Icon(Icons.add_circle_rounded, color: AppColors.green),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (costs && cost > 0)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            (chosen.length > 1
                                ? tr('{0} articles · environ {1} au prix d’achat', [chosen.length, money(cost)])
                                : tr('{0} article · environ {1} au prix d’achat', [chosen.length, money(cost)])),
                            key: const Key('reorder_total'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 52,
                              child: OutlinedButton.icon(
                                key: const Key('reorder_whatsapp'),
                                onPressed: chosen.isEmpty ? null : () => _whatsApp(d.items),
                                icon: const Icon(Icons.send_rounded),
                                label: Text(tr('Envoyer au fournisseur')),
                              ),
                            ),
                          ),
                          if (ref.can('purchasing:write')) ...[
                            const SizedBox(width: 10),
                            Expanded(
                              child: SizedBox(
                                height: 52,
                                child: FilledButton.icon(
                                  key: const Key('reorder_order'),
                                  onPressed: chosen.isEmpty ? null : () => _order(d.items),
                                  icon: const Icon(Icons.shopping_cart_checkout_rounded),
                                  label: Text(tr('Créer la commande')),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
