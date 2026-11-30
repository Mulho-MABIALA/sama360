import 'package:flutter_test/flutter_test.dart';
import 'package:sama360/core/crash_reports.dart';

void main() {
  test('masque les numéros de téléphone', () {
    expect(maskPhones('Échec pour +221771234567'), 'Échec pour +221…67');
    expect(maskPhones('Stock 1500 F'), 'Stock 1500 F');
  });
  test('inactif sans SENTRY_DSN', () {
    expect(crashReportsEnabled, isFalse);
  });
}
