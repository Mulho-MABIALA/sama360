import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Durée minimale de l'écran de démarrage (logo et nom XIM sur fond vert), avec sa barre de chargement.
const splashMinimum = Duration(seconds: 4);

/// Vrai tant que l'écran de démarrage doit rester affiché, même si la session est déjà prête.
/// Coupé dans les tests (pas d'attente).
class SplashHold extends Notifier<bool> {
  @override
  bool build() {
    final testing = WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (testing) return false;
    final t = Timer(splashMinimum, () => state = false);
    ref.onDispose(t.cancel);
    return true;
  }
}

final splashHoldProvider = NotifierProvider<SplashHold, bool>(SplashHold.new);
