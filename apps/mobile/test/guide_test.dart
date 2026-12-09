import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sama360/core/models.dart';
import 'package:sama360/core/providers.dart';
import 'package:sama360/features/guide/guide_content.dart';
import 'package:sama360/features/guide/welcome_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

const _seller = CurrentBusiness(
  id: 'b1',
  name: 'Awa Beauté',
  slug: 'awa-beaute',
  role: 'cashier',
  permissions: ['business:read', 'contacts:read', 'contacts:write', 'sales:read', 'sales:create'],
  modules: ['sales', 'inventory'],
);

/// Boutique tout juste créée sur ce téléphone.
class _Pending extends WelcomePending {
  @override
  bool build() => true;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('fr');
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('chaque tutoriel : une famille connue, des étapes, un identifiant unique', () {
    final families = {for (final (f, _) in guideFamilies) f};
    expect(guides.map((g) => g.id).toSet().length, guides.length);
    for (final g in guides) {
      expect(families, contains(g.family), reason: g.id);
      expect(g.steps.length, greaterThanOrEqualTo(2), reason: g.id);
      expect(g.route == null || g.route!.startsWith('/'), isTrue, reason: g.id);
    }
  });

  testWidgets('guide : familles, recherche, étapes, « Essayer maintenant »', (tester) async {
    phoneSize(tester);
    final (c, _) = await pumpSama(tester, location: '/guide');
    expect(find.text('Guide d’utilisation'), findsOneWidget);
    expect(find.text('Vos 5 premières minutes'), findsOneWidget);
    // Recherche sans accents
    await tester.enterText(find.byKey(const Key('guide_search')), 'credit');
    await tester.pumpAndSettle();
    expect(find.text('Vendre à crédit'), findsOneWidget);
    expect(find.text('Faire l’inventaire'), findsNothing);
    await tester.tap(find.byKey(const Key('guide_credit')));
    await tester.pumpAndSettle();
    expect(find.text('Touchez « Valider à crédit »'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('guide_try')), 200, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('guide_tip')), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('guide_try')));
    await tester.pumpAndSettle();
    expect(routerOf(c).state.uri.path, '/pos');
  });

  testWidgets('un vendeur ne voit pas les tutoriels de l’équipe ni de la boutique en ligne', (tester) async {
    phoneSize(tester);
    await pumpSama(
      tester,
      location: '/guide',
      overrides: [currentBusinessProvider.overrideWith((ref) async => _seller)],
    );
    await tester.scrollUntilVisible(find.byKey(const Key('guide_sale')), 300, scrollable: find.byType(Scrollable).first);
    await tester.scrollUntilVisible(find.byKey(const Key('guide_offline')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const Key('guide_team')), findsNothing);
    expect(find.byKey(const Key('guide_shop')), findsNothing);
  });

  testWidgets('nouvelle boutique : la présentation s’ouvre une fois sur l’accueil', (tester) async {
    phoneSize(tester);
    final (c, _) = await pumpSama(tester, overrides: [welcomePendingProvider.overrideWith(_Pending.new)]);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('welcome')), findsOneWidget);
    expect(find.text('Bienvenue sur XIM, Awa'), findsOneWidget);
    // Propriétaire : vente, stock, factures, boutique en ligne, suivi, puis « Tout est prêt »
    for (final title in [
      'Vendre et encaisser',
      'Votre stock, toujours à jour',
      'Factures, clients et crédits',
      'Votre boutique en ligne',
      'Suivre votre activité',
      'Tout est prêt',
    ]) {
      await tester.tap(find.byKey(const Key('welcome_next')));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
    }
    await tester.tap(find.byKey(const Key('welcome_guide')));
    await tester.pumpAndSettle();
    expect(routerOf(c).state.uri.path, '/guide');
    // Déjà vue : ne revient pas
    expect(c.read(welcomePendingProvider), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('welcome.seen.u1.b1'), isTrue);
  });

  testWidgets('compte ancien, pas de nouvelle boutique : pas de présentation', (tester) async {
    phoneSize(tester);
    await pumpSama(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('welcome')), findsNothing);
  });

  testWidgets('Profil → Guide d’utilisation', (tester) async {
    phoneSize(tester);
    final (c, _) = await pumpSama(tester, location: '/account');
    await tester.scrollUntilVisible(find.byKey(const Key('guide_row')), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guide d’utilisation'));
    await tester.pumpAndSettle();
    expect(routerOf(c).state.uri.path, '/guide');
  });
}
