import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/en.dart';

/// Langues de l'app. Le texte français sert de clé ; l'anglais vient du dictionnaire [enStrings].
const appLanguages = {'fr': 'Français', 'en': 'English'};

String _lang = 'fr';

/// Langue en cours : « fr » ou « en ».
String get appLang => _lang;

/// Pour les formats de date et de nombre (intl).
String get appLocale => _lang;

/// Change la langue de tout le code (formats compris). L'interface suit via [languageProvider].
void setAppLang(String lang) {
  _lang = appLanguages.containsKey(lang) ? lang : 'fr';
  Intl.defaultLocale = _lang;
}

/// Traduit un texte écrit en français. `{0}`, `{1}`… sont remplacés par [args], dans l'ordre.
/// Une phrase pas encore traduite reste en français (jamais de texte vide).
String tr(String fr, [List<Object?> args = const []]) {
  var s = _lang == 'fr' ? fr : (enStrings[fr] ?? fr);
  for (var i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i] ?? ''}');
  }
  return s;
}

/// Singulier ou pluriel : `plural(n, '{0} produit', '{0} produits')` ; [more] remplit {1}, {2}…
String plural(num n, String one, String many, [List<Object?> more = const []]) =>
    tr(n.abs() < 2 ? one : many, [n, ...more]);

const _key = 'app.lang';

/// Langue au lancement : celle choisie, sinon celle du téléphone (anglais ou français).
Future<String> loadAppLang(String deviceLanguage) async {
  String? saved;
  try {
    saved = (await SharedPreferences.getInstance()).getString(_key);
  } catch (_) {}
  final lang = saved ?? (deviceLanguage == 'en' ? 'en' : 'fr');
  setAppLang(lang);
  return lang;
}

/// La langue choisie, gardée sur le téléphone. Changer la langue redessine toute l'app.
class LanguageController extends Notifier<String> {
  @override
  String build() => appLang;

  Future<void> set(String lang) async {
    setAppLang(lang);
    state = appLang;
    try {
      await (await SharedPreferences.getInstance()).setString(_key, appLang);
    } catch (_) {}
  }
}

final languageProvider = NotifierProvider<LanguageController, String>(LanguageController.new);
