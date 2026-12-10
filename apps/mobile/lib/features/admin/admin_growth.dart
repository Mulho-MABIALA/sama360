import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

const _channelLabel = {'sms': 'SMS', 'whatsapp': 'WhatsApp', 'call': 'Appel'};

String _countryLabel(String code) => code == 'autre' ? 'Autres pays' : Country.fromCode(code).name;

double _pad(BuildContext context) => MediaQuery.sizeOf(context).width >= adminWide ? 28.0 : 16.0;
bool _wide(BuildContext context) => MediaQuery.sizeOf(context).width >= adminWide;

/// Petite ligne « libellé … valeur » des cartes.
class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.strong = false, this.color});
  final String label, value;
  final bool strong;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: TextStyle(color: AppColors.muted)),
        ),
        Text(
          value,
          style: TextStyle(fontWeight: strong ? FontWeight.w900 : FontWeight.w700, color: color ?? AppColors.ink),
        ),
      ],
    ),
  );
}

Widget _empty(String text) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 14),
  child: Text(text, style: TextStyle(color: AppColors.muted)),
);

// ─────────────────────────────────────────────── codes de connexion

/// Back office : codes de connexion envoyés (SMS, WhatsApp, appel), coût estimé, fraude.
class AdminOtpScreen extends ConsumerStatefulWidget {
  const AdminOtpScreen({super.key});

  @override
  ConsumerState<AdminOtpScreen> createState() => _AdminOtpScreenState();
}

class _AdminOtpScreenState extends ConsumerState<AdminOtpScreen> {
  int _days = 30;

