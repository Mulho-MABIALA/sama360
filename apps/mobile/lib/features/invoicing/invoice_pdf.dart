import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/pdf_brand.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../sales/receipt.dart' show ReceiptFonts, receiptMoney;
import '../../core/i18n.dart';

DateFormat get _date => DateFormat('d MMMM yyyy', appLocale);
String docDate(DateTime d) => _date.format(d);

/// Titre du document : « FACTURE », « DEVIS », « FACTURE ANNULÉE ».
String docTitle(DocDetail d) => switch ((d.kind, d.status)) {
  (DocKind.invoice, 'cancelled') => tr('FACTURE ANNULÉE'),
  (DocKind.invoice, _) => 'FACTURE',
  _ => 'DEVIS',
};

/// Phrase d'échéance ou de validité.
String? docDueLine(DocDetail d) {
  if (d.isQuote) return d.dueDate == null ? null : tr('Valable jusqu’au {0}', [docDate(d.dueDate!)]);
  if (d.dueDate == null) return tr('Payable à réception');
  return tr('À payer avant le {0}', [docDate(d.dueDate!)]);
}

/// Texte WhatsApp d'un devis ou d'une facture.
String docText(DocDetail d, CurrentBusiness b) {
  final out = StringBuffer()
    ..writeln('*${b.name}*')
    ..writeln(tr('{0} {1} du {2}', [d.kind.label, d.number, docDate(d.issueDate)]))
    ..writeln(tr('Client : {0}', [d.customer.name]))
    ..writeln();
  for (final l in d.lines) {
    out.writeln(
      '${qty(l.quantity)} × ${l.name} : ${receiptMoney(l.total)}'
      '${l.discount > 0 ? ' (remise ${receiptMoney(l.discount)})' : ''}',
    );
  }
  out.writeln();
  if (d.discount > 0) out.writeln(tr('Réduction : -{0}', [receiptMoney(d.discount)]));
  out.writeln(tr('*Total : {0}*', [receiptMoney(d.total)]));
  if (!d.isQuote && d.paid > 0) out.writeln(tr('Déjà payé : {0}', [receiptMoney(d.paid)]));
  if (!d.isQuote && d.due > 0 && !d.cancelled) out.writeln(tr('*Reste à payer : {0}*', [receiptMoney(d.due)]));
  final due = docDueLine(d);
  if (due != null && !d.cancelled) out.writeln(due);
  out
    ..writeln()
    ..write(tr('Merci de votre confiance !'));
  return out.toString();
}

/// « +221 33 820 00 00 » pour un numéro de nos pays, sinon tel quel.
String prettyPhone(String e164) => intlPhone(e164);

String docFileName(DocDetail d) => '${d.isQuote ? 'Devis' : 'Facture'}-${d.number}.pdf';

