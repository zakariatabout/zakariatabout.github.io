import 'distance.dart';

/// Ce qu'une langue écrit autrement que par simple traduction : l'heure, les
/// prix, les distances dites à voix haute, « sur » devant une rue.
///
/// Les réglages de base valent pour l'Europe continentale : « 16:40 »,
/// « 4,40 € », « 1 h 30 min ».
abstract class Grammar {
  const Grammar();

  // ── Nombres ───────────────────────────────────────────────────────────────

  /// Vrai si [count] demande le singulier.
  bool isOne(int count) => count == 1;

  String get decimalPoint => ',';

  String decimal(double value, int digits) =>
      value.toStringAsFixed(digits).replaceAll('.', decimalPoint);

  /// Vrai si la monnaie s'écrit devant le montant : « €4 ».
  bool get writesSymbolFirst => false;

  /// « 6 € », « 4,40 € » : sans décimales inutiles.
  String money(double amount, [String symbol = '€']) => writesSymbolFirst
      ? '$symbol${_amount(amount)}'
      : '${_amount(amount)}\u00A0$symbol';

  String _amount(double amount) {
    final rounded = (amount * 100).round() / 100;
    return rounded == rounded.roundToDouble()
        ? '${rounded.round()}'
        : decimal(rounded, 2);
  }

  String get and;

  /// « 1, 2 et 3 ».
  String join(List<String> items) => items.length < 2
      ? items.join()
      : '${items.take(items.length - 1).join(', ')} $and ${items.last}';

  // ── Heures ────────────────────────────────────────────────────────────────

  /// De lundi à dimanche.
  List<String> get weekdays;
  List<String> get shortWeekdays;

  /// De janvier à décembre.
  List<String> get shortMonths;
  String get midnight;
  String get today;
  String get tomorrow;

  /// « 16:40 ».
  String clock(DateTime moment) =>
      '${moment.hour}:${moment.minute.toString().padLeft(2, '0')}';

  /// L'heure, sans les minutes quand la langue sait s'en passer : « 20 h ».
  String hour(DateTime moment) => clock(moment);

  /// Heure d'ouverture ou de fermeture ; 1 440 minutes, c'est la fin du jour.
  String openingHour(int minutes) =>
      minutes == 1440 ? '24:00' : hour(DateTime.utc(2000, 1, 1, 0, minutes));

  /// « 12 janv. ».
  String date(DateTime day) => '${day.day} ${shortMonths[day.month - 1]}';

  /// « lundi » ; « lundi 4 janv. » dès qu'un autre lundi vient avant.
  String dayName(DateTime moment, DateTime now) {
    final name = weekdays[moment.weekday - 1];
    return _daysBetween(moment, now).abs() < 7
        ? name
        : '$name$_beforeDate${date(moment)}';
  }

  String get _beforeDate => ' ';

  /// « 1er et 3e mardi du mois » ; [day] : 0 pour lundi.
  String daysOfMonth(List<int> ranks, int day);

  /// « 20:00 », « minuit », « demain 9:00 », « lundi 9:00 » ; « aujourd’hui
  /// 9:00 » si [saysToday].
  String moment(DateTime moment, DateTime now, {bool saysToday = false}) =>
      switch (_dayOf(moment, now)) {
        _Day.midnight => saysToday ? '$today $midnight' : midnight,
        _Day.today => saysToday ? '$today ${hour(moment)}' : hour(moment),
        _Day.tomorrow => '$tomorrow ${hour(moment)}',
        _Day.later => '${dayName(moment, now)} ${hour(moment)}',
      };

  /// « jusqu’à 20 h », « jusqu’à demain 9 h ».
  String until(DateTime moment, DateTime now);

  /// « jusqu’à 16 h 00 » : l'heure de fin d'un ticket, à la minute près.
  String untilClock(DateTime moment) => until(moment, moment);

  /// « dès 20 h », « dès lundi 9 h ».
  String from(DateTime moment, DateTime now);

  /// « depuis 20 h » : le même instant, une fois passé.
  String since(DateTime moment, DateTime now) => from(moment, now);

  /// « à 20 h », « demain 9 h ».
  String at(DateTime moment, DateTime now);

