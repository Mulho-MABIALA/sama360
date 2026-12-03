import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/admin_models.dart';
import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../home/monument.dart' show MonumentBackdrop, MonumentChip;
import '../team/team_screen.dart' show openUrlProvider;
import 'admin_widgets.dart';

/// Back office : vue d'ensemble de XIM (boutiques, abonnements, revenus).
class AdminDashboardScreen extends ConsumerStatefulWidget {
  const AdminDashboardScreen({super.key});
  @override
  ConsumerState<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends ConsumerState<AdminDashboardScreen> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(adminOverviewProvider(_days));
    final wide = MediaQuery.sizeOf(context).width >= adminWide;
    return AdminShell(
      section: AdminSection.dashboard,
      title: 'Tableau de bord',
      subtitle: 'Toute l’activité de XIM',
      actions: [
        IconButton(
          tooltip: 'Actualiser',
          onPressed: () => ref.invalidate(adminOverviewProvider(_days)),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: RefreshIndicator(
        onRefresh: () => ref.refresh(adminOverviewProvider(_days).future),
        child: AsyncView<AdminOverview>(
          value: data,
          onRetry: () => ref.invalidate(adminOverviewProvider(_days)),
          data: (o) => ListView(
            padding: EdgeInsets.fromLTRB(wide ? 28 : 16, 0, wide ? 28 : 16, wide ? 32 : 110),
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (d, label) in const [(7, '7 jours'), (30, '30 jours'), (90, '3 mois'), (365, '1 an')])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Pill(
                          key: Key('admin_days_$d'),
                          label: label,
                          selected: _days == d,
                          onTap: () => setState(() => _days = d),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (o.pendingPayments > 0) ...[_PendingBanner(count: o.pendingPayments), const SizedBox(height: 14)],
              if (o.newFeedback > 0) ...[
                _PendingBanner(
                  key: const Key('admin_feedback_banner'),
                  count: o.newFeedback,
                  text:
                      '${o.newFeedback} nouvelle${o.newFeedback > 1 ? 's' : ''} suggestion${o.newFeedback > 1 ? 's' : ''} de commerçants',
                  icon: Icons.lightbulb_rounded,
                  path: '/admin/feedback',
                ),
                const SizedBox(height: 14),
              ],
              _Hero(o: o),
              const SizedBox(height: 14),
              TileGrid(
                children: [
                  KpiTile(
                    key: const Key('kpi_shops'),
                    icon: Icons.storefront_rounded,
                    color: const Color(0xFF0F9D6B),
                    label: 'Boutiques',
                    value: '${o.businesses}',
                    hint: '+${o.newBusinesses} sur la période',
                    change: AdminOverview.change(o.newBusinesses, o.newPrevious),
                    onTap: () => context.pushReplacement('/admin/merchants'),
                  ),
                  KpiTile(
                    icon: Icons.bolt_rounded,
                    color: const Color(0xFFEA580C),
                    label: 'Actives (7 j)',
                    value: '${o.active7}',
                    hint: o.businesses == 0 ? '—' : '${(o.active7 * 100 / o.businesses).round()} % ont vendu',
                  ),
                  KpiTile(
                    icon: Icons.workspace_premium_rounded,
                    color: const Color(0xFFB7791F),
                    label: 'Clients Pro',
                    value: '${o.plans[AdminPlan.active]}',
                    hint: '${o.plans[AdminPlan.trial]} en essai',
                  ),
                  KpiTile(
                    icon: Icons.people_alt_rounded,
                    color: const Color(0xFF2563EB),
                    label: 'Utilisateurs',
                    value: '${o.users}',
                    hint: '${o.everSold} boutiques ont déjà vendu',
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (o.funnel.signedUp > 0) ...[_Funnel(f: o.funnel, wide: wide), const SizedBox(height: 14)],
              _Columns(
                wide: wide,
                left: [
                  if (o.weeks.isNotEmpty) _Weeks(o: o),
                  AdminCard(
                    title: 'Revenus Pro',
                    trailing: Text(
                      '${o.paymentsCount} paiement${o.paymentsCount > 1 ? 's' : ''}',
                      style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                    ),
                    child: o.revenueByDay.every((d) => d.value == 0)
                        ? const _Empty(
                            key: Key('admin_revenue_chart'),
                            icon: Icons.workspace_premium_rounded,
                            text: 'Aucun abonnement payé sur la période',
                          )
                        : DailyChart(
                            key: const Key('admin_revenue_chart'),
                            bars: true,
                            points: o.revenueByDay,
                            color: const Color(0xFFB7791F),
                            format: moneyShort,
                          ),
                  ),
                  AdminCard(
                    title: 'Nouvelles boutiques',
                    trailing: Text(
                      '+${o.newBusinesses} sur la période',
                      style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                    ),
                    child: o.signupsByDay.every((d) => d.value == 0)
                        ? const _Empty(icon: Icons.storefront_rounded, text: 'Aucune inscription sur la période')
                        : DailyChart(
                            bars: true,
                            points: o.signupsByDay,
                            color: AppColors.leaf,
                            format: (v) => '$v boutique${v > 1 ? 's' : ''}',
                          ),
                  ),
                  if (o.top.isNotEmpty) _TopShops(o: o),
                ],
                // À relancer : en tête de la colonne de droite sur bureau, juste après le parcours sur téléphone
                lead: [_ToReach(o: o)],
                right: [
                  if (o.trialsEnding.isNotEmpty) _TrialsEnding(o: o),
                  AdminCard(
                    title: 'Abonnements',
                    child: Donut(
                      center: '${o.businesses}',
                      parts: [
                        for (final p in [AdminPlan.active, AdminPlan.trial, AdminPlan.expired, AdminPlan.free])
                          (label: p.label, value: o.plans[p] ?? 0, color: PlanBadge.colorOf(p)),
                      ],
                    ),
                  ),
                  AdminCard(
                    title: 'Pays',
                    child: Column(
                      children: [
                        for (final c in o.countries)
                          ShareBar(
                            leading: CountryFlag(c.country, width: 20),
                            label: c.country.name,
                            value: '${c.count}',
                            ratio: o.businesses == 0 ? 0 : c.count / o.businesses,
                            color: AppColors.leaf,
                          ),
                      ],
                    ),
                  ),
                  _Latest(o: o),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Deux colonnes sur bureau, une seule sur téléphone.
class _Columns extends StatelessWidget {
  const _Columns({required this.wide, required this.left, required this.right, this.lead = const []});
  final bool wide;
  final List<Widget> lead, left, right;

  List<Widget> _spaced(List<Widget> w) => [
    for (var i = 0; i < w.length; i++) ...[if (i > 0) const SizedBox(height: 14), w[i]],
  ];

  @override
  Widget build(BuildContext context) {
    if (!wide) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _spaced([...lead, ...left, ...right]));
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _spaced(left)),
        ),
        const SizedBox(width: 14),
        Expanded(
          flex: 2,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _spaced([...lead, ...right])),
        ),
      ],
    );
  }
}

class _PendingBanner extends StatelessWidget {
  const _PendingBanner({
    super.key = const Key('admin_pending_banner'),
    required this.count,
    this.text,
    this.icon = Icons.hourglass_top_rounded,
    this.path = '/admin/payments',
  });
  final int count;
  final String? text;
  final IconData icon;
  final String path;
  @override
  Widget build(BuildContext context) => Glass(
    radius: 20,
    tint: AppColors.orange,
    onTap: () => context.pushReplacement(path),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    child: Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.orange.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: AppColors.warnText, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text ?? '$count paiement${count > 1 ? 's' : ''} par transfert à vérifier',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        Icon(Icons.chevron_right_rounded, color: AppColors.muted),
      ],
    ),
  );
}

/// Carte vert profond : ce que XIM encaisse.
class _Hero extends StatelessWidget {
  const _Hero({required this.o});
  final AdminOverview o;

  @override
  Widget build(BuildContext context) {
    const muted = Color(0xFFCDE9DD);
    final change = AdminOverview.change(o.revenue, o.revenuePrevious);
    Widget stat(String label, String value, {Color color = Colors.white}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: muted, fontSize: 11.5)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 17),
          ),
        ),
      ],
    );
    final period = o.days == 365 ? '1 an' : '${o.days} jours';
    final neverPaid = o.revenueAllTime == 0;
    Widget big(String label, String value, String sub, {Key? key, Widget? chip}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: muted, fontSize: 12.5)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            key: key,
            style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: -1),
          ),
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            if (chip != null) ...[chip, const SizedBox(width: 8)],
            Flexible(
              child: Text(
                sub,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: muted, fontSize: 12),
              ),
            ),
          ],
        ),
      ],
    );
    final xim = big(
      'Encaissé par XIM · $period',
      moneyShort(o.revenue),
      neverPaid
          ? 'Pas encore d’abonnement payé · ${o.plans[AdminPlan.trial] ?? 0} boutiques en essai'
          : 'contre ${moneyShort(o.revenuePrevious)} la période précédente',
      key: const Key('admin_revenue'),
      chip: change == null ? null : TrendChip(pct: change, onDark: true),
    );
    final merchants = big(
      'Vendu par les commerçants · 30 jours',
      moneyShort(o.gmv30),
      '${o.sales30} vente${o.sales30 > 1 ? 's' : ''} dans ${o.everSold} boutique${o.everSold > 1 ? 's' : ''}',
      key: const Key('admin_gmv'),
    );
    return Sheen(
      radius: 26,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: AuroraBackground(
          tone: AuroraTone.deep,
          child: Stack(
            children: [
              // Image du jour (monument ou fête), comme sur l'accueil de l'app
              const Positioned.fill(child: MonumentBackdrop()),
              // Voile plus sombre à gauche : les chiffres restent lisibles sur toutes les photos
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      // Téléphone : le texte couvre toute la largeur, voile plus uniforme
                      colors: MediaQuery.sizeOf(context).width < 600
                          ? const [Color(0xB3052A1F), Color(0x99052A1F), Color(0x80052A1F)]
                          : const [Color(0xB3052A1F), Color(0x59052A1F), Color(0x0D052A1F)],
                    ),
                  ),
                ),
              ),
              const Positioned(top: 14, right: 14, child: MonumentChip()),
              Container(
                width: double.infinity,
                // Téléphone : place pour l'étiquette de la photo au-dessus des chiffres
                padding: MediaQuery.sizeOf(context).width < 600
                    ? const EdgeInsets.fromLTRB(20, 60, 20, 20)
                    : const EdgeInsets.fromLTRB(24, 30, 24, 30),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(
                      builder: (context, c) => c.maxWidth >= 560
                          ? IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(child: xim),
                                  Container(
                                    width: 1,
                                    margin: const EdgeInsets.symmetric(horizontal: 20),
                                    color: Colors.white.withValues(alpha: 0.18),
                                  ),
                                  Expanded(child: merchants),
                                ],
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [xim, const SizedBox(height: 14), merchants],
                            ),
                    ),
                    if (!neverPaid) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: LayoutBuilder(
                          builder: (context, c) {
                            final cells = [
                              stat('Revenu mensuel', moneyShort(o.mrr), color: AppColors.glow),
                              stat('En ligne', compactMoney(o.revenueOnline)),
                              stat('Transfert', compactMoney(o.revenueManual)),
                              stat('Depuis le début', compactMoney(o.revenueAllTime)),
                            ];
                            final cols = c.maxWidth >= 520 ? 4 : 2;
                            final w = (c.maxWidth - 12 * (cols - 1)) / cols;
                            return Wrap(
                              spacing: 12,
                              runSpacing: 10,
                              children: [for (final cell in cells) SizedBox(width: w, child: cell)],
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopShops extends StatelessWidget {
  const _TopShops({required this.o});
  final AdminOverview o;
  @override
  Widget build(BuildContext context) {
    final best = o.top.first.revenue30;
    return AdminCard(
      title: 'Boutiques les plus actives',
      trailing: Text('30 jours', style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
      child: Column(
        children: [
          for (final (i, t) in o.top.indexed)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => context.push('/admin/merchants/${t.id}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: ShareBar(
                  leading: Text(
                    '${i + 1}',
                    style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w900),
                  ),
                  label: t.name,
                  value: moneyShort(t.revenue30),
                  ratio: best == 0 ? 0 : t.revenue30 / best,
                  color: const Color(0xFF0F9D6B),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TrialsEnding extends StatelessWidget {
  const _TrialsEnding({required this.o});
  final AdminOverview o;
  @override
  Widget build(BuildContext context) => AdminCard(
    title: 'Essais qui se terminent',
    trailing: Text('à relancer', style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
    child: Column(
      children: [
        for (final t in o.trialsEnding)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            onTap: () => context.push('/admin/merchants/${t.id}'),
            leading: ShopAvatar(t.name, size: 36),
            title: Text(t.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(intlPhone(t.ownerPhone)),
            trailing: Text(
              t.daysLeft <= 0 ? 'aujourd’hui' : '${t.daysLeft} j',
              style: TextStyle(
                fontWeight: FontWeight.w900,
                color: t.daysLeft <= 2 ? AppColors.danger : AppColors.warnText,
              ),
            ),
          ),
      ],
    ),
  );
}

class _Latest extends StatelessWidget {
  const _Latest({required this.o});
  final AdminOverview o;
  @override
  Widget build(BuildContext context) => AdminCard(
    title: 'Dernières inscriptions',
    trailing: TextButton(
      style: TextButton.styleFrom(minimumSize: const Size(0, 36)),
      onPressed: () => context.pushReplacement('/admin/merchants'),
      child: const Text('Tout voir'),
    ),
    child: o.latest.isEmpty
        ? Text('Aucune boutique', style: TextStyle(color: AppColors.muted))
        : Column(
            children: [
              for (final b in o.latest)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  onTap: () => context.push('/admin/merchants/${b.id}'),
                  leading: ShopAvatar(b.name, size: 36),
                  title: Text(
                    b.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Row(
                    children: [
                      CountryFlag(b.country, width: 16),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text([b.country.name, DateFormat('d MMM', 'fr').format(b.createdAt)].join(' · ')),
                      ),
                    ],
                  ),
                  trailing: PlanBadge(b.plan),
                ),
            ],
          ),
  );
}

/// Semaine par semaine : est-ce que XIM prend ? Inscrits → ont vendu → Pro, et les départs.
class _Weeks extends StatelessWidget {
  const _Weeks({required this.o});
  final AdminOverview o;

  @override
  Widget build(BuildContext context) {
    final head = TextStyle(color: AppColors.muted, fontSize: 11.5, fontWeight: FontWeight.w700);
    String pct(int part, int of) => of == 0 ? '' : ' (${(part * 100 / of).round()} %)';
    final total = o.weeks.fold((0, 0, 0), (t, w) => (t.$1 + w.signups, t.$2 + w.sold, t.$3 + w.paid));
    // Les semaines vides avant le lancement n'apprennent rien : on part de la première semaine active
    bool empty(AdminWeek w) => w.signups + w.sold + w.paid + w.stopped + w.trialsLost == 0;
    final first = o.weeks.indexWhere((w) => !empty(w));
    final shown = first <= 0 ? o.weeks : o.weeks.sublist(first.clamp(0, o.weeks.length - 1));
    final best = shown.fold(1, (m, w) => w.signups > m ? w.signups : m);
    final narrow = MediaQuery.sizeOf(context).width < 520;
    return AdminCard(
      key: const Key('admin_weeks'),
      title: 'Semaine par semaine',
      child: Column(
        children: [
          Text(
            'Sur ${shown.length} semaine${shown.length > 1 ? 's' : ''} : ${total.$1} inscrits, ${total.$2} vendent${pct(total.$2, total.$1)}, '
            '${total.$3} passés à Pro${pct(total.$3, total.$1)}',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
          const SizedBox(height: 10),
          // Vrai tableau : traits horizontaux et verticaux, coins arrondis
          Table(
            key: const Key('admin_weeks_table'),
            border: TableBorder.all(color: AppColors.cardLine, width: 1, borderRadius: BorderRadius.circular(12)),
            columnWidths: const {0: FlexColumnWidth(3)},
            defaultColumnWidth: const FlexColumnWidth(2),
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(
                decoration: BoxDecoration(
                  color: AppColors.leaf.withValues(alpha: 0.10),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                ),
                children: [
                  for (final (i, h) in ['Semaine', 'Inscrits', 'Vendent', 'Pro', 'Arrêts'].indexed)
                    _td(h, style: head, start: i == 0),
                ],
              ),
              for (final (i, w) in shown.reversed.indexed)
                TableRow(
                  decoration: BoxDecoration(color: i == 0 ? AppColors.leaf.withValues(alpha: 0.05) : null),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              i == 0
                                  ? (narrow ? 'Cette sem.' : 'Cette semaine')
                                  : '${narrow ? '' : 'du '}${DateFormat('d MMM', 'fr').format(w.week)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: i == 0 ? FontWeight.w800 : FontWeight.w500),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Barre : volume d'inscriptions de la semaine
                          if (!narrow)
                            Container(
                              width: 36.0 * w.signups / best,
                              height: 6,
                              decoration: BoxDecoration(
                                color: AppColors.leaf.withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                        ],
                      ),
                    ),
                    _td('${w.signups}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    _td(
                      '${w.sold}',
                      style: TextStyle(color: AppColors.green, fontWeight: FontWeight.w700),
                    ),
                    _td(
                      '${w.paid}',
                      style: const TextStyle(color: Color(0xFFB7791F), fontWeight: FontWeight.w800),
                    ),
                    _td(
                      '${w.stopped + w.trialsLost}',
                      style: TextStyle(
                        color: w.stopped > 0 ? AppColors.danger : AppColors.muted,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Vendent et Pro : parmi les inscrits de la semaine. Arrêts : abonnés non renouvelés '
            '(en rouge) et essais finis sans payer, pendant la semaine.',
            style: TextStyle(color: AppColors.muted, fontSize: 11.5),
          ),
        ],
      ),
    );
  }
}

/// Case du tableau des semaines.
Widget _td(String text, {TextStyle? style, bool start = false}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
  child: Text(text, textAlign: start ? TextAlign.start : TextAlign.end, style: style),
);

/// Carte vide : rien à tracer sur la période.
class _Empty extends StatelessWidget {
  const _Empty({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 18, color: AppColors.muted),
        const SizedBox(width: 8),
        Flexible(
          child: Text(text, style: TextStyle(color: AppColors.muted)),
        ),
      ],
    ),
  );
}

/// De l'inscription au paiement : chaque étape, sa part des inscrits et la plus grosse perte.
class _Funnel extends StatelessWidget {
  const _Funnel({required this.f, required this.wide});
  final AdminFunnel f;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final steps = [
      (Icons.how_to_reg_rounded, 'Inscrites', f.signedUp),
      (Icons.inventory_2_rounded, 'Ont ajouté un produit', f.addedProducts),
      (Icons.point_of_sale_rounded, 'Ont fait une vente', f.firstSale),
      (Icons.bolt_rounded, 'Vendent cette semaine', f.sellingNow),
      (Icons.workspace_premium_rounded, 'Ont payé Pro', f.paid),
    ];
    // Étape où l'on perd le plus de boutiques : là où il faut agir
    var worst = -1, worstLoss = 0;
    for (var i = 1; i < steps.length; i++) {
      final loss = steps[i - 1].$3 - steps[i].$3;
      if (loss > worstLoss) (worst, worstLoss) = (i, loss);
    }
    Widget step(int i) {
      final (icon, label, n) = steps[i];
      final ratio = f.signedUp == 0 ? 0.0 : n / f.signedUp;
      final hot = i == worst;
      return Container(
        key: Key('funnel_$i'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: hot ? AppColors.orange.withValues(alpha: 0.10) : Colors.white.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: hot ? AppColors.orange.withValues(alpha: 0.5) : Colors.transparent),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: hot ? AppColors.warnText : AppColors.leaf),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('$n', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
                const SizedBox(width: 6),
                if (i > 0) Text('${(ratio * 100).round()} %', style: TextStyle(color: AppColors.muted, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 6,
                backgroundColor: AppColors.leaf.withValues(alpha: 0.12),
                color: hot ? AppColors.orange : AppColors.leaf,
              ),
            ),
          ],
        ),
      );
    }

    return AdminCard(
      key: const Key('admin_funnel'),
      title: 'Parcours des boutiques',
      trailing: Text('depuis le début', style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (wide)
            Row(
              children: [
                for (var i = 0; i < steps.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.muted),
                    ),
                  Expanded(child: step(i)),
                ],
              ],
            )
          else
            // Téléphone : une ligne par étape, plus compact
            for (var i = 0; i < steps.length; i++)
              Container(
                key: Key('funnel_$i'),
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: i == worst ? AppColors.orange.withValues(alpha: 0.10) : null,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(steps[i].$1, size: 16, color: i == worst ? AppColors.warnText : AppColors.leaf),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(steps[i].$2, style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                        Text('${steps[i].$3}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                        SizedBox(
                          width: 46,
                          child: Text(
                            i == 0 || f.signedUp == 0 ? '' : '${(steps[i].$3 * 100 / f.signedUp).round()} %',
                            textAlign: TextAlign.end,
                            style: TextStyle(color: AppColors.muted, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: f.signedUp == 0 ? 0 : steps[i].$3 / f.signedUp,
                        minHeight: 5,
                        backgroundColor: AppColors.leaf.withValues(alpha: 0.12),
                        color: i == worst ? AppColors.orange : AppColors.leaf,
                      ),
                    ),
                  ],
                ),
              ),
          if (worst > 0) ...[
            const SizedBox(height: 10),
            Text(
              'Plus grosse perte : $worstLoss boutique${worstLoss > 1 ? 's' : ''} entre « ${steps[worst - 1].$2.toLowerCase()} » '
              'et « ${steps[worst].$2.toLowerCase()} ».',
              key: const Key('funnel_hint'),
              style: TextStyle(color: AppColors.warnText, fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ],
        ],
      ),
    );
  }
}

/// Boutiques à relancer : un message WhatsApp au bon moment évite qu'elles abandonnent.
class _ToReach extends ConsumerWidget {
  const _ToReach({required this.o});
  final AdminOverview o;

  void _whatsApp(WidgetRef ref, AdminNudge n) {
    final digits = n.ownerPhone.replaceAll(RegExp(r'\D'), '');
    final first = n.ownerName?.split(' ').first;
    final hello = switch (n.reason) {
      NudgeReason.noProduct =>
        'Bonjour${first == null ? '' : ' $first'}, c’est l’équipe XIM. Besoin d’aide pour ajouter vos premiers produits ?',
      NudgeReason.noSale =>
        'Bonjour${first == null ? '' : ' $first'}, c’est l’équipe XIM. Vos produits sont prêts : on vous montre comment faire votre première vente ?',
      NudgeReason.idle =>
        'Bonjour${first == null ? '' : ' $first'}, c’est l’équipe XIM. Tout se passe bien avec l’app ? On peut vous aider ?',
    };
    ref.read(openUrlProvider)(Uri.parse('https://wa.me/$digits?text=${Uri.encodeComponent(hello)}'));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => AdminCard(
    key: const Key('admin_to_reach'),
    title: 'À relancer',
    trailing: o.toReachTotal == 0
        ? null
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.orange.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '${o.toReachTotal}',
              style: TextStyle(color: AppColors.warnText, fontWeight: FontWeight.w900, fontSize: 12.5),
            ),
          ),
    child: o.toReach.isEmpty
        ? const _Empty(icon: Icons.check_circle_rounded, text: 'Toutes les boutiques sont actives')
        : Column(
            children: [
              for (final n in o.toReach)
                ListTile(
                  key: Key('nudge_${n.id}'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  onTap: () => context.push('/admin/merchants/${n.id}'),
                  leading: ShopAvatar(n.name, size: 36),
                  title: Text(
                    n.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    n.detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: n.reason == NudgeReason.idle ? AppColors.danger : AppColors.warnText),
                  ),
                  trailing: IconButton(
                    key: Key('nudge_wa_${n.id}'),
                    tooltip: 'Écrire sur WhatsApp',
                    onPressed: () => _whatsApp(ref, n),
                    icon: Icon(Icons.chat_rounded, color: AppColors.green),
                  ),
                ),
              if (o.toReachTotal > o.toReach.length)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '+ ${o.toReachTotal - o.toReach.length} autres dans Commerçants',
                    style: TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
                ),
            ],
          ),
  );
}
