import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'cart.dart';
import '../../core/i18n.dart';

/// Choix fait dans la feuille du prix : un nouveau prix (null = prix normal), ou passer à une remise en %.
typedef LinePriceChoice = ({int? price, bool percent});

/// « Prix de vente » d'un article pour cette vente seulement (le prix de la fiche ne change pas).
/// [manager] : propriétaire ou gérant (remise possible, pas d'alerte) ; sinon le gérant est averti.
Future<LinePriceChoice?> pickLinePrice(BuildContext context, CartLine line, {bool manager = true}) =>
    showModalBottomSheet<LinePriceChoice>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PriceSheet(line: line, manager: manager),
    );

class _PriceSheet extends StatefulWidget {
  const _PriceSheet({required this.line, required this.manager});
  final CartLine line;
  final bool manager;

  @override
  State<_PriceSheet> createState() => _PriceSheetState();
}

class _PriceSheetState extends State<_PriceSheet> {
  CartLine get l => widget.line;
  late final _ctrl = TextEditingController(text: '${l.customPrice ?? l.catalogPrice}')
    ..selection = TextSelection(baseOffset: 0, extentOffset: '${l.customPrice ?? l.catalogPrice}'.length);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  int? get _price => int.tryParse(_ctrl.text.replaceAll(RegExp(r'\s'), ''));

  @override
  Widget build(BuildContext context) {
    final p = _price;
    final ok = p != null && p > 0;
    final extras = l.unitPrice - (l.customPrice ?? l.catalogPrice);
    final total = ok ? ((p + extras) * l.quantity).round() : 0;
    final diff = ok ? p - l.catalogPrice : 0;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('Prix de « {0} »', [l.product.name]),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            Text(
              tr('Pour cette vente seulement. Prix normal : {0}', [moneyShort(l.catalogPrice)]) +
                  (extras > 0 ? tr(' (suppléments en plus)') : ''),
              style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('line_price_value'),
              controller: _ctrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
              textAlign: TextAlign.center,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: tr('Prix de vente (l’unité)'),
                suffixText: 'F',
                errorText: _ctrl.text.isNotEmpty && !ok ? tr('Indiquez un prix') : null,
              ),
            ),
            const SizedBox(height: 10),
            if (ok)
              Text(
                tr('{0} × {1} = {2}', [qty(l.quantity), moneyShort(p + extras), moneyShort(total)]) +
                    (diff < 0
                        ? tr('  ·  {0} de moins l’unité', [moneyShort(-diff)])
                        : diff > 0
                        ? tr('  ·  {0} de plus l’unité', [moneyShort(diff)])
                        : ''),
                key: const Key('line_price_preview'),
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.green),
              ),
            // Sous le prix d'achat : vente à perte
            if (ok && l.product.cost > 0 && p < l.product.cost) ...[
              const SizedBox(height: 10),
              Container(
                key: const Key('line_price_loss'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  tr(
                    'Attention : en dessous du prix d’achat ({0}). '
                    'Vous perdez {1} par unité.',
                    [moneyShort(l.product.cost), moneyShort(l.product.cost - p)],
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700, fontSize: 12.5),
                ),
              ),
            ],
            if (!widget.manager && ok && p != l.catalogPrice) ...[
              const SizedBox(height: 10),
              Row(
                key: const Key('line_price_alert'),
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.notifications_active_outlined, size: 16, color: AppColors.warnText),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      tr('Le propriétaire sera prévenu de ce changement de prix.'),
                      style: TextStyle(color: AppColors.warnText, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: const Key('line_price_apply'),
                style: accentButtonStyle(),
                onPressed: ok ? () => Navigator.pop<LinePriceChoice>(context, (price: p, percent: false)) : null,
                child: Text(ok ? tr('Vendre à {0} l’unité', [moneyShort(p)]) : tr('Indiquez le prix')),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                if (l.customPrice != null)
                  Expanded(
                    child: TextButton(
                      key: const Key('line_price_reset'),
                      onPressed: () => Navigator.pop<LinePriceChoice>(context, (price: null, percent: false)),
                      child: Text(tr('Prix normal')),
                    ),
                  ),
                if (widget.manager)
                  Expanded(
                    child: TextButton.icon(
                      key: const Key('line_price_percent'),
                      onPressed: () => Navigator.pop<LinePriceChoice>(context, (price: null, percent: true)),
                      icon: const Icon(Icons.percent_rounded, size: 18),
                      label: Text(tr('Remise en %')),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
