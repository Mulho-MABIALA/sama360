import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/app_shortcuts.dart';
import 'core/brand_logo_data.dart';
import 'core/crash_reports.dart';
import 'core/api/session_store.dart';
import 'core/display.dart';
import 'core/glass.dart';
import 'core/i18n.dart';
import 'core/keyboard_shortcuts.dart';
import 'core/offline/kv_store.dart';
import 'core/offline/pending_sales.dart';
import 'core/providers.dart';
import 'core/responsive.dart';
import 'core/support_view.dart';
import 'core/push.dart';
import 'core/theme.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/pin_screen.dart';
import 'features/home/monument.dart';
import 'features/home/occasions.dart';
import 'router.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Safari sur iPhone : sans flou ni fond animé, sinon la page plante par manque de mémoire
  if (Motion.iosWeb) {
    Motion.blur = false;
    Motion.enabled = false;
  }
  await initializeDateFormatting('fr');
  await initializeDateFormatting('en');
  // Langue de l'app : celle choisie, sinon celle du téléphone (anglais ou français)
  await loadAppLang(WidgetsBinding.instance.platformDispatcher.locale.languageCode);
  // Vue support XIM (lien du back office) : session à part, rien gardé dans le navigateur
  if (kIsWeb) SupportView.readFrom(Uri.base);
  SessionStore sessions = kIsWeb ? PrefsSessionStore() : SecureSessionStore();
  if (SupportView.active) {
    sessions = MemorySessionStore()
      ..session = Session(accessToken: SupportView.token!, refreshToken: 'support-view')
      ..businessId = SupportView.businessId;
  }
  // Cache hors ligne et ventes en attente : gardés sur le téléphone entre deux lancements.
  KeyValueStore store;
  try {
    store = SupportView.active ? MemoryStore() : PrefsStore(await SharedPreferences.getInstance());
  } catch (_) {
    store = MemoryStore();
  }
  await runWithCrashReports(
    () => runApp(
      ProviderScope(
        retry: samaRetry,
        overrides: [sessionStoreProvider.overrideWithValue(sessions), keyValueStoreProvider.overrideWithValue(store)],
        child: const SamaApp(),
      ),
    ),
  );
}

/// Notifications push : abonne l'appareil dès la connexion ; une notification touchée ouvre son écran.
final pushBootstrapProvider = Provider<void>((ref) {
  final push = ref.read(pushProvider.notifier);
  push.onOpenLink = (link) => ref.read(pendingLinkProvider.notifier).set(link);
  ref.listen(authProvider, (_, next) {
    if ((next.value?.signedIn ?? false) && !SupportView.active) push.start();
    setCrashUser(next.value?.me?.id);
  }, fireImmediately: true);
  // Nouvelle langue choisie : les notifications du téléphone suivent (la connexion l'envoie déjà via X-Lang).
  ref.listen(languageProvider, (prev, lang) {
    if (prev == lang || !(ref.read(authProvider).value?.signedIn ?? false) || SupportView.active) return;
    ref.read(repoProvider).updateLocale(lang).catchError((_) {});
  });
});

class SamaApp extends ConsumerWidget {
  const SamaApp({super.key, this.googleFonts = true});
  final bool googleFonts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final display = ref.watch(displaySettingsProvider);
    final brand = ref.watch(brandColorProvider);
    ref.watch(pushBootstrapProvider);
    ref.watch(appShortcutsProvider);
    final lang = ref.watch(languageProvider);
    return MaterialApp.router(
      title: 'XIM',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(SamaPalette.light(brand), googleFonts: googleFonts),
      darkTheme: AppTheme.build(SamaPalette.dark(brand), googleFonts: googleFonts),
      themeMode: display.mode,
      routerConfig: ref.watch(routerProvider),
      locale: Locale(lang),
      supportedLocales: const [Locale('fr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) {
        // Mode effectif (système, clair ou sombre) et couleur de la boutique → palette de l'app.
        syncPalette(Theme.of(context).brightness, brand);
        // Changement de langue : les écrans sont reconstruits (textes, dates) sans perdre le code secret
        final page = KeyedSubtree(key: ValueKey('lang-$lang'), child: child!);
        // Code secret par-dessus toute l'app (l'écran en cours reste monté dessous)
        final gated = SupportBanner(
          child: _Precache(
            child: KeyboardShortcuts(child: SupportView.active ? page : PinGate(child: page)),
          ),
        );
        // Télé et grands écrans : toute l'interface agrandie (voir UiScale)
        if (!display.largeText) return UiScale(child: gated);
        final mq = MediaQuery.of(context);
        return UiScale(
          child: MediaQuery(
            data: mq.copyWith(textScaler: TextScaler.linear((mq.textScaler.scale(1) * largeTextScale).clamp(1.0, 2.0))),
            child: gated,
          ),
        );
      },
    );
  }
}

/// Logo et photo du jour chargés dès le lancement : les écrans du code secret et de connexion
/// s'affichent tout de suite complets, sans image qui arrive après coup.
class _Precache extends ConsumerStatefulWidget {
  const _Precache({required this.child});
  final Widget child;

  @override
  ConsumerState<_Precache> createState() => _PrecacheState();
}

class _PrecacheState extends ConsumerState<_Precache> {
  bool _done = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_done) return;
    _done = true;
    // Sans lire l'entreprise (pas encore connectée) : monument du jour et fête commune à tous les pays
    final date = ref.read(monumentDateProvider);
    final photos = [monumentOfDay(date).asset, ?occasionOf(date, null)?.photo.asset];
    precacheImage(MemoryImage(brandLogoBytes), context).ignore();
    for (final asset in photos) {
      precacheImage(AssetImage(asset), context).ignore();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
