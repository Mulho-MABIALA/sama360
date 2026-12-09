import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';

import '../auth/pin_screen.dart' show confirmSensitive;
import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../core/op_key.dart';
import '../sales/receipt_screen.dart' show receiptActionsProvider, whatsAppUri;
import 'purchase_pdf.dart';
import 'purchases_screen.dart';
import '../../core/i18n.dart';

/// Détail d'un bon de commande : lignes commandées et reçues, réceptions, paiements, actions.
class PurchaseScreen extends ConsumerStatefulWidget {
  const PurchaseScreen({super.key, required this.purchaseId});
  final String purchaseId;
  @override
  ConsumerState<PurchaseScreen> createState() => _PurchaseScreenState();
}

class _PurchaseScreenState extends ConsumerState<PurchaseScreen> {
  String? _busy;

  Future<void> _run(String key, Future<void> Function() task, {String? done}) async {
    setState(() => _busy = key);
    try {
      await task();
      refreshPurchasing(ref);
      if (done != null && mounted) showInfo(context, done);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<List<int>> _pdf(PurchaseDetail d) async {
    final b = await ref.read(currentBusinessProvider.future);
    final logo = b.logoFileId == null ? null : await ref.read(repoProvider).fileBytes(b.logoFileId!);
    return buildPurchasePdf(d, b, logo: logo);
  }

  Future<void> _receive(PurchaseDetail d) async {
    final done = await showModalBottomSheet<bool>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ReceiveSheet(detail: d),
    );
    if (done == true && mounted) {
      refreshPurchasing(ref);
      showInfo(context, tr('Marchandise reçue : le stock est à jour'));
    }
  }

  Future<void> _pay(PurchaseDetail d) async {
    final payment = OpKey(); // un seul paiement si l'envoi est répété
    final done = await showModalBottomSheet<bool>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PaySheet(
        title: tr('Payer {0}', [d.supplier.name]),
        subtitle: d.summary.due > 0
            ? tr('Reste à payer sur {0} : {1}', [d.number, money(d.summary.due)])
            : tr('Paiement d’avance sur {0}', [d.number]),
        max: d.summary.due > 0 ? d.summary.due : d.payable,
        onPay: (amount, method) => ref
            .read(repoProvider)
            .payPurchase(d.id, amount: amount, method: method, key: payment.of([amount, method.api])),
      ),
    );
    if (done == true && mounted) {
      refreshPurchasing(ref);
      showInfo(context, tr('Paiement enregistré'));
    }
  }