  /// « aujourd’hui à 20 h », « demain 9 h ».
  String todayAt(DateTime moment, DateTime now);

  /// « 30 min », « 1 h », « 1 h 30 min ».
  String duration(int minutes) {
    final (hours, rest) = (minutes ~/ 60, minutes % 60);
    return [
      if (hours > 0) '$hours\u00A0$hourUnit',
      if (rest > 0 || hours == 0) '$rest\u00A0min',
    ].join('\u00A0');
  }

  String get hourUnit => 'h';

  // ── Route ─────────────────────────────────────────────────────────────────

  /// « 1re », « 2e » : rang d'une sortie.
  String ordinal(int rank);

  /// Une route sans nom, dite par son numéro : « l’A 1 », « la D 940 ».
  String road(String number) => number;

  /// Ce qui suit « Tournez à droite » : « sur la rue X ».
  String onto(String street);

  /// Ce qui suit « Continuez » : « sur la rue X ».
  String along(String street) => onto(street);

  /// Ce qu'annonce le panneau : « , direction Lyon ».
  String toward(String place);

  /// « 400 mètres », « 1,2 kilomètre ». [isAfterIn] : derrière « Dans… », que
  /// l'allemand décline.
  String spokenDistance(double meters, {bool isAfterIn = false}) =>
      switch (SpokenDistance.of(meters)) {
        SpokenShort(:final count, :final units) =>
          '$count ${smallUnit(units, isAfterIn: isAfterIn)}',
        final SpokenLong long =>
          '${long.isWhole ? long.count.round() : decimal(long.count, 1)} '
              '${longUnit(long, isAfterIn: isAfterIn)}',
        SpokenQuarters(:final quarters) => quarterMiles(
          quarters,
          isAfterIn: isAfterIn,
        ),
      };

  /// Mètres, pieds ou yards.
  String smallUnit(DistanceUnits units, {required bool isAfterIn});

  /// Kilomètre(s) ou mile(s).
  String longUnit(SpokenLong distance, {required bool isAfterIn});

  /// Un quart de mile, un demi-mile, trois quarts de mile.
  String quarterMiles(int quarters, {required bool isAfterIn});

  /// Jours comptés en UTC : une nuit de changement d'heure n'a que 23 h.
  static int _daysBetween(DateTime moment, DateTime now) => DateTime.utc(
    moment.year,
    moment.month,
    moment.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;

  static _Day _dayOf(DateTime moment, DateTime now) {
    final days = _daysBetween(moment, now);
    if (days == 1 && moment.hour == 0 && moment.minute == 0) {
      return _Day.midnight;
    }
    return switch (days) {
      0 => _Day.today,
      1 => _Day.tomorrow,
      _ => _Day.later,
    };
  }
}

/// Le jour même, minuit compris, l'heure seule suffit.
enum _Day { today, midnight, tomorrow, later }

/// « 8 PM », « 4:40 PM ».
String _twelveHours(DateTime moment, String am, String pm, {bool full = true}) {
  final hour = moment.hour % 12 == 0 ? 12 : moment.hour % 12;
  final minutes = moment.minute.toString().padLeft(2, '0');
  return '$hour${full ? ':$minutes' : ''}\u00A0${moment.hour < 12 ? am : pm}';
}

class FrenchGrammar extends Grammar {
  const FrenchGrammar();

  /// « 0 rue », « 1 rue », « 2 rues ».
  @override
  bool isOne(int count) => count < 2;
  @override
  String get and => 'et';
  @override
  List<String> get weekdays => const [
    'lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche', //
  ];
  @override
  List<String> get shortWeekdays => const [
    'lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.', //
  ];
  @override
  List<String> get shortMonths => const [
    'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', //
    'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
  ];
  @override
  String get midnight => 'minuit';
  @override
  String get today => 'aujourd’hui';
  @override
  String get tomorrow => 'demain';

  /// « 16 h 40 », « 9 h 05 ».
  @override
  String clock(DateTime moment) =>
      '${moment.hour}\u00A0h\u00A0${moment.minute.toString().padLeft(2, '0')}';

