import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/i18n.dart';

/// Montant pour le reçu, avec espaces simples (certaines imprimantes et polices
/// n'affichent pas l'espace fine insécable du format français).
String receiptMoney(num amount) => moneyShort(amount).replaceAll(' ', ' ').replaceAll(' ', ' ');

String receiptDate(DateTime d) => DateFormat('dd/MM/yyyy HH:mm', appLocale).format(d.toLocal());

String paymentLabel(PayMethod? m) => m?.label ?? tr('Autre');

/// Ligne « 2 × 3 500 F » (ou « 1,5 × … »).
String lineDetail(ReceiptLine l) => tr('{0} × {1}', [qty(l.quantity), receiptMoney(l.unitPrice)]);

/// Reçu en texte, pour WhatsApp (*gras* compris par WhatsApp).
/// « +12 points · solde 17 points » (null si la vente n'a rien changé aux points).
String? loyaltyLine(SaleLoyalty? l) {
  if (l == null || (l.earned == 0 && l.redeemed == 0)) return null;
  final parts = [
    if (l.earned > 0) plural(l.earned, '+{0} point', '+{0} points'),
    if (l.redeemed > 0) tr('{0} utilisés', [l.redeemed]),
    plural(l.balance, 'solde {0} point', 'solde {0} points'),
  ];
  return parts.join(' · ');
}

/// Lien de la boutique en ligne à mettre sur le reçu (QR code), si elle est ouverte aux clients.
String? receiptShopUrl(CurrentBusiness b, String apiBase) =>
    b.hasOnlineShop ? '${apiBase.replaceAll(RegExp(r'/+$'), '')}/s/${b.slug}' : null;

/// Phrase sous le QR code du reçu.
const receiptShopLine = 'Commandez en ligne : scannez-moi';

String receiptText(SaleDetail s, CurrentBusiness b, {String? shopUrl}) {
  final out = StringBuffer()
    ..writeln('*${b.name}*')
    ..writeln(tr('Reçu {0} - {1}', [s.number, receiptDate(s.soldAt)]));
  if (s.voided) out.writeln(tr('*VENTE ANNULÉE*'));
  out.writeln();
  for (final l in s.lines) {
    out.writeln(tr('{0} × {1} : {2}', [qty(l.quantity), l.name, receiptMoney(l.total)]));
    for (final t in serialLines(l)) {
      out.writeln('   $t');
    }
  }
  out.writeln();
  if (s.discount > 0) out.writeln(tr('Réduction : -{0}', [receiptMoney(s.discount)]));
  out.writeln(tr('*Total : {0}*', [receiptMoney(s.total)]));
  for (final p in s.payments) {
    out.writeln(tr('Payé ({0}) : {1}', [paymentLabel(p.method), receiptMoney(p.amount)]));
  }
  if (s.outstanding > 0) out.writeln(tr('*Reste à payer : {0}*', [receiptMoney(s.outstanding)]));
  if (s.creditSettled) out.writeln(tr('Crédit remboursé : soldé'));
  final pts = loyaltyLine(s.loyalty);
  if (pts != null) {
    out
      ..writeln()
      ..writeln('⭐ $pts');
  }
  out
    ..writeln()
    ..write(tr('Merci de votre confiance !'));
  if (shopUrl != null) {
    out
      ..writeln()
      ..writeln()
      ..write(tr('🛍️ Commandez en ligne : {0}', [shopUrl]));
  }
  // Version gratuite : chaque reçu envoyé fait connaître XIM ; Pro l'enlève
  if (!b.isPro) {
    out
      ..writeln()
      ..writeln()
      ..write(tr('_Reçu fait avec XIM, la caisse gratuite des commerçants_'));
  }
  return out.toString();
}

/// Polices du PDF, chargées une fois depuis les assets de l'app.
class ReceiptFonts {
  ReceiptFonts(this.regular, this.bold);
  final pw.Font regular;
  final pw.Font bold;

  static ReceiptFonts? _cache;
  static Future<ReceiptFonts> load() async => _cache ??= ReceiptFonts(
    pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Regular.ttf')),
    pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Bold.ttf')),
  );
}

