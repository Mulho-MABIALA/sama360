import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sama360/admin_main.dart';
import 'package:sama360/core/admin_models.dart';
import 'package:sama360/features/auth/auth_controller.dart';
import 'package:sama360/core/models.dart';
import 'package:sama360/features/admin/admin_widgets.dart';
import 'package:sama360/features/team/team_screen.dart' show openUrlProvider;
import 'helpers.dart';

AdminBusinessDetail detailOf(
  AdminBusiness b, {
  String? suspendedReason,
  String status = 'active',
  String? supportUntil,
  String? agent,
}) => AdminBusinessDetail.fromJson({
  'supportUntil': supportUntil,
  'agent': agent,
  'id': b.id,
  'name': b.name,
  'slug': b.slug,
  'country': b.country.code,
  'createdAt': '2026-10-02T09:00:00Z',
  'status': status,
  'owner': {'id': 'u', 'name': b.ownerName, 'phone': b.ownerPhone},
  'plan': {'state': b.plan.name, 'endsAt': '2026-12-20T00:00:00Z', 'daysLeft': 27},
  'everPaid': b.everPaid,
  'stats': {
    'sales30': b.sales30,
    'revenue30': b.revenue30,
    'sales7': b.sales7,
    'lastSaleAt': b.lastSaleAt?.toUtc().toIso8601String(),
    'products': 35,
    'customers': 18,
  },
  'currency': 'XOF',
  'suspendedReason': suspendedReason,
  'referralCode': 'AWA7K2',
  'referrals': [
    {'id': 'b2', 'name': 'Chez Maman Mav', 'createdAt': '2026-11-01T09:00:00Z'},
  ],
  'members': [
    {'name': b.ownerName, 'phone': b.ownerPhone, 'role': 'Propriétaire', 'roleKey': 'owner'},
    {'name': 'Fatou', 'phone': '+221770000002', 'role': 'Caissier', 'roleKey': 'cashier'},
  ],
  'locations': [
    {'name': 'Boutique principale', 'main': true},
    {'name': 'Dépôt Pikine', 'main': false},
  ],
  'payments': [
    {
      'id': 'p1',
      'source': 'online',
      'businessId': b.id,
      'businessName': b.name,
      'cycle': 'monthly',
      'amount': 5000,
      'method': 'chariow',
      'status': 'paid',
      'createdAt': '2026-11-02T09:00:00Z',
      'settledAt': '2026-11-02T09:01:00Z',
    },
  ],
  'actions': [
    {
      'action': 'gift',
      'details': {'days': 15, 'reason': 'Panne réseau'},
      'at': '2026-11-10T12:00:00Z',
      'by': 'Mulho',
    },
  ],
});

FakeRepo adminRepo() {
  final awa = fakeAdminBusiness('b1', 'Boutique Awa', plan: 'active', revenue30: 2450000);
  final mav = fakeAdminBusiness('b2', 'Chez Maman Mav', country: 'CG', phone: '+242061234567');
  final kone = fakeAdminBusiness('b3', 'Koné Market', country: 'CI', plan: 'expired', revenue30: 1810000);
  return FakeRepo()
    ..platformAdmin = true
    ..adminBusinessList.addAll([awa, mav, kone])
    ..adminDetails.addAll({'b1': detailOf(awa), 'b2': detailOf(mav), 'b3': detailOf(kone)})
    ..adminPaymentList.addAll([
      AdminPayment.fromJson({
        'id': 'p1',
        'source': 'online',
        'businessId': 'b1',
        'businessName': 'Boutique Awa',
        'cycle': 'yearly',
        'amount': 50000,
        'method': 'chariow',
        'status': 'paid',
        'createdAt': '2026-11-20T09:00:00Z',
      }),
      AdminPayment.fromJson({
        'id': 'p2',
        'source': 'manual',
        'businessId': 'b3',
        'businessName': 'Koné Market',
        'cycle': 'monthly',
        'amount': 5000,
        'method': 'mtn_momo',
        'reference': 'MP2611',
        'status': 'rejected',
        'note': 'Référence introuvable',
        'createdAt': '2026-11-19T09:00:00Z',
      }),
    ]);
}