  /// « 20 h », « 20 h 30 ».
  @override
  String hour(DateTime moment) =>
      moment.minute == 0 ? '${moment.hour}\u00A0h' : clock(moment);
  @override
  String openingHour(int minutes) =>
      minutes == 1440 ? '24\u00A0h' : super.openingHour(minutes);
  @override
  String date(DateTime day) =>
      day.day == 1 ? '1er ${shortMonths[day.month - 1]}' : super.date(day);

  /// « jusqu’à vendredi minuit », plutôt que « samedi 0 h ».
  @override
  String until(DateTime moment, DateTime now) {
    final isMidnight = moment.hour == 0 && moment.minute == 0;
    if (!isMidnight || Grammar._daysBetween(moment, now) < 2) {
      return 'jusqu’à ${this.moment(moment, now)}';
    }
    final eve = moment.subtract(const Duration(hours: 12));
    return Grammar._dayOf(eve, now) == _Day.tomorrow
        ? 'jusqu’à $tomorrow $midnight'
        : 'jusqu’à ${dayName(eve, now)} $midnight';
  }

  @override
  String untilClock(DateTime moment) => 'jusqu’à ${clock(moment)}';
  @override
  String from(DateTime moment, DateTime now) =>
      'dès ${this.moment(moment, now)}';
  @override
  String since(DateTime moment, DateTime now) =>
      'depuis ${this.moment(moment, now)}';
  @override
  String at(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight => 'à minuit',
        _Day.today => 'à ${hour(moment)}',
        _ => this.moment(moment, now),
      };
  @override
  String todayAt(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight || _Day.today => 'aujourd’hui ${at(moment, now)}',
        _ => this.moment(moment, now),
      };

  /// « 1 h 30 » : les minutes se devinent.
  @override
  String duration(int minutes) => minutes > 60 && minutes % 60 > 0
      ? '${minutes ~/ 60}\u00A0h\u00A0${(minutes % 60).toString().padLeft(2, '0')}'
      : super.duration(minutes);
  @override
  String daysOfMonth(List<int> ranks, int day) =>
      '${join([for (final rank in ranks) rank == 1 ? '1er' : '${rank}e'])} '
      '${weekdays[day]} du mois';
  @override
  String ordinal(int rank) => rank == 1 ? '1re' : '${rank}e';
  @override
  String road(String number) =>
      RegExp('^[AEIO]').hasMatch(number) ? 'l’$number' : 'la $number';
  @override
  String onto(String street) => ' sur $street';
  @override
  String toward(String place) => ', direction $place';
  @override
  String smallUnit(DistanceUnits units, {required bool isAfterIn}) =>
      switch (units) {
        DistanceUnits.metric => 'mètres',
        DistanceUnits.feet => 'pieds',
        DistanceUnits.yards => 'yards',
      };
  @override
  String longUnit(SpokenLong distance, {required bool isAfterIn}) =>
      '${distance.isKilometers ? 'kilomètre' : 'mile'}'
      '${distance.count >= 2 ? 's' : ''}';
  @override
  String quarterMiles(int quarters, {required bool isAfterIn}) => const [
    'un quart de mile',
    'un demi-mile',
    'trois quarts de mile',
  ][quarters - 1];
}

class EnglishGrammar extends Grammar {
  const EnglishGrammar();

  @override
  String get decimalPoint => '.';

