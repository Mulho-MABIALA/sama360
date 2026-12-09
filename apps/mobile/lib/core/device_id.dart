import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

const _key = 'device.id';

/// Identifiant de cet appareil, tiré une fois et gardé : « android:uuid », « ios:… » ou « web:… ».
/// Le serveur s'en sert pour prévenir le titulaire d'une connexion depuis un appareil inconnu.
Future<String?> appDeviceId() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    if (saved != null) return saved;
    final platform = kIsWeb
        ? 'web'
        : defaultTargetPlatform == TargetPlatform.iOS
        ? 'ios'
        : 'android';
    final id = '$platform:${const Uuid().v4()}';
    await prefs.setString(_key, id);
    return id;
  } catch (_) {
    return null; // pas de stockage (tests, navigateur privé) : connexion sans alerte
  }
}
