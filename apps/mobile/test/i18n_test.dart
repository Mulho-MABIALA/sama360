import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sama360/core/api/session_store.dart';
import 'package:sama360/core/format.dart';
import 'package:sama360/core/i18n.dart';
import 'package:sama360/core/providers.dart';
import 'package:sama360/features/auth/auth_controller.dart';
import 'package:sama360/l10n/en.dart';
import 'package:sama360/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

class _SignedOut extends AuthController {
  @override
  Future<AuthState> build() async => const AuthState();
}

void main() {
  setUpAll(loadTestFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => setAppLang('fr'));

  test('tr : français par défaut, anglais traduit, phrase inconnue gardée en français', () {
    expect(tr('Recevoir le code'), 'Recevoir le code');
    setAppLang('en');
    expect(tr('Recevoir le code'), 'Get the code');
    expect(tr('Envoyé {0} au {1}', ['par SMS', '+221 77']), 'Sent par SMS to +221 77');
    expect(tr('Une phrase pas encore traduite'), 'Une phrase pas encore traduite');
    setAppLang('de'); // langue inconnue : retour au français
    expect(appLang, 'fr');
  });

  test('dictionnaire anglais : mêmes {0}, {1}… que le français, aucune valeur vide', () {
    final ph = RegExp(r'\{\d\}');
    for (final MapEntry(key: fr, value: en) in enStrings.entries) {
      expect(en.trim(), isNotEmpty, reason: fr);
      expect(ph.allMatches(en).map((m) => m[0]).toSet(), ph.allMatches(fr).map((m) => m[0]).toSet(), reason: fr);
    }
  });

  test('dates et montants suivent la langue', () async {
    await initializeDateFormatting('fr');
    await initializeDateFormatting('en');
    final d = DateTime(2026, 3, 2);
    expect(longDate(d), 'lundi 2 mars');
    setAppLang('en');
    expect(longDate(d), 'Monday 2 March');
    expect(proEndLabel(DateTime.now().add(const Duration(days: 10))), contains('days left'));
  });

  testWidgets('connexion : FR · EN en haut, toute l’app passe en anglais et le choix est gardé', (tester) async {
    phoneSize(tester);
    await initializeDateFormatting('fr');
    await initializeDateFormatting('en');
    final c = ProviderContainer(
      overrides: [
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        authProvider.overrideWith(_SignedOut.new),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: c, child: const SamaApp(googleFonts: false)));
    await tester.pumpAndSettle();
    expect(find.text('Recevoir le code'), findsOneWidget);

    await tester.tap(find.byKey(const Key('lang_toggle_en')));
    await tester.pumpAndSettle();
    expect(find.text('Get the code'), findsOneWidget);
    expect(find.text('Your phone number'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getString('app.lang'), 'en');
    expect(await loadAppLang('fr'), 'en', reason: 'au prochain lancement, l’anglais reste choisi');

    await tester.tap(find.byKey(const Key('lang_toggle_fr')));
    await tester.pumpAndSettle();
    expect(find.text('Recevoir le code'), findsOneWidget);
  });

  testWidgets('Profil → Langue : choix de l’anglais, accueil et barre du bas traduits', (tester) async {
    phoneSize(tester);
    await initializeDateFormatting('en');
    await pumpSama(tester, location: '/account');
    await tester.scrollUntilVisible(find.byKey(const Key('language_row')), 300);
    expect(find.text('Français'), findsWidgets);
    await tapCentered(tester, find.byKey(const Key('language_row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lang_en')));
    await tester.pumpAndSettle();
    expect(find.text('English'), findsOneWidget);
    expect(find.text('Language'), findsOneWidget);
    expect(appLang, 'en');
  });

  testWidgets('écrans de tous les jours en anglais : rien ne déborde, rien ne casse', (tester) async {
    phoneSize(tester);
    await initializeDateFormatting('en');
    setAppLang('en');
    final (c, _) = await pumpSama(tester);
    expect(find.text('Home'), findsWidgets);
    for (final route in [
      '/pos',
      '/stock',
      '/customers',
      '/sales',
      '/account',
      '/guide',
      '/cash',
      '/notifications',
      '/reminders',
      '/settings/display',
      '/loyalty',
      '/shop',
      '/shop/settings',
      '/pro',
      '/referral',
      '/status',
      '/purchases',
      '/purchases/new',
      '/locations',
      '/team',
      '/categories',
      '/day',
      '/reorder',
      '/inventory/count',
      '/reports',
      '/deliveries',
      '/booking',
      '/booking/settings',
      '/documents',
      '/insights',
      '/invoices',
      '/invoices/new',
      '/business/settings',
      '/business/services',
      '/feedback',
    ]) {
      routerOf(c).go(route);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: route);
    }
    routerOf(c).go('/customers');
    await tester.pumpAndSettle();
    expect(find.text('Customers'), findsWidgets);
  });

  test('téléphone en anglais : l’app démarre en anglais ; sinon en français', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await loadAppLang('en'), 'en');
    SharedPreferences.setMockInitialValues({});
    expect(await loadAppLang('wo'), 'fr');
  });
}
