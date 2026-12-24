import '../curb_rules.dart';
import 'curb_week.dart';

/// Ce que dit un panneau de New York, une règle à la fois.
///
/// La ville publie le texte de ses panneaux, pas leur sens : « 2 HMP 9AM-7PM
/// EXCEPT SUNDAY » veut dire payant, deux heures au plus. Un mot inconnu ne
/// fait jamais disparaître une interdiction : elle est donnée à lire sur
/// place ([unread]).
class NewYorkRule {
  const NewYorkRule(
    this.term, {
    this.periods = const [],
    this.season,
    this.unread,
  });

  final CurbTerm term;

  /// Jours et heures où elle vaut ; vide : tout le temps.
  final List<SignPeriod> periods;

  /// « May 15-Sep 30 » : elle ne vaut qu'à cette saison.
  final String? season;

  /// Texte du panneau, si l'app n'a pas tout compris.
  final String? unread;

  bool get isAlways => periods.isEmpty && season == null && unread == null;

  bool get isCleaning => term.isCleaning;

  NewYorkRule priced(String price) => NewYorkRule(
    term.at(price),
    periods: periods,
    season: season,
    unread: unread,
  );

  /// Inscrit la règle dans la semaine d'un trottoir.
  void addTo(CurbWeek week) {
    if (unread case final text?) {
      week.addUnread(term, text);
      return;
    }
    const always = (days: _everyDay, from: 0, to: _dayMinutes);
    for (final (:days, :from, :to) in periods.isEmpty ? [always] : periods) {
      week.add(term, days: days, from: from, to: to, season: season);
    }
  }
}

/// Jours de la semaine ([CurbWeek.holidays] compris), heures en minutes.
typedef SignPeriod = ({Set<int> days, int from, int to});

const _dayMinutes = 24 * 60;
const _everyDay = {0, 1, 2, 3, 4, 5, 6};
const _schoolDays = {0, 1, 2, 3, 4};

