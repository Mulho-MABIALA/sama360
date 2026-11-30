import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../router.dart';

/// Raccourcis clavier sur ordinateur (web, Windows) :
/// « / » ou Ctrl+K : rechercher · F2 : nouvelle vente · F4 : historique des ventes.
class KeyboardShortcuts extends ConsumerWidget {
  const KeyboardShortcuts({super.key, required this.child});
  final Widget child;

  static bool get enabled =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;

  /// On est en train d'écrire dans un champ : « / » reste un caractère.
  static bool get _typing =>
      FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>() != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!enabled) return child;
    void go(String route, {bool push = false}) {
      final r = ref.read(routerProvider);
      push ? r.push(route) : r.go(route);
    }

    void search() {
      if (!_typing) go('/search', push: true);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.slash): search,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => go('/search', push: true),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () => go('/search', push: true),
        const SingleActivator(LogicalKeyboardKey.f2): () => go('/pos'),
        const SingleActivator(LogicalKeyboardKey.f4): () => go('/sales', push: true),
      },
      child: Focus(autofocus: true, child: child),
    );
  }
}