/// Reçu PDF au format ticket de caisse (rouleau 80 mm) : imprimable et partageable.
Future<List<int>> buildReceiptPdf(
  SaleDetail s,
  CurrentBusiness b, {
  ReceiptFonts? fonts,
  List<int>? logo,
  String? shopUrl,
}) async {
  final f = fonts ?? await ReceiptFonts.load();
  pw.ImageProvider? logoImage;
  if (logo != null && logo.isNotEmpty) {
    try {
      logoImage = pw.MemoryImage(Uint8List.fromList(logo));
    } catch (_) {
      logoImage = null; // image illisible : reçu sans logo
    }
  }
  final doc = pw.Document(title: tr('Reçu {0}', [s.number]), author: b.name, creator: 'XIM');
  final base = pw.TextStyle(font: f.regular, fontSize: 8.5);
  final bold = pw.TextStyle(font: f.bold, fontSize: 8.5);
  pw.Widget row(String left, String right, {pw.TextStyle? style}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 1.2),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(child: pw.Text(left, style: style ?? base)),
        pw.SizedBox(width: 6),
        pw.Text(right, style: style ?? base),
      ],
    ),
  );
  // Nouvelle instance à chaque usage : un widget pdf garde son état de mise en page.
  pw.Widget dash() => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 5),
    child: pw.Container(
      height: 1,
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(width: 0.6, style: pw.BorderStyle.dashed)),
      ),
    ),
  );

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.roll80.copyWith(marginLeft: 12, marginRight: 12, marginTop: 14, marginBottom: 14),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          if (logoImage != null)
            pw.Center(
              child: pw.Container(
                width: 46,
                height: 46,
                margin: const pw.EdgeInsets.only(bottom: 4),
                child: pw.Image(logoImage, fit: pw.BoxFit.contain),
              ),
            ),
          pw.Text(
            b.name,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(font: f.bold, fontSize: 13),
          ),
          for (final line in [
            [b.address, b.city].whereType<String>().where((x) => x.isNotEmpty).join(', '),
            if (b.phone != null) tr('Tél. {0}', [b.phone]),
            if (b.ninea != null) '${b.country.taxIdLabel} ${b.ninea}',
          ].where((x) => x.isNotEmpty))
            pw.Text(line, textAlign: pw.TextAlign.center, style: base.copyWith(fontSize: 7.5)),
          dash(),
          pw.Text(tr('REÇU {0}', [s.number]), textAlign: pw.TextAlign.center, style: bold.copyWith(fontSize: 10)),
          pw.Text(receiptDate(s.soldAt), textAlign: pw.TextAlign.center, style: base),
          if (s.voided)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 4),
              child: pw.Text(tr('VENTE ANNULÉE'), textAlign: pw.TextAlign.center, style: bold.copyWith(fontSize: 11)),
            ),
          pw.SizedBox(height: 4),
          if (s.cashierName != null) row(tr('Vendeur'), s.cashierName!),
          if (s.customer != null) row(tr('Client'), s.customer!.name),
          dash(),
          for (final l in s.lines) ...[
            pw.Text(l.name, style: bold),
            row(lineDetail(l), receiptMoney(l.total)),
            if (l.discount > 0) row(tr('  Réduction'), '-${receiptMoney(l.discount)}'),
            for (final t in serialLines(l)) pw.Text('  $t', style: base),
          ],
          dash(),
          if (s.discount > 0) ...[
            row(tr('Sous-total'), receiptMoney(s.subtotal)),
            row(tr('Réduction'), '-${receiptMoney(s.discount)}'),
          ],
          row('TOTAL', receiptMoney(s.total), style: bold.copyWith(fontSize: 11)),
          pw.SizedBox(height: 3),
          for (final p in s.payments) row(tr('Payé ({0})', [paymentLabel(p.method)]), receiptMoney(p.amount)),
          if (s.outstanding > 0) row(tr('Reste à payer'), receiptMoney(s.outstanding), style: bold),
          if (s.creditSettled) row(tr('Crédit remboursé'), tr('Soldé'), style: bold),
          if (loyaltyLine(s.loyalty) != null) ...[
            pw.SizedBox(height: 3),
            pw.Text(tr('Fidélité : {0}', [loyaltyLine(s.loyalty)]), style: base),
          ],
          dash(),
          pw.Text(tr('Merci de votre confiance !'), textAlign: pw.TextAlign.center, style: bold),
          pw.SizedBox(height: 2),
          // Boutique en ligne : le client scanne pour recommander
          if (shopUrl != null) ...[
            pw.SizedBox(height: 4),
            pw.Center(
              child: pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: shopUrl, width: 72, height: 72),
            ),
            pw.SizedBox(height: 3),
            pw.Text(receiptShopLine, textAlign: pw.TextAlign.center, style: bold.copyWith(fontSize: 7.5)),
            pw.Text(
              shopUrl.replaceFirst(RegExp(r'^https?://'), ''),
              textAlign: pw.TextAlign.center,
              style: base.copyWith(fontSize: 6.5),
            ),
            pw.SizedBox(height: 2),
          ],
          if (!b.isPro)
            pw.Text(tr('Reçu émis avec XIM'), textAlign: pw.TextAlign.center, style: base.copyWith(fontSize: 6.5)),
        ],
      ),
    ),
  );
  return doc.save();
}

/// Nom de fichier du PDF : « Recu-VEN-2026-0004.pdf ».
String receiptFileName(SaleDetail s) => 'Recu-${s.number}.pdf';

DateFormat get _warrantyDay => DateFormat('d/MM/yyyy', appLocale);

/// Téléphonie : IMEI vendus et fin de garantie, sous la ligne du reçu.
List<String> serialLines(ReceiptLine l) => [
  if (l.serials.isNotEmpty) tr('IMEI / N° de série : {0}', [l.serials.join(', ')]),
  if (l.warrantyUntil != null) tr('Garantie jusqu’au {0}', [_warrantyDay.format(l.warrantyUntil!)]),
];
