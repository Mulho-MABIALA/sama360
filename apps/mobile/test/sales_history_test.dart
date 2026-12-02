import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sama360/core/models.dart';

import 'helpers.dart';

void main() {
  setUpAll(loadTestFonts);

  testWidgets('historique : aujourd’hui, hier, 7 jours regroupés par jour, voir plus', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, location: '/sales');
    expect(find.text('Historique des ventes'), findsOneWidget);
    expect(find.textContaining('VEN-2026-0042'), findsOneWidget);

    await tester.tap(find.byKey(const Key('period_yesterday')));
    await tester.pumpAndSettle();
    expect(find.text('Aucune vente sur cette période.'), findsOneWidget);

    final list = find.descendant(of: find.byType(RefreshIndicator), matching: find.byType(Scrollable)).first;
    await tester.tap(find.byKey(const Key('period_week')));
    await tester.pumpAndSettle();
    expect(find.text('Lundi 16 novembre'), findsOneWidget);
    expect(find.textContaining('VEN-2026-0007'), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const Key('history_more')), 200, scrollable: list);
    await tester.tap(find.byKey(const Key('history_more')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('VEN-2026-0007'), 200, scrollable: list);
    expect(find.text('Jeudi 12 novembre'), findsOneWidget);
    expect(find.byKey(const Key('history_more')), findsNothing);
  });

  testWidgets('ventes du jour : les dettes remboursées s’affichent aussi', (tester) async {
    phoneSize(tester);
    final repo = FakeRepo()
      ..repaymentsList = [
        Repayment(
          id: 'r1',
          customerId: 'k1',
          customerName: 'Aminata Ba',
          amount: 2000,
          method: 'wave',
          occurredAt: DateTime.now(),
          cashierName: 'Awa Diallo',
        ),
      ];
    await pumpSama(tester, location: '/sales', repo: repo);
    final section = find.byKey(const Key('history_repayments'));
    expect(section, findsOneWidget);
    expect(find.descendant(of: section, matching: find.text('Dettes remboursées (1)')), findsOneWidget);
    expect(find.descendant(of: section, matching: find.text('Aminata Ba')), findsOneWidget);
    expect(find.descendant(of: section, matching: find.textContaining(RegExp(r'^\+2.000 F$'))), findsWidgets);
  });
}
