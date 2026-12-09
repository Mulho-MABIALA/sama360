import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/countries.dart';
import '../../core/providers.dart';
import 'monument.dart';
import 'monuments_data.dart';
import '../../core/i18n.dart';

/// Fête ou grand événement : ce jour-là, l'accueil montre sa photo et un vœu au lieu du monument.
class Occasion {
  const Occasion(this._greeting, this.photo, this.days, {this.countries});

  /// « Bonne fête de Tabaski », affiché sur l'étiquette de l'en-tête.
  final String _greeting;
  String get greeting => tr(_greeting);
  final Monument photo;

  /// Jours concernés (année, mois, jour), ou chaque année si l'année vaut 0.
  final List<(int, int, int)> days;

  /// Pays où la fête s'affiche (null : partout).
  final Set<Country>? countries;

  bool matches(DateTime date, Country? country) {
    if (countries != null && (country == null || !countries!.contains(country))) return false;
    return days.any((d) => d.$2 == date.month && d.$3 == date.day && (d.$1 == 0 || d.$1 == date.year));
  }
}

Monument _monument(String asset) => monuments.firstWhere((m) => m.asset == asset);

const _tabaski = Monument(
  name: 'Tabaski',
  place: 'Plage de Ngor, Dakar, Sénégal',
  asset: 'assets/events/tabaski.jpg',
  author: 'Tbo47',
  license: 'CC0',
  source: 'https://commons.wikimedia.org/wiki/File:Moutons_pour_la_Tabaski_sur_la_plage_de_Ngor_%C3%A0_Dakar.jpg',
);
const _magal = Monument(
  name: 'Grand Magal de Touba',
  place: 'Touba, Sénégal',
  asset: 'assets/events/magal.jpg',
  author: 'Kateryna Serdiuk',
  license: 'CC BY-SA 4.0',
  source: 'https://commons.wikimedia.org/wiki/File:Grandmagal_2019_by_Serdiuk.jpg',
);
const _newYear = Monument(
  name: 'Nouvel an',
  place: 'Feux d’artifice du Nouvel an',
  asset: 'assets/events/nouvel-an.jpg',
  author: 'Ondrejk',
  license: 'Domaine public',
  source: 'https://commons.wikimedia.org/wiki/File:Bratislava_New_Year_Fireworks.jpg',
);
const _christmas = Monument(
  name: 'Noël',
  place: 'Illuminations de Noël',
  asset: 'assets/events/noel.jpg',
  author: 'Roan Fourie',
  license: 'CC BY-SA 2.0',
  source: 'https://commons.wikimedia.org/wiki/File:Christmas_Lights_in_Randfontein_2023.jpg',
);
const _valentine = Monument(
  name: 'Saint-Valentin',
  place: 'Bouquet de roses',
  asset: 'assets/events/saint-valentin.jpg',
  author: 'Montanabw',
  license: 'CC BY-SA 4.0',
  source: 'https://commons.wikimedia.org/wiki/File:Red_roses_from_bouquet.jpg',
);

/// Les fêtes, de la plus précise à la plus générale (la première qui correspond l'emporte).
/// Fêtes musulmanes : dates prévues (lune), avec un jour de marge de chaque côté.
final List<Occasion> occasions = [
  Occasion('Bonne fête de Tabaski', _tabaski, const [
    (2027, 5, 15), (2027, 5, 16), (2027, 5, 17), (2027, 5, 18), //
    (2028, 5, 4), (2028, 5, 5), (2028, 5, 6), (2028, 5, 7),
  ]),
  Occasion(
    'Bonne fête de Korité',
    _monument('assets/monuments/grande-mosquee-de-touba.jpg'),
    const [
      (2027, 3, 9), (2027, 3, 10), (2027, 3, 11), //
      (2028, 2, 26), (2028, 2, 27), (2028, 2, 28),
    ],
    countries: {Country.sn},
  ),
  Occasion('Bonne fête du Ramadan', _monument('assets/monuments/grande-mosquee-de-touba.jpg'), const [
    (2027, 3, 9), (2027, 3, 10), (2027, 3, 11), //
    (2028, 2, 26), (2028, 2, 27), (2028, 2, 28),
  ]),
  Occasion(
    'Bon Magal de Touba',
    _magal,
    const [
      (2027, 7, 22), (2027, 7, 23), (2027, 7, 24), //
      (2028, 7, 10), (2028, 7, 11), (2028, 7, 12),
    ],
    countries: {Country.sn},
  ),
  Occasion(
    'Bonne fête de l’indépendance',
    _monument('assets/monuments/monument-de-la-renaissance-africaine.jpg'),
    const [(0, 4, 4)],
    countries: {Country.sn},
  ),
  Occasion(
    'Bonne fête de l’indépendance',
    _monument('assets/monuments/basilique-notre-dame-de-la-paix.jpg'),
    const [(0, 8, 7)],
    countries: {Country.ci},
  ),
  Occasion(
    'Bonne fête de l’indépendance',
    _monument('assets/monuments/basilique-sainte-anne-du-congo.jpg'),
    const [(0, 8, 15)],
    countries: {Country.cg},
  ),
  Occasion('Bonne Saint-Valentin', _valentine, const [(0, 2, 13), (0, 2, 14)]),
  Occasion('Joyeux Noël', _christmas, const [(0, 12, 24), (0, 12, 25)]),
  Occasion('Bonne année !', _newYear, const [(0, 12, 31), (0, 1, 1), (0, 1, 2)]),
];

/// La fête du jour pour ce pays, s'il y en a une.
Occasion? occasionOf(DateTime date, Country? country) {
  for (final o in occasions) {
    if (o.matches(date, country)) return o;
  }
  return null;
}

/// Photo du jour de l'accueil : la fête s'il y en a une, sinon le monument du jour.
final photoOfDayProvider = Provider<(Monument, String?)>((ref) {
  final date = ref.watch(monumentDateProvider);
  final country = ref.watch(currentBusinessProvider).value?.country;
  final o = occasionOf(date, country);
  return o == null ? (monumentOfDay(date), null) : (o.photo, o.greeting);
});
