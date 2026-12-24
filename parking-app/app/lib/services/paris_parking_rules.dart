import '../l10n/l10n.dart';
import 'paris_time.dart';
import 'french_holidays.dart';

/// Règles horaires du stationnement payant de surface à Paris (visiteurs).
///
/// Source officielle : Ville de Paris, « Payer son stationnement »
/// (https://www.paris.fr/pages/payer-son-stationnement-2129) — payant du
/// lundi au samedi, de 9 h à 20 h, hors dimanches et jours fériés, août
/// compris ; 6 heures consécutives au plus au même emplacement pour un
/// visiteur. Les tarifs, eux, viennent du jeu de données « zones
/// tarifaires » : ce fichier ne contient aucun prix.
///
/// Toutes les dates attendues ici sont des heures murales de Paris (voir
/// `atParis` dans paris_time.dart).
abstract final class ParisStreetParkingRules {
  static const int paidStartHour = 9;
  static const int paidEndHour = 20;

  /// Durée maximale d'un stationnement visiteur au même emplacement.
  static const Duration maxVisitorDuration = Duration(hours: 6);

  static const String sourceUrl =
      'https://www.paris.fr/pages/payer-son-stationnement-2129';

  /// Titulaires d'une carte mobilité inclusion « stationnement » (CMI-S) ou
  /// d'une carte européenne de stationnement : le stationnement de surface
  /// est gratuit ; sur une place payante, il faut un Ticket HANDI (gratuit,
  /// virtuel) ou un véhicule référencé dans Handi'Stat. Source : Ville de
  /// Paris, « Le stationnement pour les personnes en situation de handicap ».
  static const String disabledPermitSourceUrl =
      'https://www.paris.fr/pages/le-stationnement-pour-les-personnes-en-situation-de-handicap-7844';

  /// Phrase affichée aux titulaires de la carte.
  static String get disabledPermitNotice => tr(
    'Avec votre carte mobilité inclusion «\u00A0stationnement\u00A0», le '
    'stationnement de surface est gratuit. Sur une place payante, prenez un '
    'Ticket HANDI (gratuit) ou référencez votre véhicule dans Handi’Stat.',
  );

  /// Heure murale « naïve » : mêmes champs (année…seconde) que [value], sans
  /// fuseau. Les appelants passent l'heure de Paris (souvent un `TZDateTime`)
  /// ; tous les calculs se font ensuite sur ces champs, pour ne jamais
  /// comparer un instant de Paris à un instant du fuseau de l'appareil.
  static DateTime _wall(DateTime value) => DateTime(
    value.year,
    value.month,
    value.day,
    value.hour,
    value.minute,
    value.second,
  );

  /// Vrai si le stationnement visiteur est payant à cet instant.
  static bool isPaidAt(DateTime parisTime) {
    if (!isPaidDay(parisTime)) return false;
    return parisTime.hour >= paidStartHour && parisTime.hour < paidEndHour;
  }

  /// Vrai si ce jour comporte une plage payante (ni dimanche ni férié).
  static bool isPaidDay(DateTime parisDay) =>
      parisDay.weekday != DateTime.sunday && !isPublicHoliday(parisDay);

  /// Prochain basculement payant ↔ gratuit après [parisTime] (heure murale
  /// de Paris).
  static DateTime nextChange(DateTime parisTime) {
    parisTime = _wall(parisTime);
    if (isPaidAt(parisTime)) {
      return DateTime(
        parisTime.year,
        parisTime.month,
        parisTime.day,
        paidEndHour,
      );
    }
    // Gratuit : prochain début de plage payante.
    var day = DateTime(parisTime.year, parisTime.month, parisTime.day);
    if (!(isPaidDay(day) && parisTime.hour < paidStartHour)) {
      day = DateTime(day.year, day.month, day.day + 1);
    }
    for (var guard = 0; guard < 10 && !isPaidDay(day); guard++) {
      day = DateTime(day.year, day.month, day.day + 1);
    }
    return DateTime(day.year, day.month, day.day, paidStartHour);
  }

  /// Instant où la rue, gratuite à [instant], redevient payante ; null si elle
  /// l'est déjà.
  static DateTime? paidAgainAfter(DateTime instant) {
    final paris = atParis(instant);
    if (isPaidAt(paris)) return null;
    final start = nextChange(paris);
    final at = nextParisHour(
      DateTime.utc(start.year, start.month, start.day),
      start.hour,
    );
    return DateTime.fromMillisecondsSinceEpoch(
      at.millisecondsSinceEpoch,
      isUtc: true,
    );
  }

  /// Durée payante comprise entre [arrival] et [arrival] + [stay] : ce qui
  /// tombe la nuit, un dimanche ou un jour férié n'est pas facturé.
  static Duration paidDurationWithin(DateTime arrival, Duration stay) {
    if (stay <= Duration.zero) return Duration.zero;
    arrival = _wall(arrival);
    final end = arrival.add(stay);
    var paid = Duration.zero;
    var day = DateTime(arrival.year, arrival.month, arrival.day);
    while (day.isBefore(end)) {
      if (isPaidDay(day)) {
        final windowStart = DateTime(
          day.year,
          day.month,
          day.day,
          paidStartHour,
        );
        final windowEnd = DateTime(day.year, day.month, day.day, paidEndHour);
        final from = arrival.isAfter(windowStart) ? arrival : windowStart;
        final to = end.isBefore(windowEnd) ? end : windowEnd;
        if (to.isAfter(from)) paid += to.difference(from);
      }
      day = DateTime(day.year, day.month, day.day + 1);
    }
    return paid;
  }

  /// Jours fériés légaux en France métropolitaine.
  static bool isPublicHoliday(DateTime day) => FrenchHolidays.contains(day);

  static DateTime easterSunday(int year) => FrenchHolidays.easterSunday(year);
}
