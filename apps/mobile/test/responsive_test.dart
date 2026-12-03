import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sama360/core/offline/pending_sales.dart' show keyValueStoreProvider;
import 'package:sama360/core/responsive.dart';
import 'package:sama360/features/shell/shell.dart';

import 'helpers.dart';

void main() {
  setUpAll(loadTestFonts);

  Future<void> sized(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('téléphone : barre du bas, pas de menu de côté', (tester) async {
    await sized(tester, const Size(390, 844));
    await pumpSama(tester);
    await tester.pumpAndSettle();
    expect(find.byType(SideNav), findsNothing);
    expect(find.byType(SellButton), findsOneWidget);
  });

  testWidgets('ordinateur : le menu se réduit aux icônes et se rouvre ; le choix est gardé', (tester) async {
    await sized(tester, const Size(1440, 900));
    final (c, _) = await pumpSama(tester);
    await tester.pumpAndSettle();
    SideNav nav() => tester.widget<SideNav>(find.byType(SideNav));
    expect(nav().extended, isTrue);

    await tester.tap(find.byKey(const Key('side_nav_toggle')));
    await tester.pumpAndSettle();
    expect(nav().extended, isFalse);
    expect(find.byTooltip('Ouvrir le menu'), findsOneWidget);
    expect(c.read(keyValueStoreProvider).getString('display.sideNavOpen'), 'closed');

    // Sur tablette aussi, on peut l'ouvrir
    await sized(tester, const Size(820, 1180));
    await tester.pumpAndSettle();
    expect(nav().extended, isFalse);
    await tester.tap(find.byKey(const Key('side_nav_toggle')));
    await tester.pumpAndSettle();
    expect(nav().extended, isTrue);
    expect(find.text('Mon compte'), findsOneWidget);
  });

  testWidgets('tablette : menu de côté replié ; ordinateur : déplié avec les noms', (tester) async {
    await sized(tester, const Size(820, 1180));
    await pumpSama(tester);
    await tester.pumpAndSettle();
    expect(tester.widget<SideNav>(find.byType(SideNav)).extended, isFalse);

    await sized(tester, const Size(1440, 900));
    await tester.pumpAndSettle();
    expect(tester.widget<SideNav>(find.byType(SideNav)).extended, isTrue);
    expect(find.text('Mon compte'), findsOneWidget);

    // Le menu mène aux onglets
    await tester.tap(find.text('Stock').first);
    await tester.pumpAndSettle();
    expect(find.text('Valeur du stock'), findsOneWidget);
  });

  test('télé et grands écrans : interface agrandie, pas sur ordinateur portable', () {
    expect(UiScale.factorFor(const Size(1440, 900)), 1);
    expect(UiScale.factorFor(const Size(1920, 1080)), 1.2);
    expect(UiScale.factorFor(const Size(3840, 2160)), 2.4);
    expect(UiScale.factorFor(const Size(1920, 500)), 1); // fenêtre très basse : pas d'agrandissement
  });

  testWidgets('grand écran : contenu centré dans une largeur de lecture', (tester) async {
    await sized(tester, const Size(1440, 900));
    await tester.pumpWidget(
      const MaterialApp(
        home: ContentFrame(child: SizedBox.expand(key: Key('c'))),
      ),
    );
    expect(tester.getSize(find.byKey(const Key('c'))).width, kContentMaxWidth);
    expect(sideGutter(390), 16);
    expect(sideGutter(1440), (1440 - kContentMaxWidth) / 2);
  });
}