  @override
  bool get writesSymbolFirst => true;
  @override
  String get and => 'and';
  @override
  List<String> get weekdays => const [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', //
    'Sunday',
  ];
  @override
  List<String> get shortWeekdays => const [
    'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun', //
  ];
  @override
  List<String> get shortMonths => const [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  @override
  String get midnight => 'midnight';
  @override
  String get today => 'today';
  @override
  String get tomorrow => 'tomorrow';
  @override
  String clock(DateTime moment) =>
      usesTwelveHours ? _twelveHours(moment, 'AM', 'PM') : super.clock(moment);
  @override
  String hour(DateTime moment) => usesTwelveHours && moment.minute == 0
      ? _twelveHours(moment, 'AM', 'PM', full: false)
      : clock(moment);
  @override
  String openingHour(int minutes) => minutes == 1440 && usesTwelveHours
      ? midnight
      : super.openingHour(minutes);

  /// « Jan 12 » avec l'horloge américaine, « 12 Jan » sinon.
  @override
  String date(DateTime day) => usesTwelveHours
      ? '${shortMonths[day.month - 1]} ${day.day}'
      : super.date(day);

  /// « 8 PM », « 9 AM tomorrow », « 9 AM Monday ».
  String _after(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight => midnight,
        _Day.today => hour(moment),
        _Day.tomorrow => '${hour(moment)} tomorrow',
        _Day.later => '${hour(moment)} ${dayName(moment, now)}',
      };
  @override
  String until(DateTime moment, DateTime now) => 'until ${_after(moment, now)}';
  @override
  String from(DateTime moment, DateTime now) => 'from ${_after(moment, now)}';
  @override
  String since(DateTime moment, DateTime now) => 'since ${_after(moment, now)}';
  @override
  String at(DateTime moment, DateTime now) => 'at ${_after(moment, now)}';
  @override
  String todayAt(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight || _Day.today => 'today ${at(moment, now)}',
        _Day.tomorrow => 'tomorrow at ${hour(moment)}',
        _Day.later => '${dayName(moment, now)} at ${hour(moment)}',
      };
  @override
  String get hourUnit => 'hr';
  @override
  String get _beforeDate => ', ';
  @override
  String daysOfMonth(List<int> ranks, int day) =>
      '${join([for (final rank in ranks) ordinal(rank)])} '
      '${weekdays[day]} of the month';
  @override
  String ordinal(int rank) => switch (rank) {
    1 => '1st',
    2 => '2nd',
    3 => '3rd',
    _ => '${rank}th',
  };
  @override
  String onto(String street) => ' onto $street';
  @override
  String along(String street) => ' on $street';
  @override
  String toward(String place) => ' toward $place';
  @override
  String smallUnit(DistanceUnits units, {required bool isAfterIn}) =>
      switch (units) {
        DistanceUnits.metric => 'meters',
        DistanceUnits.feet => 'feet',
        DistanceUnits.yards => 'yards',
      };
  @override
  String longUnit(SpokenLong distance, {required bool isAfterIn}) =>
      '${distance.isKilometers ? 'kilometer' : 'mile'}'
      '${distance.count == 1 ? '' : 's'}';
  @override
  String quarterMiles(int quarters, {required bool isAfterIn}) => const [
    'a quarter mile',
    'half a mile',
    'three quarters of a mile',
  ][quarters - 1];
}

class SpanishGrammar extends Grammar {
  const SpanishGrammar();

  @override
  String get and => 'y';
  @override
  List<String> get weekdays => const [
    'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo', //
  ];
  @override
  List<String> get shortWeekdays => const [
    'lun.', 'mar.', 'mié.', 'jue.', 'vie.', 'sáb.', 'dom.', //
  ];
  @override
  List<String> get shortMonths => const [
    'ene.', 'feb.', 'mar.', 'abr.', 'may.', 'jun.', //
    'jul.', 'ago.', 'sept.', 'oct.', 'nov.', 'dic.',
  ];
  @override
  String get midnight => 'medianoche';
  @override
  String get today => 'hoy';
  @override
  String get tomorrow => 'mañana';
  @override
  String clock(DateTime moment) => usesTwelveHours
      ? _twelveHours(moment, 'a.\u00A0m.', 'p.\u00A0m.')
      : super.clock(moment);

  /// « las 20:00 », « la 1:00 ».
  String _hours(DateTime moment) {
    final text = hour(moment);
    return '${text.startsWith('1:') ? 'la' : 'las'} $text';
  }

  String _phrase(DateTime moment, DateTime now, String sameDay) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight => '$sameDay $midnight',
        _Day.today => '$sameDay ${_hours(moment)}',
        _Day.tomorrow => 'mañana a ${_hours(moment)}',
        _Day.later => 'el ${dayName(moment, now)} a ${_hours(moment)}',
      };

  String _linked(DateTime moment, DateTime now, String word) {
    final phrase = _phrase(moment, now, word);
    return phrase.startsWith(word) ? phrase : '$word $phrase';
  }

