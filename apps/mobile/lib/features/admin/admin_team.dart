import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/admin_models.dart';
import '../../core/countries.dart';
import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../auth/auth_controller.dart';
import '../auth/pin_screen.dart' show confirmSensitive;
import 'admin_widgets.dart';

/// Back office : qui fait partie de l'équipe XIM (accès au back office).
class AdminTeamScreen extends ConsumerStatefulWidget {
  const AdminTeamScreen({super.key});

  @override
  ConsumerState<AdminTeamScreen> createState() => _AdminTeamScreenState();
}

class _AdminTeamScreenState extends ConsumerState<AdminTeamScreen> {
  final _phone = TextEditingController();
  bool _busy = false;

  Future<void> _add() async {
    if (!await confirmSensitive(context, ref, action: 'Ajouter un administrateur')) return;
    setState(() => _busy = true);
    try {
      await ref.read(repoProvider).adminAddTeam(_phone.text.trim());
      _phone.clear();
      ref.invalidate(adminTeamProvider);
      if (mounted) showInfo(context, 'Ajouté à l’équipe XIM');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(TeamMember m) async {
    final who = m.name ?? intlPhone(m.phone);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Retirer $who ?'),
        content: const Text('Cette personne n’aura plus accès au back office. Son compte commerçant n’est pas touché.'),
        actions: dialogActions([
          CancelButton(onPressed: () => Navigator.pop(ctx, false)),
          ConfirmButton(danger: true, label: 'Retirer', onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(repoProvider).adminRemoveTeam(m.id!);
      ref.invalidate(adminTeamProvider);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= adminWide;
    final pad = wide ? 28.0 : 16.0;
    final me = ref.watch(authProvider).value?.me;
    final data = ref.watch(adminTeamProvider);
    return AdminShell(
      section: AdminSection.team,
      title: 'Équipe XIM',
      subtitle: 'Les personnes qui ont accès au back office',
      child: ListView(
        padding: EdgeInsets.fromLTRB(pad, 0, pad, wide ? 32 : 110),
        children: [
          AdminCard(
            title: 'Ajouter un membre',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'La personne doit déjà avoir un compte XIM (s’être connectée une fois avec ce numéro).',
                  style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('team_phone'),
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'Numéro de téléphone', hintText: '+221 77 123 45 67'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 120,
                      child: FilledButton(
                        key: const Key('team_add'),
                        onPressed: _phone.text.replaceAll(RegExp(r'\D'), '').length >= 8 && !_busy ? _add : null,
                        child: const Text('Ajouter'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          AdminCard(
            title: 'Membres',
            child: AsyncView(
              value: data,
              onRetry: () => ref.invalidate(adminTeamProvider),
              data: (team) => Column(
                children: [
                  for (final m in team)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Glass(
                        key: Key('team_${m.phone}'),
                        radius: 14,
                        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: AppColors.leaf.withValues(alpha: 0.14),
                              child: Text(
                                initials(m.name, fallback: 'X'),
                                style: TextStyle(color: AppColors.leaf, fontWeight: FontWeight.w900, fontSize: 13),
                              ),
                            ),
                            const SizedBox(width: 12),
                            if (Country.ofPhone(m.phone) case final c?) ...[CountryFlag(c, width: 18), const SizedBox(width: 8)],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${m.name ?? 'Sans nom'}${m.id != null && m.id == me?.id ? ' (vous)' : ''}',
                                    style: const TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                  Text(
                                    m.fixed
                                        ? '${intlPhone(m.phone)} · fixé dans Render (ADMIN_PHONES)'
                                        : '${intlPhone(m.phone)} · ajouté${m.addedBy == null ? '' : ' par ${m.addedBy}'}${m.addedAt == null ? '' : ' le ${shortDate(m.addedAt!)}'}',
                                    style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                                  ),
                                ],
                              ),
                            ),
                            if (m.fixed)
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: Tooltip(message: 'À retirer dans Render', child: Icon(Icons.lock_rounded, size: 18, color: AppColors.muted)),
                              )
                            else if (m.id != me?.id)
                              IconButton(
                                key: Key('team_remove_${m.phone}'),
                                tooltip: 'Retirer de l’équipe',
                                onPressed: () => _remove(m),
                                icon: Icon(Icons.person_remove_rounded, color: AppColors.danger),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const AdminFooter(),
        ],
      ),
    );
  }
}
