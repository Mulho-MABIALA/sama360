import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'admin_widgets.dart';

/// Back office : santé technique du serveur (base, Redis, codes SMS, sessions, files d'attente).
class AdminSystemScreen extends ConsumerWidget {
  const AdminSystemScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = MediaQuery.sizeOf(context).width >= adminWide;
    final pad = wide ? 28.0 : 16.0;
    final data = ref.watch(adminSystemProvider);
    return AdminShell(
      section: AdminSection.system,
      title: 'Système',
      subtitle: 'Santé technique de XIM',
      actions: [
        IconButton(
          tooltip: 'Actualiser',
          onPressed: () => ref.invalidate(adminSystemProvider),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      child: AsyncView(
        value: data,
        onRetry: () => ref.invalidate(adminSystemProvider),
        data: (s) {
          Widget status(String label, bool ok, String detail, {Key? key}) => _Status(
            key: key,
            label: label,
            ok: ok,
            detail: detail,
          );
          Widget line(String label, String value, {Color? color}) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(child: Text(label, style: TextStyle(color: AppColors.muted))),
                Text(value, style: TextStyle(fontWeight: FontWeight.w800, color: color)),
              ],
            ),
          );
          final up = s.uptimeMinutes >= 120 ? '${s.uptimeMinutes ~/ 60} h' : '${s.uptimeMinutes} min';
          final cards = [
            AdminCard(
              title: 'Services',
              child: Column(
                children: [
                  status('Base de données', s.dbOk, '${s.dbMs} ms', key: const Key('sys_db')),
                  status('Redis (files d’attente)', s.redisOk, s.redisOk ? '${s.redisMs} ms' : 'injoignable', key: const Key('sys_redis')),
                  status(
                    'Suivi des plantages (Sentry)',
                    s.crashReports,
                    s.crashReports ? 'actif' : 'SENTRY_DSN absent',
                    key: const Key('sys_sentry'),
                  ),
                ],
              ),
            ),
            AdminCard(
              title: 'Serveur',
              child: Column(
                children: [
                  line('Version déployée', s.version),
                  line('Environnement', s.environment),
                  line('Démarré depuis', up),
                ],
              ),
            ),
            AdminCard(
              title: 'Codes de connexion',
              trailing: Text('SMS payants', style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
              child: Column(
                children: [
                  line('Envoyés sur 24 h', '${s.otp24h}'),
                  line('Utilisés sur 24 h', '${s.otpUsed24h}'),
                  line('Par WhatsApp sur 24 h', '${s.otpWhatsApp24h}'),
                  line('Envoyés sur 7 jours', '${s.otp7d}'),
                  if (s.otp24h >= 10 && s.otpUsed24h * 2 < s.otp24h)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Moins de la moitié des codes sont utilisés : les SMS arrivent-ils bien ?',
                        key: const Key('sys_otp_warning'),
                        style: TextStyle(color: AppColors.warnText, fontWeight: FontWeight.w700, fontSize: 12.5),
                      ),
                    ),
                ],
              ),
            ),
            AdminCard(
              title: 'Utilisation',
              child: Column(
                children: [
                  line('Comptes connectés sur 24 h', '${s.active24h}'),
                  line('Comptes connectés sur 7 jours', '${s.active7d}'),
                  line('Comptes suspendus', '${s.suspendedAccounts}', color: s.suspendedAccounts > 0 ? AppColors.danger : null),
                  line('Téléphones avec notifications', '${s.pushDevices}'),
                ],
              ),
            ),
            AdminCard(
              title: 'Files d’attente',
              child: Column(
                children: [
                  line('Notifications en attente', '${s.pushBacklog}', color: s.pushBacklog > 50 ? AppColors.warnText : null),
                  line('Événements en attente', '${s.eventsBacklog}', color: s.eventsBacklog > 50 ? AppColors.warnText : null),
                  line('Événements en échec', '${s.eventsFailed}', color: s.eventsFailed > 0 ? AppColors.danger : null),
                ],
              ),
            ),
          ];
          return ListView(
            padding: EdgeInsets.fromLTRB(pad, 0, pad, wide ? 32 : 110),
            children: [
              if (wide)
                LayoutBuilder(
                  builder: (context, box) => Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: [for (final c in cards) SizedBox(width: (box.maxWidth - 14) / 2, child: c)],
                  ),
                )
              else
                for (final c in cards) Padding(padding: const EdgeInsets.only(bottom: 14), child: c),
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Vérifié à ${DateFormat('HH:mm:ss', 'fr').format(s.checkedAt.toLocal())}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ),
              const AdminFooter(),
            ],
          );
        },
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({super.key, required this.label, required this.ok, required this.detail});
  final String label, detail;
  final bool ok;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Icon(ok ? Icons.check_circle_rounded : Icons.error_rounded, size: 18, color: ok ? AppColors.leaf : AppColors.danger),
        const SizedBox(width: 10),
        Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
        Text(detail, style: TextStyle(color: ok ? AppColors.muted : AppColors.danger, fontWeight: FontWeight.w700)),
      ],
    ),
  );
}