  Future<void> _block([String? prefix]) async {
    final p = TextEditingController(text: prefix ?? '+221');
    final reason = TextEditingController(text: prefix == null ? '' : 'Beaucoup de codes jamais utilisés');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bloquer un début de numéro'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Les nouveaux numéros qui commencent ainsi ne recevront plus de code. Les comptes existants '
              'continuent de se connecter.',
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('block_prefix'),
              controller: p,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Début du numéro', hintText: '+2217712'),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('block_reason'),
              controller: reason,
              decoration: const InputDecoration(labelText: 'Raison'),
            ),
          ],
        ),
        actions: dialogActions([
          CancelButton(onPressed: () => Navigator.pop(ctx, false)),
          ConfirmButton(danger: true, label: 'Bloquer', onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref
          .read(repoProvider)
          .adminBlockPrefix(p.text.trim(), reason.text.trim().isEmpty ? 'Fraude' : reason.text.trim());
      ref.invalidate(adminOtpProvider);
      if (mounted) showInfo(context, '${p.text.trim()}… bloqué');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _unblock(String prefix) async {
    try {
      await ref.read(repoProvider).adminUnblockPrefix(prefix);
      ref.invalidate(adminOtpProvider);
      if (mounted) showInfo(context, '$prefix… débloqué');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = _pad(context);
    final data = ref.watch(adminOtpProvider(_days));
    return AdminShell(
      section: AdminSection.otp,
      title: 'Codes de connexion',
      subtitle: 'Ce que coûtent les codes envoyés, et la fraude aux SMS',
      actions: [
        IconButton(tooltip: 'Bloquer un début de numéro', onPressed: _block, icon: const Icon(Icons.block_rounded)),
      ],
      child: ListView(
        padding: EdgeInsets.fromLTRB(pad, 0, pad, _wide(context) ? 32 : 110),
        children: [
          Wrap(
            spacing: 6,
            children: [
              for (final d in const [7, 30, 90])
                Pill(
                  key: Key('otp_days_$d'),
                  label: '$d jours',
                  selected: _days == d,
                  onTap: () => setState(() => _days = d),
                ),
            ],
          ),
          const SizedBox(height: 12),
          AsyncView<AdminOtpStats>(
            value: data,
            onRetry: () => ref.invalidate(adminOtpProvider),
            data: (s) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TileGrid(
                  children: [
                    KpiTile(
                      icon: Icons.sms_rounded,
                      color: AppColors.sky,
                      label: 'Codes envoyés',
                      value: '${s.sent}',
                      hint: 'sur $_days jours',
                    ),
                    KpiTile(
                      icon: Icons.payments_rounded,
                      color: const Color(0xFFFF7A00),
                      label: 'Coût estimé',
                      value: moneyShort(s.cost),
                      hint: s.sent == 0 ? null : '${moneyShort(s.cost / s.sent)} par code',
                    ),
                    KpiTile(
                      icon: Icons.verified_rounded,
                      color: AppColors.green,
                      label: 'Codes utilisés',
                      value: '${s.usedRate} %',
                      hint: '${s.used} connexions réussies',
                    ),
                    KpiTile(
                      icon: Icons.shield_rounded,
                      color: AppColors.danger,
                      label: 'Blocages actifs',
                      value: '${s.blocks.length}',
                      hint: s.suspects.isEmpty
                          ? 'rien de suspect sur 24 h'
                          : '${s.suspects.length} suspect(s) sur 24 h',
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                AdminCard(
                  key: const Key('otp_suspects'),
                  title: 'Suspects des dernières 24 h',
                  child: s.suspects.isEmpty
                      ? _empty('Rien d’anormal : les codes envoyés sont utilisés.')
                      : Column(
                          children: [
                            for (final x in s.suspects)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(Icons.warning_amber_rounded, color: AppColors.danger),
                                title: Text('${x.prefix}…', style: const TextStyle(fontWeight: FontWeight.w800)),
                                subtitle: Text('${x.sent} codes vers ${x.numbers} numéros · ${x.used} utilisés'),
                                trailing: s.blocks.any((b) => b.prefix == x.prefix)
                                    ? const Text('Bloqué')
                                    : TextButton(
                                        key: Key('block_${x.prefix}'),
                                        onPressed: () => _block(x.prefix),
                                        child: const Text('Bloquer'),
                                      ),
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 14),
                AdminCard(
                  title: 'Débuts de numéro bloqués',
                  trailing: TextButton.icon(
                    key: const Key('block_add'),
                    onPressed: _block,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Bloquer'),
                  ),
                  child: s.blocks.isEmpty
                      ? _empty('Aucun blocage. Le blocage automatique s’active tout seul en cas de fraude (24 h).')
                      : Column(
                          children: [
                            for (final b in s.blocks)
                              ListTile(
                                key: Key('blocked_${b.prefix}'),
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  b.auto ? Icons.smart_toy_rounded : Icons.block_rounded,
                                  color: AppColors.danger,
                                ),
                                title: Text('${b.prefix}…', style: const TextStyle(fontWeight: FontWeight.w800)),
                                subtitle: Text(
                                  [
                                    b.reason,
                                    if (b.auto) 'automatique' else if (b.byName != null) 'par ${b.byName}',
                                    if (b.expiresAt != null) 'jusqu’au ${dateTime(b.expiresAt!)}',
                                  ].join(' · '),
                                ),
                                trailing: TextButton(
                                  key: Key('unblock_${b.prefix}'),
                                  onPressed: () => _unblock(b.prefix),
                                  child: const Text('Débloquer'),
                                ),
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    for (final (title, map, label) in [
                      ('Par moyen', s.byChannel, (String k) => _channelLabel[k] ?? k),
                      ('Par pays', s.byCountry, _countryLabel),
                    ])
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 280, maxWidth: 520),
                        child: AdminCard(
                          title: title,
                          child: map.isEmpty
                              ? _empty('Aucun code sur la période')
                              : Column(
                                  children: [
                                    for (final e in map.entries)
                                      _Line(label(e.key), '${e.value.sent} codes · ${moneyShort(e.value.cost)}'),
                                  ],
                                ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Coût estimé : SMS 75 F, WhatsApp 45 F, appel 90 F par code (à ajuster avec les factures Twilio).',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────── commerciaux de terrain

/// Back office : commerciaux de terrain, leurs boutiques et leur commission.
class AdminAgentsScreen extends ConsumerWidget {
  const AdminAgentsScreen({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref, [SalesAgent? a]) async {
    final name = TextEditingController(text: a?.name);
    final phone = TextEditingController(text: a?.phone);
    final zone = TextEditingController(text: a?.zone);
    final perActive = TextEditingController(text: '${a?.perActive ?? 1000}');
    final perPro = TextEditingController(text: '${a?.perPro ?? 2000}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(a == null ? 'Nouveau commercial' : 'Modifier ${a.name}'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('agent_name'),
                  controller: name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Nom', prefixIcon: Icon(Icons.person_outline_rounded)),
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('agent_phone'),
                  controller: phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Téléphone (facultatif)',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('agent_zone'),
                  controller: zone,
                  decoration: const InputDecoration(
                    labelText: 'Zone',
                    hintText: 'ex. Sandaga, Pikine',
                    prefixIcon: Icon(Icons.place_outlined),
                  ),
                ),
                const SizedBox(height: 22),
                const Text('Commission par boutique', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                const SizedBox(height: 4),
                Text(
                  'Payée au commercial pour chaque boutique qu’il fait inscrire.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('agent_per_active'),
                  controller: perActive,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Quand elle fait sa 1re vente',
                    suffixText: 'F',
                    prefixIcon: Icon(Icons.point_of_sale_rounded),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('agent_per_pro'),
                  controller: perPro,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Quand elle passe à XIM Pro',
                    suffixText: 'F',
                    prefixIcon: Icon(Icons.workspace_premium_outlined),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: dialogActions([
          CancelButton(onPressed: () => Navigator.pop(ctx, false)),
          ConfirmButton(label: 'Enregistrer', onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      final code = await ref
          .read(repoProvider)
          .adminSaveAgent(
            id: a?.id,
            name: name.text.trim(),
            phone: phone.text.trim().isEmpty ? null : phone.text.trim(),
            zone: zone.text.trim().isEmpty ? null : zone.text.trim(),
            perActive: int.tryParse(perActive.text) ?? 0,
            perPro: int.tryParse(perPro.text) ?? 0,
          );
      ref.invalidate(adminAgentsProvider);
      if (context.mounted) {
        showInfo(context, a == null ? 'Code du commercial : $code (à saisir à l’inscription)' : 'Enregistré');
      }
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _pay(BuildContext context, WidgetRef ref, SalesAgent a) async {
    final amount = TextEditingController(text: a.due > 0 ? '${a.due}' : '');
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Versement à ${a.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const Key('payout_amount'),
              controller: amount,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(labelText: 'Montant versé (F)', helperText: 'Dû : ${moneyShort(a.due)}'),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: note,
              decoration: const InputDecoration(labelText: 'Note', hintText: 'ex. Wave du 3 décembre'),
            ),
          ],
        ),
        actions: dialogActions([
          CancelButton(onPressed: () => Navigator.pop(ctx, false)),
          ConfirmButton(label: 'Enregistrer', onPressed: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    final n = int.tryParse(amount.text) ?? 0;
    if (ok != true || n <= 0 || !context.mounted) return;
    if (!await confirmSensitive(context, ref, action: 'Enregistrer un versement')) return;
    try {
      await ref.read(repoProvider).adminPayAgent(a.id, n, note: note.text.trim().isEmpty ? null : note.text.trim());
      ref.invalidate(adminAgentsProvider);
      if (context.mounted) showInfo(context, 'Versement de ${moneyShort(n)} enregistré');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pad = _pad(context);
    final data = ref.watch(adminAgentsProvider);
    return AdminShell(
      section: AdminSection.agents,
      title: 'Commerciaux',
      subtitle: 'Les agents de terrain, les boutiques qu’ils apportent, leur commission',
      actions: [
        IconButton(
          key: const Key('agent_add'),
          tooltip: 'Nouveau commercial',
          onPressed: () => _edit(context, ref),
          icon: const Icon(Icons.person_add_alt_1_rounded),
        ),
      ],
      child: AsyncView<List<SalesAgent>>(
        value: data,
        onRetry: () => ref.invalidate(adminAgentsProvider),
        data: (agents) => ListView(
          padding: EdgeInsets.fromLTRB(pad, 0, pad, _wide(context) ? 32 : 110),
          children: [
            TileGrid(
              children: [
                KpiTile(
                  icon: Icons.badge_rounded,
                  color: AppColors.sky,
                  label: 'Commerciaux actifs',
                  value: '${agents.where((a) => a.active).length}',
                ),
                KpiTile(
                  icon: Icons.storefront_rounded,
                  color: AppColors.green,
                  label: 'Boutiques apportées',
                  value: '${agents.fold(0, (t, a) => t + a.signups)}',
                  hint: '${agents.fold(0, (t, a) => t + a.selling)} vendent',
                ),
                KpiTile(
                  icon: Icons.workspace_premium_rounded,
                  color: const Color(0xFFFF7A00),
                  label: 'Passées à Pro',
                  value: '${agents.fold(0, (t, a) => t + a.pro)}',
                ),
                KpiTile(
                  icon: Icons.payments_rounded,
                  color: AppColors.danger,
                  label: 'Commissions dues',
                  value: moneyShort(agents.fold(0, (t, a) => t + a.due)),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (agents.isEmpty)
              EmptyHint(
                icon: Icons.badge_rounded,
                title: 'Aucun commercial',
                text: 'Ajoutez vos agents de terrain : chacun reçoit un code à donner aux commerçants à l’inscription.',
                actions: [
                  FilledButton.icon(
                    onPressed: () => _edit(context, ref),
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: const Text('Ajouter un commercial'),
                  ),
                ],
              )
            else
              for (final a in agents)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AdminCard(
                    key: Key('agent_${a.code}'),
                    title: a.active ? a.name : '${a.name} (inactif)',
                    trailing: PopupMenuButton<String>(
                      tooltip: 'Actions',
                      onSelected: (v) async {
                        switch (v) {
                          case 'edit':
                            await _edit(context, ref, a);
                          case 'pay':
                            await _pay(context, ref, a);
                          case 'toggle':
                            try {
                              await ref.read(repoProvider).adminAgentActive(a.id, !a.active);
                              ref.invalidate(adminAgentsProvider);
                            } catch (e) {
                              if (context.mounted) showError(context, e);
                            }
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(value: 'pay', child: Text('Enregistrer un versement')),
                        const PopupMenuItem(value: 'edit', child: Text('Modifier')),
                        PopupMenuItem(
                          value: 'toggle',
                          child: Text(a.active ? 'Désactiver le code' : 'Réactiver le code'),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Glass(
                              radius: 10,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              onTap: () {
                                Clipboard.setData(ClipboardData(text: a.code));
                                showInfo(context, 'Code ${a.code} copié');
                              },
                              child: Text(
                                a.code,
                                style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.2),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                [?a.zone, if (a.phone != null) intlPhone(a.phone!)].join(' · '),
                                style: TextStyle(color: AppColors.muted),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _Line('Boutiques inscrites', '${a.signups}'),
                        _Line('Qui vendent (× ${moneyShort(a.perActive)})', '${a.selling}'),
                        _Line('Passées à Pro (× ${moneyShort(a.perPro)})', '${a.pro}'),
                        _Line('Gagné / déjà versé', '${moneyShort(a.earned)} / ${moneyShort(a.paid)}'),
                        _Line(
                          'Reste à verser',
                          moneyShort(a.due),
                          strong: true,
                          color: a.due > 0 ? AppColors.danger : AppColors.green,
                        ),
                        if (a.shops.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final s in a.shops.take(12))
                                Chip(
                                  visualDensity: VisualDensity.compact,
                                  avatar: Icon(
                                    s.pro
                                        ? Icons.workspace_premium_rounded
                                        : s.sold
                                        ? Icons.check_circle_rounded
                                        : Icons.hourglass_empty_rounded,
                                    size: 16,
                                    color: s.pro
                                        ? const Color(0xFFFF7A00)
                                        : s.sold
                                        ? AppColors.green
                                        : AppColors.muted,
                                  ),
                                  label: Text(s.name),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────── codes promo

/// Back office : codes promo (jours de Pro offerts ou remise), utilisations, boutiques restées payantes.
class AdminPromosScreen extends ConsumerWidget {
  const AdminPromosScreen({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final r = await showDialog<_PromoDraft>(context: context, builder: (_) => const _PromoDialog());
    if (r == null || !context.mounted) return;
    try {
      await ref
          .read(repoProvider)
          .adminAddPromo(
            code: r.code,
            label: r.label,
            kind: r.kind,
            days: r.kind == 'days' ? r.value : null,
            percent: r.kind == 'discount' ? r.value : null,
            maxUses: r.maxUses,
            endsAt: r.endsAt,
          );
      ref.invalidate(adminPromosProvider);
      if (context.mounted) showInfo(context, 'Code ${r.code} créé');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pad = _pad(context);
    final data = ref.watch(adminPromosProvider);
    return AdminShell(
      section: AdminSection.promos,
      title: 'Codes promo',
      subtitle: 'Jours de Pro offerts ou remise, à saisir à l’inscription ou sur l’écran Pro',
      actions: [
        IconButton(
          key: const Key('promo_add'),
          tooltip: 'Nouveau code',
          onPressed: () => _add(context, ref),
          icon: const Icon(Icons.add_rounded),
        ),
      ],
      child: AsyncView<List<PromoCode>>(
        value: data,
        onRetry: () => ref.invalidate(adminPromosProvider),
        data: (promos) => ListView(
          padding: EdgeInsets.fromLTRB(pad, 0, pad, _wide(context) ? 32 : 110),
          children: [
            if (promos.isEmpty)
              EmptyHint(
                icon: Icons.local_offer_rounded,
                title: 'Aucun code promo',
                text: 'Ex. TABASKI30 : 30 jours de Pro offerts, jusqu’au 15 juin, 200 utilisations au plus.',
                actions: [
                  FilledButton.icon(
                    onPressed: () => _add(context, ref),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Créer un code'),
                  ),
                ],
              )
            else
              AdminCard(
                title: '${promos.length} code${promos.length > 1 ? 's' : ''}',
                child: Column(
                  children: [
                    for (final p in promos)
                      ListTile(
                        key: Key('promo_${p.code}'),
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          backgroundColor: (p.active ? AppColors.green : AppColors.muted).withValues(alpha: 0.14),
                          child: Icon(
                            p.kind == 'days' ? Icons.card_giftcard_rounded : Icons.percent_rounded,
                            color: p.active ? AppColors.green : AppColors.muted,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          '${p.code} · ${p.offer}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            decoration: p.active ? null : TextDecoration.lineThrough,
                          ),
                        ),
                        subtitle: Text(
                          [
                            p.label,
                            '${p.uses}${p.maxUses == null ? '' : ' / ${p.maxUses}'} utilisation${p.uses > 1 ? 's' : ''}',
                            '${p.paying} restée${p.paying > 1 ? 's' : ''} payante${p.paying > 1 ? 's' : ''}',
                            if (p.endsAt != null) 'jusqu’au ${shortDate(p.endsAt!)}',
                          ].join(' · '),
                        ),
                        trailing: Switch(
                          key: Key('promo_switch_${p.code}'),
                          value: p.active,
                          onChanged: (v) async {
                            try {
                              await ref.read(repoProvider).adminPromoActive(p.code, v);
                              ref.invalidate(adminPromosProvider);
                            } catch (e) {
                              if (context.mounted) showError(context, e);
                            }
                          },
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

typedef _PromoDraft = ({String code, String label, String kind, int value, int? maxUses, DateTime? endsAt});

class _PromoDialog extends StatefulWidget {
  const _PromoDialog();

  @override
  State<_PromoDialog> createState() => _PromoDialogState();
}

class _PromoDialogState extends State<_PromoDialog> {
  final _code = TextEditingController();
  final _label = TextEditingController();
  final _value = TextEditingController(text: '30');
  final _max = TextEditingController();
  String _kind = 'days';
  DateTime? _ends;

  bool get _ready =>
      _code.text.trim().length >= 3 && _label.text.trim().length >= 2 && (int.tryParse(_value.text) ?? 0) > 0;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nouveau code promo'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('promo_new_code'),
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Code', hintText: 'TABASKI30'),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('promo_new_label'),
              controller: _label,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Description', hintText: 'Offre Tabaski'),
            ),
            const SizedBox(height: 18),
            const Text('Ce que le code donne', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                Pill(
                  key: const Key('promo_kind_days'),
                  label: 'Jours offerts',
                  selected: _kind == 'days',
                  onTap: () => setState(() {
                    _kind = 'days';
                    _value.text = '30';
                  }),
                ),
                Pill(
                  key: const Key('promo_kind_discount'),
                  label: 'Remise %',
                  selected: _kind == 'discount',
                  onTap: () => setState(() {
                    _kind = 'discount';
                    _value.text = '20';
                  }),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('promo_new_value'),
              controller: _value,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: _kind == 'days' ? 'Jours de Pro offerts' : 'Remise sur le prochain paiement',
                suffixText: _kind == 'days' ? 'jours' : '%',
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('promo_new_max'),
              controller: _max,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Utilisations au plus (facultatif)',
                hintText: 'Vide : sans limite',
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () async {
                final d = await showDatePicker(
                  context: context,
                  firstDate: DateTime.now(),
                  lastDate: DateTime.now().add(const Duration(days: 730)),
                  initialDate: DateTime.now().add(const Duration(days: 30)),
                );
                if (d != null) setState(() => _ends = DateTime(d.year, d.month, d.day, 23, 59));
              },
              icon: const Icon(Icons.event_rounded, size: 18),
              label: Text(_ends == null ? 'Date de fin (facultatif)' : 'Jusqu’au ${shortDate(_ends!)}'),
            ),
          ],
        ),
      ),
    ),
    actions: dialogActions([
      CancelButton(onPressed: () => Navigator.pop(context)),
      ConfirmButton(
        label: 'Créer',
        onPressed: _ready
            ? () => Navigator.pop<_PromoDraft>(context, (
                code: _code.text.trim().toUpperCase(),
                label: _label.text.trim(),
                kind: _kind,
                value: int.parse(_value.text),
                maxUses: int.tryParse(_max.text),
                endsAt: _ends,
              ))
            : null,
      ),
    ]),
  );
}
