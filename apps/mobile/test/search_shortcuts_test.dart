import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sama360/core/app_actions.dart';
import 'package:sama360/features/sales/cart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';
import 'team_test.dart' show CashierRepo;

void main() {
  setUpAll(loadTestFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('actions : accents et majuscules ignorés, tous les mots', () {
    final expense = appActions.firstWhere((a) => a.id == 'expense');
    expect(expense.matches('depense'), isTrue);
    expect(expense.matches('Dépense loyer'), isTrue);
    expect(expense.matches('facture'), isFalse);
    expect(fold('Équipe  Gérant'), 'equipe gerant');
  });

  testWidgets('recherche de l’accueil : actions, produits (vendre), clients, reçus', (tester) async {
    phoneSize(tester);
    final (c, _) = await pumpSama(tester, repo: FakeRepo()..cashOpen = false);
    await tester.tap(find.byKey(const Key('home_search')));
    await tester.pumpAndSettle();
    expect(find.text('Que voulez-vous faire ?'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('global_search')), 'depense');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('action_expense')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('global_search')), 'dette');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('action_debts')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('global_search')), 'fatou');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('search_customer_k1')), findsOneWidget);
    expect(find.textContaining('doit 17'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('global_search')), '42');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('search_receipt_s2')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('global_search')), 'karite');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('search_sell_p1')));
    await tester.pumpAndSettle();
    expect(c.read(cartProvider).lines.keys, ['p1']);
    expect(find.text('Nouvelle vente'), findsWidgets);
  });

  testWidgets('recherche : un vendeur ne voit pas les actions réservées au gérant', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, location: '/search', repo: CashierRepo());
    await tester.enterText(find.byKey(const Key('global_search')), 'rapports');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('action_reports')), findsNothing);
    await tester.enterText(find.byKey(const Key('global_search')), 'vendre');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('action_sell')), findsOneWidget);
  });

  testWidgets('raccourcis de l’accueil : on choisit les siens, on revient au choix par défaut', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, repo: FakeRepo()..cashOpen = false);
    expect(find.text('Factures'), findsOneWidget);
    await tester.tap(find.byKey(const Key('edit_pins')));
    await tester.pumpAndSettle();
    // On part des raccourcis actuels : on les retire tous, puis on choisit Clients et Rapports
    for (final chip in tester.widgetList<FilterChip>(find.byType(FilterChip)).where((f) => f.selected).toList()) {
      await tester.tap(find.byKey(chip.key!));
      await tester.pump();
    }
    await tester.tap(find.byKey(const Key('pin_Clients')));
    await tester.tap(find.byKey(const Key('pin_Rapports')));
    await tester.pump();
    expect(find.text('1. Clients'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pins_save')));
    await tester.pumpAndSettle();
    expect(find.text('Factures'), findsNothing);
    expect(find.text('Rapports'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getStringList('home.pins'), ['Clients', 'Rapports']);

    await tester.tap(find.byKey(const Key('edit_pins')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pins_reset')));
    await tester.pumpAndSettle();
    expect(find.text('Factures'), findsOneWidget);
  });
}
