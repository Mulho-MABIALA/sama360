import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';

/// Ce que le gérant a choisi de reprendre : quantité par ligne de la vente, moyen de remboursement, motif.
typedef ReturnChoice = ({Map<String, double> quantities, PayMethod method, String? reason});

/// Valeur d'une quantité rendue : prix payé par article (remises comprises) × quantité,
/// avec la remise sur toute la vente répartie au prorata (même calcul que le serveur).
int returnValue(SaleDetail s, ReceiptLine l, double q) {
  final linesTotal = s.lines.fold<int>(0, (t, x) => t + x.total);
  final ratio = linesTotal > 0 ? s.total / linesTotal : 1.0;
  return l.quantity <= 0 ? 0 : (l.total / l.quantity * q * ratio).round();
}

/// Feuille « Le client rend des articles » : quantités à reprendre, ce qui sera rendu.
Future<ReturnChoice?> showReturnSheet(BuildContext context, SaleDetail sale, Country country) =>
    showModalBottomSheet<ReturnChoice>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: ReturnSheet(sale: sale, country: country),
      ),
    );

class ReturnSheet extends StatefulWidget {
  const ReturnSheet({super.key, required this.sale, required this.country});
  final SaleDetail sale;
  final Country country;

  @override
  State<ReturnSheet> createState() => _ReturnSheetState();
}

class _ReturnSheetState extends State<ReturnSheet> {
  final _qty = <String, double>{};
  final _reason = TextEditingController();
  PayMethod _method = PayMethod.cash;

  SaleDetail get s => widget.sale;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  int get _value => s.lines.fold(0, (t, l) => t + (l.id == null ? 0 : returnValue(s, l, _qty[l.id] ?? 0)));

  /// Dette encore due sur cette vente : elle baisse d'abord.
  int get _debtLeft {
    if (s.customer == null) return 0;
    final reduced = s.returns.fold<int>(0, (t, r) => t + r.debtReduction);
    return (s.due - reduced).clamp(0, s.due);
  }

  void _set(ReceiptLine l, double q) => setState(() => _qty[l.id!] = q.clamp(0, s.leftToReturn(l)));

  @override
  Widget build(BuildContext context) {
    final value = _value;
    final debt = value.clamp(0, _debtLeft);
    final refund = value - debt;
    final methods = [PayMethod.cash, ...widget.country.mobileMoney];
    final lines = s.lines.where((l) => s.leftToReturn(l) > 0).toList();

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            const Text('Le client rend des articles', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              'Choisissez ce qu’il rapporte. Les articles reviennent en stock.',
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 12),
            for (final l in lines) _line(l),
            const SizedBox(height: 12),
            if (value > 0) ...[
              Container(
                key: const Key('return_preview'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.greenSoft, borderRadius: BorderRadius.circular(14)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (debt > 0) _row('Dette de ${s.customer?.name ?? 'client'} réduite de', money(debt)),
                    _row(refund > 0 ? 'À rendre au client' : 'Rien à rendre en argent', money(refund), strong: true),
                  ],
                ),
              ),
              if (refund > 0) ...[
                const SizedBox(height: 12),
                const Text('Rendu en', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final m in methods)
                      ChoiceChip(
                        key: Key('return_method_${m.api}'),
                        label: Text(m.label),
                        selected: _method == m,
                        onSelected: (_) => setState(() => _method = m),
                      ),
                  ],
                ),
              ],
            ],
            const SizedBox(height: 12),
            TextField(
              key: const Key('return_reason'),
              controller: _reason,
              decoration: const InputDecoration(labelText: 'Motif (facultatif)', hintText: 'Ex. taille, défaut'),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('return_confirm'),
              onPressed: value <= 0 && !_qty.values.any((q) => q > 0)
                  ? null
                  : () => Navigator.pop<ReturnChoice>(context, (
                      quantities: {
                        for (final e in _qty.entries)
                          if (e.value > 0) e.key: e.value,
                      },
                      method: _method,
                      reason: _reason.text.trim().isEmpty ? null : _reason.text.trim(),
                    )),
              icon: const Icon(Icons.assignment_return_rounded),
              label: Text(refund > 0 ? 'Valider et rendre ${money(refund)}' : 'Valider le retour'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _line(ReceiptLine l) {
    final left = s.leftToReturn(l);
    final q = _qty[l.id] ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(
                  '${qty(left)} peut être rendu · ${money(returnValue(s, l, 1))} l’unité',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            key: Key('return_minus_${l.id}'),
            onPressed: q > 0 ? () => _set(l, q - 1) : null,
            icon: const Icon(Icons.remove_circle_outline_rounded),
          ),
          SizedBox(
            width: 34,
            child: Text(
              qty(q),
              key: Key('return_qty_${l.id}'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
          IconButton(
            key: Key('return_plus_${l.id}'),
            onPressed: q < left ? () => _set(l, q + 1 > left ? left : q + 1) : null,
            icon: Icon(Icons.add_circle_rounded, color: AppColors.green),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool strong = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: TextStyle(fontWeight: strong ? FontWeight.w800 : FontWeight.w500)),
        ),
        Text(
          value,
          style: TextStyle(fontWeight: FontWeight.w800, color: strong ? AppColors.greenDark : null),
        ),
      ],
    ),
  );
}

/// Les retours déjà faits sur la vente, sous le reçu.
class SaleReturnsCard extends StatelessWidget {
  const SaleReturnsCard({super.key, required this.sale});
  final SaleDetail sale;

  @override
  Widget build(BuildContext context) {
    if (sale.returns.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('sale_returns'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.warnBg,
        border: Border.all(color: AppColors.warnLine),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            sale.returns.length == 1 ? 'Articles rendus' : 'Articles rendus (${sale.returns.length} retours)',
            style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.warnText),
          ),
          for (final r in sale.returns) ...[
            const SizedBox(height: 8),
            Text(
              r.items.map((i) => '${qty(i.quantity)} × ${i.name}').join(', '),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(
              [
                dateTime(r.createdAt),
                if (r.debtReduction > 0) 'dette −${money(r.debtReduction)}',
                if (r.refund > 0) '${money(r.refund)} rendus${r.method == null ? '' : ' (${r.method!.label})'}',
                if ((r.reason ?? '').isNotEmpty) r.reason!,
              ].join(' · '),
              style: TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
          ],
        ],
      ),
    );
  }
}
