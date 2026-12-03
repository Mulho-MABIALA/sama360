import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'package:sama360/core/models.dart';
import 'package:sama360/features/auth/auth_controller.dart';

import 'helpers.dart';

class _NoName extends AuthController {
  @override
  Future<AuthState> build() async =>
      const AuthState(me: Me(id: 'u1', phone: '+221771234567', fullName: null, createdAt: null, businesses: []));
}

class _SignedOut extends AuthController {
  @override
  Future<AuthState> build() async => const AuthState();
}

/// Captures de l'app à plusieurs tailles d'écran (téléphone, tablette, ordinateur, télé).
/// SAMA_SCREENSHOTS=1 flutter test test/responsive_shots_test.dart --update-goldens
const sizes = {
  'tel': Size(390, 844),
  'tablette': Size(820, 1180),
  'tablette_paysage': Size(1180, 820),
  'ordi': Size(1440, 900),
  'tele': Size(1920, 1080),
};
const screens = {
  'accueil': '/',
  'caisse': '/pos',
  'stock': '/stock',
  'clients': '/customers',
  'ventes': '/sales',
  'rapports': '/reports',
  'produit': '/products/p1',
  'profil': '/account',
  'code_secret': '/pin/change',
  'nouveau_produit': '/products/new',
  'facture': '/invoices/new',
  'import': '/products/import',
  'journee': '/day',
  'commander': '/reorder',
  'inventaire': '/inventory/count',
};

void main() {
  if (Platform.environment['SAMA_SCREENSHOTS'] != '1') return;
  final only = Platform.environment['ONLY'];
  setUpAll(() async {
    await loadTestFonts();
    await initializeDateFormatting('fr');
  });
  for (final z in sizes.entries) {
    if (only != null && !only.split(',').contains('connexion')) break;
    testWidgets('connexion_${z.key}', (tester) async {
      tester.view.physicalSize = z.value;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpSama(tester, auth: _SignedOut.new, location: '/login');
      await tester.runAsync(() async {
        for (final e in find.byType(Image).evaluate()) {
          await precacheImage((e.widget as Image).image, e);
        }
      });
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/responsive/connexion_${z.key}.png'));
    });
  }
  for (final z in sizes.entries) {
    if (only != null && !only.split(',').contains('nom')) break;
    testWidgets('nom_${z.key}', (tester) async {
      tester.view.physicalSize = z.value;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpSama(tester, auth: _NoName.new, location: '/profile');
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/responsive/nom_${z.key}.png'));
    });
  }
  for (final s in screens.entries) {
    if (only != null && !only.split(',').contains(s.key)) continue;
    for (final z in sizes.entries) {
      testWidgets('${s.key}_${z.key}', (tester) async {
        tester.view.physicalSize = z.value;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await pumpSama(tester, location: s.value);
        await tester.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/responsive/${s.key}_${z.key}.png'));
      });
    }
  }
}
