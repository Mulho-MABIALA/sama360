import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/pin_screen.dart' show confirmSensitive;
import '../../core/privacy.dart';
import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../core/op_key.dart';
import '../../core/i18n.dart';

String hourOf(DateTime d) => DateFormat('HH:mm', appLocale).format(d.toLocal());

/// Ma caisse : ouverture avec fond de caisse, attendu en direct, entrées et sorties, clôture.
class CashScreen extends ConsumerWidget {
  const CashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(cashCurrentProvider);
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(tr('Ma caisse'), style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: tr('Historique des caisses'),
            icon: const Icon(Icons.history_rounded),
            onPressed: () => context.push('/cash/history'),
          ),
        ],
      ),
      body: AsyncView<CashSession?>(
        value: current,
        onRetry: () => ref.invalidate(cashCurrentProvider),
        data: (s) => s == null ? const _OpenForm() : _OpenSession(session: s),
      ),
    );
  }
}

class _OpenForm extends ConsumerStatefulWidget {
  const _OpenForm();
  @override
  ConsumerState<_OpenForm> createState() => _OpenFormState();
}

class _OpenFormState extends ConsumerState<_OpenForm> {
  final _float = TextEditingController();
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _float.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    setState(() => _busy = true);
    try {
      await ref.read(repoProvider).openCash(openingFloat: int.tryParse(_float.text) ?? 0, note: _note.text);
      refreshCash(ref);
      if (mounted) showInfo(context, tr('Caisse ouverte : bonnes ventes !'));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
    children: [
      Glass(
        radius: 26,
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: GlossyOrb(icon: Icons.point_of_sale_rounded, color: AppColors.green, size: 68),
            ),
            const SizedBox(height: 14),
            Text(
              tr('Ouvrir la caisse'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              tr(
                'Comptez la monnaie de départ. Le soir, XIM vous dira combien vous devez avoir '
                'en espèces, Wave et Orange Money.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted, height: 1.4),
            ),
            const SizedBox(height: 18),
            TextField(
              key: const Key('openingFloat'),
              controller: _float,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(labelText: tr('Fond de caisse (espèces)'), suffixText: 'F'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final v in const [0, 5000, 10000, 20000, 50000])
                  Pill(
                    label: v == 0 ? tr('Aucun') : moneyShort(v),
                    selected: (int.tryParse(_float.text) ?? 0) == v,
                    onTap: () => setState(() => _float.text = v == 0 ? '' : '$v'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('openingNote'),
              controller: _note,
              decoration: InputDecoration(labelText: tr('Note (facultatif)')),
            ),
            const SizedBox(height: 18),
            BusyButton(label: tr('Ouvrir ma caisse'), busy: _busy, onPressed: _open),
          ],
        ),
      ),
    ],
  );
}

class _OpenSession extends ConsumerWidget {
  const _OpenSession({required this.session});
  final CashSession session;

  Future<void> _movement(BuildContext context, WidgetRef ref, bool isIn) async {
    final done = await showModalBottomSheet<bool>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _MovementSheet(isIn: isIn, cash: session.report.expectedCash),
    );
    if (done == true && context.mounted) {
      refreshCash(ref);
      showInfo(context, isIn ? tr('Entrée enregistrée') : tr('Sortie enregistrée'));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = session.report;
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async => refreshCash(ref),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Sheen(
                  radius: 26,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(26),
                    child: AuroraBackground(
                      tone: AuroraTone.deep,
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.circle, size: 10, color: AppColors.glow),
                                const SizedBox(width: 6),
                                Text(
                                  tr('Ouverte à {0} · {1}', [hourOf(session.openedAt), session.number]),
                                  style: const TextStyle(color: Color(0xFFCDE9DD), fontSize: 12.5),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            LabelWithEye(
                              tr('Espèces attendues'),
                              style: TextStyle(color: Color(0xFFCDE9DD), fontSize: 12.5),
                            ),
                            MaskedText(
                              money(r.expectedCash),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 32,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.6,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 16,
                              runSpacing: 4,
                              children: [
                                _kv(tr('Ventes'), '${r.salesCount} · ${moneyShort(r.salesTotal)}'),
                                if (r.creditTotal > 0) _kv(tr('À crédit'), moneyShort(r.creditTotal)),
                                _kv(tr('Fond'), moneyShort(session.openingFloat)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(tr('Ce que vous devez avoir'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                for (final m in r.methods)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: CashMethodTile(line: m),
                  ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _movement(context, ref, true),
                        icon: const Icon(Icons.add_circle_outline_rounded),
                        label: Text(tr('Entrée')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _movement(context, ref, false),
                        icon: const Icon(Icons.remove_circle_outline_rounded),
                        label: Text(tr('Sortie')),
                      ),
                    ),
                  ],
                ),
                if (session.movements.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(tr('Entrées et sorties'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  CashMovementsCard(movements: session.movements),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(10, 4, 10, 8 + MediaQuery.paddingOf(context).bottom),
          child: Glass(
            radius: 28,
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              onPressed: () => context.push('/cash/close'),
              icon: const Icon(Icons.lock_clock_rounded),
              label: Text(tr('Fermer la caisse')),
            ),
          ),
        ),
      ],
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

/// Attendu d'un moyen de paiement, avec le détail (fond, ventes, dépenses…) à déplier.
class CashMethodTile extends StatelessWidget {
  const CashMethodTile({super.key, required this.line});
  final CashMethodLine line;

  @override
  Widget build(BuildContext context) => Glass(
    radius: 18,
    padding: EdgeInsets.zero,
    child: Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        shape: const RoundedRectangleBorder(),
        leading: PayLogo(line.method, size: 26, color: AppColors.green),
        title: Text(line.method.label, style: const TextStyle(fontWeight: FontWeight.w700)),
        trailing: Text(
          money(line.expected),
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: AppColors.green),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          for (final (label, amount) in line.breakdown)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(label, style: TextStyle(color: AppColors.muted, fontSize: 13)),
                  ),
                  Text(
                    '${amount < 0 ? '−' : '+'} ${moneyShort(amount.abs())}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: amount < 0 ? AppColors.danger : AppColors.green,
                    ),
                  ),
                ],
              ),
            ),
          if (line.breakdown.isEmpty)
            Text(tr('Aucun mouvement'), style: TextStyle(color: AppColors.muted, fontSize: 13)),
        ],
      ),
    ),
  );
}

