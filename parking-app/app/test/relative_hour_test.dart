import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/services/place_context.dart';
import 'package:parking_app/services/relative_hour.dart';

void main() {
  final tuesday = DateTime(2026, 12, 22, 16, 10);

  test('à la minute, ou à l’heure ronde', () {
    expect(formatClock(DateTime(2026, 12, 22, 9, 5)), '9 h 05');
    expect(formatClock(DateTime(2026, 12, 22, 20)), '20 h 00');
    expect(formatHour(DateTime(2026, 12, 22, 20)), '20 h');
    expect(formatHour(DateTime(2026, 12, 22, 20, 30)), '20 h 30');
  });

  test('l’heure seule le jour même, puis « demain », puis le jour', () {
    expect(formatRelativeHour(DateTime(2026, 12, 22, 20), tuesday), '20 h');
    expect(
      formatRelativeHour(DateTime(2026, 12, 22, 20, 5), tuesday),
      '20 h 05',
    );
    expect(
      formatRelativeHour(DateTime(2026, 12, 23, 9), tuesday),
      'demain 9 h',
    );
    expect(formatRelativeHour(DateTime(2026, 12, 28, 9), tuesday), 'lundi 9 h');
  });

  test('ce soir à minuit : « minuit », pas « demain 0 h »', () {
    expect(formatRelativeHour(DateTime(2026, 12, 23), tuesday), 'minuit');
    expect(
      formatRelativeHour(DateTime(2026, 12, 23), tuesday, sameDayPrefix: 'à '),
      'à minuit',
    );
    expect(
      formatRelativeHour(DateTime(2026, 12, 23, 0, 30), tuesday),
      'demain 0 h 30',
    );
    expect(formatRelativeHour(DateTime(2026, 12, 24), tuesday), 'jeudi 0 h');
  });

  test('le préfixe du jour même ne sert que ce jour-là', () {
    expect(
      formatRelativeHour(
        DateTime(2026, 12, 22, 18),
        tuesday,
        sameDayPrefix: 'à ',
      ),
      'à 18 h',
    );
    expect(
      formatRelativeHour(
        DateTime(2026, 12, 23, 6),
        tuesday,
        sameDayPrefix: 'à ',
      ),
      'demain 6 h',
    );
  });

  test('nuits de changement d’heure : « demain » reste demain', () {
    for (final (zone, evening, morning) in [
      // 23 h seulement séparent les deux minuits…
      (
        'Europe/Paris',
        DateTime.utc(2027, 3, 27, 22, 30),
        DateTime.utc(2027, 3, 28, 7),
      ),
      // … et là, 25 h.
      (
        'Europe/Paris',
        DateTime.utc(2027, 10, 30, 21, 30),
        DateTime.utc(2027, 10, 31, 8),
      ),
      (
        'America/New_York',
        DateTime.utc(2027, 3, 14, 4, 30),
        DateTime.utc(2027, 3, 14, 13),
      ),
    ]) {
      expect(
        formatRelativeHour(atZone(morning, zone), atZone(evening, zone)),
        'demain 9 h',
        reason: '$zone $evening',
      );
    }
  });
}
