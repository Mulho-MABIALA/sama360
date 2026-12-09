import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/offline/pending_sales.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../offline/offline_ui.dart';
import '../../core/i18n.dart';

/// Recherche d'un reçu par son numéro (« 42 » ou « VEN-2026-0042 »), tous les jours confondus.
final saleSearchProvider = FutureProvider.autoDispose.family<List<SaleSummary>, String>(
  (ref, q) => ref.watch(repoProvider).salesByNumber(q),
);

/// Période de l'historique des ventes, et clé (du, au, seulement mes ventes).
enum _Period { today, yesterday, week, month, custom }

/// Historique des ventes (aujourd'hui par défaut) : retrouver une vente et renvoyer son reçu.
class SalesHistoryScreen extends ConsumerStatefulWidget {
  const SalesHistoryScreen({super.key});

  @override
  ConsumerState<SalesHistoryScreen> createState() => _SalesHistoryScreenState();
}

class _SalesHistoryScreenState extends ConsumerState<SalesHistoryScreen> {
  final _search = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Widget _searchField() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
    child: TextField(
      key: const Key('sale_search'),
      controller: _search,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: tr('N° de reçu (ex. 42)'),
        prefixIcon: const Icon(Icons.receipt_long_rounded),
        suffixIcon: _q.isEmpty
            ? null
            : IconButton(
                tooltip: tr('Effacer'),
                icon: const Icon(Icons.close_rounded),
                onPressed: () => setState(() {
                  _search.clear();
                  _q = '';
                }),
              ),
      ),
      onChanged: (v) => setState(() => _q = v.trim()),
    ),
  );

  Widget _results() => AsyncView<List<SaleSummary>>(
    value: ref.watch(saleSearchProvider(_q)),
    onRetry: () => ref.invalidate(saleSearchProvider(_q)),
    data: (found) => found.isEmpty
        ? Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              tr('Aucun reçu n° {0}', [_q]),
              key: const Key('sale_search_empty'),
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted),
            ),
          )
        : ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [for (final s in found) _SaleTile(sale: s, showSeller: true)],
          ),
  );

  _Period _period = _Period.today;
  DateTimeRange? _custom;
  final _more = <SaleSummary>[];
  String? _next;
  bool _loadingMore = false;

  DateTime get _today => DateUtils.dateOnly(DateTime.now());

  DateTimeRange get _range => switch (_period) {
    _Period.today => DateTimeRange(start: _today, end: _today),
    _Period.yesterday => DateTimeRange(
      start: _today.subtract(const Duration(days: 1)),
      end: _today.subtract(const Duration(days: 1)),
    ),
    _Period.week => DateTimeRange(start: _today.subtract(const Duration(days: 6)), end: _today),
    _Period.month => DateTimeRange(start: _today.subtract(const Duration(days: 29)), end: _today),
    _Period.custom => _custom ?? DateTimeRange(start: _today, end: _today),
  };

  void _select(_Period p) => setState(() {
    _period = p;
    _more.clear();
    _next = null;
  });

  Future<void> _pickRange() async {
    final pro = ref.read(currentBusinessProvider).value?.isPro ?? false;
    final r = await showDateRangePicker(
      context: context,
      locale: Locale(appLang),
      firstDate: pro ? DateTime(2024) : _today.subtract(const Duration(days: 29)),
      lastDate: _today,
      initialDateRange: _custom,
      helpText: tr('Choisir la période'),
      saveText: tr('Voir'),
    );
    if (r == null) return;
    setState(() {
      _custom = r;
      _period = _Period.custom;
      _more.clear();
      _next = null;
    });
  }

  Future<void> _loadMore(SalesHistoryKey key, String cursor) async {
    setState(() => _loadingMore = true);
    try {
      final page = await ref.read(repoProvider).salesBetween(key.$1, key.$2, mine: key.$3, cursor: cursor);
      setState(() {
        _more.addAll(page.sales);
        _next = page.next;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  String _rangeLabel(DateTimeRange r) {
    final f = DateFormat('d MMM', appLocale);
    return r.start == r.end
        ? DateFormat('EEEE d MMMM', appLocale).format(r.start)
        : '${f.format(r.start)} – ${f.format(r.end)}';
  }

  Widget _periods() {
    final chips = [
      (_Period.today, tr("Aujourd'hui")),
      (_Period.yesterday, tr('Hier')),
      (_Period.week, tr('7 jours')),
      (_Period.month, tr('30 jours')),
    ];
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final (p, label) in chips)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Pill(key: Key('period_${p.name}'), label: label, selected: _period == p, onTap: () => _select(p)),
            ),
          Pill(
            key: const Key('period_custom'),
            icon: Icons.date_range_rounded,
            label: _period == _Period.custom && _custom != null ? _rangeLabel(_custom!) : tr('Dates…'),
            selected: _period == _Period.custom,
            onTap: _pickRange,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final manager = ref.can('reports:read');
    final range = _range;
    final SalesHistoryKey key = (range.start, range.end, !manager);
    final first = ref.watch(salesHistoryProvider(key));
    final isToday = _period == _Period.today;
    final single = range.start == range.end;
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(
          manager ? tr('Historique des ventes') : tr('Mes ventes'),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: Column(
        children: [
          _searchField(),
          if (_q.isEmpty) ...[_periods(), const SizedBox(height: 10)],
          Expanded(
            child: _q.isNotEmpty
                ? _results()
                : AsyncView<SalesPage>(
                    value: first,
                    onRetry: () => ref.invalidate(salesHistoryProvider(key)),
                    data: (page) {
                      final list = [...page.sales, ..._more];
                      final next = _more.isEmpty ? page.next : _next;
                      // Plusieurs vendeurs : on indique qui a fait chaque vente
                      final showSeller = list.map((s) => s.cashierName).whereType<String>().toSet().length > 1;
                      final children = <Widget>[];
                      DateTime? day;
                      for (final s in list) {
                        final d = DateUtils.dateOnly(s.soldAt.toLocal());
                        if (!single && d != day) {
                          day = d;
                          children.add(_DayHeader(day: d, sales: list));
                        }
                        children.add(_SaleTile(sale: s, showSeller: showSeller));
                      }
                      return RefreshIndicator(
                        onRefresh: () async {
                          _select(_period);
                          ref.invalidate(salesHistoryProvider(key));
                          ref.invalidate(_repaymentsProvider);
                        },
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: StatTile(label: tr('Ventes'), value: '${page.count}'),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: StatTile(
                                    label: tr("Chiffre d'affaires"),
                                    value: moneyShort(page.amount),
                                    money: true,
                                  ),
                                ),
                              ],
                            ),
                            if (page.due > 0)
                              Padding(
                                padding: const EdgeInsets.only(top: 6, left: 4),
                                child: Text(
                                  tr('Dont {0} encore dû', [moneyShort(page.due)]),
                                  key: const Key('history_due'),
                                  style: TextStyle(color: AppColors.warnText, fontWeight: FontWeight.w700),
                                ),
                              ),
                            const SizedBox(height: 12),
                            const _PendingVoids(),
                            if (isToday) const PendingSalesSection(),
                            // Les dettes remboursées sur la période : de l'argent encaissé, même sans vente
                            _RepaymentsSection(from: range.start, to: range.end),
                            if (list.isEmpty && (!isToday || ref.watch(pendingForBusinessProvider).isEmpty))
                              isToday
                                  ? EmptyHint(
                                      key: const Key('sales_empty'),
                                      icon: Icons.point_of_sale_rounded,
                                      title: tr('Aucune vente aujourd’hui pour l’instant'),
                                      text: tr('Chaque vente encaissée apparaît ici, avec son reçu.'),
                                      actions: [
                                        if (ref.can('sales:create'))
                                          FilledButton.icon(
                                            onPressed: () => context.go('/pos'),
                                            icon: const Icon(Icons.add_shopping_cart_rounded),
                                            label: Text(tr('Faire une vente')),
                                          ),
                                      ],
                                    )
                                  : Padding(
                                      padding: const EdgeInsets.all(32),
                                      child: Text(
                                        tr('Aucune vente sur cette période.'),
                                        textAlign: TextAlign.center,
                                        style: TextStyle(color: AppColors.muted),
                                      ),
                                    ),
                            ...children,
                            if (next != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: OutlinedButton(
                                  key: const Key('history_more'),
                                  onPressed: _loadingMore ? null : () => _loadMore(key, next),
                                  child: Text(_loadingMore ? tr('Chargement…') : tr('Voir plus de ventes')),
                                ),
                              ),
                            if (!(ref.watch(currentBusinessProvider).value?.isPro ?? true))
                              Padding(
                                padding: const EdgeInsets.only(top: 16),
                                child: InkWell(
                                  key: const Key('history_pro'),
                                  onTap: () => context.push('/pro?feature=history'),
                                  child: Text(
                                    tr(
                                      'Offre gratuite : historique des 30 derniers jours. Avec Pro, tout l’historique.',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Une vente de la liste (aujourd'hui ou résultat de recherche).
typedef _Range = (DateTime, DateTime);

final _repaymentsProvider = FutureProvider.autoDispose.family<List<Repayment>, _Range>(
  (ref, r) => ref.watch(repoProvider).repaymentsBetween(r.$1, r.$2),
);

/// « Dettes remboursées » : les clients qui ont payé ce qu'ils devaient sur la période.
class _RepaymentsSection extends ConsumerWidget {
  const _RepaymentsSection({required this.from, required this.to});
  final DateTime from;
  final DateTime to;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(_repaymentsProvider((from, to))).value ?? const <Repayment>[];
    if (list.isEmpty) return const SizedBox.shrink();
    final total = list.fold<int>(0, (s, r) => s + r.amount);
    return Padding(
      key: const Key('history_repayments'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Glass(
        radius: 20,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.savings_rounded, color: AppColors.green, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tr('Dettes remboursées ({0})', [list.length]),
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                ),
                Text(
                  '+${moneyShort(total)}',
                  style: TextStyle(color: AppColors.green, fontWeight: FontWeight.w900, fontSize: 15),
                ),
              ],
            ),
            const SizedBox(height: 4),
            for (final r in list)
              ListTile(
                key: Key('repayment_${r.id}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Avatar(name: r.customerName, bg: AppColors.greenSoft, fg: AppColors.green),
                title: Text(r.customerName, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                  [
                    DateFormat('HH:mm').format(r.occurredAt.toLocal()),
                    PayMethod.fromApi(r.method)?.label ?? r.method,
                    ?r.cashierName,
                  ].join(' · '),
                ),
                trailing: Text(
                  '+${moneyShort(r.amount)}',
                  style: TextStyle(color: AppColors.green, fontWeight: FontWeight.w800),
                ),
                onTap: () => context.push('/customers/${r.customerId}'),
              ),
          ],
        ),
      ),
    );
  }
}

class _SaleTile extends StatelessWidget {
  const _SaleTile({required this.sale, this.showSeller = false});
  final SaleSummary sale;
  final bool showSeller;

  @override
  Widget build(BuildContext context) {
    final s = sale;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          // Reçu en relief, vert (annulée : rouge barré)
          leading: GlossyOrb(
            icon: s.status == 'voided' ? Icons.block_rounded : Icons.receipt_long_rounded,
            color: s.status == 'voided' ? AppColors.danger : const Color(0xFF0E9F6E),
            size: 44,
          ),
          title: Text(
            s.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: _subtitle(
            s,
            [
              DateFormat('HH:mm', appLocale).format(s.soldAt.toLocal()),
              // Le numéro reste visible, en petit
              if (s.title != s.number) s.number,
              if (s.customerName != null && s.firstItem != null) s.firstItem!,
              if (showSeller && s.cashierName != null) tr('par {0}', [firstName(s.cashierName!)]),
              if (s.status == 'voided') tr('Annulée'),
            ].join(' · '),
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                moneyShort(s.total),
                style: TextStyle(
                  fontSize: 16,
                  // Le montant ressort : vert, annulé gris
                  color: s.status == 'voided' ? AppColors.muted : AppColors.green,
                  fontWeight: FontWeight.w900,
                  decoration: s.status == 'voided' ? TextDecoration.lineThrough : null,
                ),
              ),
              if (s.outstanding > 0 && s.status != 'voided')
                Text(
                  tr('Reste {0}', [moneyShort(s.outstanding)]),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.warnText),
                )
              else if (s.due > 0 && s.status != 'voided')
                Text(
                  tr('Crédit soldé'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.green),
                ),
            ],
          ),
          onTap: () => context.push('/sales/${s.id}'),
        ),
      ),
    );
  }
}

Widget _subtitle(SaleSummary s, String text) => s.voidPending
    ? Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text),
          Text(
            tr('Annulation demandée'),
            style: TextStyle(color: AppColors.warnText, fontWeight: FontWeight.w800, fontSize: 12.5),
          ),
        ],
      )
    : Text(text);

/// Gérant : les ventes dont un vendeur demande l'annulation, en haut de la liste.
class _PendingVoids extends ConsumerWidget {
  const _PendingVoids();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(pendingVoidsProvider).value ?? const [];
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      key: const Key('pending_voids'),
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text(
              list.length == 1 ? tr('1 demande d’annulation') : tr('{0} demandes d’annulation', [list.length]),
              style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.warnText),
            ),
          ),
          for (final s in list) _SaleTile(sale: s, showSeller: true),
        ],
      ),
    );
  }
}

/// En-tête d'une journée dans l'historique : « Lundi 30 novembre · 4 ventes · 85 000 F ».
class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.day, required this.sales});
  final DateTime day;
  final List<SaleSummary> sales;

  @override
  Widget build(BuildContext context) {
    final done = sales.where((s) => s.status == 'completed' && DateUtils.dateOnly(s.soldAt.toLocal()) == day);
    final total = done.fold(0, (t, s) => t + s.total);
    final today = DateUtils.dateOnly(DateTime.now());
    final label = day == today
        ? tr("Aujourd'hui")
        : day == today.subtract(const Duration(days: 1))
        ? tr('Hier')
        : toBeginningOfSentenceCase(DateFormat('EEEE d MMMM', appLocale).format(day));
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          ),
          Text(
            (done.length > 1 ? tr('{0} ventes · ', [done.length]) : tr('{0} vente · ', [done.length])),
            style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w600),
          ),
          Text(
            moneyShort(total),
            style: TextStyle(color: AppColors.green, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}