/// Lit [description] ; une liste vide si le panneau ne règle pas le
/// stationnement (ligne de bus, numéro à payer, consigne aux moteurs…).
List<NewYorkRule> readNewYorkSign(String description) {
  final text = _cleaned(description);
  if (text.isEmpty || _elsewhere.hasMatch(text)) return const [];
  final isCleaning = _broom.hasMatch(text);
  final plain = text
      .replaceAll('(FOR BUS STOP ONLY)', 'BUS')
      .replaceAll(RegExp(r'\([^()]*\)?'), ' ')
      .replaceAll(_exceptOthers, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final starts = _regime.allMatches(plain).toList();
  if (starts.isEmpty) {
    return _layout.hasMatch(plain)
        ? const []
        : [
            NewYorkRule(
              const CurbTerm.forbidden(),
              unread: plain.isEmpty ? description.trim() : plain,
            ),
          ];
  }
  return [
    for (final (index, match) in starts.indexed)
      ..._rules(
        match,
        // Ce qui précède le premier régime le décrit aussi.
        plain.substring(
          index == 0 ? 0 : match.start,
          index + 1 < starts.length ? starts[index + 1].start : plain.length,
        ),
        isCleaning: isCleaning,
      ),
  ];
}

/// Vrai si le panneau demande de se garer en épi ou en bataille.
String? newYorkLayout(String description) {
  final text = _cleaned(description);
  if (!_layout.hasMatch(text)) return null;
  return text.contains('PARALLEL')
      ? 'Longitudinal'
      : text.contains('90')
      ? 'Bataille'
      : 'Epi';
}

String _cleaned(String description) => description
    .toUpperCase()
    .replaceAll('–', '-')
    .replaceAll('1/2 HOUR', '30 MINUTE')
    // Le modèle que ce panneau a remplacé, et la date du dessin.
    .replaceAll(
      RegExp(
        r'\(?\s*\b(S[UY]PE[RSE]{1,4}DE?[SD]?|REPLACE[SD] BY|REVIS(ED|ION))\b.*',
      ),
      ' ',
    )
    .replaceAll(RegExp(r'\(?\s*W?/?\s*\(?SINGLE ARROW\)?'), ' ')
    .replaceAll(RegExp(r'<-+>?|-+>'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    // Affiché sous la règle : une consigne aux moteurs, et son amende.
    .replaceFirst(RegExp(r'(?<=.) NO ENGINE IDLING.*'), '')
    .trim();

final _broom = RegExp(r'\bBR?R?O+M+\b');

final _layout = RegExp(r'(BACK|HEAD) IN .*PARKING|PARALLEL PARKING');

/// Panneaux qui ne disent rien du stationnement.
final _elsewhere = RegExp(
  r'^(?!BUS STOP SIGN).*\bPANEL\b|PAY-BY-CELL|SCOOTER|INFORMATION|DELINEATOR|'
  r'(METERS ARE|PARKING IS) NOT IN EFFECT|\bIDLING LAW\b|^NO ENGINE IDLING|'
  r'\bNO TRUCKS\b|RULES SIGN|ZONE SIGN|^CURBSIDE EV CHARGING SIGN|'
  r'^DAY - DAY|\bRIDER\)?$|CODING RIDER|^\(?PARKNYC LOGO|APP PAYMENT ONLY|MICROHUB SIGN|'
  r'^PAY HERE|OPEN STREETS|HAZARD MARKER|(ARROW|CURVE) SIGN|^KEEP\b|'
  r'WEIGHT LIMIT|^TOW AWAY ZONE$',
);

/// « EXCEPT AUTHORIZED VEHICLES » : l'exception n'est pas pour une voiture
/// particulière. « EXCEPT SUNDAY », si.
final _exceptOthers = RegExp(
  '\\bEXCEPT(?! (?:$_dayName|HOLIDAY))(?: (?!$_dayName|SCHOOL DAYS|$_timeName)'
  '[A-Z&/,.]+)+',
);

const _dayName =
    '(?:MON|TUE|WED|THU|FRI|SAT|SUN)(?:S|RS?|URS?|NES?)?(?:DAY?)?S?\\b';
const _timeName =
    r'(?:\d{1,2}(?::\d{2})?(?: ?[AP]\.?M\b\.?)?|MIDNIGHT|MIDNITE|NOON)';

/// Ce que le panneau impose. L'ordre compte : « NO STANDING HOTEL LOADING
/// ZONE » n'est pas un simple « NO STANDING ».
final _regime = RegExp(
  r'(?<other>\bOTHER TIMES?\b.*)|'
  r'(?<permitted>\bPARKING PERMITTED\b)|'
  r'(?<bus>\bBUS STOP SIGN(?: NO STANDING)?|'
  r'\bNO (?:STANDING|PARKING|STOPPING) ?/?(?:W/ )?(?:HANDICAP )?BUS\b[A-Z &]*|'
  r'\b(?:(?:NON-)?MTA )?BUS LAYOVER ONLY)|'
  r'(?<trucks>\b\d+ ?[HM]MP COMMERCIAL VEHICLES? ONLY|'
  r'\b(?:TRUCK )*TRUCKS? LOADING(?: ONLY)?(?: ZONE)?|\bNLZ LOADING ONLY|'
  r'\bCOMMERCIAL VEHICLES? ONLY|\bNO (?:STANDING|PARKING) (?:COMMERCIAL )?'
  r'LOADING ZONE)(?: OTHERS NO (?:STANDING|PARKING))?|'
  r'(?<meter>\b(?<paid>\d+) ?(?<unit>[HM])MP\b)|'
  r'(?<limit>\b(?<stay>\d+) (?<span>HOUR|MINUTE) PARKING\b)|'
  r'(?<riders>\b(?:NO (?:STANDING|PARKING|STOPPING) )?'
  r'(?:HOTEL|PASSENGER|THEAT(?:RE|ER)|HOSPITAL|SCHOOL BUS) LOADING(?: ZONE)?|'
  r'\bPASSENGER PICK.?UP[A-Z &-]*)|'
  r'(?<taxi>\bTAXI[A-Z/ ]* STAND(?: \d+ HOUR LIMIT)?|'
  r'\b(?:FHV )?FOR-HIRE VEHICLES? ONLY|\b(?:FHV )?TAXI/FHV\b)|'
  r'(?<shared>\bCARSHARE PARKING ONLY(?: OTHERS NO (?:STANDING|PARKING)'
  r'(?: ANYTIME)?)?)|'
  r'(?<charging>\b(?:ELECTRIC VEHICLE )+CHARGING ONLY|\bEV CHARGING ONLY)|'
  r'(?<permit>\b(?:AVO|AUTHORIZED VEHICLES? ONLY|AMBULANCE|AMBULETTE|DOCTOR|'
  r'PRESS|NYP LICENSE|CONSUL|DIPLOMAT|FARMERS MARKET|NYS ROAD TEST|'
  r'MICROHUB ZONE)\b'
  r'(?:(?! (?:NO (?:STANDING|PARKING|STOPPING)|OTHER TIMES?|\d+ [HM]MP)\b)'
  ' (?!$_dayName|SCHOOL DAYS|ALL DAYS|$_timeName|$_monthName)[A-Z&/,.0-9-]+)*)|'
  r'(?<ban>\bNO (?:STOPPING|STANDING|PARKING)\b)',
);

const _monthName =
    '(?:JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)'
    '(?:T|E|Y|UARY|RUARY|CH|IL|UST|TEMBER|OBER|EMBER)?\\b\\.?';

List<NewYorkRule> _rules(
  RegExpMatch regime,
  String text, {
  required bool isCleaning,
}) {
  String? group(String name) => regime.namedGroup(name);
  bool has(String name) => group(name) != null;
  if (has('other')) return const [NewYorkRule(CurbTerm.forbidden())];
  final term = has('bus')
      ? const CurbTerm.reserved('bus_stop')
      : has('trucks')
      ? const CurbTerm.reserved('loading_only')
      : has('meter')
      ? CurbTerm.paid(stay: _stay(group('paid')!, group('unit')!))
      : has('limit')
      ? CurbTerm.free(stay: _stay(group('stay')!, group('span')!))
      : has('riders')
      ? const CurbTerm.reserved('passenger_loading')
      : has('taxi')
      ? const CurbTerm.reserved('taxi')
      : has('shared')
      ? const CurbTerm.reserved('car_sharing')
      : has('charging')
      ? const CurbTerm.reserved('charging_only')
      : has('permit')
      ? const CurbTerm.reserved('permit')
      : CurbTerm.forbidden(isCleaning: isCleaning);
  // Une place réservée sans heure lisible l'est à toute heure : le reste
  // compte des lignes de bus ou rappelle une amende.
  final isAlways = term.restriction != 'none' && !has('ban') && !has('trucks');
  return [
    for (final part in _Schedule.seasons(text.replaceFirst(regime[0]!, ' ')))
      if (_Schedule.read(part) case final schedule)
        NewYorkRule(
          // « 3 HMP BUSES WITH PERMIT ONLY » : payant, mais pas pour une
          // voiture.
          term.restriction == 'none' &&
                  schedule.others.any(_knownWord.hasNoMatch)
              ? const CurbTerm.reserved('other')
              : term,
          periods: schedule.periods,
          season: schedule.season,
          unread:
              has('permitted') ||
                  !schedule.isWhole && !(isAlways && schedule.periods.isEmpty)
              ? text.trim()
              : null,
        ),
  ];
}

/// Mots qui n'ôtent rien à une voiture particulière.
final _knownWord = RegExp(r'^(MOON|STARS|METERED|PARKING|TIME|LIMIT)$');

extension on RegExp {
  bool hasNoMatch(String word) => !hasMatch(word);
}

String _stay(String amount, String unit) =>
    '$amount ${unit.startsWith('H') ? 'hours' : 'minutes'}';

/// Jours, heures et saison écrits dans un panneau.
class _Schedule {
  final List<SignPeriod> periods = [];
  String? season;

  /// Mots qui ne disent ni un jour, ni une heure.
  List<String> others = const [];

  /// Faux s'il reste un chiffre, un jour ou un mot de calendrier que rien n'a
  /// expliqué.
  bool isWhole = true;

  /// « JUNE-AUG 9AM » : ce 9 est une heure, pas un jour du mois.
  static const _date = '$_monthName(?: ?\\d{1,2}(?!\\d|:| ?[AP]M|-\\d))?';
  static const _dates = '$_date ?(?:-|TO|THRU) ?$_date';

  /// Une partie de [text] par saison : « JUNE-AUG 9AM-MIDNIGHT SEPT-MAY
  /// 9AM-7PM » en compte deux.
  static List<String> seasons(String text) {
    final starts = [
      for (final match in RegExp(_dates).allMatches(text)) match.start,
    ];
    if (starts.length < 2 || text.substring(0, starts.first).trim() != '') {
      return [text];
    }
    return [
      for (final (index, start) in starts.indexed)
        text.substring(start, starts.elementAtOrNull(index + 1)),
    ];
  }

  static final _token = RegExp(
    '(?<season>$_dates)|'
    '(?<days>(?<first>$_dayName) ?(?:-|TO|THRU) ?(?<last>$_dayName))|'
    '(?<day>$_dayName)|'
    r'(?<school>\bSCHOOL DAYS\b)|'
    r'(?<all>\bALL DAYS\b|\bDAILY\b|\bEVERY ?DAY\b|\b7 DAYS\b)|'
    r'(?<whole>\bALL DAY\b)|'
    r'(?<stay>\b\d+ (?:HOUR|MINUTE) LIMIT\b)|'
    '(?<hours>(?<from>$_timeName) ?(?:-|TO-?|THRU) ?(?<to>$_timeName))|'
    r'(?<holiday>\bHO[IL]+DAYS?\b)|'
    r'(?<except>\bEXC?E?PT\b)|'
    r'(?<including>\bINCLUDING\b)|'
    r'(?<anytime>\bANY ?TIME\b)|'
    r'(?<puzzle>\d|\bX+\b|\bZZ+\b|\b[AP]M\b|MIDNIGHT|NOON|EVENT|SUMMER|WINTER|'
    'SEASON|DURING|WHEN|AFTER|BEFORE|UNTIL|$_monthName|SUNRISE|SUNSET|DUSK|'
    r'DAWN|\bDATE|\bWEEK|\bDAYS?\b|\bHOURS?\b)',
  );

  static _Schedule read(String text) {
    final schedule = _Schedule();
    var days = <int>{};
    var hours = <(int, int)>[];
    var hasDays = false;
    var daysCameLast = false;
    var isExcept = false;

    void close() {
      if (!hasDays && hours.isEmpty) return;
      for (final (from, to) in hours.isEmpty ? [(0, _dayMinutes)] : hours) {
        schedule.periods.add((
          days: hasDays ? {...days} : _everyDay,
          from: from,
          to: to,
        ));
      }
      days = {};
      hours = [];
      hasDays = daysCameLast = isExcept = false;
    }

    void name(Set<int> named) {
      // « lundi 8 h à 10 h, samedi… » : une nouvelle période commence.
      if (hours.isNotEmpty && hasDays && !daysCameLast && !isExcept) close();
      daysCameLast = hours.isNotEmpty;
      if (isExcept) {
        days = (hasDays ? days : _everyDay).difference(named);
      } else {
        days = {...days, ...named};
      }
      hasDays = true;
    }

    final spaced = text
        // « 10A M » pour « 10AM », « 8-9:30 » collé à un mot.
        .replaceAllMapped(
          RegExp(r'(\d) ?([AP]) ?M\b'),
          (m) => '${m[1]}${m[2]}M',
        )
        .replaceAll(RegExp(r'[,&;]'), ' ')
        .replaceAll(RegExp(r'\bAND\b'), ' ')
        .replaceAll(RegExp(r' +'), ' ');
    for (final token in _token.allMatches(spaced)) {
      String? group(String name) => token.namedGroup(name);
      if (group('hours') != null) {
        final span = _span(group('from')!, group('to')!);
        if (span == null) {
          schedule.isWhole = false;
          continue;
        }
        if (daysCameLast) close();
        isExcept = false;
        hours.add(span);
      } else if (group('days') != null) {
        final first = _day(group('first')!);
        final last = _day(group('last')!);
        name({
          for (var day = first; day != (last + 1) % 7; day = (day + 1) % 7) day,
          last,
        });
      } else if (group('day') case final day?) {
        name({_day(day)});
      } else if (group('school') != null) {
        // L'app ne connaît pas les vacances : du lundi au vendredi.
        name(_schoolDays);
      } else if (group('all') != null) {
        name(_everyDay);
      } else if (group('including') != null) {
        // « INCLUDING SUNDAY » : tous les jours, dimanche compris.
        name(_everyDay);
      } else if (group('except') != null) {
        isExcept = true;
      } else if (group('holiday') != null) {
        // « sauf jours fériés » : la source ne dit pas lesquels.
        if (!isExcept) name(const {CurbWeek.holidays});
      } else if (group('whole') != null) {
        hours.add((0, _dayMinutes));
      } else if (group('season') case final season?) {
        if (schedule.season != null) schedule.isWhole = false;
        schedule.season = _season(season);
      } else if (group('puzzle') != null) {
        schedule.isWhole = false;
      }
    }
    close();
    // « MODAY », « STAURDAY » : un jour mal écrit ne se perd pas.
    final left = spaced.replaceAll(_token, ' ');
    if (RegExp(r'\b[MTWFS][A-Z]*(DAY|NAY)\b').hasMatch(left)) {
      schedule.isWhole = false;
    }
    schedule.others = [
      for (final word in RegExp(r'[A-Z]{3,}').allMatches(left)) word[0]!,
    ];
    return schedule;
  }

  static int _day(String name) => const [
    'MON',
    'TUE',
    'WED',
    'THU',
    'FRI',
    'SAT',
    'SUN',
  ].indexOf(name.substring(0, 3));

  /// « MAY 15 - SEPT 30 » → « May 15-Sep 30 ».
  static String _season(String text) => [
    for (final date in RegExp('($_monthName) ?(\\d*)').allMatches(text))
      '${date[1]![0]}${date[1]!.substring(1, 3).toLowerCase()}'
          '${date[2]!.isEmpty ? '' : ' ${date[2]}'}',
  ].join('-');

  /// « 9:30-11AM » → 9 h 30 à 11 h. Null si les heures n'ont pas de sens.
  static (int, int)? _span(String from, String to) {
    final end = _minutes(to, null);
    if (end == null) return null;
    final isAfternoon = end >= _dayMinutes / 2;
    var start = _minutes(from, isAfternoon ? 'PM' : 'AM');
    // « 11:30-1PM » commence le matin.
    if (!from.endsWith('M') && start != null && start >= end && isAfternoon) {
      start = _minutes(from, 'AM');
    }
    if (start == null || start == end) return null;
    return (start, end == 0 ? _dayMinutes : end);
  }

  static int? _minutes(String text, String? half) {
    if (text.startsWith('MIDNI')) return 0;
    if (text == 'NOON') return _dayMinutes ~/ 2;
    final match = RegExp(
      r'^(\d{1,2})(?::(\d{2}))?([AP])?M?$',
    ).firstMatch(text.replaceAll(RegExp(r'[ .]'), ''));
    if (match == null) return null;
    final hour = int.parse(match[1]!);
    final minute = int.parse(match[2] ?? '0');
    final side = match[3] ?? half?.substring(0, 1);
    if (side == null || hour < 1 || hour > 12 || minute > 59) return null;
    return (hour % 12 + (side == 'P' ? 12 : 0)) * 60 + minute;
  }
}