  Future<void> _cancel(PurchaseDetail d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Annuler {0} ?', [d.number])),
        content: Text(tr('La commande reste dans l’historique, marquée « Annulé ».')),
        actions: dialogActions([
          CancelButton(label: tr('Retour'), onPressed: () => Navigator.pop(ctx, false)),
          ConfirmButton(danger: true, label: tr('Oui, annuler'), onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    if (ok != true || !mounted) return;
    if (!await confirmSensitive(context, ref, action: tr('Annuler la commande {0}', [d.number]))) return;
    await _run('cancel', () => ref.read(repoProvider).cancelPurchase(d.id), done: tr('Commande annulée'));
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(purchaseProvider(widget.purchaseId));
    final canWrite = ref.watch(canProvider('purchasing:write'));
    final d = detail.value;
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(d?.number ?? tr('Commande fournisseur'), style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (d != null)
            PopupMenuButton<String>(
              tooltip: tr('Plus d’actions'),
              onSelected: (v) async {
                final actions = ref.read(receiptActionsProvider);
                switch (v) {
                  case 'whatsapp':
                    final b = await ref.read(currentBusinessProvider.future);
                    await actions.openWhatsApp(whatsAppUri(purchaseText(d, b), phone: d.supplier.phone));
                  case 'pdf':
                    await _run('pdf', () async => actions.sharePdf(await _pdf(d), purchaseFileName(d)));
                  case 'print':
                    await _run(
                      'print',
                      () async => actions.printPdf(await _pdf(d), d.number, format: PdfPageFormat.a4),
                    );
                  case 'edit':
                    if (context.mounted) context.push('/purchases/${d.id}/edit');
                  case 'cancel':
                    await _cancel(d);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'whatsapp',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.chat_rounded),
                    title: Text(tr('Envoyer au fournisseur')),
                  ),
                ),
                PopupMenuItem(
                  value: 'pdf',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.picture_as_pdf_outlined),
                    title: Text(tr('Commande en PDF')),
                  ),
                ),
                PopupMenuItem(
                  value: 'print',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.print_rounded),
                    title: Text(tr('Imprimer')),
                  ),
                ),
                if (canWrite && d.editable)
                  PopupMenuItem(
                    value: 'edit',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.edit_outlined),
                      title: Text(tr('Modifier')),
                    ),
                  ),
                if (canWrite && d.status.open && d.summary.receivedTotal == 0 && d.summary.paid == 0)
                  PopupMenuItem(
                    value: 'cancel',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.block_rounded, color: AppColors.danger),
                      title: Text(tr('Annuler la commande')),
                    ),
                  ),
              ],
            ),
        ],
      ),
      body: AsyncView<PurchaseDetail>(
        value: detail,
        onRetry: () => ref.invalidate(purchaseProvider(widget.purchaseId)),
        data: (d) => Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async => ref.invalidate(purchaseProvider(widget.purchaseId)),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
                    _Header(d: d),
                    const SizedBox(height: 12),
                    _Amounts(d: d),
                    const SizedBox(height: 16),
                    Text(tr('Produits'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    Card(
                      child: Column(
                        children: [
                          for (final (i, l) in d.lines.indexed) ...[
                            _LineRow(line: l, showReceived: d.status != PurchaseStatus.draft),
                            if (i < d.lines.length - 1) const Divider(height: 1, indent: 14, endIndent: 14),
                          ],
                        ],
                      ),
                    ),
                    if ((d.note ?? '').isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Glass(
                        radius: 18,
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Icon(Icons.sticky_note_2_outlined, size: 20, color: AppColors.muted),
                            const SizedBox(width: 10),
                            Expanded(child: Text(d.note!, style: const TextStyle(fontSize: 13.5))),
                          ],
                        ),
                      ),
                    ],
                    if (d.receipts.isNotEmpty || d.payments.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(tr('Historique'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Card(child: Column(children: [for (final e in _history(d)) e])),
                    ],
                  ],
                ),
              ),
            ),
            if (canWrite) _ActionBar(d: d, busy: _busy, onReceive: _receive, onPay: _pay, run: _run),
          ],
        ),
      ),
    );
  }

  List<Widget> _history(PurchaseDetail d) {
    final items = <(DateTime, Widget)>[
      for (final r in d.receipts)
        (
          r.receivedAt,
          ListTile(
            leading: Icon(Icons.inventory_rounded, color: AppColors.green),
            title: Text(
              'Marchandise reçue${r.note == null ? '' : ' · ${r.note}'}',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
            subtitle: Text(
              '${dateTime(r.receivedAt)}${r.receivedBy == null ? '' : ' · ${r.receivedBy}'}',
              style: const TextStyle(fontSize: 12),
            ),
            trailing: Text(moneyShort(r.total), style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
      for (final p in d.payments)
        (
          p.paidAt,
          ListTile(
            leading: const Icon(Icons.payments_outlined, color: Color(0xFF1F5BB8)),
            title: Text(
              'Paiement ${p.method?.label ?? ''}'.trim(),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
            subtitle: Text(dateTime(p.paidAt), style: const TextStyle(fontSize: 12)),
            trailing: Text(
              '− ${moneyShort(p.amount)}',
              style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.green),
            ),
          ),
        ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    return [
      for (final (i, e) in items.indexed) ...[
        e.$2,
        if (i < items.length - 1) const Divider(height: 1, indent: 14, endIndent: 14),
      ],
    ];
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.d});
  final PurchaseDetail d;

  @override
  Widget build(BuildContext context) => Glass(
    radius: 22,
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    onTap: () => context.push('/suppliers/${d.supplier.id}'),
    child: Row(
      children: [
        Avatar(
          name: d.supplier.name,
          size: 46,
          bg: AppColors.softOf(const Color(0xFFE6EFFC), const Color(0xFF1F5BB8)),
          fg: AppColors.strongOf(const Color(0xFFE6EFFC), const Color(0xFF1F5BB8)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(d.supplier.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              Text(
                tr('Commandé le {0}', [purchaseDay(d.summary.orderDate)]) +
                    (d.summary.expectedDate == null || !d.status.open
                        ? ''
                        : tr(' · livraison {0}', [purchaseDay(d.summary.expectedDate!)])),
                style: TextStyle(color: AppColors.muted, fontSize: 12.5),
              ),
            ],
          ),
        ),
        PurchaseStatusChip(status: d.status, late: d.summary.late()),
      ],
    ),
  );
}

class _Amounts extends StatelessWidget {
  const _Amounts({required this.d});
  final PurchaseDetail d;

  @override
  Widget build(BuildContext context) {
    final s = d.summary;
    final receivedPart = s.total == 0 ? 0.0 : (s.receivedTotal / s.total).clamp(0.0, 1.0);
    return Sheen(
      radius: 24,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: AuroraBackground(
          tone: AuroraTone.deep,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.receivedTotal > 0 ? tr('Reste à payer') : tr('Total commandé'),
                  style: const TextStyle(color: Color(0xFFCDE9DD), fontSize: 12),
                ),
                Text(
                  money(s.receivedTotal > 0 ? s.due : s.total),
                  style: TextStyle(
                    color: s.receivedTotal > 0 && s.due == 0 ? AppColors.glow : const Color(0xFFFFC28F),
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (s.status != PurchaseStatus.draft && s.status != PurchaseStatus.cancelled) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: receivedPart,
                      minHeight: 7,
                      backgroundColor: Colors.white.withValues(alpha: 0.15),
                      color: AppColors.glow,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      _kv(tr('Commandé'), moneyShort(s.total)),
                      _kv(tr('Reçu'), moneyShort(s.receivedTotal)),
                      _kv(tr('Payé'), moneyShort(s.paid)),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _kv(String k, String v) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$k ',
          style: const TextStyle(color: Color(0xFFCDE9DD), fontSize: 12.5),
        ),
        TextSpan(
          text: v,
          style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

class _LineRow extends StatelessWidget {
  const _LineRow({required this.line, required this.showReceived});
  final PurchaseLine line;
  final bool showReceived;

  @override
  Widget build(BuildContext context) {
    final complete = line.receivedQty >= line.quantity;
    final unit = line.unit == 'pièce' ? '' : ' ${tr(line.unit)}';
    return ListTile(
      title: Text(line.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
      subtitle: Text(
        '${qty(line.quantity)}$unit × ${moneyShort(line.unitCost)}'
        '${showReceived ? tr(' · reçu {0}/{1}', [qty(line.receivedQty), qty(line.quantity)]) : ''}',
        style: TextStyle(
          fontSize: 12.5,
          color: showReceived && complete ? AppColors.green : AppColors.muted,
          fontWeight: showReceived && complete ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      trailing: Text(moneyShort(line.total), style: const TextStyle(fontWeight: FontWeight.w800)),
    );
  }
}

class _ActionBar extends ConsumerWidget {
  const _ActionBar({
    required this.d,
    required this.busy,
    required this.onReceive,
    required this.onPay,
    required this.run,
  });
  final PurchaseDetail d;
  final String? busy;
  final Future<void> Function(PurchaseDetail) onReceive;
  final Future<void> Function(PurchaseDetail) onPay;
  final Future<void> Function(String, Future<void> Function(), {String? done}) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final buttons = <Widget>[
      if (d.status == PurchaseStatus.draft)
        Expanded(
          child: BusyButton(
            label: tr('Passer la commande'),
            accent: true,
            busy: busy == 'confirm',
            onPressed: () =>
                run('confirm', () => ref.read(repoProvider).confirmPurchase(d.id), done: tr('Commande passée')),
          ),
        ),
      if (d.status.canReceive)
        Expanded(
          flex: 3,
          child: BusyButton(label: tr('Marchandise arrivée'), busy: false, onPressed: () => onReceive(d)),
        ),
      if (d.payable > 0 && d.status != PurchaseStatus.draft)
        Expanded(
          flex: 2,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () => onPay(d),
            icon: const Icon(Icons.payments_outlined, size: 18),
            label: Text(tr('Payer')),
          ),
        ),
    ];
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.fromLTRB(10, 4, 10, 8 + MediaQuery.paddingOf(context).bottom),
      child: Glass(
        radius: 28,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            for (final (i, b) in buttons.indexed) ...[b, if (i < buttons.length - 1) const SizedBox(width: 10)],
          ],
        ),
      ),
    );
  }
}

/// Réception : quantités arrivées (tout le reste par défaut), prix réel, paiement au livreur.
class _ReceiveSheet extends ConsumerStatefulWidget {
  const _ReceiveSheet({required this.detail});
  final PurchaseDetail detail;
  @override
  ConsumerState<_ReceiveSheet> createState() => _ReceiveSheetState();
}

class _ReceiveSheetState extends ConsumerState<_ReceiveSheet> {
  final _op = OpKey(); // même clé à chaque essai : pas de doublon
  late final _open = widget.detail.lines.where((l) => l.remaining > 0).toList();
  late final _qty = {for (final l in _open) l.id: TextEditingController(text: qty(l.remaining))};
  late final _cost = {for (final l in _open) l.id: TextEditingController(text: '${l.unitCost}')};
  final _note = TextEditingController();
  final _paid = TextEditingController();
  PayMethod _method = PayMethod.cash;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [..._qty.values, ..._cost.values, _note, _paid]) {
      c.dispose();
    }
    super.dispose();
  }

  double _q(String id) => double.tryParse(_qty[id]!.text.replaceAll(',', '.').replaceAll(RegExp(r'\s'), '')) ?? -1;
  int _c(String id) => int.tryParse(_cost[id]!.text.replaceAll(RegExp(r'\s'), '')) ?? -1;

  int get _value => _open.fold(0, (s, l) {
    final q = _q(l.id);
    final c = _c(l.id);
    return s + (q > 0 && c >= 0 ? (q * c).round() : 0);
  });

  Future<void> _save() async {
    final lines = <({String lineId, double quantity, int unitCost})>[];
    for (final l in _open) {
      final q = _q(l.id);
      final c = _c(l.id);
      if (q < 0 || c < 0) return showInfo(context, tr('Vérifiez la quantité et le prix de « {0} »', [l.name]));
      if (q > l.remaining) {
        return showInfo(context, tr('« {0} » : {1} au maximum restent à recevoir', [l.name, qty(l.remaining)]));
      }
      if (q > 0) lines.add((lineId: l.id, quantity: q, unitCost: c));
    }
    if (lines.isEmpty) return showInfo(context, tr('Indiquez au moins une quantité reçue'));
    final paid = int.tryParse(_paid.text) ?? 0;
    setState(() => _busy = true);
    try {
      await ref
          .read(repoProvider)
          .receivePurchase(
            widget.detail.id,
            lines: lines,
            note: _note.text,
            payment: paid > 0 ? (amount: paid, method: _method) : null,
            key: _op.of([for (final l in lines) l.quantity, paid]),
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, e);
      }
    }
  }

  Widget _sectionTitle(IconData icon, String text, Color color) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 8),
    child: Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Text(
          text,
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: color),
        ),
      ],
    ),
  );

  Widget _line(PurchaseLine l) {
    final q = _q(l.id);
    final c = _c(l.id);
    final sub = q > 0 && c >= 0 ? (q * c).round() : 0;
    final (warnBg, warnFg) = AppColors.tone(AppColors.warnBg, AppColors.warnText);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.surface(0.9),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.glassLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: AppColors.greenSoft, borderRadius: BorderRadius.circular(10)),
                child: Icon(Icons.inventory_2_rounded, size: 18, color: AppColors.green),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(color: warnBg, borderRadius: BorderRadius.circular(20)),
                child: Text(
                  tr('Attendu : {0}', ['${qty(l.remaining)}${l.unit == 'pièce' ? '' : ' ${tr(l.unit)}'}']),
                  style: TextStyle(color: warnFg, fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: Key('rq_${l.id}'),
                  controller: _qty[l.id],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr('Reçu'), isDense: true),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TextField(
                  key: Key('rc_${l.id}'),
                  controller: _cost[l.id],
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(labelText: tr('Prix unitaire'), suffixText: 'F', isDense: true),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          if (sub > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '= ${money(sub)}',
                textAlign: TextAlign.right,
                style: TextStyle(color: AppColors.green, fontWeight: FontWeight.w800),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final paid = int.tryParse(_paid.text) ?? 0;
    final rest = _value - paid;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.88,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [AppColors.green, AppColors.greenDark]),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.local_shipping_rounded, color: AppColors.onGreen),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('La marchandise est arrivée'),
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        tr('Vérifiez ce qui est arrivé et le prix. Le stock se met à jour tout seul.'),
                        style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Expanded(
              child: ListView(
                children: [
                  _sectionTitle(Icons.inventory_2_outlined, tr('Produits reçus'), AppColors.green),
                  for (final l in _open) _line(l),
                  const SizedBox(height: 6),
                  _sectionTitle(Icons.payments_rounded, tr('Payer le livreur'), AppColors.accent),
                  TextField(
                    key: const Key('receivePaid'),
                    controller: _paid,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(labelText: tr('Montant payé maintenant (facultatif)'), suffixText: 'F'),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final m in [PayMethod.cash, ...ref.watch(countryProvider).mobileMoney])
                        PayMethodChip(m, selected: _method == m, onTap: () => setState(() => _method = m)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('receiveNote'),
                    controller: _note,
                    decoration: InputDecoration(
                      labelText: tr('Note (facultatif)'),
                      hintText: tr('Ex. 2 cartons abîmés'),
                      prefixIcon: Icon(Icons.edit_note_rounded),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: AppColors.greenSoft, borderRadius: BorderRadius.circular(16)),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr('Valeur reçue'), style: TextStyle(color: AppColors.greenDark, fontSize: 12)),
                        Text(
                          money(_value),
                          style: TextStyle(color: AppColors.greenDark, fontSize: 20, fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                  if (paid > 0)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          rest > 0 ? tr('Reste à payer') : tr('Tout est payé'),
                          style: TextStyle(color: AppColors.muted, fontSize: 12),
                        ),
                        if (rest > 0)
                          Text(
                            money(rest),
                            style: TextStyle(color: AppColors.warnText, fontSize: 15, fontWeight: FontWeight.w800),
                          ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            BusyButton(
              accent: true,
              icon: Icons.check_circle_rounded,
              label: tr('Valider la réception'),
              busy: _busy,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }
}