PaymentRequest req(String id, String name, Country c) => PaymentRequest(
  id: id,
  cycle: 'monthly',
  amount: 5000,
  method: PayMethod.wave,
  reference: 'TX-$id',
  status: 'pending',
  createdAt: DateTime(2026, 11, 18, 9),
  payerPhone: '+2250707123456',
  businessName: name,
  businessCountry: c,
  businessCity: 'Abidjan',
);

void desktopSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('fr');
  });

  testWidgets('back office : tableau de bord, puis paiements à valider et refuser', (tester) async {
    phoneSize(tester);
    final repo = adminRepo()
      ..adminQueue.addAll([req('a', 'Koné Market', Country.ci), req('b', 'Chez Maman Mav', Country.cg)]);
    await pumpAdmin(tester, repo: repo);

    // Tableau de bord
    expect(find.text('Tableau de bord'), findsWidgets);
    expect(find.byKey(const Key('admin_revenue')), findsOneWidget);
    expect(find.textContaining('185'), findsWidgets);
    expect(find.text('128'), findsWidgets); // boutiques
    expect(find.byKey(const Key('admin_pending_banner')), findsOneWidget);
    // Semaine par semaine : la plus récente en premier
    await tester.scrollUntilVisible(
      find.byKey(const Key('admin_weeks')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Cette sem.'), findsOneWidget);
    expect(find.textContaining('108 inscrits, 76 vendent (70 %)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('admin_days_7')),
      -300,
      scrollable: find.byType(Scrollable).first,
    );

    // Autre période : le tableau de bord est rechargé
    await tester.ensureVisible(find.byKey(const Key('admin_days_7')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('admin_days_7')));
    await tester.pumpAndSettle();
    expect(find.text('Encaissé par XIM · 7 jours'), findsOneWidget);

    // Paiements à vérifier
    await tester.tap(find.byKey(const Key('admin_tab_payments')));
    await tester.pumpAndSettle();
    expect(find.text('Koné Market'), findsOneWidget);
    expect(find.textContaining('depuis +225 07 07 12 34 56'), findsWidgets);

    await tester.tap(find.byKey(const Key('approve_a')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Valider').last);
    await tester.pumpAndSettle();
    expect(repo.adminOps.single, ('approve', 'a', null));
    expect(find.text('Koné Market'), findsNothing);

    await tester.tap(find.byKey(const Key('reject_b')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('reject_note')), 'Référence introuvable');
    await tester.tap(find.text('Refuser').last);
    await tester.pumpAndSettle();
    expect(repo.adminOps.last, ('reject', 'b', 'Référence introuvable'));
    expect(find.text('Tout est à jour'), findsOneWidget);

    // Historique : en ligne et par transfert
    await tester.tap(find.byKey(const Key('pay_tab_history')));
    await tester.pumpAndSettle();
    expect(find.text('Boutique Awa'), findsOneWidget);
    expect(find.textContaining('Référence introuvable'), findsOneWidget);
    await tester.tap(find.text('Payés'));
    await tester.pumpAndSettle();
    expect(find.text('Koné Market'), findsNothing);
    expect(find.text('Encaissé : 50 000 F'.replaceAll(' ', ' ')), findsNothing); // séparateur fin selon la locale
    expect(find.textContaining('Encaissé'), findsOneWidget);
  });

  testWidgets('commerçants : recherche, filtres, fiche, offrir du Pro, suspendre', (tester) async {
    phoneSize(tester);
    final repo = adminRepo();
    await pumpAdmin(tester, location: '/admin/merchants', repo: repo);
    expect(find.text('Boutique Awa'), findsOneWidget);
    expect(find.text('Chez Maman Mav'), findsOneWidget);
    expect(find.text('3 boutiques'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('admin_search')), 'kon');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Koné Market'), findsOneWidget);
    expect(find.text('Boutique Awa'), findsNothing);
    expect(repo.adminQueries.last.search, 'kon');

    await tester.tap(find.byTooltip('Effacer'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('admin_plan_active')));
    await tester.pumpAndSettle();
    expect(repo.adminQueries.last.plan, AdminPlan.active);
    expect(find.text('Boutique Awa'), findsOneWidget);
    expect(find.text('Chez Maman Mav'), findsNothing);

    // Fiche
    await tester.tap(find.byKey(const Key('admin_biz_b1')));
    await tester.pumpAndSettle();
    expect(find.text('Boutique Awa'), findsWidgets);
    expect(find.text('Offrir des jours de Pro'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Dépôt Pikine'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('15 jour(s) de Pro offert(s)'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const Key('admin_gift')),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('admin_gift')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gift_90')));
    await tester.enterText(find.byKey(const Key('gift_reason')), 'Merci pour votre fidélité');
    await tester.tap(find.text('Offrir'));
    await tester.pumpAndSettle();
    expect(repo.adminOps.last, ('gift:90', 'b1', 'Merci pour votre fidélité'));

    await tester.tap(find.byKey(const Key('admin_suspend')));
    await tester.pumpAndSettle();
    // Raison obligatoire
    final confirm = find.widgetWithText(FilledButton, 'Suspendre');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('suspend_reason')), 'Fraude signalée');
    await tester.pump();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(repo.adminOps.last, ('suspend', 'b1', 'Fraude signalée'));
  });

  testWidgets('grand écran : menu latéral et tableau des commerçants', (tester) async {
    desktopSize(tester);
    final repo = adminRepo();
    final opened = <Uri>[];
    await pumpAdmin(
      tester,
      repo: repo,
      overrides: [
        openUrlProvider.overrideWithValue((u) async {
          opened.add(u);
          return true;
        }),
      ],
    );
    expect(find.text('BACK OFFICE'), findsOneWidget);
    expect(find.byKey(const Key('admin_side_merchants')), findsOneWidget);
    expect(find.byKey(const Key('admin_tab_merchants')), findsNothing);
    expect(find.text('Boutiques les plus actives'), findsOneWidget);
    expect(find.text('Essais qui se terminent'), findsOneWidget);
    // Parcours : la plus grosse perte est signalée
    expect(find.byKey(const Key('admin_funnel')), findsOneWidget);
    expect(find.textContaining('Plus grosse perte : 38 boutiques'), findsOneWidget);
    // À relancer : message WhatsApp adapté à la situation
    expect(find.text('À relancer'), findsOneWidget);
    expect(find.text('Aucun produit ajouté · inscrite il y a 3 j'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('nudge_wa_b4')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nudge_wa_b4')));
    await tester.pumpAndSettle();
    expect(opened.last.toString(), contains('wa.me/221770000004'));
    expect(Uri.decodeComponent(opened.last.toString()), contains('première vente'));

    await tester.tap(find.byKey(const Key('admin_side_merchants')));
    await tester.pumpAndSettle();
    expect(find.text('Dernière vente'), findsOneWidget); // en-tête du tableau
    expect(find.text('Koné Market'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('réservé à l’équipe XIM', (tester) async {
    phoneSize(tester);
    await pumpAdmin(tester, repo: FakeRepo()..platformAdmin = false);
    expect(find.text('Réservé à l’équipe XIM'), findsOneWidget);
  });

  test('libellés de durée et montants courts', () {
    final now = DateTime(2026, 11, 23, 15);
    expect(sinceLabel(null, now: now), 'jamais');
    expect(sinceLabel(DateTime(2026, 11, 23, 8), now: now), 'aujourd’hui');
    expect(sinceLabel(DateTime(2026, 11, 22, 23), now: now), 'hier');
    expect(sinceLabel(DateTime(2026, 11, 13), now: now), 'il y a 10 j');
    expect(sinceLabel(DateTime(2026, 8, 1), now: now), 'il y a 3 mois');
    expect(compactMoney(2450000), '2,5 M F');
    expect(compactMoney(48500000), '49 M F');
    expect(compactMoney(185000), '185 k F');
    expect(AdminOverview.change(21, 14), 50);
    expect(AdminOverview.change(3, 0), isNull);
  });

  testWidgets('supervision : activité filtrée, comptes suspendus, santé du système, menu « Plus » sur téléphone', (
    tester,
  ) async {
    desktopSize(tester);
    final repo = adminRepo();
    final (c, _) = await pumpAdmin(tester, repo: repo, location: '/admin/activity');
    // Menu latéral : groupes et nouvelles rubriques
    expect(find.text('GESTION'), findsOneWidget);
    expect(find.byKey(const Key('admin_side_system')), findsOneWidget);
    // Menu réductible : icônes seules, puis de nouveau agrandi
    await tester.tap(find.byKey(const Key('admin_sidebar_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('GESTION'), findsNothing);
    expect(find.byKey(const Key('admin_side_users')), findsOneWidget);
    await tester.tap(find.byKey(const Key('admin_sidebar_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('GESTION'), findsOneWidget);
    expect(find.textContaining('Nouvelle boutique', findRichText: true), findsOneWidget);
    expect(
      find.text('Aujourd’hui').evaluate().isNotEmpty || find.textContaining('novembre').evaluate().isNotEmpty,
      isTrue,
    );
    await tester.tap(find.byKey(const Key('act_payment')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nouvelle boutique', findRichText: true), findsNothing);
    expect(find.textContaining('Paiement par transfert', findRichText: true), findsOneWidget);

    // Comptes : suspendre avec une raison
    c.read(adminRouterProvider).go('/admin/users');
    await tester.pumpAndSettle();
    expect(find.text('Fatou Sow'), findsOneWidget);
    expect(find.text('Suspendu'), findsOneWidget); // Awa Koné
    await tester.tap(find.byKey(const Key('user_toggle_u1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('user_suspend_reason')), 'Fraude signalée');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suspendre').last);
    await tester.pumpAndSettle();
    expect(repo.suspendedUsers['u1'], 'Fraude signalée');
    await tester.tap(find.byKey(const Key('users_suspended')));
    await tester.pumpAndSettle();
    expect(find.text('Modou Fall'), findsNothing);

    // Système
    c.read(adminRouterProvider).go('/admin/system');
    await tester.pumpAndSettle();
    expect(find.text('Version déployée'), findsOneWidget);
    expect(find.text('909257e'), findsOneWidget);
    expect(find.byKey(const Key('sys_otp_warning')), findsOneWidget); // 5 codes utilisés sur 14
  });

  testWidgets('finances, annonces, commandes en ligne, équipe et exports', (tester) async {
    desktopSize(tester);
    final repo = adminRepo();
    final saved = <String>[];
    final (c, _) = await pumpAdmin(
      tester,
      repo: repo,
      location: '/admin/finances',
      overrides: [adminSaveFileProvider.overrideWithValue((bytes, name) async => saved.add(name))],
    );
    // Finances : bénéfice du mois, ajout d'une dépense
    expect(find.text('Revenu mensuel récurrent'), findsOneWidget);
    expect(find.textContaining('Bénéfice de'), findsOneWidget);
    expect(find.text('Render (serveur)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('expense_add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('expense_label')), 'SMS Orange');
    await tester.enterText(find.byKey(const Key('expense_amount')), '7 500');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(repo.expensesList.first.label, 'SMS Orange');
    expect(repo.expensesList.first.amount, 7500);

    // Annonce au Sénégal
    c.read(adminRouterProvider).go('/admin/announcements');
    await tester.pumpAndSettle();
    expect(find.text('Maintenance dimanche'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('ann_title')), 'Nouveau : QR code');
    await tester.enterText(find.byKey(const Key('ann_body')), 'Vos reçus montrent votre boutique en ligne.');
    await tester.tap(find.byKey(const Key('ann_SN')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ann_send')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ann_send')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Envoyer').last);
    await tester.pumpAndSettle();
    expect(repo.announced.single, ('Nouveau : QR code', 'Vos reçus montrent votre boutique en ligne.', 'SN'));

    // Commandes en ligne de toutes les boutiques
    c.read(adminRouterProvider).go('/admin/orders');
    await tester.pumpAndSettle();
    expect(find.text('CMD-0012 · Aminata'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('orders_cancelled')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('orders_cancelled')));
    await tester.pumpAndSettle();
    expect(find.text('CMD-0012 · Aminata'), findsNothing);
    expect(find.text('CMD-0010 · Khady'), findsOneWidget);

    // Équipe : les numéros fixés dans Render ne se retirent pas
    c.read(adminRouterProvider).go('/admin/team');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('team_remove_+221771234567')), findsNothing);
    await tester.tap(find.byKey(const Key('team_remove_+221776665544')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retirer'));
    await tester.pumpAndSettle();
    expect(repo.xteam.map((m) => m.phone), isNot(contains('+221776665544')));
    await tester.enterText(find.byKey(const Key('team_phone')), '+221 70 111 22 33');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('team_add')));
    await tester.pumpAndSettle();
    expect(repo.xteam.last.phone, '+221 70 111 22 33');

    // Export Excel des commerçants
    c.read(adminRouterProvider).go('/admin/merchants');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('export_businesses')));
    await tester.pumpAndSettle();
    expect(repo.exported, ['businesses']);
    expect(saved.single, startsWith('xim-commercants-'));
  });

  testWidgets('croissance : codes de connexion, commerciaux, codes promo', (tester) async {
    desktopSize(tester);
    final repo = adminRepo();
    final (c, _) = await pumpAdmin(tester, repo: repo, location: '/admin/otp');
    // Coût et fraude
    expect(find.text('Codes de connexion'), findsWidgets);
    expect(find.text('420'), findsOneWidget);
    expect(find.text('71 %'), findsOneWidget);
    expect(find.text('+2346123…'), findsOneWidget);
    expect(find.text('Autres pays'), findsOneWidget);
    await tester.tap(find.byKey(const Key('block_+2346123')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bloquer').last);
    await tester.pumpAndSettle();
    expect(repo.blockedPrefixes, ['+2346123']);
    await tester.tap(find.byKey(const Key('unblock_+2217644')));
    await tester.pumpAndSettle();
    expect(repo.unblockedPrefixes, ['+2217644']);

    // Commerciaux : commission due, versement, nouveau commercial
    c.read(adminRouterProvider).go('/admin/agents');
    await tester.pumpAndSettle();
    expect(find.text('NDEY123'), findsOneWidget);
    expect(find.text('Quincaillerie Sandaga'), findsOneWidget);
    expect(find.text('Reste à verser'), findsOneWidget);
    await tester.tap(find.byTooltip('Actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer un versement'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer').last);
    await tester.pumpAndSettle();
    expect(repo.agentPayouts, [('ag1', 4000)]);
    await tester.tap(find.byKey(const Key('agent_add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('agent_name')), 'Modou Sarr');
    await tester.tap(find.text('Enregistrer').last);
    await tester.pumpAndSettle();
    expect(repo.savedAgents, ['Modou Sarr']);
    expect(find.textContaining('MODO456'), findsOneWidget);

    // Codes promo : liste et création d'une remise
    c.read(adminRouterProvider).go('/admin/promos');
    await tester.pumpAndSettle();
    expect(find.text('TABASKI30 · 30 jours de Pro offerts'), findsOneWidget);
    expect(find.textContaining('41 / 200 utilisations'), findsOneWidget);
    await tester.tap(find.byKey(const Key('promo_add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('promo_new_code')), 'rentree');
    await tester.enterText(find.byKey(const Key('promo_new_label')), 'Rentrée scolaire');
    await tester.tap(find.byKey(const Key('promo_kind_discount')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('promo_new_max')), '100');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Créer'));
    await tester.pumpAndSettle();
    expect(repo.createdPromos, [('RENTREE', 'discount', 20, 100)]);
  });

  testWidgets('répondre à une suggestion, annonce ciblée, voir comme le commerçant', (tester) async {
    desktopSize(tester);
    final awa = fakeAdminBusiness('b1', 'Boutique Awa', plan: 'active', revenue30: 2450000);
    final repo = adminRepo()
      ..adminDetails['b1'] = detailOf(awa, supportUntil: '2026-12-31T18:00:00Z', agent: 'Ndèye Fall')
      ..feedbackInbox.add(
        AdminFeedback(
          id: 'f1',
          kind: FeedbackKind.idea,
          message: 'Vendre au kilo',
          status: FeedbackStatus.fresh,
          createdAt: DateTime(2026, 12, 1, 10),
          userPhone: '+221771234567',
          userName: 'Awa',
          businessId: 'b1',
          businessName: 'Boutique Awa',
        ),
      );
    final opened = <Uri>[];
    final (c, _) = await pumpAdmin(
      tester,
      repo: repo,
      location: '/admin/feedback',
      overrides: [
        openUrlProvider.overrideWithValue((uri) async {
          opened.add(uri);
          return true;
        }),
      ],
    );
    await tester.tap(find.byKey(const Key('fb_reply_f1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('fb_reply_text')), 'Merci, c’est prévu en janvier !');
    await tester.tap(find.text('Envoyer').last);
    await tester.pumpAndSettle();
    expect(repo.feedbackReplies, [('f1', 'Merci, c’est prévu en janvier !')]);
    expect(find.text('Réponse envoyée au commerçant'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6)); // le message se referme
    await tester.pumpAndSettle();

    // Annonce aux boutiques qui ne vendent plus
    c.read(adminRouterProvider).go('/admin/announcements');
    await tester.pumpAndSettle();
    expect(find.text('40 boutiques recevront l’annonce'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ann_inactive_7')));
    await tester.pumpAndSettle();
    expect(find.text('3 boutiques recevront l’annonce'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('ann_title')), 'On vous attend');
    await tester.enterText(find.byKey(const Key('ann_body')), 'Revenez vendre avec XIM');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ann_send')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ann_send')));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 boutiques'), findsWidgets);
    await tester.tap(find.text('Envoyer').last);
    await tester.pumpAndSettle();
    expect(repo.announcedTargets.single.inactiveDays, 7);

    // Vue support : la boutique a donné son accord
    c.read(adminRouterProvider).go('/admin/merchants/b1');
    await tester.pumpAndSettle();
    expect(find.text('Apportée par Ndèye Fall (commercial)'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('admin_support_view')));
    await tester.tap(find.byKey(const Key('admin_support_view')));
    await tester.pumpAndSettle();
    expect(repo.supportViews, ['b1']);
    expect(opened.single.path, '/app/');
    expect(opened.single.queryParameters, {'support': 'jeton-support-lecture-seule-0123456789', 'b': 'b1'});
  });

  testWidgets('back office sur téléphone : « Plus » ouvre les autres rubriques', (tester) async {
    phoneSize(tester);
    final repo = adminRepo();
    await pumpAdmin(tester, repo: repo);
    await tester.tap(find.byKey(const Key('admin_tab_more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('admin_more_system')));
    await tester.pumpAndSettle();
    expect(find.text('Version déployée'), findsOneWidget);
  });

  testWidgets('l’app des commerçants ne contient pas le back office, même pour un admin', (tester) async {
    phoneSize(tester);
    final (c, _) = await pumpSama(tester, location: '/account', repo: FakeRepo()..platformAdmin = true);
    await tester.scrollUntilVisible(find.text('Se déconnecter'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Back office'), findsNothing);
    expect(find.byKey(const Key('admin_row')), findsNothing);
    routerOf(c).go('/admin');
    await tester.pumpAndSettle();
    expect(find.text('Tableau de bord'), findsNothing);
  });

  test('back office : connexion, puis accès selon le numéro', () {
    const out = AsyncValue<AuthState>.data(AuthState());
    const inn = AsyncValue<AuthState>.data(AuthState(me: demoMe));
    expect(adminRedirect(out, const AsyncValue.data(false), '/admin'), '/login');
    expect(adminRedirect(out, const AsyncValue.data(false), '/otp'), isNull);
    expect(adminRedirect(inn, const AsyncValue.loading(), '/admin'), '/splash');
    expect(adminRedirect(inn, const AsyncValue.data(false), '/admin'), '/denied');
    expect(adminRedirect(inn, const AsyncValue.data(true), '/login'), '/admin');
    expect(adminRedirect(inn, const AsyncValue.data(true), '/admin/payments'), isNull);
  });
}
