import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sama360/core/countries.dart';
import 'package:sama360/features/home/monument.dart';
import 'package:sama360/features/home/occasions.dart';

import 'helpers.dart';

void main() {
  setUpAll(loadTestFonts);

  test('fêtes : la bonne photo selon le jour et le pays', () {
    expect(occasionOf(DateTime(2026, 12, 25), Country.sn)?.greeting, 'Joyeux Noël');
    expect(occasionOf(DateTime(2027, 1, 1), Country.cg)?.greeting, 'Bonne année !');
    expect(occasionOf(DateTime(2027, 2, 14), null)?.greeting, 'Bonne Saint-Valentin');
    expect(occasionOf(DateTime(2027, 5, 16), Country.ci)?.greeting, 'Bonne fête de Tabaski');
    expect(occasionOf(DateTime(2027, 3, 10), Country.sn)?.greeting, 'Bonne fête de Korité');
    expect(occasionOf(DateTime(2027, 3, 10), Country.ci)?.greeting, 'Bonne fête du Ramadan');
    expect(occasionOf(DateTime(2027, 7, 23), Country.sn)?.greeting, 'Bon Magal de Touba');
    expect(occasionOf(DateTime(2027, 7, 23), Country.ci), isNull);
    // Indépendances : chacun la sienne
    expect(occasionOf(DateTime(2027, 4, 4), Country.sn)?.greeting, 'Bonne fête de l’indépendance');
    expect(occasionOf(DateTime(2027, 4, 4), Country.ci), isNull);
    expect(occasionOf(DateTime(2027, 8, 7), Country.ci)?.photo.place, contains('Yamoussoukro'));
    expect(occasionOf(DateTime(2027, 8, 15), Country.cg)?.photo.place, contains('Brazzaville'));
    expect(occasionOf(DateTime(2027, 6, 3), Country.sn), isNull);
  });

  test('toutes les photos de fête existent dans l’app', () {
    for (final o in occasions) {
      expect(File(o.photo.asset).existsSync(), isTrue, reason: o.photo.asset);
      expect(o.photo.license, isNotEmpty);
    }
  });

  testWidgets('accueil un jour de fête : le vœu remplace le nom du monument', (tester) async {
    phoneSize(tester);
    await pumpSama(tester, overrides: [monumentDateProvider.overrideWithValue(DateTime(2026, 12, 25))]);
    expect(find.byKey(const Key('occasion_chip')), findsOneWidget);
    expect(find.text('Joyeux Noël'), findsOneWidget);
  });
}
