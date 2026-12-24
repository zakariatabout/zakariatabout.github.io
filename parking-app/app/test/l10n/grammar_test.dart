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

  test('une période finit à minuit le soir où elle finit', () {
    String until(int day, [int hour = 0]) =>
        french.until(DateTime(2026, 12, day, hour), tuesday);
    expect(until(23), 'jusqu’à minuit');
    expect(until(24), 'jusqu’à demain minuit');
    expect(until(26), 'jusqu’à vendredi minuit');
    expect(until(26, 1), 'jusqu’à samedi 1\u00A0h');
    expect(french.from(DateTime(2026, 12, 26), tuesday), 'dès samedi 0\u00A0h');
  });

  test('le préfixe du jour même ne sert que ce jour-là', () {
    expect(french.at(DateTime(2026, 12, 22, 18), tuesday), 'à 18\u00A0h');
    expect(french.at(DateTime(2026, 12, 23, 6), tuesday), 'demain 6\u00A0h');
  });

  group('les autres langues', () {
    final tonight = DateTime(2026, 12, 22, 20);
    final midnight = DateTime(2026, 12, 23);
    final tomorrow = DateTime(2026, 12, 23, 9);
    final monday = DateTime(2026, 12, 28, 9, 30);

    /// Jusqu'à, à partir de, depuis, à : pour chacun des quatre moments.
    void says(Grammar grammar, Map<String, List<String>> expected) {
      final moments = [tonight, midnight, tomorrow, monday];
      List<String> all(String Function(DateTime, DateTime) of) => [
        for (final moment in moments)
          of(moment, tuesday).replaceAll('\u00A0', ' '),
      ];
      expect({
        'until': all(grammar.until),
        'from': all(grammar.from),
        'since': all(grammar.since).sublist(0, 1),
        'at': all(grammar.at),
      }, expected);
    }

    test('anglais, douze heures', () {
      usesTwelveHours = true;
      says(const EnglishGrammar(), {
        'until': [
          'until 8 PM',
          'until midnight',
          'until 9 AM tomorrow',
          'until 9:30 AM Monday',
        ],
        'from': [
          'from 8 PM',
          'from midnight',
          'from 9 AM tomorrow',
          'from 9:30 AM Monday',
        ],
        'since': ['since 8 PM'],
        'at': [
          'at 8 PM',
          'at midnight',
          'at 9 AM tomorrow',
          'at 9:30 AM Monday',
        ],
      });
    });

    test('anglais, vingt-quatre heures', () {
      expect(const EnglishGrammar().until(tonight, tuesday), 'until 20:00');
      expect(const EnglishGrammar().date(DateTime(2027, 1, 12)), '12 Jan');
    });

    test('espagnol', () {
      says(const SpanishGrammar(), {
        'until': [
          'hasta las 20:00',
          'hasta medianoche',
          'hasta mañana a las 9:00',
          'hasta el lunes a las 9:30',
        ],
        'from': [
          'desde las 20:00',
          'desde medianoche',
          'desde mañana a las 9:00',
          'desde el lunes a las 9:30',
        ],
        'since': ['desde las 20:00'],
        'at': [
          'a las 20:00',
          'a medianoche',
          'mañana a las 9:00',
          'el lunes a las 9:30',
        ],
      });
      expect(
        const SpanishGrammar().at(DateTime(2026, 12, 23, 1), tuesday),
        contains('a la 1:00'),
      );
    });

    test('allemand', () {
      says(const GermanGrammar(), {
        'until': [
          'bis 20:00 Uhr',
          'bis Mitternacht',
          'bis morgen 9:00 Uhr',
          'bis Montag 9:30 Uhr',
        ],
        'from': [
          'ab 20:00 Uhr',
          'ab Mitternacht',
          'ab morgen 9:00 Uhr',
          'ab Montag 9:30 Uhr',
        ],
        'since': ['seit 20:00 Uhr'],
        'at': [
          'um 20:00 Uhr',
          'um Mitternacht',
          'morgen um 9:00 Uhr',
          'Montag um 9:30 Uhr',
        ],
      });
    });

    test('italien', () {
      says(const ItalianGrammar(), {
        'until': [
          'fino alle 20:00',
          'fino a mezzanotte',
          'fino a domani alle 9:00',
          'fino a lunedì alle 9:30',
        ],
        'from': [
          'dalle 20:00',
          'da mezzanotte',
          'da domani alle 9:00',
          'da lunedì alle 9:30',
        ],
        'since': ['dalle 20:00'],
        'at': [
          'alle 20:00',
          'a mezzanotte',
          'domani alle 9:00',
          'lunedì alle 9:30',
        ],
      });
      expect(
        const ItalianGrammar().until(DateTime(2026, 12, 22, 1), tuesday),
        'fino all’1:00',
      );
    });

    test('portugais', () {
      says(const PortugueseGrammar(), {
        'until': [
          'até as 20:00',
          'até a meia-noite',
          'até amanhã às 9:00',
          'até segunda às 9:30',
        ],
        'from': [
          'a partir das 20:00',
          'a partir da meia-noite',
          'a partir de amanhã às 9:00',
          'a partir de segunda às 9:30',
        ],
        'since': ['desde as 20:00'],
        'at': ['às 20:00', 'à meia-noite', 'amanhã às 9:00', 'segunda às 9:30'],
      });
    });

    test('zéro compte comme un en français et en portugais seulement', () {
      expect(
        [
          for (final language in AppLanguage.values)
            if (language.grammar.isOne(0)) language.code,
        ],
        ['fr', 'pt'],
      );
      for (final language in AppLanguage.values) {
        expect(language.grammar.isOne(1), isTrue);
        expect(language.grammar.isOne(2), isFalse);
      }
    });
  });

  test('à plus de six jours, le jour porte sa date', () {
    final monday = DateTime(2026, 12, 21, 14);
    final sunday = DateTime(2026, 12, 27, 9);
    final later = DateTime(2027, 1, 5, 9);
    expect(grammar.until(sunday, monday), 'jusqu’à dimanche 9\u00A0h');
    expect(grammar.until(later, monday), 'jusqu’à mardi 5 janv. 9\u00A0h');
    for (final (language, text) in [
      (AppLanguage.english, 'until 9:00 Tuesday, 5 Jan'),
      (AppLanguage.spanish, 'hasta el martes 5 ene. a las 9:00'),
      (AppLanguage.german, 'bis Dienstag, 5. Jan. 9:00\u00A0Uhr'),
      (AppLanguage.italian, 'fino a martedì 5 gen alle 9:00'),
      (AppLanguage.portuguese, 'até terça, 5 jan. às 9:00'),
    ]) {
      useLanguage(language);
      expect(grammar.until(later, monday), text, reason: language.name);
    }
  });

  test('un rang dans le mois se dit dans chaque langue', () {
    for (final (language, tuesdays, sunday) in [
      (AppLanguage.french, '1er et 3e mardi du mois', '2e dimanche du mois'),
      (
        AppLanguage.english,
        '1st and 3rd Tuesday of the month',
        '2nd Sunday of the month',
      ),
      (
        AppLanguage.spanish,
        '1.er y 3.er martes del mes',
        '2.º domingo del mes',
      ),
      (
        AppLanguage.german,
        '1. und 3. Dienstag im Monat',
        '2. Sonntag im Monat',
      ),
      (AppLanguage.italian, '1º e 3º martedì del mese', '2ª domenica del mese'),
      (AppLanguage.portuguese, '1ª e 3ª terça do mês', '2º domingo do mês'),
    ]) {
      useLanguage(language);
      expect(grammar.daysOfMonth([1, 3], 1), tuesdays);
      expect(grammar.daysOfMonth([2], 6), sunday);
    }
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
