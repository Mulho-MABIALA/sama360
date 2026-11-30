import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/admin_models.dart';
import '../../core/glass.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'admin_widgets.dart';

/// Back office : tout ce qui se passe sur la plateforme, du plus récent au plus ancien.
class AdminActivityScreen extends ConsumerStatefulWidget {
  const AdminActivityScreen({super.key});

  @override
  ConsumerState<AdminActivityScreen> createState() => _AdminActivityScreenState();
}

class _AdminActivityScreenState extends ConsumerState<AdminActivityScreen> {
  ActivityKind? _kind;
  final _items = <AdminEvent>[];
  DateTime? _next;
  bool _loading = false, _done = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() {
      _items.clear();
      _next = null;
      _done = false;
      _error = null;
    });
    await _more();
  }

  Future<void> _more() async {
    if (_loading || _done) return;
    setState(() => _loading = true);
    try {
      final r = await ref.read(repoProvider).adminActivity(kind: _kind, before: _next);
      if (!mounted) return;
      setState(() {
        _items.addAll(r.items);
        _next = r.next;
        _done = r.next == null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Color _color(ActivityKind k) => switch (k) {
    ActivityKind.shop => AppColors.leaf,
    ActivityKind.user => const Color(0xFF2563EB),
    ActivityKind.payment => const Color(0xFFB7791F),
    ActivityKind.team => const Color(0xFF7C3AED),
    ActivityKind.feedback => AppColors.orange,
    ActivityKind.closed => AppColors.danger,
  };

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= adminWide;
    final pad = wide ? 28.0 : 16.0;
    String day(DateTime d) {
      final now = DateTime.now();
      final l = d.toLocal();
      if (DateUtils.isSameDay(l, now)) return 'Aujourd’hui';
      if (DateUtils.isSameDay(l, now.subtract(const Duration(days: 1)))) return 'Hier';
      return DateFormat('EEEE d MMMM', 'fr').format(l);
    }

    final rows = <Widget>[];
    String? last;
    for (final e in _items) {
      final d = day(e.at);
      if (d != last) {
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
            child: Text(
              d[0].toUpperCase() + d.substring(1),
              style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w800, fontSize: 12.5),
            ),
          ),
        );
        last = d;
      }
      final c = _color(e.kind);
      rows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Glass(
            radius: 16,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            onTap: e.businessId == null ? null : () => context.push('/admin/merchants/${e.businessId}'),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
                  child: Icon(e.kind.icon, size: 18, color: c),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: e.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                            if (e.business != null)
                              TextSpan(text: ' · ${e.business}', style: TextStyle(color: AppColors.muted)),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (e.detail != null || e.who != null)
                        Text(
                          [if (e.who != null) e.who!, if (e.detail != null) e.detail!].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  DateFormat('HH:mm', 'fr').format(e.at.toLocal()),
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return AdminShell(
      section: AdminSection.activity,
      title: 'Activité',
      subtitle: 'Tout ce qui se passe sur XIM, en direct',
      actions: [
        IconButton(tooltip: 'Actualiser', onPressed: _reload, icon: const Icon(Icons.refresh_rounded)),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Pill(
                    key: const Key('act_all'),
                    label: 'Tout',
                    selected: _kind == null,
                    onTap: () {
                      _kind = null;
                      _reload();
                    },
                  ),
                ),
                for (final k in ActivityKind.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Pill(
                      key: Key('act_${k.name}'),
                      label: k.label,
                      selected: _kind == k,
                      onTap: () {
                        _kind = k;
                        _reload();
                      },
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _error != null && _items.isEmpty
                ? Center(
                    child: TextButton.icon(
                      onPressed: _reload,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Réessayer'),
                    ),
                  )
                : NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      if (n.metrics.extentAfter < 400) _more();
                      return false;
                    },
                    child: ListView(
                      key: const Key('activity_list'),
                      padding: EdgeInsets.fromLTRB(pad, 4, pad, wide ? 32 : 110),
                      children: [
                        ...rows,
                        if (_loading)
                          const Padding(
                            padding: EdgeInsets.all(20),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (_items.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(40),
                            child: Center(child: Text('Rien pour l’instant', style: TextStyle(color: AppColors.muted))),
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