/// Devis / facture au format A4.
Future<List<int>> buildDocumentPdf(DocDetail d, CurrentBusiness b, {ReceiptFonts? fonts, List<int>? logo}) async {
  final f = fonts ?? await ReceiptFonts.load();
  final brandColors = pdfBrandColors(b);
  final green = brandColors.brand;
  const ink = PdfColor.fromInt(0xFF13241C);
  const muted = PdfColor.fromInt(0xFF5E6E66);
  final soft = brandColors.soft;
  const line = PdfColor.fromInt(0xFFE3EBE6);
  final base = pw.TextStyle(font: f.regular, fontSize: 9.5, color: ink);
  final bold = pw.TextStyle(font: f.bold, fontSize: 9.5, color: ink);
  final small = base.copyWith(fontSize: 8.5, color: muted);

  pw.Widget totalRow(String label, String value, {bool strong = false, PdfColor? color}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
    child: pw.Row(
      children: [
        pw.Expanded(child: pw.Text(label, style: strong ? bold.copyWith(fontSize: 11) : base)),
        pw.Text(value, style: (strong ? bold.copyWith(fontSize: 11) : bold).copyWith(color: color)),
      ],
    ),
  );

  final businessLines = [
    [b.address, b.city].whereType<String>().where((x) => x.isNotEmpty).join(', '),
    if (b.phone != null) tr('Tél. {0}', [b.phone]),
    if (b.ninea != null) '${b.country.taxIdLabel} ${b.ninea}',
  ].where((x) => x.isNotEmpty);

  pw.ImageProvider? logoImage;
  if (logo != null && logo.isNotEmpty) {
    try {
      logoImage = pw.MemoryImage(Uint8List.fromList(logo));
    } catch (_) {
      logoImage = null; // image illisible : document sans logo
    }
  }

  final doc = pw.Document(title: '${d.kind.label} ${d.number}', author: b.name, creator: 'XIM');
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.copyWith(marginLeft: 40, marginRight: 40, marginTop: 40, marginBottom: 40),
      theme: pw.ThemeData.withFont(base: f.regular, bold: f.bold),
      footer: (ctx) => pw.Row(
        children: [
          pw.Expanded(child: pw.Text('${b.name} · ${d.kind.label} ${d.number}', style: small)),
          pw.Text(tr('Page {0}/{1} · Émis avec XIM', [ctx.pageNumber, ctx.pagesCount]), style: small),
        ],
      ),
      build: (ctx) => [
        // En-tête : entreprise à gauche, titre et numéro à droite
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            if (logoImage != null)
              pw.Container(
                width: 64,
                height: 64,
                margin: const pw.EdgeInsets.only(right: 12),
                child: pw.Image(logoImage, fit: pw.BoxFit.contain),
              ),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(b.name, style: bold.copyWith(fontSize: 18, color: green)),
                  pw.SizedBox(height: 4),
                  for (final l in businessLines) pw.Text(l, style: small),
                ],
              ),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(docTitle(d), style: bold.copyWith(fontSize: 22, letterSpacing: 1)),
                pw.Text(d.number, style: bold.copyWith(fontSize: 12, color: green)),
                pw.SizedBox(height: 4),
                pw.Text(tr('Date : {0}', [docDate(d.issueDate)]), style: base),
                if (docDueLine(d) != null && !d.cancelled) pw.Text(docDueLine(d)!, style: base),
                if (d.related != null)
                  pw.Text('${d.isQuote ? 'Facture' : 'Devis'} : ${d.related!.number}', style: small),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 24),
        // Client
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(color: soft, borderRadius: pw.BorderRadius.circular(8)),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(d.isQuote ? tr('DEVIS POUR') : tr('FACTURÉ À'), style: small.copyWith(letterSpacing: 1)),
              pw.SizedBox(height: 3),
              pw.Text(d.customer.name, style: bold.copyWith(fontSize: 12)),
              if ((d.customer.address ?? '').isNotEmpty) pw.Text(d.customer.address!, style: base),
              if (d.customer.phone != null) pw.Text(tr('Tél. {0}', [prettyPhone(d.customer.phone!)]), style: base),
              if ((d.customer.email ?? '').isNotEmpty) pw.Text(d.customer.email!, style: base),
            ],
          ),
        ),
        pw.SizedBox(height: 18),
        // Lignes
        pw.TableHelper.fromTextArray(
          border: null,
          headers: [tr('Désignation'), tr('Qté'), tr('Prix unitaire'), tr('Montant')],
          data: [
            for (final l in d.lines)
              [
                [
                  l.name,
                  if ((l.description ?? '').isNotEmpty) l.description!,
                  if (l.discount > 0) tr('Remise : -{0}', [receiptMoney(l.discount)]),
                ].join('\n'),
                qty(l.quantity),
                receiptMoney(l.unitPrice),
                receiptMoney(l.total),
              ],
          ],
          headerStyle: bold.copyWith(color: PdfColors.white, fontSize: 9),
          headerDecoration: pw.BoxDecoration(color: green),
          cellStyle: base,
          cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          rowDecoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(color: line, width: 0.6)),
          ),
          columnWidths: {
            0: const pw.FlexColumnWidth(5),
            1: const pw.FlexColumnWidth(1),
            2: const pw.FlexColumnWidth(2),
            3: const pw.FlexColumnWidth(2),
          },
          cellAlignments: {
            0: pw.Alignment.centerLeft,
            1: pw.Alignment.centerRight,
            2: pw.Alignment.centerRight,
            3: pw.Alignment.centerRight,
          },
          headerAlignments: {
            0: pw.Alignment.centerLeft,
            1: pw.Alignment.centerRight,
            2: pw.Alignment.centerRight,
            3: pw.Alignment.centerRight,
          },
        ),
        pw.SizedBox(height: 12),
        // Totaux
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: d.note == null
                  ? pw.SizedBox()
                  : pw.Padding(
                      padding: const pw.EdgeInsets.only(right: 24),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(tr('Note'), style: small.copyWith(letterSpacing: 1)),
                          pw.Text(d.note!, style: base),
                        ],
                      ),
                    ),
            ),
            pw.SizedBox(
              width: 220,
              child: pw.Column(
                children: [
                  if (d.discount > 0) ...[
                    totalRow(tr('Sous-total'), receiptMoney(d.subtotal)),
                    totalRow(tr('Réduction'), '-${receiptMoney(d.discount)}'),
                  ],
                  pw.Divider(color: line),
                  totalRow('TOTAL', receiptMoney(d.total), strong: true),
                  if (!d.isQuote && d.paid > 0) totalRow(tr('Déjà payé'), receiptMoney(d.paid)),
                  if (!d.isQuote && !d.cancelled && d.due > 0)
                    totalRow(tr('Reste à payer'), receiptMoney(d.due), strong: true, color: green),
                  if (!d.isQuote && d.status == 'paid') totalRow(tr('Statut'), tr('Payée'), color: green),
                ],
              ),
            ),
          ],
        ),
        if (d.payments.isNotEmpty) ...[
          pw.SizedBox(height: 18),
          pw.Text(tr('Paiements reçus'), style: bold),
          pw.SizedBox(height: 4),
          for (final p in d.payments)
            pw.Text(
              '${docDate(p.paidAt.toLocal())} · ${p.method?.label ?? 'Autre'} · ${receiptMoney(p.amount)}'
              '${p.reference == null ? '' : ' · réf. ${p.reference}'}',
              style: base,
            ),
        ],
        if (d.cancelled && d.cancelReason != null) ...[
          pw.SizedBox(height: 18),
          pw.Text(tr('Facture annulée : {0}', [d.cancelReason]), style: bold.copyWith(color: PdfColors.red800)),
        ],
        pw.SizedBox(height: 28),
        pw.Text(
          d.isQuote ? tr('Bon pour accord — date et signature du client :') : tr('Merci de votre confiance !'),
          style: d.isQuote ? base : bold,
        ),
      ],
    ),
  );
  return doc.save();
}
