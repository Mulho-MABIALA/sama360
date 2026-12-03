import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sama360/core/models.dart';
import 'package:sama360/features/sales/receipt.dart';

import 'helpers.dart';

void main() {
  setUpAll(loadTestFonts);

  testWidgets('retour : le client rend des articles, la dette baisse d’abord puis on lui rend l’argent', (
    tester,
  ) async {
    phoneSize(tester);
    final (_, repo) = await pumpSama(tester, location: '/sales/s2');
    await tester.scrollUntilVisible(
      find.byKey(const Key('sale_return')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('sale_return')));
    await tester.pumpAndSettle();
    expect(find.text('Le client rend des articles'), findsWidgets);
    expect(find.byKey(const Key('return_confirm')), findsOneWidget);

    // 1 beurre de karité (3 500 F, moins la remise de la vente : 3 316 F) : couvert par la dette (4 000 F)
    await tester.tap(find.byKey(const Key('return_plus_l1')));
    await tester.pumpAndSettle();
    final preview = find.byKey(const Key('return_preview'));
    expect(find.descendant(of: preview, matching: find.textContaining('Dette de Aminata Ba')), findsOneWidget);
    expect(find.text('Rien à rendre en argent'), findsOneWidget);
    expect(find.byKey(const Key('return_method_cash')), findsNothing);

    // + le savon : la dette est soldée, le reste est rendu en Wave
    await tester.tap(find.byKey(const Key('return_plus_l2')));
    await tester.pumpAndSettle();
    expect(find.text('À rendre au client'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('return_method_wave')));
    await tester.tap(find.byKey(const Key('return_method_wave')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('return_confirm')));
    await tester.tap(find.byKey(const Key('return_confirm')));
    await tester.pumpAndSettle();

    final r = repo.saleReturns.single;
    expect(r.items.map((i) => (i.saleItemId, i.quantity)), [('l1', 1.0), ('l2', 1.0)]);
    expect(r.debtReduction, 4000);
    expect(r.refund, r.amount - 4000);
    expect(r.method, PayMethod.wave);
    expect(find.byKey(const Key('sale_returns')), findsOneWidget);
    expect(find.textContaining('1 × Beurre de karité 250 g, 1 × Savon noir'), findsOneWidget);
    // L'annulation n'est plus proposée ; il reste un beurre à rendre
    expect(find.byTooltip('Annuler la vente'), findsNothing);
    expect(find.byKey(const Key('sale_return')), findsOneWidget);
  });

  test('crédit remboursé : reçu « soldé », plus de reste à payer', () {
    final paidOff = SaleDetail(
      id: 's9',
      number: 'VEN-2026-0050',
      status: 'completed',
      soldAt: DateTime(2026, 11, 10),
      subtotal: 9000,
      discount: 0,
      total: 9000,
      paid: 5000,
      due: 4000,
      outstanding: 0,
      lines: demoSale.lines,
      payments: demoSale.payments,
      customer: demoSale.customer,
    );
    expect(paidOff.creditSettled, isTrue);
    final text = receiptText(paidOff, demoBusiness);
    expect(text, isNot(contains('Reste à payer')));
    expect(text, contains('Crédit remboursé : soldé'));
    expect(demoSale.outstanding, 4000);
  });

  test('quantité restante à rendre', () {
    final s = demoSale;
    expect(s.leftToReturn(s.lines.first), 2);
    expect(s.returnable, isTrue);
    expect(demoVoidedSale.returnable, isFalse);
  });
}
