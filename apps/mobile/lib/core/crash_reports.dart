import 'package:sentry_flutter/sentry_flutter.dart';

/// Suivi des plantages (Sentry). Actif seulement si l'app est compilée avec
/// `--dart-define=SENTRY_DSN=...` ; sinon rien n'est envoyé.
const sentryDsn = String.fromEnvironment('SENTRY_DSN');
bool get crashReportsEnabled => sentryDsn.isNotEmpty;

/// Numéros de téléphone masqués dans les messages d'erreur (+221…67).
String maskPhones(String text) => text.replaceAllMapped(RegExp(r'\+?\d[\d ]{7,}\d'), (m) {
      final s = m[0]!;
      final digits = s.replaceAll(RegExp(r'\D'), '');
      return digits.length < 8 ? s : '${s.substring(0, 4)}…${digits.substring(digits.length - 2)}';
    });

/// Lance l'app sous la surveillance de Sentry (ou directement si Sentry n'est pas configuré).
Future<void> runWithCrashReports(void Function() appRunner) async {
  if (!crashReportsEnabled) {
    appRunner();
    return;
  }
  await SentryFlutter.init(
    (o) {
      o.dsn = sentryDsn;
      o.environment = const String.fromEnvironment('SENTRY_ENV', defaultValue: 'production');
      o.sendDefaultPii = false;
      o.tracesSampleRate = 0;
      o.attachScreenshot = false;
      o.attachViewHierarchy = false;
      o.beforeSend = (event, hint) {
        final values = event.exceptions;
        if (values != null) {
          for (final e in values) {
            if (e.value != null) e.value = maskPhones(e.value!);
          }
        }
        final msg = event.message;
        if (msg != null) event.message = SentryMessage(maskPhones(msg.formatted));
        return event;
      };
    },
    appRunner: appRunner,
  );
}

/// Rattache les plantages au compte connecté (identifiant seulement, jamais le numéro).
void setCrashUser(String? userId) {
  if (!crashReportsEnabled) return;
  Sentry.configureScope((s) => s.setUser(userId == null ? null : SentryUser(id: userId)));
}