class CashMovementsCard extends StatelessWidget {
  const CashMovementsCard({super.key, required this.movements});
  final List<CashMovement> movements;

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        for (final (i, m) in movements.indexed) ...[
          ListTile(
            leading: Icon(
              m.isIn ? Icons.south_west_rounded : Icons.north_east_rounded,
              color: m.isIn ? AppColors.green : AppColors.danger,
            ),
            title: Text(m.reason, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            subtitle: Text(
              '${hourOf(m.createdAt)}${m.createdByName == null ? '' : ' · ${m.createdByName}'}',
              style: const TextStyle(fontSize: 12),
            ),
            trailing: Text(
              '${m.isIn ? '+' : '−'} ${moneyShort(m.amount)}',
              style: TextStyle(fontWeight: FontWeight.w800, color: m.isIn ? AppColors.green : AppColors.danger),
            ),
          ),
          if (i < movements.length - 1) const Divider(height: 1, indent: 14, endIndent: 14),
        ],
      ],
    ),
  );
}

class _MovementSheet extends ConsumerStatefulWidget {
  const _MovementSheet({required this.isIn, required this.cash});
  final bool isIn;
  final int cash;
  @override
  ConsumerState<_MovementSheet> createState() => _MovementSheetState();
}

class _MovementSheetState extends ConsumerState<_MovementSheet> {
  final _op = OpKey(); // même clé à chaque essai : pas de doublon
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  bool _busy = false;

  List<String> get _presets => widget.isIn
      ? [tr('Appoint du gérant'), tr('Monnaie ajoutée')]
      : [tr('Dépôt à la banque'), tr('Remis au gérant'), tr('Monnaie rendue')];

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final a = int.tryParse(_amount.text) ?? 0;
    if (a <= 0) return showInfo(context, tr('Indiquez le montant'));
    if (_reason.text.trim().length < 3) return showInfo(context, tr('Indiquez la raison'));
    if (!widget.isIn && a > widget.cash) {
      return showInfo(context, tr('Il n’y a que {0} en espèces dans la caisse', [money(widget.cash)]));
    }
    // Sortie d'argent : le code secret protège la caisse
    final action = tr('Sortie de caisse de {0}', [money(a)]);
    if (!widget.isIn && !await confirmSensitive(context, ref, action: action)) return;
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(repoProvider)
          .cashMovement(isIn: widget.isIn, amount: a, reason: _reason.text, key: _op.of([a, _reason.text.trim()]));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.isIn ? tr('Entrée d’argent') : tr('Sortie d’argent'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        Text(
          widget.isIn
              ? tr('Espèces ajoutées dans la caisse (hors ventes)')
              : tr('Espèces retirées de la caisse (hors dépenses : utilisez « Dépense »)'),
          style: TextStyle(color: AppColors.muted, fontSize: 13),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('movementAmount'),
          controller: _amount,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: tr('Montant'), suffixText: 'F'),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('movementReason'),
          controller: _reason,
          decoration: InputDecoration(labelText: tr('Raison')),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in _presets)
              Pill(label: p, selected: _reason.text == p, onTap: () => setState(() => _reason.text = p)),
          ],
        ),
        const SizedBox(height: 16),
        BusyButton(label: tr('Enregistrer'), busy: _busy, onPressed: _save),
      ],
    ),
  );
}
