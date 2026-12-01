@Tags(['screenshots'])
library;

/// Tour complet de l'app : une capture par écran (390 × 844) pour relecture.
/// SAMA_SCREENSHOTS=1 flutter test test/tour_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sama360/core/api/api_client.dart';
import 'package:sama360/core/admin_models.dart';
import 'package:sama360/core/models.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'admin_test.dart' show adminRepo;
import 'package:sama360/features/auth/auth_controller.dart';

import 'package:sama360/features/sales/cart.dart';
import 'package:sama360/core/splash_hold.dart';
import 'package:sama360/features/home/monument.dart';
import 'package:sama360/router.dart';
import 'package:sama360/features/admin/admin_widgets.dart' show adminNowProvider;
import 'helpers.dart';

Future<void> _shot(WidgetTester tester, String name) async {
  debugDisableShadows = false;
  try {
    for (final r in tester.allRenderObjects) {
      r.markNeedsPaint();
    }
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screenshots/tour/$name.png'));
  } finally {
    debugDisableShadows = true;
  }
}

const routes = <String, String>{
  '01_accueil': '/',
  '02_caisse': '/pos',
  '03_stock': '/stock',
  '04_clients': '/customers',
  '05_ventes': '/sales',
  '06_recu': '/sales/s2',
  '07_produit_nouveau': '/products/new',
  '08_produit_fiche': '/products/p1',
  '09_variantes': '/products/p1/variants',
  '10_categories': '/categories',
  '11_client_fiche': '/customers/k1',
  '12_client_nouveau': '/customers/new',
  '13_profil': '/account',
  '14_ma_boutique': '/business/settings',
  '15_comptes_paiement': '/business/pay-accounts',
  '16_entreprises': '/business',
  '17_caisse_jour': '/cash',
  '18_fin_journee': '/cash/close',
  '19_historique_caisse': '/cash/history',
  '20_notifications': '/notifications',
  '21_relances': '/reminders',
  '22_affichage': '/settings/display',
  '23_fidelite': '/loyalty',
  '24_fidelite_reglages': '/loyalty/settings',
  '25_boutique_ligne': '/shop',
  '26_boutique_reglages': '/shop/settings',
  '27_boutique_produits': '/shop/products',
  '28_commande_ligne': '/shop/orders/so1',
  '29_pro': '/pro',
  '30_parrainage': '/referral',
  '31_statut': '/status',
  '32_achats': '/purchases',
  '33_achat_nouveau': '/purchases/new',
  '34_achat_fiche': '/purchases/po1',
  '35_fournisseur': '/suppliers/sp1',
  '36_points_vente': '/locations',
  '37_transfert': '/stock/transfer',
  '38_equipe': '/team',
  '39_rapports': '/reports',
  '40_analyses': '/insights',
  '41_semaine': '/insights/week',
  '42_livraisons': '/deliveries',
  '43_livraison_nouvelle': '/deliveries/new',
  '44_livreurs': '/deliveries/couriers',
  '45_rdv': '/booking',
  '46_rdv_reglages': '/booking/settings',
  '47_rdv_nouveau': '/booking/new',
  '48_assistant': '/assistant',
  '49_documents': '/documents',
  '50_factures': '/invoices',
  '51_facture_nouvelle': '/invoices/new',
  '52_facture_fiche': '/invoices/inv7',
  '53_code_pin': '/pin/change',
  '54_suppression_compte': '/account/delete',
  '55_achat_scan': '/purchases/scan',
};

