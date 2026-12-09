import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/push.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../core/i18n.dart';

/// Écrans de la barre de navigation du bas.
const tabRoutes = {'/', '/pos', '/stock', '/customers'};

/// Icône et couleur de chaque type de notification.
(IconData, Color) notificationStyle(String kind) => switch (kind) {
  'stock_low' => (Icons.inventory_2_rounded, const Color(0xFFD9822B)),
  'shop_order' => (Icons.shopping_bag_rounded, AppColors.green),
  'sale_voided' => (Icons.receipt_long_rounded, const Color(0xFFC62828)),
  'void_request' => (Icons.undo_rounded, const Color(0xFFD9822B)),
  'price_changed' => (Icons.sell_rounded, const Color(0xFFD9822B)),
  'day_summary' => (Icons.today_rounded, const Color(0xFF0B7A75)),
  'inventory_missing' => (Icons.fact_check_rounded, const Color(0xFFDC2626)),
  'void_accepted' => (Icons.check_circle_rounded, AppColors.green),
  'void_rejected' => (Icons.do_not_disturb_on_rounded, const Color(0xFFC62828)),
  'invoices_overdue' => (Icons.request_quote_rounded, const Color(0xFF7A5AF8)),
  'credit_stale' => (Icons.menu_book_rounded, const Color(0xFF2F6FDB)),
  'cash_open' || 'cash_open_team' || 'cash_close_tonight' => (Icons.point_of_sale_rounded, AppColors.ink),
  'welcome' => (Icons.celebration_rounded, const Color(0xFFE0533D)),
  'birthday' => (Icons.cake_rounded, const Color(0xFFE0A100)),
  'weekly_report' => (Icons.chat_rounded, AppColors.whatsapp),
  'appointment_online' => (Icons.public_rounded, const Color(0xFF2F6FDB)),
  'appointments_today' => (Icons.event_available_rounded, const Color(0xFF2F6FDB)),
  'document_expiring' => (Icons.event_busy_rounded, const Color(0xFF6B7280)),
  'cash_gap' => (Icons.point_of_sale_rounded, const Color(0xFFC62828)),
  'stock_expiring' => (Icons.hourglass_bottom_rounded, const Color(0xFFE0533D)),
  'purchase_expected' => (Icons.local_shipping_rounded, const Color(0xFF2F6FDB)),
  'new_device' => (Icons.phonelink_lock_rounded, const Color(0xFFC62828)),
  'stock_out' => (Icons.remove_shopping_cart_rounded, const Color(0xFFC62828)),
  'big_discount' => (Icons.percent_rounded, const Color(0xFFD9822B)),
  'supplier_debt' => (Icons.local_shipping_rounded, const Color(0xFF7A5AF8)),
  'shop_order_waiting' => (Icons.hourglass_top_rounded, const Color(0xFFD9822B)),
  'courier_cash' => (Icons.two_wheeler_rounded, const Color(0xFFD9822B)),
  'member_joined' => (Icons.group_add_rounded, AppColors.green),
  'no_sales_today' => (Icons.point_of_sale_rounded, const Color(0xFF6B7280)),
  'free_limit' => (Icons.workspace_premium_rounded, const Color(0xFFB45309)),
  'monthly_report' => (Icons.insights_rounded, const Color(0xFF0B7A75)),
  _ => (Icons.notifications_rounded, AppColors.green),
};

/// « à l’instant », « il y a 12 min », « 14:20 », « hier, 09:05 », « 12 nov. ».
String notificationTime(DateTime at, DateTime now) {
  final diff = now.difference(at);
  if (diff.inMinutes < 1) return tr('à l’instant');
  if (diff.inMinutes < 60) return tr('il y a {0} min', [diff.inMinutes]);
  final day = DateTime(at.year, at.month, at.day);
  final today = DateTime(now.year, now.month, now.day);
  final hm = '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  if (day == today) return hm;
  if (today.difference(day).inDays == 1) return tr('hier, {0}', [hm]);
  return shortDate(at);
}

