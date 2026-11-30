import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sama360/core/models.dart';
import 'package:sama360/features/sales/receipt.dart';
import 'package:sama360/features/sales/receipt_escpos.dart';

import 'helpers.dart';

CurrentBusiness _biz({bool open = true, bool pro = true}) => CurrentBusiness(
  id: 'b1',
  name: 'Awa Beauté',
  slug: 'awa-beaute',
  role: 'owner',
  permissions: const ['*'],
  modules: const ['sales', 'shop'],
  shopOpen: open,
  proUntil: pro ? DateTime(2100) : null,
);

void main() {
  setUpAll(() async {
    await loadTestFonts();
    await initializeDateFormatting('fr');
  });

  test('lien de la boutique : seulement si elle est ouverte et Pro', () {
    expect(receiptShopUrl(_biz(), 'https://api.sama360.app/'), 'https://api.sama360.app/s/awa-beaute');
    expect(receiptShopUrl(_biz(open: false), 'https://x'), isNull);
    expect(receiptShopUrl(_biz(pro: false), 'https://x'), isNull);
  });

  test('message WhatsApp et ticket Bluetooth : le lien / le QR code', () {
    const url = 'https://x/s/awa-beaute';
    expect(receiptText(demoSale, _biz(), shopUrl: url), contains('Commandez en ligne : $url'));
    expect(receiptText(demoSale, _biz()), isNot(contains('Commandez')));
    final t = receiptEscPos(demoSale, _biz(), shopUrl: url);
    // Commande QR (GS ( k) suivie des données du lien
    final i = String.fromCharCodes(t).indexOf(url);
    expect(i, greaterThan(0));
    expect(t.sublist(i - 8, i - 5), [0x1D, 0x28, 0x6B]);
    expect(String.fromCharCodes(receiptEscPos(demoSale, _biz())), isNot(contains(url)));
  });

  test('PDF : se construit avec le QR code', () async {
    final pdf = await buildReceiptPdf(demoSale, _biz(), shopUrl: 'https://x/s/awa-beaute');
    expect(pdf.length, greaterThan(1000));
  });

  testWidgets('écran du reçu : QR code de la boutique quand elle est ouverte', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, location: '/sales/s2', repo: FakeRepo()..shopOpen = true);
    await tester.scrollUntilVisible(find.byKey(const Key('receipt_shop_qr')), 200);
    expect(find.text(receiptShopLine), findsOneWidget);
  });

  testWidgets('écran du reçu : pas de QR code sans boutique ouverte', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, location: '/sales/s2');
    expect(find.byKey(const Key('receipt_shop_qr')), findsNothing);
  });
}