void main() {
  if (Platform.environment['SAMA_SCREENSHOTS'] != '1') return;
  setUpAll(() async {
    await loadTestFonts();
    await initializeDateFormatting('fr');
    final serif = FontLoader('serif');
    for (final f in ['DejaVuSerif.ttf', 'DejaVuSerif-Italic.ttf']) {
      serif.addFont(Future.value(ByteData.view(File('/usr/share/fonts/truetype/dejavu/$f').readAsBytesSync().buffer)));
    }
    await serif.load();
  });
  // Version gratuite : l'offre Pro, la jauge de produits, un rapport au-delà de 30 jours
  final free = {
    '56_pro_gratuit': ('/pro', null),
    '57_stock_gratuit': ('/stock', null),
    '58_rapport_bloque': ('/reports', 'history'),
  };
  for (final e in free.entries) {
    testWidgets(e.key, (tester) async {
      phoneSize(tester);
      final repo = FakeRepo()
        ..proUntil = DateTime(2026, 1, 1)
        ..extraProducts = [for (var i = 0; i < 42; i++) Product(id: 'x$i', name: 'Article $i', price: 1000, cost: 500)];
      if (e.value.$2 != null) {
        repo.reportsError = const ApiException(
          'PRO_REQUIRED',
          'Version gratuite : rapports des 30 derniers jours. Passez à Pro pour tout votre historique',
          details: {'feature': 'history'},
        );
      }
      await pumpSama(tester, location: e.value.$1, repo: repo);
      await _shot(tester, e.key);
    });
  }
  // Métiers : l'accueil d'une boutique d'habits et d'un restaurant, et l'écran des services
  final trades = {
    '59_accueil_mode': ('/', 'mode'),
    '60_accueil_restaurant': ('/', 'restaurant'),
    '61_services': ('/business/services', 'mode'),
  };
  for (final e in trades.entries) {
    testWidgets(e.key, (tester) async {
      phoneSize(tester);
      await pumpSama(tester, location: e.value.$1, repo: FakeRepo()..businessCategory = e.value.$2);
      if (e.value.$1 == '/') {
        await tester.ensureVisible(find.byIcon(Icons.apps_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.apps_rounded));
        await tester.pumpAndSettle();
      }
      await _shot(tester, e.key);
    });
  }
  // Suggestions : l'écran du commerçant, et ce que l'équipe reçoit (avec le suivi par semaine)
  testWidgets('65_nom', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, auth: _NoNameAuth.new);
    await _shot(tester, '65_nom');
  });
  // Retouches du test : création d'entreprise, « Plus », conditions
  testWidgets('69_variantes_parfum', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, location: '/products/p1/variants', repo: FakeRepo()..businessCategory = 'cosmetique');
    await _shot(tester, '69_variantes_parfum');
  });
  testWidgets('70_unites', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, location: '/products/new', repo: FakeRepo()..businessCategory = 'quincaillerie');
    await tester.tap(find.byKey(const Key('pMore')));
    await tester.pumpAndSettle();
    final unit = find.text('Vendu par');
    await tester.scrollUntilVisible(unit, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.ancestor(of: unit, matching: find.byType(InputDecorator)),
        matching: find.byType(DropdownButton<String>),
      ),
    );
    await tester.pumpAndSettle();
    await _shot(tester, '70_unites');
  });
  testWidgets('71_photos', (tester) async {
    phoneSize(tester);
    final repo = FakeRepo();
    await pumpSama(tester, location: '/products/new', repo: repo);
    await tester.enterText(find.byKey(const Key('pName')), 'Eau de parfum Oud');
    await tester.pumpAndSettle();
    await _shot(tester, '71_photos');
  });
  testWidgets('72_credit_avance', (tester) async {
    phoneSize(tester);
    final (c, _) = await pumpSama(tester, location: '/pos');
    await tester.tap(find.text('Savon noir'));
    await tester.pump();
    c.read(cartProvider.notifier).setCustomer(const Contact(id: 'k1', name: 'Aminata Ba'));
    await tester.tap(find.text('Crédit'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('advance_wave')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('deposit')), '500');
    await tester.pumpAndSettle();
    await _shot(tester, '72_credit_avance');
  });
  testWidgets('73_rapports_chiffres', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, location: '/reports');
    final more = find.byKey(const Key('report_more'));
    await tester.scrollUntilVisible(more, 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -350));
    await tester.pumpAndSettle();
    await _shot(tester, '73_rapports_chiffres');
  });
  testWidgets('77_connexion', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, auth: _SignedOut.new, location: '/login');
    // Le logo (image) se charge hors du temps simulé des tests
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await tester.pumpAndSettle();
    await _shot(tester, '77_connexion');
  });
  testWidgets('78_code_connexion', (tester) async {
    phoneSize(tester);
    final (c, _) = await pumpSama(tester, auth: _SignedOut.new, location: '/login');
    c.read(routerProvider).push(
      '/otp',
      extra: const OtpTarget(
        '+221787308706',
        channel: OtpChannel.whatsapp,
        channels: [OtpChannel.whatsapp, OtpChannel.sms, OtpChannel.call],
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 15));
    await _shot(tester, '78_code_connexion');
    await tester.pump(const Duration(seconds: 181)); // fin du compte à rebours
  });
  testWidgets('79_demarrage', (tester) async {
    phoneSize(tester);
    await pumpSama(
      tester,
      auth: _SignedOut.new,
      location: '/splash',
      overrides: [splashHoldProvider.overrideWith(_Hold.new)],
    );
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await tester.pump(const Duration(milliseconds: 300));
    await _shot(tester, '79_demarrage');
  });
  testWidgets('80_accueil_fete', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, overrides: [monumentDateProvider.overrideWithValue(DateTime(2027, 5, 16))]);
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await tester.pump(const Duration(seconds: 1));
    await _shot(tester, '80_accueil_fete');
  });
  testWidgets('74_recherche', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, location: '/search');
    await tester.enterText(find.byKey(const Key('global_search')), 'fa');
    await tester.pumpAndSettle();
    await _shot(tester, '74_recherche');
  });
  testWidgets('75_historique_ventes', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, location: '/sales');
    await tester.tap(find.byKey(const Key('period_week')));
    await tester.pumpAndSettle();
    await _shot(tester, '75_historique_ventes');
  });
  testWidgets('76_raccourcis', (tester) async {
    phoneSize(tester);
    await pumpSama(tester);
    await tester.tap(find.byKey(const Key('edit_pins')));
    await tester.pumpAndSettle();
    await _shot(tester, '76_raccourcis');
  });
  testWidgets('66_creation', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, location: '/business');
    await tester.tap(find.text('Créer une entreprise'));
    await tester.pumpAndSettle();
    await _shot(tester, '66_creation');
  });
  testWidgets('67_plus', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, repo: FakeRepo()..businessCategory = 'cosmetique');
    await tester.ensureVisible(find.byIcon(Icons.apps_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.apps_rounded));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Tous les services'), const Offset(0, -900));
    await tester.pumpAndSettle();
    await _shot(tester, '67_plus');
  });
  testWidgets('68_conditions', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, location: '/account');
    await tester.scrollUntilVisible(find.byKey(const Key('legal_row')), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const Key('legal_row')));
    await tester.pumpAndSettle();
    await _shot(tester, '68_conditions');
  });
  testWidgets('62_suggestions', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, location: '/feedback');
    await tester.enterText(
      find.byKey(const Key('fb_message')),
      'Pouvoir envoyer le reçu par SMS aux clients sans WhatsApp',
    );
    await tester.pumpAndSettle();
    await _shot(tester, '62_suggestions');
  });
  for (final name in ['63_admin_suggestions', '64_admin_semaines']) {
    testWidgets(name, (tester) async {
      phoneSize(tester);
      final repo = adminRepo()
        ..feedbackInbox.addAll([
          AdminFeedback(
            id: 'f1',
            kind: FeedbackKind.idea,
            message: 'Ajoutez le wolof, mes vendeuses lisent mal le français.',
            status: FeedbackStatus.fresh,
            createdAt: DateTime(2026, 11, 25, 10, 30),
            userPhone: '+221770000001',
            userName: 'Awa Ndiaye',
            businessId: 'b1',
            businessName: 'Awa Beauté',
            category: 'cosmetique',
            appVersion: '1.0.0',
          ),
          AdminFeedback(
            id: 'f2',
            kind: FeedbackKind.problem,
            message: 'Le reçu ne s’imprime pas sur mon imprimante Bluetooth.',
            status: FeedbackStatus.fresh,
            createdAt: DateTime(2026, 11, 24, 18, 5),
            userPhone: '+221770000002',
            businessName: 'Quincaillerie Touba',
            category: 'quincaillerie',
          ),
        ]);
      await pumpAdmin(tester, repo: repo, location: name.contains('suggestions') ? '/admin/feedback' : '/admin');
      if (name.contains('semaines')) {
        await tester.scrollUntilVisible(
          find.byKey(const Key('admin_weeks')),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
      }
      await _shot(tester, name);
    });
  }
  // Tableau de bord du back office au démarrage de XIM : peu de boutiques, pas encore de paiement
  AdminOverview earlyOverview() {
    final today = DateTime(2026, 11, 30);
    List<Map<String, dynamic>> series(int Function(int) f) => [
      for (var i = 29; i >= 0; i--)
        {'date': today.subtract(Duration(days: i)).toIso8601String().substring(0, 10), 'value': f(i)},
    ];
    const signups = [0, 0, 0, 0, 1, 2, 5, 0];
    const sold = [0, 0, 0, 0, 1, 1, 1, 0];
    return AdminOverview.fromJson({
      'days': 30,
      'businesses': {'total': 8, 'new': 8, 'newPrevious': 0, 'active7': 2, 'everSold': 3, 'suspended': 0, 'deleted': 0},
      'users': 9,
      'plans': {'trial': 8, 'active': 0, 'expired': 0, 'free': 0},
      'trialsEnding': [
        {'id': 'b5', 'name': 'Diop Cosmétiques', 'ownerPhone': '+221771112233', 'daysLeft': 4},
      ],
      'funnel': {'signedUp': 8, 'addedProducts': 5, 'firstSale': 3, 'sellingNow': 2, 'paid': 0},
      'toReach': {
        'total': 4,
        'items': [
          {'id': 'b6', 'name': 'Chez Fatou', 'ownerName': 'Fatou Sow', 'ownerPhone': '+221772223344', 'plan': 'trial', 'reason': 'no_product', 'days': 3},
          {'id': 'b7', 'name': 'Boulangerie Touba', 'ownerName': 'Modou', 'ownerPhone': '+221773334455', 'plan': 'trial', 'reason': 'no_sale', 'days': 6},
          {'id': 'b8', 'name': 'Mode Abidjan', 'ownerName': 'Awa Koné', 'ownerPhone': '+2250707123456', 'plan': 'trial', 'reason': 'no_product', 'days': 9},
          {'id': 'b5', 'name': 'Diop Cosmétiques', 'ownerName': 'Aïssa Diop', 'ownerPhone': '+221771112233', 'plan': 'trial', 'reason': 'idle', 'days': 8},
        ],
      },
      'weeks': [
        for (var i = 0; i < 8; i++)
          {
            'week': DateTime.utc(2026, 10, 12).add(Duration(days: 7 * i)).toIso8601String().substring(0, 10),
            'signups': signups[i],
            'sold': sold[i],
            'paid': 0,
            'stopped': 0,
            'trialsLost': 0,
          },
      ],
      'revenue': {'period': 0, 'previous': 0, 'allTime': 0, 'mrr': 0, 'online': 0, 'manual': 0, 'payments': 0},
      'pendingPayments': 0,
      'merchantsGmv30': 134950,
      'merchantsSales30': 22,
      'signupsByDay': series((i) => const {1: 1, 3: 2, 7: 2, 8: 1, 12: 1, 18: 1}[i] ?? 0),
      'revenueByDay': series((_) => 0),
      'countries': [
        {'code': 'SN', 'name': 'Sénégal', 'count': 6},
        {'code': 'CI', 'name': 'Côte d’Ivoire', 'count': 1},
        {'code': 'CG', 'name': 'Congo', 'count': 1},
      ],
      'topBusinesses': [
        {'id': 'b1', 'name': 'XIM', 'country': 'CG', 'revenue30': 96500, 'sales30': 15},
        {'id': 'b5', 'name': 'Diop Cosmétiques', 'country': 'SN', 'revenue30': 31450, 'sales30': 5},
        {'id': 'b9', 'name': 'Épicerie Ndiaye', 'country': 'SN', 'revenue30': 7000, 'sales30': 2},
      ],
      'latest': [
        {'id': 'b6', 'name': 'Chez Fatou', 'country': 'SN', 'ownerName': 'Fatou', 'createdAt': '2026-11-27T10:00:00Z', 'plan': 'trial'},
        {'id': 'b7', 'name': 'Boulangerie Touba', 'country': 'SN', 'ownerName': 'Modou', 'createdAt': '2026-11-24T10:00:00Z', 'plan': 'trial'},
        {'id': 'b8', 'name': 'Mode Abidjan', 'country': 'CI', 'ownerName': 'Awa', 'createdAt': '2026-11-21T10:00:00Z', 'plan': 'trial'},
      ],
    });
  }

  for (final (name, path) in [
    ('86_admin_activite', '/admin/activity'),
    ('87_admin_comptes', '/admin/users'),
    ('88_admin_systeme', '/admin/system'),
    ('89_admin_menu_reduit', '/admin'),
    ('90_admin_finances', '/admin/finances'),
    ('91_admin_annonces', '/admin/announcements'),
    ('92_admin_commandes', '/admin/orders'),
    ('93_admin_equipe', '/admin/team'),
    ('94_admin_commercants', '/admin/merchants'),
  ]) {
    testWidgets(name, (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpAdmin(
        tester,
        repo: adminRepo()..overview = earlyOverview(),
        location: path,
        overrides: [adminNowProvider.overrideWithValue(() => DateTime(2026, 12, 1, 0, 5))],
      );
      if (name.contains('reduit')) {
        await tester.tap(find.byKey(const Key('admin_sidebar_toggle')));
        await tester.pumpAndSettle();
      }
      await _shot(tester, name);
    });
  }

  for (final name in ['81_admin_bureau', '82_admin_bureau_bas', '83_admin_telephone', '84_admin_telephone_bas', '85_admin_bureau_pied']) {
    testWidgets(name, (tester) async {
      if (name.contains('telephone')) {
        phoneSize(tester);
      } else {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
      }
      final repo = adminRepo()..overview = earlyOverview();
      await pumpAdmin(tester, repo: repo);
      if (name.endsWith('_pied')) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -5000));
        await tester.pumpAndSettle();
      }
      if (name.endsWith('_bas')) {
        await tester.drag(find.byType(Scrollable).first, Offset(0, name.contains('telephone') ? -900 : -620));
        await tester.pumpAndSettle();
      }
      await _shot(tester, name);
    });
  }
  for (final e in routes.entries) {
    testWidgets(e.key, (tester) async {
      phoneSize(tester);
      await pumpSama(tester, location: e.value);
      await _shot(tester, e.key);
    });
  }
}

class _NoNameAuth extends AuthController {
  @override
  Future<AuthState> build() async => const AuthState(
    me: Me(id: 'u1', phone: '+221771234567', fullName: null, createdAt: null, businesses: []),
  );
}

class _SignedOut extends AuthController {
  @override
  Future<AuthState> build() async => const AuthState();
}

class _Hold extends SplashHold {
  @override
  bool build() => true;
}
