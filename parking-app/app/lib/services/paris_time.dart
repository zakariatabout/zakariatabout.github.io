import 'place_context.dart';

const _parisZone = 'Europe/Paris';

/// Convertit un instant vers l'heure civile de Paris avec les règles IANA,
/// notamment les transitions heure d'été / heure d'hiver.
DateTime atParis(DateTime instant) => atZone(instant, _parisZone);

/// Prochaine occurrence d'une heure pleine dans le fuseau de Paris.
DateTime nextParisHour(DateTime instant, int hour) =>
    nextHourInZone(instant, hour, _parisZone);
