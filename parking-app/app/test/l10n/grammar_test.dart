import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/l10n/l10n.dart';
import 'package:parking_app/services/place_context.dart';

void main() {
  const french = FrenchGrammar();
  final tuesday = DateTime(2026, 12, 22, 16, 10);

  test('à la minute, ou à l’heure ronde', () {
    expect(french.clock(DateTime(2026, 12, 22, 9, 5)), '9\u00A0h\u00A005');
    expect(french.clock(DateTime(2026, 12, 22, 20)), '20\u00A0h\u00A000');
    expect(french.hour(DateTime(2026, 12, 22, 20)), '20\u00A0h');
    expect(french.hour(DateTime(2026, 12, 22, 20, 30)), '20\u00A0h\u00A030');
  });

  test('l’heure seule le jour même, puis « demain », puis le jour', () {
    expect(french.moment(DateTime(2026, 12, 22, 20), tuesday), '20\u00A0h');
    expect(
      french.moment(DateTime(2026, 12, 22, 20, 5), tuesday),
      '20\u00A0h\u00A005',
    );
    expect(
      french.moment(DateTime(2026, 12, 23, 9), tuesday),
      'demain 9\u00A0h',
    );
    expect(french.moment(DateTime(2026, 12, 28, 9), tuesday), 'lundi 9\u00A0h');
  });

  test('ce soir à minuit : « minuit », pas « demain 0\u00A0h »', () {
    expect(french.moment(DateTime(2026, 12, 23), tuesday), 'minuit');
    expect(french.at(DateTime(2026, 12, 23), tuesday), 'à minuit');
    expect(
      french.moment(DateTime(2026, 12, 23, 0, 30), tuesday),
      'demain 0\u00A0h\u00A030',
    );
    expect(french.moment(DateTime(2026, 12, 24), tuesday), 'jeudi 0\u00A0h');
  });

  test('le préfixe du jour même ne sert que ce jour-là', () {
    expect(french.at(DateTime(2026, 12, 22, 18), tuesday), 'à 18\u00A0h');
    expect(french.at(DateTime(2026, 12, 23, 6), tuesday), 'demain 6\u00A0h');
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
        french.moment(atZone(morning, zone), atZone(evening, zone)),
        'demain 9\u00A0h',
        reason: '$zone $evening',
      );
    }
  });
}
