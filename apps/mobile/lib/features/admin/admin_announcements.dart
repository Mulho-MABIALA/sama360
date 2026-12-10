import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/countries.dart';
import '../../core/format.dart';
import '../../core/glass.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/trades.dart';
import '../../core/widgets.dart';
import '../auth/pin_screen.dart' show confirmSensitive;
import 'admin_widgets.dart';

typedef _Target = ({String? country, String? plan, String? category, int? inactiveDays});

/// Nombre de boutiques touchées par une annonce ciblée.
final _audienceProvider = FutureProvider.autoDispose.family<int, _Target>(
  (ref, t) => ref
      .watch(repoProvider)
      .adminAudience(country: t.country, plan: t.plan, category: t.category, inactiveDays: t.inactiveDays),
);

const _plans = {'trial': 'En essai', 'active': 'Pro', 'expired': 'Pro terminé', 'free': 'Gratuit'};

/// Back office : annonces envoyées dans les notifications de toutes les boutiques (ou d'un pays).
class AdminAnnouncementsScreen extends ConsumerStatefulWidget {
  const AdminAnnouncementsScreen({super.key});

  @override
  ConsumerState<AdminAnnouncementsScreen> createState() => _AdminAnnouncementsScreenState();
}

class _AdminAnnouncementsScreenState extends ConsumerState<AdminAnnouncementsScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  Country? _country;
  String? _plan;
  String? _category;
  int? _inactive;
  bool _busy = false;

  _Target get _target => (country: _country?.code, plan: _plan, category: _category, inactiveDays: _inactive);

  Future<void> _send() async {
    final n = ref.read(_audienceProvider(_target)).value;
    final where = n == null ? 'les boutiques choisies' : '$n boutique${n > 1 ? 's' : ''}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Envoyer l’annonce ?'),
        content: Text(
          '« ${_title.text.trim()} » sera envoyée à $where, dans leurs notifications et sur leur téléphone.',
        ),
        actions: dialogActions([
          CancelButton(onPressed: () => Navigator.pop(ctx, false)),
          ConfirmButton(label: 'Envoyer', onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    if (ok != true || !mounted) return;
    if (!await confirmSensitive(context, ref, action: 'Envoyer une annonce')) return;
    setState(() => _busy = true);
    try {
      final n = await ref
          .read(repoProvider)
          .adminAnnounce(
            _title.text.trim(),
            _body.text.trim(),
            country: _country?.code,
            plan: _plan,
            category: _category,
            inactiveDays: _inactive,
          );
      _title.clear();
      _body.clear();
      ref.invalidate(adminAnnouncementsProvider);
      if (mounted) showInfo(context, 'Annonce envoyée à $n boutique${n > 1 ? 's' : ''}');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= adminWide;
    final pad = wide ? 28.0 : 16.0;
    final history = ref.watch(adminAnnouncementsProvider);
    final ready = _title.text.trim().length >= 3 && _body.text.trim().length >= 3 && !_busy;
    final form = AdminCard(
      key: const Key('ann_form'),
      title: 'Nouvelle annonce',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('ann_title'),
            controller: _title,
            maxLength: 120,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Titre', hintText: 'Ex. Nouveau : QR code sur les reçus'),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const Key('ann_body'),
            controller: _body,
            maxLength: 400,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Message'),
          ),
          const SizedBox(height: 6),
          Text(
            'Destinataires',
            style: TextStyle(color: AppColors.muted, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pill(
                key: const Key('ann_all'),
                label: 'Tous les pays',
                selected: _country == null,
                onTap: () => setState(() => _country = null),
              ),
              for (final c in Country.values)
                Pill(
                  key: Key('ann_${c.code}'),
                  label: c.name,
                  selected: _country == c,
                  onTap: () => setState(() => _country = c),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pill(
                key: const Key('ann_plan_all'),
                label: 'Toutes formules',
                selected: _plan == null,
                onTap: () => setState(() => _plan = null),
              ),
              for (final p in _plans.entries)
                Pill(
                  key: Key('ann_plan_${p.key}'),
                  label: p.value,
                  selected: _plan == p.key,
                  onTap: () => setState(() => _plan = p.key),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Pill(
                key: const Key('ann_active_all'),
                label: 'Actives ou non',
                selected: _inactive == null,
                onTap: () => setState(() => _inactive = null),
              ),
              for (final d in const [7, 14, 30])
                Pill(
                  key: Key('ann_inactive_$d'),
                  label: 'Sans vente depuis $d j',
                  selected: _inactive == d,
                  onTap: () => setState(() => _inactive = d),
                ),
            ],
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            key: const Key('ann_category'),
            initialValue: _category,
            decoration: const InputDecoration(labelText: 'Métier'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Tous les métiers')),
              for (final t in tradeLabels.entries) DropdownMenuItem(value: t.key, child: Text(t.value)),
            ],
            onChanged: (v) => setState(() => _category = v),
          ),
          const SizedBox(height: 8),
          Row(
            key: const Key('ann_audience'),
            children: [
              Icon(Icons.groups_rounded, size: 18, color: AppColors.muted),
              const SizedBox(width: 6),
              Text(switch (ref.watch(_audienceProvider(_target))) {
                AsyncData(:final value) => '$value boutique${value > 1 ? 's' : ''} recevront l’annonce',
                AsyncError() => 'Nombre de boutiques indisponible',
                _ => 'Calcul des destinataires…',
              }, style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 14),
          // Aperçu de la notification
          if (_title.text.trim().isNotEmpty)
            Glass(
              radius: 16,
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const BrandMark(size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_title.text.trim(), style: const TextStyle(fontWeight: FontWeight.w800)),
                        if (_body.text.trim().isNotEmpty)
                          Text(_body.text.trim(), style: TextStyle(color: AppColors.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('ann_send'),
            onPressed: ready ? _send : null,
            icon: const Icon(Icons.send_rounded),
            label: Text(_busy ? 'Envoi…' : 'Envoyer'),
          ),
        ],
      ),
    );
    final list = AdminCard(
      title: 'Annonces envoyées',
      child: AsyncView(
        value: history,
        onRetry: () => ref.invalidate(adminAnnouncementsProvider),
        data: (items) => items.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text('Aucune annonce pour l’instant', style: TextStyle(color: AppColors.muted)),
              )
            : Column(
                children: [
                  for (final a in items)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: AppColors.leaf.withValues(alpha: 0.14),
                        child: a.country == null
                            ? Icon(Icons.public_rounded, color: AppColors.leaf, size: 20)
                            : CountryFlag(a.country!, width: 20),
                      ),
                      title: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text(
                        '${a.body}\n${dateTime(a.createdAt)} · ${a.recipients} boutique${a.recipients > 1 ? 's' : ''}${a.author == null ? '' : ' · ${a.author}'}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      isThreeLine: true,
                    ),
                ],
              ),
      ),
    );
    return AdminShell(
      section: AdminSection.announcements,
      title: 'Annonces',
      subtitle: 'Prévenir les commerçants (nouveautés, maintenance…)',
      child: ListView(
        padding: EdgeInsets.fromLTRB(pad, 0, pad, wide ? 32 : 110),
        children: [
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: form),
                const SizedBox(width: 14),
                Expanded(child: list),
              ],
            )
          else ...[
            form,
            const SizedBox(height: 14),
            list,
          ],
        ],
      ),
    );
  }
}
