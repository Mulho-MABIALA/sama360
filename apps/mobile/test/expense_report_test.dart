import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sama360/router.dart';

import 'package:sama360/core/models.dart';

import 'helpers.dart';

/// Une dépense ajoutée depuis l'accueil apparaît dans les rapports (ils sont rechargés).
void main() {
  setUpAll(loadTestFonts);

  testWidgets('dépense : les rapports sont rechargés', (tester) async {
    phoneSize(tester);
    final (c, repo) = await pumpSama(tester, location: '/reports');
    final before = repo.reportRequests.length;
    expect(before, greaterThan(0));

    c.read(routerProvider).go('/');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dépense').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Montant'), '2000');
    // Payée par Wave : elle ne sort pas des espèces de la caisse
    await tester.tap(find.byKey(const Key('expense_method_wave')));
    await tester.pump();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(repo.expenses.single.$2, 2000);
    expect(repo.expenseMethods.single, PayMethod.wave);

    c.read(routerProvider).go('/reports');
    await tester.pumpAndSettle();
    expect(repo.reportRequests.length, greaterThan(before));
  });

  testWidgets('dépense : même clé d’idempotence si l’envoi échoue puis est refait, nouvelle clé si le montant change', (
    tester,
  ) async {
    phoneSize(tester);
    final repo = FakeRepo()..failExpense = true;
    await pumpSama(tester, repo: repo);
    await tester.tap(find.text('Dépense').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Montant'), '2000');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle(); // réseau coupé : la fiche reste ouverte
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(repo.expenseKeys, hasLength(2));
    expect(repo.expenseKeys.first, isNotNull);
    expect(repo.expenseKeys[1], repo.expenseKeys.first);
    expect(repo.expenses.single.$2, 2000);

    // Une nouvelle dépense (nouvelle fiche) : une autre clé
    await tester.tap(find.text('Dépense').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Montant'), '2000');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(repo.expenseKeys.last, isNot(repo.expenseKeys.first));
  });
}
