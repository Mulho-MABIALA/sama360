import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/admin_models.dart';
import '../../core/countries.dart';
import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'admin_widgets.dart';

/// Back office : finances de la plateforme (revenus Pro, dépenses, bénéfice, prévisions).
class AdminFinancesScreen extends ConsumerWidget {
  const AdminFinancesScreen({super.key});

  static const _methods = {'en ligne': 'En ligne (Chariow)', 'wave': 'Wave', 'orange_money': 'Orange Money', 'om': 'Orange Money', 'cash': 'Espèces'};
  static const _cycles = {'weekly': 'Semaine', 'monthly': 'Mois', 'yearly': 'Année'};

  Future<void> _addExpense(BuildContext context, WidgetRef ref) async {
    final r = await showDialog<bool>(context: context, builder: (_) => const _ExpenseDialog());
    if (r == true) {
      ref.invalidate(adminFinancesProvider);
      ref.invalidate(adminExpensesProvider);
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, PlatformExpense e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Supprimer « ${e.label} » ?'),
        content: Text('${money(e.amount)} du ${shortDate(e.spentOn)}'),
        actions: dialogActions([
          CancelButton(onPressed: () => Navigator.pop(ctx, false)),
          ConfirmButton(danger: true, label: 'Supprimer', onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(repoProvider).adminDeleteExpense(e.id);
      ref.invalidate(adminFinancesProvider);
      ref.invalidate(adminExpensesProvider);
    } catch (err) {
      if (context.mounted) showError(context, err);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = MediaQuery.sizeOf(context).width >= adminWide;
    final pad = wide ? 28.0 : 16.0;
    final data = ref.watch(adminFinancesProvider);
    final expenses = ref.watch(adminExpensesProvider);
    return AdminShell(
      section: AdminSection.finances,
      title: 'Finances',
      subtitle: 'Revenus, dépenses et bénéfice de XIM',
      actions: [
        IconButton(
          key: const Key('expense_add'),
          tooltip: 'Ajouter une dépense',
          onPressed: () => _addExpense(context, ref),
          icon: const Icon(Icons.add_card_rounded),
        ),
        IconButton(
          tooltip: 'Actualiser',
          onPressed: () {
            ref.invalidate(adminFinancesProvider);
            ref.invalidate(adminExpensesProvider);
          },
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: AsyncView(
        value: data,
        onRetry: () => ref.invalidate(adminFinancesProvider),
        data: (f) {
          final m = f.thisMonth;
          final monthName = DateFormat('MMMM', 'fr').format(m.month);
          final best = f.months.fold(1, (a, x) => [a, x.revenue, x.expenses].reduce((p, q) => p > q ? p : q));
          final cards = <Widget>[
            AdminCard(
              key: const Key('fin_months'),
              title: 'Mois par mois',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Legend(color: AppColors.leaf, label: 'Revenus'),
                  const SizedBox(width: 10),
                  _Legend(color: AppColors.orange, label: 'Dépenses'),
                ],
              ),
              child: SizedBox(
                height: 190,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final x in f.months)
                      Expanded(
                        child: Tooltip(
                          message:
                              '${DateFormat('MMMM yyyy', 'fr').format(x.month)}\nRevenus ${money(x.revenue)}\nDépenses ${money(x.expenses)}\nBénéfice ${money(x.profit)}',
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  _Bar(value: x.revenue, max: best, color: AppColors.leaf),
                                  const SizedBox(width: 2),
                                  _Bar(value: x.expenses, max: best, color: AppColors.orange),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                DateFormat('MMM', 'fr').format(x.month).replaceAll('.', ''),
                                style: TextStyle(color: AppColors.muted, fontSize: 10.5),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            AdminCard(
              title: 'Revenus par source',
              child: _Shares(
                pairs: [for (final (k, v) in f.byMethod) (_methods[k] ?? k, v)],
                color: AppColors.leaf,
                empty: 'Aucun paiement encaissé sur 12 mois',
              ),
            ),
            AdminCard(
              title: 'Revenus par formule',
              child: _Shares(pairs: [for (final (k, v) in f.byCycle) (_cycles[k] ?? k, v)], color: const Color(0xFFB7791F), empty: 'Aucun paiement'),
            ),
            AdminCard(
              title: 'Revenus par pays',
              child: _Shares(
                pairs: [for (final (k, v) in f.byCountry) (Country.fromCode(k).name, v)],
                flags: [for (final (k, _) in f.byCountry) Country.fromCode(k)],
                color: const Color(0xFF2563EB),
                empty: 'Aucun paiement',
              ),
            ),
            AdminCard(
              title: 'Dépenses par catégorie',
              child: _Shares(
                pairs: [for (final (k, v) in f.expensesByCategory) (ExpenseCategory.of(k).label, v)],
                color: AppColors.orange,
                empty: 'Aucune dépense enregistrée',
              ),
            ),
            AdminCard(
              key: const Key('fin_expenses'),
              title: 'Dépenses enregistrées',
              trailing: TextButton.icon(
                onPressed: () => _addExpense(context, ref),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Ajouter'),
              ),
              child: switch (expenses) {
                AsyncData(value: final list) when list.isEmpty => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    'Ajoutez vos frais (hébergement, SMS, publicité…) pour suivre le bénéfice.',
                    style: TextStyle(color: AppColors.muted),
                  ),
                ),
                AsyncData(value: final list) => Column(
                  children: [
                    for (final e in list.take(12))
                      ListTile(
                        key: Key('expense_${e.id}'),
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        leading: CircleAvatar(
                          radius: 17,
                          backgroundColor: AppColors.orange.withValues(alpha: 0.14),
                          child: Icon(e.category.icon, size: 17, color: AppColors.warnText),
                        ),
                        title: Text(e.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('${e.category.label} · ${shortDate(e.spentOn)}${e.note == null ? '' : ' · ${e.note}'}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(money(e.amount), style: const TextStyle(fontWeight: FontWeight.w800)),
                            IconButton(
                              tooltip: 'Supprimer',
                              onPressed: () => _delete(context, ref, e),
                              icon: Icon(Icons.delete_outline_rounded, size: 19, color: AppColors.muted),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                _ => const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
              },
            ),
          ];
          return ListView(
            padding: EdgeInsets.fromLTRB(pad, 0, pad, wide ? 32 : 110),
            children: [
              TileGrid(
                height: 132,
                children: [
                  KpiTile(
                    key: const Key('fin_profit'),
                    icon: Icons.account_balance_wallet_rounded,
                    color: m.profit >= 0 ? const Color(0xFF0F9D6B) : AppColors.danger,
                    label: 'Bénéfice de $monthName',
                    value: moneyShort(m.profit),
                    hint: '${moneyShort(m.revenue)} − ${moneyShort(m.expenses)}',
                  ),
                  KpiTile(
                    icon: Icons.autorenew_rounded,
                    color: const Color(0xFFB7791F),
                    label: 'Revenu mensuel récurrent',
                    value: moneyShort(f.mrr),
                    hint: '${moneyShort(f.mrr * 12)} sur un an',
                  ),
                  KpiTile(
                    icon: Icons.event_repeat_rounded,
                    color: const Color(0xFF2563EB),
                    label: 'Renouvellements à venir (30 j)',
                    value: moneyShort(f.renewalsAmount),
                    hint: '${f.renewalsCount} abonnement${f.renewalsCount > 1 ? 's' : ''}',
                  ),
                  KpiTile(
                    icon: Icons.savings_rounded,
                    color: const Color(0xFF7C3AED),
                    label: 'Depuis le début',
                    value: moneyShort(f.allTimeProfit),
                    hint: '${moneyShort(f.allTimeRevenue)} encaissés · ${f.payingShops} payant${f.payingShops > 1 ? 's' : ''}',
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (wide)
                LayoutBuilder(
                  builder: (context, box) => Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: [
                      SizedBox(width: box.maxWidth, child: cards[0]),
                      for (final c in cards.skip(1)) SizedBox(width: (box.maxWidth - 14) / 2, child: c),
                    ],
                  ),
                )
              else
                for (final c in cards) Padding(padding: const EdgeInsets.only(bottom: 14), child: c),
              const AdminFooter(),
            ],
          );
        },
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 9, height: 9, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
      const SizedBox(width: 4),
      Text(label, style: TextStyle(color: AppColors.muted, fontSize: 12)),
    ],
  );
}

class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.max, required this.color});
  final int value, max;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    width: 9,
    height: value == 0 ? 2 : 4 + 150.0 * value / max,
    decoration: BoxDecoration(
      color: value == 0 ? color.withValues(alpha: 0.25) : color,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
    ),
  );
}

class _Shares extends StatelessWidget {
  const _Shares({required this.pairs, required this.color, required this.empty, this.flags});
  final List<(String, int)> pairs;

  /// Drapeau devant chaque ligne (revenus par pays).
  final List<Country>? flags;
  final Color color;
  final String empty;
  @override
  Widget build(BuildContext context) {
    final total = pairs.fold(0, (a, p) => a + p.$2);
    if (total == 0) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Text(empty, style: TextStyle(color: AppColors.muted)),
      );
    }
    return Column(
      children: [
        for (final (i, (label, v)) in pairs.indexed)
          ShareBar(
            label: label,
            value: money(v),
            ratio: v / total,
            color: color,
            leading: flags == null ? null : CountryFlag(flags![i], width: 18),
          ),
      ],
    );
  }
}

class _ExpenseDialog extends ConsumerStatefulWidget {
  const _ExpenseDialog();
  @override
  ConsumerState<_ExpenseDialog> createState() => _ExpenseDialogState();
}

class _ExpenseDialogState extends ConsumerState<_ExpenseDialog> {
  final _label = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  ExpenseCategory _category = ExpenseCategory.hosting;
  DateTime _day = DateTime.now();
  bool _busy = false;

  int? get _value => int.tryParse(_amount.text.replaceAll(RegExp(r'\D'), ''));

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await ref.read(repoProvider).adminAddExpense(
        label: _label.text.trim(),
        category: _category,
        amount: _value!,
        spentOn: _day,
        note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ok = _label.text.trim().length >= 2 && (_value ?? 0) > 0 && !_busy;
    return AlertDialog(
      title: const Text('Nouvelle dépense'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('expense_label'),
              controller: _label,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Libellé (ex. Render, SMS Orange)'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('expense_amount'),
              controller: _amount,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Montant', suffixText: 'F'),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<ExpenseCategory>(
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'Catégorie'),
              items: [for (final c in ExpenseCategory.values) DropdownMenuItem(value: c, child: Text(c.label))],
              onChanged: (c) => setState(() => _category = c ?? _category),
            ),
            const SizedBox(height: 10),
            Glass(
              radius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  const Icon(Icons.event_rounded, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text(longDate(_day))),
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _day,
                        firstDate: DateTime(2025),
                        lastDate: DateTime.now(),
                      );
                      if (d != null) setState(() => _day = d);
                    },
                    child: const Text('Changer'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'Note (facultatif)')),
          ],
        ),
      ),
      actions: dialogActions([
        CancelButton(onPressed: () => Navigator.pop(context, false)),
        ConfirmButton(label: 'Enregistrer', onPressed: ok ? _save : null),
      ]),
    );
  }
}