/// Groupe d'affichage : Aujourd’hui, Hier, Plus tôt.
String notificationGroup(DateTime at, DateTime now) {
  final day = DateTime(at.year, at.month, at.day);
  final today = DateTime(now.year, now.month, now.day);
  final days = today.difference(day).inDays;
  if (days <= 0) return tr('Aujourd’hui');
  if (days == 1) return tr('Hier');
  return tr('Plus tôt');
}

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  /// Lues pendant la visite de l'écran (affichage immédiat, sans attendre le serveur).
  final _readHere = <String>{};
  bool _allRead = false;

  Future<void> _open(AppNotification n) async {
    if (!n.read && !_readHere.contains(n.id)) {
      setState(() => _readHere.add(n.id));
      ref
          .read(repoProvider)
          .markNotificationRead(n.id)
          .then((_) => ref.invalidate(unreadNotificationsProvider), onError: (_) {});
    }
    final link = n.link;
    if (link == null || !mounted) return;
    // Les onglets de la barre du bas se rejoignent, les autres écrans s'empilent (retour possible).
    if (tabRoutes.contains(Uri.parse(link).path)) {
      context.go(link);
    } else {
      await context.push(link);
    }
  }

  Future<void> _readAll() async {
    setState(() => _allRead = true);
    try {
      await ref.read(repoProvider).markAllNotificationsRead();
      ref.invalidate(unreadNotificationsProvider);
    } catch (e) {
      if (mounted) {
        setState(() => _allRead = false);
        showError(context, e);
      }
    }
  }

  Future<void> _refresh() async {
    _readHere.clear();
    _allRead = false;
    refreshNotifications(ref);
    await ref.read(notificationsProvider.future);
  }

  @override
  Widget build(BuildContext context) {
    final page = ref.watch(notificationsProvider);
    final unread = page.value == null
        ? 0
        : _allRead
        ? 0
        : page.value!.items.where((n) => !n.read && !_readHere.contains(n.id)).length;
    return AuroraScaffold(
      appBar: AppBar(
        title: Text(tr('Notifications'), style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (unread > 0)
            TextButton.icon(
              onPressed: _readAll,
              icon: const Icon(Icons.done_all_rounded, size: 18),
              label: Text(tr('Tout lire')),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: AsyncView<NotificationsPage>(
        value: page,
        onRetry: () => ref.invalidate(notificationsProvider),
        data: (p) {
          final banner = const PushBanner();
          if (p.items.isEmpty) {
            return Column(
              children: [
                const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 0), child: PushBanner()),
                const Expanded(child: _Empty()),
              ],
            );
          }
          final now = DateTime.now();
          final rows = <Widget>[banner];
          String? group;
          for (final n in p.items) {
            final g = notificationGroup(n.createdAt, now);
            if (g != group) {
              group = g;
              rows.add(
                Padding(
                  padding: EdgeInsets.fromLTRB(4, rows.length <= 1 ? 4 : 18, 4, 8),
                  child: Text(g, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                ),
              );
            }
            final read = _allRead || n.read || _readHere.contains(n.id);
            rows.add(
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: NotificationTile(
                  notification: n.copyWith(read: read),
                  now: now,
                  onTap: () => _open(n),
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: rows),
          );
        },
      ),
    );
  }
}

/// « Recevoir les notifications sur ce téléphone » : visible tant que l'appareil n'est pas abonné.
class PushBanner extends ConsumerStatefulWidget {
  const PushBanner({super.key});
  @override
  ConsumerState<PushBanner> createState() => _PushBannerState();
}

class _PushBannerState extends ConsumerState<PushBanner> {
  bool _busy = false;

  Future<void> _enable() async {
    setState(() => _busy = true);
    try {
      final ok = await ref.read(pushProvider.notifier).enable();
      if (mounted && ok) showInfo(context, tr('Notifications activées sur cet appareil'));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final push = ref.watch(pushProvider);
    if (!push.available || push.active) return const SizedBox.shrink();
    final denied = push.permission == PushPermission.denied;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Glass(
        key: const Key('push_banner'),
        radius: 20,
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: [
            Icon(
              denied ? Icons.notifications_off_rounded : Icons.notifications_active_rounded,
              color: denied ? AppColors.muted : AppColors.green,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    denied ? tr('Notifications bloquées') : tr('Être prévenu sur ce téléphone'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    denied
                        ? tr('Autorisez-les pour XIM dans les réglages du téléphone ou du navigateur.')
                        : tr('Commandes en ligne, stock bas, crédits en retard… même app fermée.'),
                    style: TextStyle(color: AppColors.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
            if (!denied) ...[
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('push_enable'),
                // Les boutons de l'app prennent toute la largeur : ici, à côté du texte
                style: FilledButton.styleFrom(minimumSize: const Size(88, 44)),
                onPressed: _busy ? null : _enable,
                child: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(tr('Activer')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class NotificationTile extends StatelessWidget {
  const NotificationTile({super.key, required this.notification, required this.now, this.onTap});
  final AppNotification notification;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final n = notification;
    final (icon, color) = notificationStyle(n.kind);
    return Semantics(
      label: n.read ? null : tr('Non lue'),
      child: Glass(
        radius: 18,
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          n.title,
                          style: TextStyle(fontWeight: n.read ? FontWeight.w600 : FontWeight.w800, fontSize: 14.5),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        notificationTime(n.createdAt, now),
                        style: TextStyle(color: AppColors.muted, fontSize: 11.5),
                      ),
                    ],
                  ),
                  if (n.body.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(n.body, style: TextStyle(color: AppColors.muted, fontSize: 13, height: 1.3)),
                  ],
                ],
              ),
            ),
            if (!n.read)
              Padding(
                padding: const EdgeInsets.only(left: 8, top: 4),
                child: Container(
                  key: ValueKey('unread_${n.id}'),
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(color: AppColors.green, shape: BoxShape.circle),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.notifications_none_rounded, size: 56, color: AppColors.muted),
          SizedBox(height: 12),
          Text(tr('Rien de nouveau'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
          SizedBox(height: 6),
          Text(
            tr('Stock bas, commandes en ligne, factures en retard, caisse restée ouverte : tout s’affichera ici.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.muted),
          ),
        ],
      ),
    ),
  );
}