  @override
  String until(DateTime moment, DateTime now) => _linked(moment, now, 'hasta');
  @override
  String from(DateTime moment, DateTime now) => _linked(moment, now, 'desde');
  @override
  String at(DateTime moment, DateTime now) => _phrase(moment, now, 'a');
  @override
  String todayAt(DateTime moment, DateTime now) =>
      _phrase(moment, now, 'hoy a');
  @override
  String daysOfMonth(List<int> ranks, int day) =>
      '${join([for (final rank in ranks) rank == 1 || rank == 3 ? '$rank.er' : '$rank.º'])} '
      '${weekdays[day]} del mes';
  @override
  String ordinal(int rank) => '$rank.ª';
  @override
  String onto(String street) => ' hacia $street';
  @override
  String along(String street) => ' por $street';
  @override
  String toward(String place) => ' dirección $place';
  @override
  String smallUnit(DistanceUnits units, {required bool isAfterIn}) =>
      switch (units) {
        DistanceUnits.metric => 'metros',
        DistanceUnits.feet => 'pies',
        DistanceUnits.yards => 'yardas',
      };
  @override
  String longUnit(SpokenLong distance, {required bool isAfterIn}) =>
      '${distance.isKilometers ? 'kilómetro' : 'milla'}'
      '${distance.count == 1 ? '' : 's'}';
  @override
  String quarterMiles(int quarters, {required bool isAfterIn}) => const [
    'un cuarto de milla',
    'media milla',
    'tres cuartos de milla',
  ][quarters - 1];
}

class GermanGrammar extends Grammar {
  const GermanGrammar();

  @override
  String get and => 'und';
  @override
  List<String> get weekdays => const [
    'Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', //
    'Sonntag',
  ];
  @override
  List<String> get shortWeekdays => const [
    'Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So', //
  ];
  @override
  List<String> get shortMonths => const [
    'Jan.', 'Feb.', 'März', 'Apr.', 'Mai', 'Juni', //
    'Juli', 'Aug.', 'Sept.', 'Okt.', 'Nov.', 'Dez.',
  ];
  @override
  String get midnight => 'Mitternacht';
  @override
  String get today => 'heute';
  @override
  String get tomorrow => 'morgen';
  @override
  String date(DateTime day) => '${day.day}. ${shortMonths[day.month - 1]}';

  String _phrase(DateTime moment, DateTime now, String word) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight => '$word $midnight',
        _ => '$word ${this.moment(moment, now)}\u00A0Uhr',
      };
  @override
  String until(DateTime moment, DateTime now) => _phrase(moment, now, 'bis');
  @override
  String from(DateTime moment, DateTime now) => _phrase(moment, now, 'ab');
  @override
  String since(DateTime moment, DateTime now) => _phrase(moment, now, 'seit');
  @override
  String at(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight => 'um $midnight',
        _Day.today => 'um ${hour(moment)}\u00A0Uhr',
        _Day.tomorrow => 'morgen um ${hour(moment)}\u00A0Uhr',
        _Day.later => '${dayName(moment, now)} um ${hour(moment)}\u00A0Uhr',
      };
  @override
  String todayAt(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight || _Day.today => 'heute ${at(moment, now)}',
        _ => at(moment, now),
      };
  @override
  String get hourUnit => 'Std.';
  @override
  String duration(int minutes) =>
      super.duration(minutes).replaceFirst(RegExp(r'min$'), 'Min.');
  @override
  String get _beforeDate => ', ';
  @override
  String daysOfMonth(List<int> ranks, int day) =>
      '${join([for (final rank in ranks) '$rank.'])} '
      '${weekdays[day]} im Monat';
  @override
  String ordinal(int rank) => '$rank.';
  @override
  String onto(String street) => ' auf $street';
  @override
  String toward(String place) => ' Richtung $place';
  @override
  String smallUnit(DistanceUnits units, {required bool isAfterIn}) =>
      switch (units) {
        DistanceUnits.metric => isAfterIn ? 'Metern' : 'Meter',
        DistanceUnits.feet => 'Fuß',
        DistanceUnits.yards => 'Yards',
      };
  @override
  String longUnit(SpokenLong distance, {required bool isAfterIn}) =>
      distance.isKilometers
      ? isAfterIn && distance.count != 1
            ? 'Kilometern'
            : 'Kilometer'
      : distance.count == 1
      ? 'Meile'
      : 'Meilen';
  @override
  String quarterMiles(int quarters, {required bool isAfterIn}) => (isAfterIn
      ? const [
          'einer Viertelmeile',
          'einer halben Meile',
          'einer Dreiviertelmeile',
        ]
      : const [
          'eine Viertelmeile',
          'eine halbe Meile',
          'eine Dreiviertelmeile',
        ])[quarters - 1];
}

