import 'package:latlong2/latlong.dart';

/// Jours fériés légaux de la France métropolitaine (Code du travail,
/// art. L3133-1).
abstract final class FrenchHolidays {
  static const _fixed = {
    ...{(1, 1), (5, 1), (5, 8), (7, 14), (8, 15), (11, 1), (11, 11), (12, 25)},
  };

  /// Vrai si le jour de [day] est férié partout en métropole.
  static bool contains(DateTime day) {
    if (_fixed.contains((day.month, day.day))) return true;
    final easter = easterSunday(day.year);
    // Lundi de Pâques, Ascension, lundi de Pentecôte.
    return const [1, 39, 50].any((offset) {
      final holiday = DateTime.utc(
        easter.year,
        easter.month,
        easter.day + offset,
      );
      return holiday.month == day.month && holiday.day == day.day;
    });
  }

  /// Vrai si les jours fériés de [point] sont ceux-là et eux seuls. L'Alsace et
  /// la Moselle en ont deux de plus, Monaco a les siens : l'app y dit qu'elle ne
  /// les connaît pas.
  static bool apply(LatLng point, String? timeZoneId) {
    if (timeZoneId != 'Europe/Paris') return false;
    final LatLng(latitude: north, longitude: east) = point;
    final isEast = north > 47.4 && east > 5.85;
    final isMonaco = north > 43.70 && north < 43.78 && east > 7.38;
    return !isEast && !(isMonaco && east < 7.46);
  }

  /// Dimanche de Pâques (algorithme grégorien de Meeus/Jones/Butcher).
  static DateTime easterSunday(int year) {
    final a = year % 19;
    final b = year ~/ 100;
    final c = year % 100;
    final d = b ~/ 4;
    final e = b % 4;
    final f = (b + 8) ~/ 25;
    final g = (b - f + 1) ~/ 3;
    final h = (19 * a + b - d - g + 15) % 30;
    final i = c ~/ 4;
    final k = c % 4;
    final l = (32 + 2 * e + 2 * i - h - k) % 7;
    final m = (a + 11 * h + 22 * l) ~/ 451;
    final month = (h + l - 7 * m + 114) ~/ 31;
    final day = (h + l - 7 * m + 114) % 31 + 1;
    return DateTime(year, month, day);
  }
}
