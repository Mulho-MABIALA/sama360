import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sama360/features/catalog/barcode_scanner.dart' show barcodeScannerProvider;
import 'package:sama360/features/catalog/import_screen.dart';
import 'package:sama360/features/catalog/product_photo.dart' show PickedPhoto;

import 'helpers.dart';

void main() {
  setUpAll(loadTestFonts);

  testWidgets('import Excel : modèle, aperçu avec les lignes à corriger, puis import', (tester) async {
    phoneSize(tester);
    final saved = <List<int>>[];
    final (c, repo) = await pumpSama(
      tester,
      location: '/stock',
      overrides: [
        importFilePickerProvider.overrideWithValue(() async => const PickedPhoto([1, 2], 'articles.xlsx')),
        importSaveTemplateProvider.overrideWithValue((b) async => saved.add(b)),
      ],
    );
    await tester.tap(find.byKey(const Key('stock_import')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('import_template')));
    await tester.pumpAndSettle();
    expect(saved.single, [1, 2, 3]);

    await tester.tap(find.byKey(const Key('import_pick')));
    await tester.pumpAndSettle();
    expect(repo.imports, [('articles.xlsx', true)]);
    expect(find.text('3 articles prêts · 1 ligne à corriger'), findsOneWidget);
    expect(find.textContaining('Ligne 7 (Sans prix) : Prix de vente manquant'), findsOneWidget);
    expect(find.textContaining('nouvelles catégories : Alimentation'), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const Key('import_confirm')), 200, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(find.text('Importer 3 articles'), findsOneWidget);
    await tester.tap(find.byKey(const Key('import_confirm')));
    await tester.pumpAndSettle();
    expect(repo.imports.last, ('articles.xlsx', false));
    expect(routerOf(c).state.matchedLocation, '/stock');
  });

  testWidgets('saisie en rafale : « Ajouter et suivant » vide la fiche et garde la catégorie', (tester) async {
    phoneSize(tester);
    var scans = 0;
    final (c, repo) = await pumpSama(
      tester,
      location: '/stock',
      overrides: [barcodeScannerProvider.overrideWithValue((_) async => '600${++scans}000000000')],
    );
    await tester.tap(find.text('Nouveau produit'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pImportHint')), findsOneWidget);

    Future<void> fill(String name, String price) async {
      await tester.enterText(find.byKey(const Key('pName')), name);
      await tester.enterText(find.byKey(const Key('pPrice')), price);
      await tester.enterText(find.byKey(const Key('pQty')), '12');
      await tester.enterText(find.byKey(const Key('pCost')), '300');
      await tester.pump();
    }

    await tester.tap(find.byKey(const Key('pCat_c1')));
    await fill('Savon Lux', '500');
    await tester.tap(find.byKey(const Key('product_save_next')));
    await tester.pumpAndSettle();
    expect(repo.createdProducts, ['Savon Lux']);
    expect(find.text('1 article ajouté. Le suivant :'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('pName'))).controller!.text, isEmpty);

    // Catégorie gardée ; Entrée sur le prix d'achat ajoute et passe au suivant
    await fill('Savon Palmolive', '600');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(repo.createdProducts, ['Savon Lux', 'Savon Palmolive']);
    expect(repo.savedDrafts.last.$2.categoryId, 'c1');
    expect(find.text('2 articles ajoutés. Le suivant :'), findsOneWidget);
    expect(routerOf(c).state.matchedLocation, '/products/new');
  });
}