class ItalianGrammar extends Grammar {
  const ItalianGrammar();

  @override
  String get and => 'e';
  @override
  List<String> get weekdays => const [
    'lunedì', 'martedì', 'mercoledì', 'giovedì', 'venerdì', 'sabato', //
    'domenica',
  ];
  @override
  List<String> get shortWeekdays => const [
    'lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom', //
  ];
  @override
  List<String> get shortMonths => const [
    'gen', 'feb', 'mar', 'apr', 'mag', 'giu', //
    'lug', 'ago', 'set', 'ott', 'nov', 'dic',
  ];
  @override
  String get midnight => 'mezzanotte';
  @override
  String get today => 'oggi';
  @override
  String get tomorrow => 'domani';

  /// « alle 20:00 », « all’1:00 », « a mezzanotte ». [stem] : « a », « da ».
  String _hours(DateTime moment, String stem) => moment.hour == 1
      ? '${stem}ll’${hour(moment)}'
      : '${stem}lle ${hour(moment)}';

  /// Le jour, puis l'heure : « domani alle 9:00 ».
  String _day(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.tomorrow => 'domani ${_hours(moment, 'a')}',
        _ => '${dayName(moment, now)} ${_hours(moment, 'a')}',
      };

  String _phrase(DateTime moment, DateTime now, String before, String stem) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight => '$before$stem $midnight',
        _Day.today => '$before${_hours(moment, stem)}',
        _ => '$before$stem ${_day(moment, now)}',
      };
  @override
  String until(DateTime moment, DateTime now) =>
      _phrase(moment, now, 'fino ', 'a');
  @override
  String from(DateTime moment, DateTime now) => _phrase(moment, now, '', 'da');
  @override
  String at(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight => 'a $midnight',
        _Day.today => _hours(moment, 'a'),
        _ => _day(moment, now),
      };
  @override
  String todayAt(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight || _Day.today => 'oggi ${at(moment, now)}',
        _ => at(moment, now),
      };

  /// « 1º e 3º martedì del mese », « 1ª domenica del mese ».
  @override
  String daysOfMonth(List<int> ranks, int day) =>
      '${join([for (final rank in ranks) '$rank${day == 6 ? 'ª' : 'º'}'])} '
      '${weekdays[day]} del mese';
  @override
  String ordinal(int rank) => '$rankª';

  /// « in Via Roma », « sulla » d'une route numérotée devenant « su SS1 ».
  @override
  String onto(String street) => RegExp(r'^[A-Z]{1,3} ?\d').hasMatch(street)
      ? ' su $street'
      : ' in $street';
  @override
  String along(String street) => ' su $street';
  @override
  String toward(String place) => ' in direzione $place';
  @override
  String smallUnit(DistanceUnits units, {required bool isAfterIn}) =>
      switch (units) {
        DistanceUnits.metric => 'metri',
        DistanceUnits.feet => 'piedi',
        DistanceUnits.yards => 'iarde',
      };
  @override
  String longUnit(SpokenLong distance, {required bool isAfterIn}) =>
      distance.isKilometers
      ? distance.count == 1
            ? 'chilometro'
            : 'chilometri'
      : distance.count == 1
      ? 'miglio'
      : 'miglia';
  @override
  String quarterMiles(int quarters, {required bool isAfterIn}) => const [
    'un quarto di miglio',
    'mezzo miglio',
    'tre quarti di miglio',
  ][quarters - 1];
}

/// Portugais du Brésil, que le Portugal lit sans peine.
class PortugueseGrammar extends Grammar {
  const PortugueseGrammar();

