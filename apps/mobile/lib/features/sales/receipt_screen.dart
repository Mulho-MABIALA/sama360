import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../auth/pin_screen.dart' show confirmSensitive;
import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/thermal/printer.dart';
import '../../core/widgets.dart';
import '../business/business_logo.dart';
import 'printer_sheet.dart';
import 'receipt.dart';
import 'return_sheet.dart';
import '../../core/i18n.dart';

/// Actions de partage (remplaçables dans les tests).
class ReceiptActions {
  const ReceiptActions();

  Future<bool> openWhatsApp(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
  Future<void> sharePdf(List<int> bytes, String filename) =>
      Printing.sharePdf(bytes: Uint8List.fromList(bytes), filename: filename);
  Future<void> printPdf(List<int> bytes, String name, {PdfPageFormat format = PdfPageFormat.roll80}) =>
      Printing.layoutPdf(name: name, format: format, onLayout: (_) async => Uint8List.fromList(bytes));
}

final receiptActionsProvider = Provider<ReceiptActions>((ref) => const ReceiptActions());

/// Lien WhatsApp : directement au client si on a son numéro, sinon choix du contact.
Uri whatsAppUri(String text, {String? phone}) {
  final number = phone?.replaceAll(RegExp(r'\D'), '');
  return Uri.parse('https://wa.me/${number ?? ''}?text=${Uri.encodeComponent(text)}');
}

class ReceiptScreen extends ConsumerStatefulWidget {
  const ReceiptScreen({super.key, required this.saleId});
  final String saleId;
  @override
  ConsumerState<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends ConsumerState<ReceiptScreen> {
  String? _busy; // action en cours

  Future<void> _run(String action, Future<void> Function() task) async {
    setState(() => _busy = action);
    try {
      await task();
    } catch (e) {
      if (mounted) showError(context, e is Exception ? tr('Action impossible : {0}', [e.toString()]) : e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// Annuler la vente : motif, puis code secret (ou empreinte).
  Future<void> _void(SaleDetail s) async {
    final reason = TextEditingController(text: s.voidPending ? (s.voidRequestReason ?? '') : '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Annuler la vente {0} ?', [s.number])),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr(
                'Les articles reviennent en stock et l’argent rendu au client sort de la caisse d’aujourd’hui. '
                'Une vente d’un autre jour, ou déjà en partie remboursée, est enregistrée comme un retour complet.',
              ),
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('voidReason'),
              controller: reason,
              autofocus: true,
              decoration: InputDecoration(labelText: tr('Motif'), hintText: tr('Ex. erreur de saisie, client a rendu')),
            ),
          ],
        ),
        actions: dialogActions([
          CancelButton(label: tr('Retour'), onPressed: () => Navigator.pop(ctx, false)),
          ConfirmButton(
            danger: true,
            label: tr('Oui, annuler'),
            onPressed: () {
              if (reason.text.trim().length < 3) return;
              Navigator.pop(ctx, true);
            },
          ),
        ]),
      ),
    );
    if (ok != true || !mounted) return;
    final action = tr('Annuler la vente {0} ({1})', [s.number, money(s.total)]);
    if (!await confirmSensitive(context, ref, action: action)) return;
    await _run('void', () async {
      await ref.read(repoProvider).voidSale(s.id, reason.text.trim());
      ref.invalidate(saleProvider(s.id));
      refreshBusinessData(ref);
      final after = await ref.read(saleProvider(s.id).future);
      final r = after.voided || after.returns.isEmpty ? null : after.returns.last;
      if (!mounted) return;
      if (r == null) {
        showInfo(
          context,
          s.paid > 0 ? tr('Vente annulée : rendez {0} au client', [money(s.paid)]) : tr('Vente annulée'),
        );
      } else {
        showInfo(
          context,
          r.refund > 0
              ? 'Enregistrée comme retour aujourd’hui : rendez ${money(r.refund)} au client (${r.method?.label ?? 'Espèces'})'
              : tr('Enregistrée comme retour aujourd’hui : dette effacée'),
        );
      }
    });
  }

  /// Le client rend une partie des articles : quantités, puis code secret, puis enregistrement.
  Future<void> _return(SaleDetail s, CurrentBusiness b) async {
    final choice = await showReturnSheet(context, s, b.country);
    if (choice == null || !mounted) return;
    if (!await confirmSensitive(context, ref, action: tr('Retour d’articles sur {0}', [s.number]))) return;
    await _run('return', () async {
      final after = await ref
          .read(repoProvider)
          .returnItems(s.id, choice.quantities, method: choice.method, reason: choice.reason);
      ref.invalidate(saleProvider(s.id));
      refreshBusinessData(ref);
      final r = after.returns.isEmpty ? null : after.returns.last;
      if (mounted && r != null) {
        showInfo(
          context,
          r.refund > 0
              ? 'Retour enregistré : rendez ${money(r.refund)} au client (${r.method?.label ?? 'Espèces'})'
              : tr('Retour enregistré : dette réduite de {0}', [money(r.debtReduction)]),
        );
      }
    });
  }

  /// Motif saisi dans une petite fenêtre (demande ou refus d'annulation). null si on renonce.
  Future<String?> _askReason({
    required String title,
    required String intro,
    required String label,
    required String confirm,
    bool required = true,
  }) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(intro, style: TextStyle(color: AppColors.muted)),
            const SizedBox(height: 12),
            TextField(
              key: const Key('askReason'),
              controller: reason,
              autofocus: true,
              decoration: InputDecoration(labelText: label),
            ),
          ],
        ),
        actions: dialogActions([
          CancelButton(label: tr('Retour'), onPressed: () => Navigator.pop(ctx, false)),
          ConfirmButton(
            label: tr(confirm),
            onPressed: () {
              if (required && reason.text.trim().length < 3) return;
              Navigator.pop(ctx, true);
            },
          ),
        ]),
      ),
    );
    return ok == true ? reason.text.trim() : null;
  }

  /// Vendeur : demander au gérant d'annuler la vente.
  Future<void> _requestVoid(SaleDetail s) async {
    final reason = await _askReason(
      title: tr('Demander l’annulation ?'),
      intro: tr('Le propriétaire ou le gérant reçoit votre demande et décide. La vente reste valable en attendant.'),
      label: tr('Motif (ex. erreur de saisie, client a rendu)'),
      confirm: tr('Envoyer la demande'),
    );
    if (reason == null || !mounted) return;
    await _run('ask', () async {
      await ref.read(repoProvider).requestVoid(s.id, reason);
      ref.invalidate(saleProvider(s.id));
      refreshBusinessData(ref);
      if (mounted) showInfo(context, tr('Demande envoyée au gérant'));
    });
  }

  /// Gérant : refuser la demande du vendeur.
  Future<void> _rejectVoid(SaleDetail s) async {
    final reason = await _askReason(
      title: tr('Refuser l’annulation ?'),
      intro: tr('La vente reste valable. Le vendeur est prévenu.'),
      label: tr('Motif (facultatif)'),
      confirm: tr('Refuser'),
      required: false,
    );
    if (reason == null || !mounted) return;
    await _run('reject', () async {
      await ref.read(repoProvider).rejectVoid(s.id, reason: reason.isEmpty ? null : reason);
      ref.invalidate(saleProvider(s.id));
      refreshBusinessData(ref);
      if (mounted) showInfo(context, tr('Demande refusée'));
    });
  }

  /// PDF ticket avec le logo de l'entreprise s'il est disponible.
  Future<List<int>> _pdf(SaleDetail s, CurrentBusiness b) async {
    final logo = b.logoFileId == null ? null : await ref.read(repoProvider).fileBytes(b.logoFileId!);
    return buildReceiptPdf(s, b, logo: logo, shopUrl: receiptShopUrl(b, ref.read(apiBaseUrlProvider)));
  }

  @override
  Widget build(BuildContext context) {
    final sale = ref.watch(saleProvider(widget.saleId));
    final business = ref.watch(currentBusinessProvider);
    final actions = ref.read(receiptActionsProvider);

    return AuroraScaffold(
      appBar: AppBar(
        title: Text(tr('Reçu'), style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (ref.can('sales:void') && sale.value != null && !sale.value!.voided && sale.value!.returns.isEmpty)
            IconButton(
              tooltip: tr('Annuler la vente'),
              onPressed: _busy == null ? () => _void(sale.value!) : null,
              icon: const Icon(Icons.block_rounded),
            )
          // Vendeur : il ne peut pas annuler, il le demande
          else if (!ref.can('sales:void') && sale.value != null && !sale.value!.voided && !sale.value!.voidPending)
            IconButton(
              key: const Key('ask_void'),
              tooltip: tr('Demander l’annulation'),
              onPressed: _busy == null ? () => _requestVoid(sale.value!) : null,
              icon: const Icon(Icons.undo_rounded),
            ),
        ],
      ),
      body: AsyncView<SaleDetail>(
        value: sale,
        onRetry: () => ref.invalidate(saleProvider(widget.saleId)),
        data: (s) => AsyncView<CurrentBusiness>(
          value: business,
          onRetry: () => ref.invalidate(currentBusinessProvider),
          data: (b) => Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 380),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _VoidRequestBanner(
                            sale: s,
                            manager: ref.can('sales:void'),
                            busy: _busy != null,
                            onAccept: () => _void(s),
                            onReject: () => _rejectVoid(s),
                          ),
                          ReceiptPaper(sale: s, business: b, shopUrl: receiptShopUrl(b, ref.watch(apiBaseUrlProvider))),
                          SaleReturnsCard(sale: s),
                          if (ref.can('sales:void') && s.returnable) ...[
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              key: const Key('sale_return'),
                              onPressed: _busy == null ? () => _return(s, b) : null,
                              icon: _busy == 'return'
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2.2),
                                    )
                                  : const Icon(Icons.assignment_return_rounded),
                              label: Text(tr('Le client rend des articles')),
                            ),
                          ],
                          AddLogoHint(
                            key: Key('receipt_add_logo'),
                            message: tr('Il apparaîtra en haut de vos reçus (écran, PDF et impression).'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              _ActionsBar(
                busy: _busy,
                hasPhone: s.customer?.phone != null,
                onWhatsApp: () => _run('whatsapp', () async {
                  final ok = await actions.openWhatsApp(
                    whatsAppUri(
                      receiptText(s, b, shopUrl: receiptShopUrl(b, ref.read(apiBaseUrlProvider))),
                      phone: s.customer?.phone,
                    ),
                  );
                  if (!ok && context.mounted) showInfo(context, tr('WhatsApp n’a pas pu être ouvert'));
                }),
                onShare: () => _run('share', () async {
                  await actions.sharePdf(await _pdf(s, b), receiptFileName(s));
                }),
                // Imprimante Bluetooth (Android) ; sinon, ou si on le préfère, le PDF
                onPrint: () => _run('print', () async {
                  final r = await printReceiptThermal(context, ref, s, b);
                  if (r == PrintOutcome.usePdf) await actions.printPdf(await _pdf(s, b), s.number);
                  if (r == PrintOutcome.printed && context.mounted) showInfo(context, tr('Reçu imprimé'));
                }),
                printerName: ref.watch(thermalPrinterProvider).supported
                    ? ref.watch(savedPrinterProvider).value?.name
                    : null,
                onChangePrinter: ref.watch(thermalPrinterProvider).supported
                    ? () => _run('print', () async {
                        final r = await printReceiptThermal(context, ref, s, b, choose: true);
                        if (r == PrintOutcome.usePdf) await actions.printPdf(await _pdf(s, b), s.number);
                      })
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionsBar extends StatelessWidget {
  const _ActionsBar({
    required this.busy,
    required this.hasPhone,
    required this.onWhatsApp,
    required this.onShare,
    required this.onPrint,
    this.printerName,
    this.onChangePrinter,
  });
  final String? busy;

  /// Imprimante Bluetooth enregistrée (affichée sous le bouton) et changement d'imprimante.
  final String? printerName;
  final VoidCallback? onChangePrinter;
  final bool hasPhone;
  final VoidCallback onWhatsApp;
  final VoidCallback onShare;
  final VoidCallback onPrint;

  @override
  Widget build(BuildContext context) {
    Widget spinner(Color c) =>
        SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: c));
    return Padding(
      padding: EdgeInsets.fromLTRB(10, 4, 10, 8 + MediaQuery.paddingOf(context).bottom),
      child: Glass(
        radius: 28,
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Le reçu en PDF : on choisit WhatsApp puis le contact (pas besoin du numéro du client)
            FilledButton.icon(
              key: const Key('receipt_send_pdf'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.whatsapp, foregroundColor: AppColors.onWhatsapp),
              onPressed: busy == null ? onShare : null,
              icon: busy == 'share' ? spinner(AppColors.onWhatsapp) : const Icon(Icons.send_rounded),
              label: Text(tr('Envoyer le reçu (PDF)')),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                // Client enregistré avec son numéro : message WhatsApp direct, en plus du PDF
                if (hasPhone) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('receipt_whatsapp_text'),
                      onPressed: busy == null ? onWhatsApp : null,
                      icon: busy == 'whatsapp' ? spinner(AppColors.green) : const Icon(Icons.chat_rounded),
                      label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr('Message au client'))),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('receipt_print'),
                    onPressed: busy == null ? onPrint : null,
                    onLongPress: busy == null ? onChangePrinter : null,
                    icon: busy == 'print' ? spinner(AppColors.green) : const Icon(Icons.print_rounded),
                    label: Text(tr('Imprimer')),
                  ),
                ),
              ],
            ),
            if (onChangePrinter != null && printerName != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: InkWell(
                  key: const Key('receipt_printer_change'),
                  onTap: busy == null ? onChangePrinter : null,
                  child: Text(
                    tr('Imprimante : {0} · changer', [printerName]),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.muted, fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Ticket de caisse à l'écran (même contenu que le PDF).
class ReceiptPaper extends StatelessWidget {
  const ReceiptPaper({super.key, required this.sale, required this.business, this.shopUrl});

  /// Boutique en ligne ouverte : QR code en bas du reçu pour recommander.
  final String? shopUrl;
  final SaleDetail sale;
  final CurrentBusiness business;

  @override
  Widget build(BuildContext context) {
    final s = sale;
    final b = business;
    final small = TextStyle(fontSize: 12, color: AppColors.muted);
    Widget row(String l, String r, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(l, style: style)),
          const SizedBox(width: 8),
          Text(r, style: style),
        ],
      ),
    );

    final contact = [
      [b.address, b.city].whereType<String>().where((x) => x.isNotEmpty).join(', '),
      if (b.phone != null) tr('Tél. {0}', [b.phone]),
      if (b.ninea != null) '${b.country.taxIdLabel} ${b.ninea}',
    ].where((x) => x.isNotEmpty);

    return Stack(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (b.logoFileId != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Center(child: BusinessLogo(business: b, size: 54, radius: 12)),
                ),
              Text(
                b.name,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
              ),
              for (final c in contact) Text(c, textAlign: TextAlign.center, style: small),
              const _Dashed(),
              Text(
                tr('REÇU {0}', [s.number]),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              Text(receiptDate(s.soldAt), textAlign: TextAlign.center, style: small),
              const SizedBox(height: 8),
              if (s.cashierName != null) row(tr('Vendeur'), s.cashierName!, style: small),
              if (s.customer != null) row(tr('Client'), s.customer!.name, style: small),
              const _Dashed(),
              for (final l in s.lines) ...[
                Text(l.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                row(lineDetail(l), moneyShort(l.total), style: const TextStyle(fontSize: 13)),
                if (l.discount > 0) row(tr('Réduction'), '−${moneyShort(l.discount)}', style: small),
                for (final t in serialLines(l)) Text(t, style: small),
                const SizedBox(height: 4),
              ],
              const _Dashed(),
              if (s.discount > 0) ...[
                row(tr('Sous-total'), moneyShort(s.subtotal)),
                row(tr('Réduction'), '−${moneyShort(s.discount)}'),
              ],
              row('TOTAL', moneyShort(s.total), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              for (final p in s.payments) row(tr('Payé ({0})', [paymentLabel(p.method)]), moneyShort(p.amount)),
              if (s.due > 0 && s.outstanding < s.due && s.outstanding > 0)
                row(tr('Déjà remboursé'), moneyShort(s.due - s.outstanding)),
              if (s.outstanding > 0)
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: AppColors.warnBg, borderRadius: BorderRadius.circular(8)),
                  child: row(
                    tr('Reste à payer'),
                    moneyShort(s.outstanding),
                    style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.warnText),
                  ),
                )
              else if (s.creditSettled)
                Container(
                  key: const Key('receipt_credit_settled'),
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: AppColors.greenSoft, borderRadius: BorderRadius.circular(8)),
                  child: row(
                    tr('Crédit remboursé'),
                    tr('Soldé'),
                    style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.greenDark),
                  ),
                ),
              if (loyaltyLine(s.loyalty) != null)
                Container(
                  key: const Key('receipt_loyalty'),
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.softOf(const Color(0xFFFFF4E2), const Color(0xFF9A5B00)),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.stars_rounded,
                        size: 18,
                        color: AppColors.strongOf(const Color(0xFFFFF4E2), const Color(0xFF9A5B00)),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          loyaltyLine(s.loyalty)!,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              const _Dashed(),
              Text(
                tr('Merci de votre confiance !'),
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              if (shopUrl != null) ...[
                const SizedBox(height: 10),
                Center(
                  child: QrImageView(
                    key: const Key('receipt_shop_qr'),
                    data: shopUrl!,
                    size: 110,
                    padding: EdgeInsets.zero,
                    backgroundColor: Colors.white,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  receiptShopLine,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
                Text(
                  shopUrl!.replaceFirst(RegExp(r'^https?://'), ''),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: AppColors.muted),
                ),
                const SizedBox(height: 6),
              ],
              Text(
                tr('Reçu émis avec XIM'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: AppColors.muted),
              ),
            ],
          ),
        ),
        if (s.voided)
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Transform.rotate(
                  angle: -0.35,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.danger, width: 3),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      tr('VENTE ANNULÉE'),
                      style: TextStyle(
                        color: AppColors.danger,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Dashed extends StatelessWidget {
  const _Dashed();
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: LayoutBuilder(
      builder: (_, c) {
        final count = (c.maxWidth / 8).floor();
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(count, (_) => Container(width: 4, height: 1.2, color: AppColors.line)),
        );
      },
    ),
  );
}

