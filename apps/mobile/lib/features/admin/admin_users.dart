import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/admin_models.dart';
import '../../core/countries.dart';
import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/pin_screen.dart' show confirmSensitive;
import 'admin_widgets.dart';

/// Back office : tous les comptes (propriétaires et employés), recherche et suspension.
class AdminUsersScreen extends ConsumerStatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  ConsumerState<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends ConsumerState<AdminUsersScreen> {
  String _q = '';
  bool? _suspended;

  static const _roles = {'owner': 'Propriétaire', 'manager': 'Gérant', 'cashier': 'Vendeur'};

  String _seen(DateTime? d) {
    if (d == null) return 'jamais connecté';
    final days = DateTime.now().difference(d.toLocal()).inDays;
    return switch (days) {
      0 => 'vu aujourd’hui',
      1 => 'vu hier',
      _ => 'vu il y a $days j',
    };
  }

  Future<void> _toggle(AdminUser u) async {
    final who = u.name ?? intlPhone(u.phone);
    if (u.suspended) {
      await _run(() => ref.read(repoProvider).adminUnsuspendUser(u.id), '$who peut de nouveau se connecter');
      return;
    }
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text('Suspendre $who ?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Ses sessions sont coupées et il ne peut plus se connecter. Ses boutiques ne sont pas touchées.'),
              const SizedBox(height: 12),
              TextField(
                key: const Key('user_suspend_reason'),
                controller: reason,
                autofocus: true,
                onChanged: (_) => set(() {}),
                decoration: const InputDecoration(labelText: 'Raison (gardée dans l’activité)'),
              ),
            ],
          ),
          actions: dialogActions([
            CancelButton(onPressed: () => Navigator.pop(ctx, false)),
            ConfirmButton(
              danger: true,
              label: 'Suspendre',
              onPressed: reason.text.trim().length < 3 ? null : () => Navigator.pop(ctx, true),
            ),
          ]),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    if (!await confirmSensitive(context, ref, action: 'Suspendre $who')) return;
    await _run(() => ref.read(repoProvider).adminSuspendUser(u.id, reason.text.trim()), '$who est suspendu');
  }

  Future<void> _run(Future<void> Function() op, String done) async {
    try {
      await op();
      ref.invalidate(adminUsersProvider);
      if (mounted) showInfo(context, done);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= adminWide;
    final pad = wide ? 28.0 : 16.0;
    final data = ref.watch(adminUsersProvider((q: _q, suspended: _suspended)));
    return AdminShell(
      section: AdminSection.users,
      title: 'Comptes',
      subtitle: data.value == null ? 'Propriétaires et employés' : '${data.value!.total} comptes',
      actions: [
        const AdminExportButton(kind: 'users', name: 'comptes'),
        IconButton(
          tooltip: 'Actualiser',
          onPressed: () => ref.invalidate(adminUsersProvider),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: TextField(
              key: const Key('users_search'),
              onSubmitted: (v) => setState(() => _q = v),
              onChanged: (v) {
                if (v.isEmpty) setState(() => _q = '');
              },
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Nom ou numéro de téléphone',
              ),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Row(
              children: [
                for (final (k, label, v) in [('all', 'Tous', null), ('active', 'Actifs', false), ('suspended', 'Suspendus', true)])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Pill(
                      key: Key('users_$k'),
                      label: label,
                      selected: _suspended == v,
                      onTap: () => setState(() => _suspended = v),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: AsyncView(
              value: data,
              onRetry: () => ref.invalidate(adminUsersProvider),
              data: (page) => ListView(
                padding: EdgeInsets.fromLTRB(pad, 0, pad, wide ? 32 : 110),
                children: [
                  if (page.items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(40),
                      child: Center(child: Text('Aucun compte', style: TextStyle(color: AppColors.muted))),
                    ),
                  for (final u in page.items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Glass(
                        key: Key('user_${u.id}'),
                        radius: 18,
                        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 20,
                              backgroundColor: (u.suspended ? AppColors.danger : AppColors.leaf).withValues(alpha: 0.14),
                              child: Text(
                                initials(u.name, fallback: '?'),
                                style: TextStyle(
                                  color: u.suspended ? AppColors.danger : AppColors.leaf,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          u.name ?? 'Sans nom',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                      if (u.suspended) ...[
                                        const SizedBox(width: 6),
                                        Text(
                                          'Suspendu',
                                          style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.w800, fontSize: 12),
                                        ),
                                      ],
                                    ],
                                  ),
                                  Row(
                                    children: [
                                      if (Country.ofPhone(u.phone) case final c?) ...[
                                        CountryFlag(c, width: 16),
                                        const SizedBox(width: 6),
                                      ],
                                      Flexible(
                                        child: Text(
                                          '${intlPhone(u.phone)} · ${_seen(u.lastSeenAt)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (u.businesses.isNotEmpty)
                                    Wrap(
                                      spacing: 6,
                                      children: [
                                        for (final b in u.businesses)
                                          InkWell(
                                            onTap: () => context.push('/admin/merchants/${b.id}'),
                                            child: Text(
                                              '${b.name} (${_roles[b.role] ?? b.role})',
                                              style: TextStyle(
                                                color: AppColors.green,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              key: Key('user_toggle_${u.id}'),
                              tooltip: u.suspended ? 'Réactiver' : 'Suspendre',
                              onPressed: () => _toggle(u),
                              icon: Icon(
                                u.suspended ? Icons.lock_open_rounded : Icons.block_rounded,
                                color: u.suspended ? AppColors.leaf : AppColors.danger,
                              ),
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