  /// « 0 rua », « 1 rua », « 2 ruas ».
  @override
  bool isOne(int count) => count < 2;
  @override
  String get and => 'e';
  @override
  List<String> get weekdays => const [
    'segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado', 'domingo', //
  ];
  @override
  List<String> get shortWeekdays => const [
    'seg.', 'ter.', 'qua.', 'qui.', 'sex.', 'sáb.', 'dom.', //
  ];
  @override
  List<String> get shortMonths => const [
    'jan.', 'fev.', 'mar.', 'abr.', 'mai.', 'jun.', //
    'jul.', 'ago.', 'set.', 'out.', 'nov.', 'dez.',
  ];
  @override
  String get midnight => 'meia-noite';
  @override
  String get today => 'hoje';
  @override
  String get tomorrow => 'amanhã';

  /// « as 20:00 », « a 1:00 », « a meia-noite » ; avec l'accent de « às ».
  String _hours(DateTime moment, {bool isMidnight = false, String a = 'a'}) =>
      isMidnight
      ? '$a $midnight'
      : '$a${moment.hour == 1 ? '' : 's'} ${hour(moment)}';

  String _day(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.tomorrow => 'amanhã ${_hours(moment, a: 'à')}',
        _ => '${dayName(moment, now)} ${_hours(moment, a: 'à')}',
      };
  @override
  String until(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight => 'até ${_hours(moment, isMidnight: true)}',
        _Day.today => 'até ${_hours(moment)}',
        _ => 'até ${_day(moment, now)}',
      };
  @override
  String from(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight => 'a partir da $midnight',
        _Day.today => 'a partir d${_hours(moment)}',
        _ => 'a partir de ${_day(moment, now)}',
      };
  @override
  String since(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight => 'desde ${_hours(moment, isMidnight: true)}',
        _Day.today => 'desde ${_hours(moment)}',
        _ => 'desde ${_day(moment, now)}',
      };
  @override
  String at(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight => _hours(moment, isMidnight: true, a: 'à'),
        _Day.today => _hours(moment, a: 'à'),
        _ => _day(moment, now),
      };
  @override
  String todayAt(DateTime moment, DateTime now) =>
      switch (Grammar._dayOf(moment, now)) {
        _Day.midnight || _Day.today => 'hoje ${at(moment, now)}',
        _ => at(moment, now),
      };
  @override
  String get _beforeDate => ', ';

  /// « 1ª e 3ª terça do mês », « 1º sábado do mês ».
  @override
  String daysOfMonth(List<int> ranks, int day) =>
      '${join([for (final rank in ranks) '$rank${day < 5 ? 'ª' : 'º'}'])} '
      '${weekdays[day]} do mês';
  @override
  String ordinal(int rank) => '$rankª';

  /// « na Rua Augusta », « no Largo do Carmo », « em Times Square ».
  @override
  String onto(String street) {
    final first = street.split(' ').first.toLowerCase();
    if (_feminine.contains(first)) return ' na $street';
    return _masculine.contains(first) ? ' no $street' : ' em $street';
  }

  static const _feminine = {
    'rua', 'avenida', 'travessa', 'praça', 'estrada', 'alameda', 'rodovia', //
    'ladeira', 'calçada', 'rotunda', 'ponte', 'marginal', 'via', 'r.', 'av.',
  };
  static const _masculine = {
    'largo', 'beco', 'viaduto', 'túnel', 'caminho', 'campo', 'cais', //
    'parque', 'elevado', 'corredor', 'pátio', 'terreiro',
  };
  @override
  String toward(String place) => ' em direção a $place';
  @override
  String smallUnit(DistanceUnits units, {required bool isAfterIn}) =>
      switch (units) {
        DistanceUnits.metric => 'metros',
        DistanceUnits.feet => 'pés',
        DistanceUnits.yards => 'jardas',
      };
  @override
  String longUnit(SpokenLong distance, {required bool isAfterIn}) =>
      '${distance.isKilometers ? 'quilômetro' : 'milha'}'
      '${distance.count >= 2 ? 's' : ''}';
  @override
  String quarterMiles(int quarters, {required bool isAfterIn}) => const [
    'um quarto de milha',
    'meia milha',
    'três quartos de milha',
  ][quarters - 1];
}