/// Demande d'annulation : en attente (le gérant accepte ou refuse) ou refusée.
class _VoidRequestBanner extends StatelessWidget {
  const _VoidRequestBanner({
    required this.sale,
    required this.manager,
    required this.busy,
    required this.onAccept,
    required this.onReject,
  });
  final SaleDetail sale;
  final bool manager;
  final bool busy;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final s = sale;
    if (s.voided || s.voidRequestStatus == null) return const SizedBox.shrink();
    final pending = s.voidPending;
    final reason = pending ? s.voidRequestReason : s.voidRejectReason;
    final title = pending
        ? (manager
              ? '${s.cashierName == null ? 'Le vendeur' : firstName(s.cashierName!)} demande l’annulation'
              : tr('Annulation demandée : en attente du gérant'))
        : tr('Demande d’annulation refusée');
    final color = pending ? AppColors.orange : AppColors.danger;
    return Container(
      key: Key(pending ? 'void_request_pending' : 'void_request_rejected'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(pending ? Icons.hourglass_top_rounded : Icons.do_not_disturb_on_rounded, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          if ((reason ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 32),
              child: Text(tr('Motif : {0}', [reason]), style: TextStyle(color: AppColors.muted)),
            ),
          if (pending && manager) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('void_reject'),
                    onPressed: busy ? null : onReject,
                    child: Text(tr('Refuser')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    key: const Key('void_accept'),
                    style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                    onPressed: busy ? null : onAccept,
                    child: Text(tr('Annuler la vente')),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
