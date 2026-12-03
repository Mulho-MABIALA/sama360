import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sama360/core/models.dart';
import 'package:sama360/features/team/team_screen.dart' show openUrlProvider;

import 'helpers.dart';

void main() {
  setUpAll(loadTestFonts);

  testWidgets('ma journée : l’essentiel du jour, envoyé sur WhatsApp', (tester) async {
    phoneSize(tester);
    final opened = <Uri>[];
    await pumpSama(
      tester,
      location: '/day',
      overrides: [
        openUrlProvider.overrideWithValue((u) async {
          opened.add(u);
          return true;
        }),
      ],
    );
    expect(find.text('Aujourd’hui'), findsOneWidget);
    expect(find.byKey(const Key('day_cash')), findsOneWidget);
    expect(find.textContaining('Moussa Sow'), findsOneWidget);
    expect(find.textContaining('2 articles en stock bas'), findsOneWidget);
    await tester.tap(find.byKey(const Key('day_share')));
    await tester.pump();
    final text = Uri.decodeComponent(opened.single.toString());
    expect(text, contains('Encaissé : 52'));
    expect(text, contains('Caisse de Moussa Sow : −500'));
    expect(text, contains('Stock bas : Parfum Thiouraye, Huile de coco'));
  });

  testWidgets('à commander : quantités ajustables, commande pré-remplie', (tester) async {
    phoneSize(tester);
    final (c, _) = await pumpSama(tester, location: '/stock');
    await tester.tap(find.byKey(const Key('stock_reorder')));
    await tester.pumpAndSettle();
    expect(find.textContaining('rupture dans 1 j'), findsOneWidget);
    expect(find.textContaining('sous le seuil'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reorder_minus_p6')));
    await tester.pump();
    expect(find.text('14'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reorder_order')));
    await tester.pumpAndSettle();
    expect(routerOf(c).state.matchedLocation, '/purchases/new');
    expect(find.text('Parfum Thiouraye'), findsWidgets);
  });

  testWidgets('inventaire : on compte, on voit les écarts en francs, le stock est corrigé', (tester) async {
    phoneSize(tester);
    final (c, repo) = await pumpSama(tester, location: '/inventory/count');
    await tester.pumpAndSettle();
    // Comptage à l'aveugle : la quantité attendue n'est pas affichée
    expect(find.textContaining('attendu'), findsNothing);
    await tester.enterText(find.byKey(const Key('count_p6')), '0');
    await tester.pump();
    await tester.tap(find.byKey(const Key('count_review')));
    await tester.pumpAndSettle();
    expect(find.text('1 écart sur 1 article compté'), findsOneWidget);
    expect(find.byKey(const Key('count_missing')), findsOneWidget); // 2 parfums × 3 000 F
    expect(find.textContaining(RegExp(r'Manque : 6\D000')), findsOneWidget);
    await tester.tap(find.byKey(const Key('count_save')));
    await tester.pumpAndSettle();
    expect(repo.counts.single, {'p6': 0.0});
    expect(routerOf(c).state.matchedLocation, '/inventory/counts/inv1');
    expect(find.textContaining('Manque : 4'), findsOneWidget);
  });

  test('résumé du jour : lecture du serveur', () {
    final d = DayOverview.fromJson({
      'date': '2026-12-03',
      'salesCount': 1,
      'revenue': 54000,
      'grossProfit': 10800,
      'cash': {'net': 54000, 'received': 54000, 'spent': 0, 'repayments': 0, 'expenses': 0, 'cashOnHand': 54000},
      'cashGaps': [
        {'name': 'Ibou', 'difference': null, 'autoClosed': true},
      ],
      'lowStock': {
        'count': 2,
        'names': ['Sucre', 'Huile'],
      },
      'top': [
        {'name': 'Huile', 'quantity': 36, 'revenue': 54000},
      ],
    });
    expect((d.cashNet, d.cashGaps.single.difference, d.top.single.quantity), (54000, null, 36.0));
    expect(d.lowStock, ['Sucre', 'Huile']);
  });
}
