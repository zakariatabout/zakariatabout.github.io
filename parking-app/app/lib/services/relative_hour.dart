const _weekdays = [
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
];

/// « 16 h 40 », « 9 h 05 ».
String formatClock(DateTime moment) =>
    '${moment.hour}\u00A0h\u00A0${moment.minute.toString().padLeft(2, '0')}';

/// « 20 h », « 20 h 30 ».
String formatHour(DateTime moment) =>
    moment.minute == 0 ? '${moment.hour}\u00A0h' : formatClock(moment);

/// « 20 h », « minuit », « demain 9 h », « lundi 9 h ». Le jour même, minuit
/// compris, l'heure seule suffit ; [sameDayPrefix] permet d'écrire « à 7 h » ou
/// « aujourd’hui 7 h » quand la phrase l'exige.
///
/// [now] est l'heure qu'il est pour qui lit la phrase ; [moment] et [now] sont
/// deux heures murales du même lieu.
String formatRelativeHour(
  DateTime moment,
  DateTime now, {
  String sameDayPrefix = '',
}) {
  // Jours comptés en UTC : une nuit de changement d'heure n'a que 23 h.
  final days = DateTime.utc(
    moment.year,
    moment.month,
    moment.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  if (days == 1 && moment.hour == 0 && moment.minute == 0) {
    return '${sameDayPrefix}minuit';
  }
  final prefix = switch (days) {
    0 => sameDayPrefix,
    1 => 'demain ',
    _ => '${_weekdays[moment.weekday - 1]} ',
  };
  return '$prefix${formatHour(moment)}';
}
