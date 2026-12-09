import '../../core/models.dart';
import '../../core/thermal/escpos.dart';
import 'receipt.dart';
import '../../core/i18n.dart';

/// Reçu pour imprimante thermique Bluetooth (ESC/POS), même contenu que le reçu PDF.
/// [width] : 32 caractères (rouleau 58 mm) ou 48 (80 mm).
List<int> receiptEscPos(SaleDetail s, CurrentBusiness b, {int width = 32, String? shopUrl}) {
  final p = EscPos(width: width);
  p.text(b.name, bold: true, center: true, big: true);
  for (final line in [
    [b.address, b.city].whereType<String>().where((x) => x.isNotEmpty).join(', '),
    if (b.phone != null) tr('Tél. {0}', [b.phone]),
    if (b.ninea != null) '${b.country.taxIdLabel} ${b.ninea}',
  ].where((x) => x.isNotEmpty)) {
    p.text(line, center: true);
  }
  p.dashes();
  p.text(tr('REÇU {0}', [s.number]), bold: true, center: true);
  p.text(receiptDate(s.soldAt), center: true);
  if (s.voided) p.text(tr('*** VENTE ANNULÉE ***'), bold: true, center: true);
  if (s.cashierName != null) p.row(tr('Vendeur'), s.cashierName!);
  if (s.customer != null) p.row(tr('Client'), s.customer!.name);
  p.dashes();
  for (final l in s.lines) {
    p.text(l.name, bold: true);
    p.row(lineDetail(l), receiptMoney(l.total));
    if (l.discount > 0) p.row(tr('  Remise'), '-${receiptMoney(l.discount)}');
    for (final t in serialLines(l)) {
      p.text('  $t');
    }
  }
  p.dashes();
  if (s.discount > 0) {
    p.row(tr('Sous-total'), receiptMoney(s.subtotal));
    p.row(tr('Remise'), '-${receiptMoney(s.discount)}');
  }
  p.row('TOTAL', receiptMoney(s.total), bold: true, big: true);
  for (final pay in s.payments) {
    p.row(tr('Payé ({0})', [paymentLabel(pay.method)]), receiptMoney(pay.amount));
  }
  if (s.outstanding > 0) p.row(tr('Reste à payer'), receiptMoney(s.outstanding), bold: true);
  if (s.creditSettled) p.row(tr('Credit rembourse'), tr('Solde'), bold: true);
  final pts = loyaltyLine(s.loyalty);
  if (pts != null) p.text(tr('Fidélité : {0}', [pts]));
  p.dashes();
  p.text(tr('Merci de votre confiance !'), bold: true, center: true);
  if (shopUrl != null) {
    p.feed();
    p.qr(shopUrl);
    p.text(receiptShopLine, bold: true, center: true);
  }
  if (!b.isPro) p.text(tr('Reçu émis avec XIM'), center: true);
  p.cut();
  return p.bytes;
}
