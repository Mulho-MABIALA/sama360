import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quick_actions/quick_actions.dart';

import '../router.dart';
import 'i18n.dart';

/// Appui long sur l'icône de l'app (Android) : Vendre, Nouveau produit, Ventes, Nouveau client.
/// Web : les mêmes raccourcis sont dans web/manifest.json (app installée sur l'écran d'accueil).
const appShortcuts = {
  'sell': ('Nouvelle vente', '/pos'),
  'product': ('Ajouter un produit', '/products/new'),
  'sales': ('Historique des ventes', '/sales'),
  'customer': ('Nouveau client', '/customers/new'),
};

final appShortcutsProvider = Provider<void>((ref) {
  // Pas de raccourcis d'icône sur le web ni dans les tests (pas de plateforme native)
  final testing = WidgetsBinding.instance.runtimeType.toString().contains('Test');
  if (kIsWeb || testing || defaultTargetPlatform != TargetPlatform.android) return;
  final qa = const QuickActions();
  try {
    qa.initialize((type) {
      final route = appShortcuts[type]?.$2;
      if (route == null) return;
      final router = ref.read(routerProvider);
      route == '/pos' ? router.go(route) : router.push(route);
    });
    qa
        .setShortcutItems([
          for (final e in appShortcuts.entries) ShortcutItem(type: e.key, localizedTitle: tr(e.value.$1)),
        ])
        .catchError((_) {});
  } catch (_) {
    // Lanceur sans raccourcis : rien à faire
  }
});
