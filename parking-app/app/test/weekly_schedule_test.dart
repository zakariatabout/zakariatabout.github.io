import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/services/weekly_schedule.dart';

/// Lundi 21 décembre 2026.
DateTime _at(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, 20 + day, hour, minute);

void main() {
  test('jours et heures simples', () {
    final schedule = WeeklySchedule.tryParse('Mo-Sa 09:00-20:00')!;

    expect(schedule.isActiveAt(_at(1, 8, 59)), isFalse);
    expect(schedule.isActiveAt(_at(1, 9)), isTrue);
    expect(schedule.isActiveAt(_at(6, 19, 59)), isTrue);
    expect(schedule.isActiveAt(_at(6, 20)), isFalse);
    expect(schedule.isActiveAt(_at(7, 12)), isFalse);
    expect(schedule.nextChange(_at(1, 12)), _at(1, 20));
    expect(schedule.nextChange(_at(6, 21)), _at(8, 9));
    expect(schedule.describe(), 'lun.–sam. 9\u00A0h–20\u00A0h');
  });

  test('plusieurs plages et un jour entier (règle réelle de Berlin)', () {
    final schedule = WeeklySchedule.tryParse(
      'Mo-Sa 00:00-09:00,22:00-24:00; Su',
    )!;

    expect(schedule.isActiveAt(_at(2, 8)), isTrue);
    expect(schedule.isActiveAt(_at(2, 9)), isFalse);
    expect(schedule.isActiveAt(_at(2, 22)), isTrue);
    expect(schedule.isActiveAt(_at(7, 15)), isTrue);
    // Samedi 22 h : gratuit sans interruption jusqu'à lundi 9 h.
    expect(schedule.nextChange(_at(6, 23)), _at(8, 9));
  });

  test('une plage qui passe minuit déborde sur le lendemain', () {
    final schedule = WeeklySchedule.tryParse('Fr 22:00-06:00')!;

    expect(schedule.isActiveAt(_at(5, 23)), isTrue);
    expect(schedule.isActiveAt(_at(6, 5, 59)), isTrue);
    expect(schedule.isActiveAt(_at(6, 6)), isFalse);
    expect(schedule.isActiveAt(_at(5, 5)), isFalse);
    expect(schedule.nextChange(_at(5, 23)), _at(6, 6));
  });

  test('sans jour, la règle vaut tous les jours', () {
    final schedule = WeeklySchedule.tryParse('06:00-22:00')!;

    for (var day = 1; day <= 7; day++) {
      expect(schedule.isActiveAt(_at(day, 6)), isTrue);
      expect(schedule.isActiveAt(_at(day, 22)), isFalse);
    }
    expect(schedule.describe(), '6\u00A0h–22\u00A0h');
  });

  test('« ; » remplace un jour, « , » ajoute une plage', () {
    final replaced = WeeklySchedule.tryParse('Mo-Su 08:00-18:00; We off')!;
    expect(replaced.isActiveAt(_at(3, 12)), isFalse);
    expect(replaced.isActiveAt(_at(4, 12)), isTrue);

    final added = WeeklySchedule.tryParse('Mo-Fr 08:00-12:00, Mo 14:00-18:00')!;
    expect(added.isActiveAt(_at(1, 9)), isTrue);
    expect(added.isActiveAt(_at(1, 15)), isTrue);
    expect(added.isActiveAt(_at(2, 15)), isFalse);
  });

  test('24/7 est toujours actif', () {
    final schedule = WeeklySchedule.tryParse('24/7')!;

    expect(schedule.isAlways, isTrue);
    expect(schedule.nextChange(_at(1, 0)), isNull);
    expect(schedule.describe(), '24\u00A0h/24');
  });

  group('un rang dans le mois', () {
    test('« 1er et 3e mardi » : ni le 2e, ni le 4e, ni le 5e', () {
      final schedule = WeeklySchedule.tryParse('Tu[1,3] 08:00-10:00')!;

      // En décembre 2026, les mardis sont les 1, 8, 15, 22 et 29.
      expect(
        [
          for (var day = 1; day <= 31; day++)
            if (schedule.isActiveAt(DateTime.utc(2026, 12, day, 9))) day,
        ],
        [1, 15],
      );
      // Le 5 janvier 2027 est le premier mardi, à quinze jours de là.
      expect(schedule.nextChange(_at(2, 9)), DateTime.utc(2027, 1, 5, 8));
      expect(
        schedule.describe(),
        '1er et 3e mardi du mois, 8\u00A0h–10\u00A0h',
      );
    });

    test('le dernier vendredi, dans un mois de quatre ou de cinq', () {
      final schedule = WeeklySchedule.tryParse('Fr[-1] 20:00-22:00')!;

      expect(schedule.isActiveAt(DateTime.utc(2026, 12, 25, 21)), isTrue);
      expect(schedule.isActiveAt(DateTime.utc(2027, 1, 22, 21)), isFalse);
      expect(schedule.isActiveAt(DateTime.utc(2027, 1, 29, 21)), isTrue);
      expect(schedule.describe(), isNull);
    });

    test('une nuit rangée au 2e lundi déborde sur le mardi qui suit', () {
      final schedule = WeeklySchedule.tryParse('Mo[2] 23:00-02:00')!;

      expect(schedule.isActiveAt(DateTime.utc(2026, 12, 14, 23, 30)), isTrue);
      expect(schedule.isActiveAt(DateTime.utc(2026, 12, 15, 1)), isTrue);
      expect(schedule.isActiveAt(DateTime.utc(2026, 12, 8, 1)), isFalse);
    });
  });

  group('des mois', () {
    test('d’avril à novembre : l’hiver ne compte pas', () {
      final schedule = WeeklySchedule.tryParse('Apr-Nov Mo-Fr 08:00-10:00')!;

      expect(schedule.isActiveAt(DateTime.utc(2026, 11, 30, 9)), isTrue);
      expect(schedule.isActiveAt(_at(1, 9)), isFalse);
      // Le 1er avril 2027 est un jeudi.
      expect(schedule.nextChange(_at(1, 9)), DateTime.utc(2027, 4, 1, 8));
      expect(schedule.describe(), isNull);
    });

    test('de novembre à mars : le Nouvel An est dedans', () {
      final schedule = WeeklySchedule.tryParse('Nov 15-Mar 15: 02:00-06:00')!;

      expect(schedule.isActiveAt(DateTime.utc(2026, 11, 14, 3)), isFalse);
      expect(schedule.isActiveAt(DateTime.utc(2026, 11, 15, 3)), isTrue);
      expect(schedule.isActiveAt(DateTime.utc(2027, 1, 1, 3)), isTrue);
      expect(schedule.isActiveAt(DateTime.utc(2027, 3, 15, 3)), isTrue);
      expect(schedule.isActiveAt(DateTime.utc(2027, 3, 16, 3)), isFalse);
    });
  });

  test('les jours fériés sont signalés, jamais supposés', () {
    final schedule = WeeklySchedule.tryParse('Mo-Fr 09:00-19:00; PH off')!;

    expect(schedule.mentionsHolidays, isTrue);
    expect(schedule.isActiveAt(_at(1, 10)), isTrue);
    expect(WeeklySchedule.tryParse('PH off'), isNull);
    expect(
      WeeklySchedule.tryParse('Su,PH 00:00-24:00')!.mentionsHolidays,
      isTrue,
    );
  });

  group('jours fériés de France', () {
    final christmas = DateTime.utc(2026, 12, 25, 10);

    test('« PH[FR] off » : Noël est libre, et la veille le sait', () {
      const rule = 'Mo-Sa 09:00-19:00; PH off';
      final french = WeeklySchedule.tryParse(WeeklySchedule.inFrance(rule))!;
      final elsewhere = WeeklySchedule.tryParse(rule)!;
      final eve = DateTime.utc(2026, 12, 24, 22, 30);

      expect(french.isActiveAt(christmas), isFalse);
      expect(french.nextChange(eve), DateTime.utc(2026, 12, 26, 9));
      expect(french.mentionsHolidays, isFalse);
      expect(elsewhere.isActiveAt(christmas), isTrue);
      expect(elsewhere.nextChange(eve), DateTime.utc(2026, 12, 25, 9));
      expect(elsewhere.mentionsHolidays, isTrue);
    });

    test('les autres semaines n’en gardent rien', () {
      final schedule = WeeklySchedule.tryParse(
        'Mo-Sa 09:00-19:00; PH[FR] off',
      )!;

      expect(schedule.isActiveAt(DateTime.utc(2027, 1, 4, 10)), isTrue);
      expect(schedule.describe(), 'lun.–sam. 9\u00A0h–19\u00A0h');
    });

    test('une règle peut ne valoir que ces jours-là', () {
      final schedule = WeeklySchedule.tryParse('Su,PH[FR] 08:00-20:00')!;
      final only = WeeklySchedule.tryParse('PH[FR]')!;

      expect(schedule.isActiveAt(christmas), isTrue);
      expect(schedule.isActiveAt(DateTime.utc(2026, 12, 24, 10)), isFalse);
      expect(only.isActiveAt(christmas), isTrue);
      expect(only.isActiveAt(DateTime.utc(2026, 12, 24, 10)), isFalse);
    });

    test('un férié peut effacer le seul jour de la semaine', () {
      // Les samedis 1er et 8 mai 2027 sont fériés tous les deux.
      final market = WeeklySchedule.tryParse('Sa 08:00-12:00; PH[FR] off')!;

      expect(
        market.nextChange(DateTime.utc(2027, 4, 26)),
        DateTime.utc(2027, 5, 15, 8),
      );
    });
  });

  test('tout ce qui sort du sous-ensemble compris est refusé', () {
    for (final text in [
      '',
      'stay < 30 minutes',
      'sunrise-sunset',
      'Mo-Fr 08:00-18:00 "sur rendez-vous"',
      'SH Mo-Fr 08:00-18:00',
      'Mo-Fr 08:00',
      'Mo-Fr 8h-18h',
      '1-15',
      'week 1-20 Mo',
      'Mo[0] 08:00-10:00',
      'Mo[6] 08:00-10:00',
      'Mo[1 08:00-10:00',
      'Mo-Fr[1] 08:00-10:00',
      'Apr 40-Nov Mo 08:00-10:00',
      'Apr-Nov-Dec Mo 08:00-10:00',
      'First half of each month',
      'Mo-Fr 08:00-18:00 off',
      'Mo-',
      '08:75-10:00',
    ]) {
      expect(WeeklySchedule.tryParse(text), isNull, reason: text);
    }
  });
}
