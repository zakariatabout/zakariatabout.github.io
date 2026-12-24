import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/services/weekly_schedule.dart';

/// Lundi 21 décembre 2026.
DateTime _at(int day, int hour, [int minute = 0]) =>
    DateTime(2026, 12, 20 + day, hour, minute);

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

  test('tout ce qui sort du sous-ensemble compris est refusé', () {
    for (final text in [
      '',
      'stay < 30 minutes',
      'Jan-Mar Mo-Fr 08:00-18:00',
      'sunrise-sunset',
      'Mo-Fr 08:00-18:00 "sur rendez-vous"',
      'SH Mo-Fr 08:00-18:00',
      'Mo-Fr 08:00',
      'Mo-Fr 8h-18h',
      '1-15',
      'week 1-20 Mo',
      'Mo[1] 08:00-10:00',
      'First half of each month',
      'Mo-Fr 08:00-18:00 off',
      'Mo-',
      '08:75-10:00',
    ]) {
      expect(WeeklySchedule.tryParse(text), isNull, reason: text);
    }
  });
}
