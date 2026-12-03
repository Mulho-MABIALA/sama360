import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sama360/core/admin_models.dart';
import 'package:sama360/core/format.dart';
import 'package:sama360/core/models.dart';
import 'package:sama360/core/support_view.dart';
import 'helpers.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('fr');
  });

  testWidgets('Ma boutique : le propriétaire autorise puis retire l’aide de XIM', (tester) async {
    phoneSize(tester);
    final repo = FakeRepo();
    await pumpSama(tester, location: '/business/settings', repo: repo);
    await tester.scrollUntilVisible(
      find.byKey(const Key('support_row')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Non'), findsOneWidget);
    await tester.tap(find.byKey(const Key('support_switch')));
    await tester.pumpAndSettle();
    expect(repo.supportAccess, [true]);
    expect(find.textContaining('Autorisé jusqu’au'), findsOneWidget);
    expect(find.text('L’équipe XIM peut regarder votre boutique pendant 24 h'), findsOneWidget);
    await tester.tap(find.byKey(const Key('support_switch')));
    await tester.pumpAndSettle();
    expect(repo.supportAccess, [true, false]);
  });

  testWidgets('Pro : « J’ai un code promo » (jours offerts), puis remise payée par Wave', (tester) async {
    phoneSize(tester);
    final repo = FakeRepo()..proUntil = DateTime(2026, 1, 1);
    await pumpSama(tester, location: '/pro', repo: repo);
    await tester.scrollUntilVisible(
      find.byKey(const Key('promo_open')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('promo_open')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('promo_code')), 'tabaski30');
    await tester.tap(find.byKey(const Key('promo_apply')));
    await tester.pumpAndSettle();
    expect(repo.redeemed, ['TABASKI30']);
    expect(find.text('30 jours de Pro offerts. Merci !'), findsOneWidget);

    // Remise en attente : prix réduit, paiement Wave vérifié par l'équipe
    repo.proStatus = ProStatus(
      pro: false,
      state: ProState.expired,
      daysLeft: 0,
      monthly: 2500,
      yearly: 25000,
      weekly: 750,
      methods: const [PayMethod.wave, PayMethod.orangeMoney],
      payTo: 'Wave au 77 000 00 00 (Zolaa Tech)',
      online: true,
      onlineCycles: const [],
      promo: (code: 'MOITIE', label: 'Moitié prix', percent: 50),
      fullMonthly: 5000,
    );
    await pumpSama(tester, location: '/pro', repo: repo);
    await tester.scrollUntilVisible(
      find.byKey(const Key('promo_pay_card')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Code MOITIE : -50 %'), findsOneWidget);
    final due = tester.widget<Text>(find.byKey(const Key('promo_amount'))).textSpan!.toPlainText();
    expect(due, 'À payer : ${moneyShort(2500)}');
    expect(find.byKey(const Key('promo_open')), findsNothing);
    await tester.enterText(find.byKey(const Key('promo_reference')), 'WV-88231');
    await tester.scrollUntilVisible(
      find.byKey(const Key('promo_paid')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('promo_paid')));
    await tester.pumpAndSettle();
    expect(repo.proPayments.single, containsPair('reference', 'WV-88231'));
    expect(repo.proPayments.single, containsPair('method', PayMethod.wave));
  });

  testWidgets('Suggestions : la réponse de l’équipe XIM s’affiche sous mon message', (tester) async {
    phoneSize(tester);
    final repo = FakeRepo()
      ..myFeedbackList.add(
        MyFeedback(
          id: 'f1',
          kind: FeedbackKind.idea,
          message: 'Vendre au kilo',
          status: FeedbackStatus.done,
          createdAt: DateTime(2026, 12, 1, 10),
          reply: 'Merci ! C’est prévu en janvier.',
        ),
      );
    await pumpSama(tester, location: '/feedback', repo: repo);
    await tester.scrollUntilVisible(find.byKey(const Key('reply_f1')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Mes messages'), findsOneWidget);
    expect(find.text('Répondu'), findsOneWidget);
    expect(find.text('Merci ! C’est prévu en janvier.'), findsOneWidget);
  });

  test('vue support : lien du back office reconnu, sinon rien', () {
    SupportView.readFrom(Uri.parse('https://xim.app/app/?ref=AWA7K2'));
    expect(SupportView.active, isFalse);
    SupportView.readFrom(
      Uri.parse('https://xim.app/app/?support=eyJhbGciOiJIUzI1NiJ9.abc.def&b=0198d2c4-1111-7222-8333-444455556666'),
    );
    expect(SupportView.active, isTrue);
    expect(SupportView.businessId, '0198d2c4-1111-7222-8333-444455556666');
    SupportView.token = null;
    SupportView.businessId = null;
  });

  testWidgets('vue support : bandeau « lecture seule » en haut de l’app', (tester) async {
    SupportView.token = 'eyJhbGciOiJIUzI1NiJ9.abc.def';
    SupportView.businessId = '0198d2c4-1111-7222-8333-444455556666';
    addTearDown(() {
      SupportView.token = null;
      SupportView.businessId = null;
    });
    await tester.pumpWidget(
      const MaterialApp(
        home: SupportBanner(child: Scaffold(body: Text('Accueil'))),
      ),
    );
    expect(find.byKey(const Key('support_banner')), findsOneWidget);
    expect(find.textContaining('lecture seule'), findsOneWidget);
    expect(find.text('Accueil'), findsOneWidget);
  });
}
