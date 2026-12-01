import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/admin_models.dart';
import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'admin_widgets.dart';

/// Back office : commandes en ligne de toutes les boutiques.
class AdminOrdersScreen extends ConsumerStatefulWidget {
  const AdminOrdersScreen({super.key});

  @override
  ConsumerState<AdminOrdersScreen> createState() => _AdminOrdersScreenState();
}

class _AdminOrdersScreenState extends ConsumerState<AdminOrdersScreen> {
  OrderState? _status;
  int _days = 30;

  Color _color(OrderState s) => switch (s) {
    OrderState.fresh => AppColors.orange,
    OrderState.confirmed || OrderState.ready || OrderState.delivering => const Color(0xFF2563EB),
    OrderState.completed => AppColors.leaf,
    OrderState.cancelled => AppColors.danger,
  };

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= adminWide;
    final pad = wide ? 28.0 : 16.0;
    final data = ref.watch(adminOrdersProvider((status: _status, days: _days)));
    final counts = data.value?.counts;
    return AdminShell(
      section: AdminSection.orders,
      title: 'Commandes en ligne',
      subtitle: data.value == null
          ? 'Toutes les boutiques en ligne'
          : '${data.value!.total} commandes · ${moneyShort(data.value!.amount)} sur $_days jours',
      actions: [
        IconButton(
          tooltip: 'Actualiser',
          onPressed: () => ref.invalidate(adminOrdersProvider),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Row(
              children: [
                for (final d in const [7, 30, 90])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Pill(label: '$d jours', selected: _days == d, onTap: () => setState(() => _days = d)),
                  ),
                const SizedBox(width: 10),
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Pill(key: const Key('orders_all'), label: 'Toutes', selected: _status == null, onTap: () => setState(() => _status = null)),
                ),
                for (final s in OrderState.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Pill(
                      key: Key('orders_${s.api}'),
                      label: counts == null || _status != null ? s.label : '${s.label} (${counts[s] ?? 0})',
                      selected: _status == s,
                      onTap: () => setState(() => _status = s),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: AsyncView(
              value: data,
              onRetry: () => ref.invalidate(adminOrdersProvider),
              data: (o) => ListView(
                padding: EdgeInsets.fromLTRB(pad, 0, pad, wide ? 32 : 110),
                children: [
                  if (o.items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(40),
                      child: Center(child: Text('Aucune commande sur la période', style: TextStyle(color: AppColors.muted))),
                    ),
                  for (final x in o.items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Glass(
                        key: Key('order_${x.id}'),
                        radius: 16,
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        onTap: () => context.push('/admin/merchants/${x.businessId}'),
                        child: Row(
                          children: [
                            Icon(
                              x.delivery ? Icons.delivery_dining_rounded : Icons.storefront_rounded,
                              color: AppColors.muted,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${x.number} · ${x.customer}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                  Row(
                                    children: [
                                      if (x.country != null) ...[CountryFlag(x.country!, width: 16), const SizedBox(width: 6)],
                                      Flexible(
                                        child: Text(
                                          '${x.business} · ${dateTime(x.createdAt)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(money(x.total), style: const TextStyle(fontWeight: FontWeight.w800)),
                                Container(
                                  margin: const EdgeInsets.only(top: 3),
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: _color(x.status).withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    x.status.label,
                                    style: TextStyle(color: _color(x.status), fontWeight: FontWeight.w800, fontSize: 11.5),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  const AdminFooter(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
