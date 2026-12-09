import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../sales/receipt.dart' show receiptMoney;
import '../team/team_screen.dart' show openUrlProvider;
import '../../core/i18n.dart';

final dayOverviewProvider = FutureProvider.autoDispose.family<DayOverview, String?>((ref, date) {
  ref.watch(scopeProvider);
  return ref.watch(repoProvider).dayOverview(date: date);
});

String _ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// « Ma journée » : tout ce qu'un propriétaire veut savoir le soir, sans être à la boutique.
class DayScreen extends ConsumerWidget {
  const DayScreen({super.key, this.date});

  /// AAAA-MM-JJ ; null = aujourd'hui.
  final String? date;

  /// Le résumé en message (à s'envoyer, ou à envoyer à un associé).
  static String shareText(DayOverview d, String shop) {
    final day = DateFormat('EEEE d MMMM', appLocale).format(DateTime.parse(d.date));
    final b = StringBuffer('*$shop — $day*\n')
      ..writeln('Encaissé : ${receiptMoney(d.cashNet)} (${d.salesCount} vente${d.salesCount > 1 ? 's' : ''})')
      ..writeln('Ventes : ${receiptMoney(d.revenue)} · bénéfice ${receiptMoney(d.grossProfit)}');
    if (d.newDebt > 0) b.writeln('Vendu à crédit : ${receiptMoney(d.newDebt)}');
    if (d.repayments > 0) b.writeln('Dettes remboursées : ${receiptMoney(d.repayments)}');
    if (d.expenses > 0) b.writeln('Dépenses : ${receiptMoney(d.expenses)}');
    for (final g in d.cashGaps) {
      b.writeln(
        g.difference == null
            ? 'Caisse de ${g.name} : pas comptée'
            : 'Caisse de ${g.name} : ${g.difference! > 0 ? '+' : '−'}${receiptMoney(g.difference!.abs())}',
      );
    }
    if (d.lowStockCount > 0) b.writeln('Stock bas : ${d.lowStock.join(', ')}');
    b.write('Clients qui vous doivent : ${receiptMoney(d.debtTotal)}');
    return b.toString();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = _ymd(DateTime.now());
    final day = date ?? today;
    final v = ref.watch(dayOverviewProvider(date));
    final shop = ref.watch(currentBusinessProvider).value?.name ?? 'Ma boutique';
    final dt = DateTime.parse(day);
    void go(int delta) {
      final next = _ymd(dt.add(Duration(days: delta)));
      context.replace(next == today ? '/day' : '/day?date=$next');
    }

    return AuroraScaffold(
      appBar: AppBar(
        title: const Text('Ma journée', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (v.value case final d?)
            IconButton(
              key: const Key('day_share'),
              tooltip: 'Envoyer sur WhatsApp',
              onPressed: () => ref.read(openUrlProvider)(
                Uri.parse('https://wa.me/?text=${Uri.encodeComponent(shareText(d, shop))}'),
              ),
              icon: const Icon(Icons.send_rounded),
            ),
        ],
      ),
      body: AsyncView(
        value: v,
        onRetry: () => ref.invalidate(dayOverviewProvider(date)),
        data: (d) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            Row(
              children: [
                IconButton(
                  key: const Key('day_prev'),
                  tooltip: 'Jour précédent',
                  onPressed: () => go(-1),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Text(
                    day == today
                        ? 'Aujourd’hui'
                        : toBeginningOfSentenceCase(DateFormat('EEEE d MMMM', appLocale).format(dt)),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                ),
                IconButton(
                  key: const Key('day_next'),
                  tooltip: 'Jour suivant',
                  onPressed: day == today ? null : () => go(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            Glass(
              radius: 22,
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Encaissé',
                    style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    money(d.cashNet),
                    key: const Key('day_cash'),
                    style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '${d.salesCount} vente${d.salesCount > 1 ? 's' : ''} · ${moneyShort(d.revenue)} vendus'
                    '${d.repayments > 0 ? ' · ${moneyShort(d.repayments)} de dettes remboursées' : ''}'
                    '${d.expenses > 0 ? ' · − ${moneyShort(d.expenses)} de dépenses' : ''}',
                    style: TextStyle(color: AppColors.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _Stat(label: 'Bénéfice', value: moneyShort(d.grossProfit), color: AppColors.green),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Stat(
                    label: 'Vendu à crédit',
                    value: moneyShort(d.newDebt),
                    color: d.newDebt > 0 ? AppColors.warnText : AppColors.muted,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Stat(label: 'On vous doit', value: moneyShort(d.debtTotal), color: AppColors.warnText),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _Section(
              title: 'Caisse',
              child: d.cashGaps.isEmpty
                  ? Text(
                      d.openCash > 0
                          ? '${d.openCash} caisse${d.openCash > 1 ? 's' : ''} encore ouverte${d.openCash > 1 ? 's' : ''}. '
                                'Pas d’écart sur les caisses fermées.'
                          : 'Pas d’écart : les caisses fermées tombent juste.',
                      style: TextStyle(color: AppColors.muted),
                    )
                  : Column(
                      children: [
                        for (final g in d.cashGaps)
                          _Line(
                            g.name,
                            g.difference == null
                                ? 'pas comptée'
                                : '${g.difference! > 0 ? '+' : '−'}${moneyShort(g.difference!.abs())}',
                            color: AppColors.danger,
                          ),
                      ],
                    ),
            ),
            if (d.top.isNotEmpty)
              _Section(
                title: 'Les plus vendus',
                child: Column(
                  children: [for (final t in d.top) _Line('${qty(t.quantity)} × ${t.name}', moneyShort(t.revenue))],
                ),
              ),
            _Section(
              title: 'Stock',
              child: d.lowStockCount == 0
                  ? Text('Rien en stock bas.', style: TextStyle(color: AppColors.muted))
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '${d.lowStockCount} article${d.lowStockCount > 1 ? 's' : ''} en stock bas : ${d.lowStock.join(', ')}'
                          '${d.lowStockCount > d.lowStock.length ? '…' : ''}',
                          style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            key: const Key('day_reorder'),
                            onPressed: () => context.push('/reorder'),
                            icon: const Icon(Icons.shopping_cart_checkout_rounded),
                            label: const Text('Voir ce qu’il faut commander'),
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const Key('day_share_button'),
              onPressed: () => ref.read(openUrlProvider)(
                Uri.parse('https://wa.me/?text=${Uri.encodeComponent(shareText(d, shop))}'),
              ),
              icon: const Icon(Icons.send_rounded),
              label: const Text('Envoyer ce résumé sur WhatsApp'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Glass(
    radius: 18,
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          style: TextStyle(color: AppColors.muted, fontSize: 12, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Glass(
      radius: 18,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 6),
          child,
        ],
      ),
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(
          value,
          style: TextStyle(fontWeight: FontWeight.w800, color: color),
        ),
      ],
    ),
  );
}
