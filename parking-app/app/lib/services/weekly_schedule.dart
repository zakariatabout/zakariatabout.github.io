import '../l10n/l10n.dart';
import 'french_holidays.dart';

/// L'heure affichée par une horloge du lieu, sans fuseau : deux heures murales
/// ne se comparent qu'ainsi, quel que soit celui du téléphone.
DateTime wallClock(DateTime time) =>
    DateTime.utc(time.year, time.month, time.day, time.hour, time.minute);

/// Horaires lus dans la syntaxe `opening_hours` d'OpenStreetMap, dans un
/// sous-ensemble volontairement strict : jours de la semaine (« Tu »), leur
/// rang dans le mois (« Tu[1,3] »), mois (« Apr-Nov ») et plages horaires. Tout
/// le reste (vacances scolaires, commentaires, lever du soleil…) fait échouer
/// la lecture : l'appelant montre alors le texte d'origine au lieu d'en deviner
/// le sens.
class WeeklySchedule {
  WeeklySchedule._(this._rules, {required this.mentionsHolidays})
    : _week = _rules.any((rule) => rule.isDated)
          ? null
          // Du lundi 8 au dimanche 14 janvier 2024 : aucun jour férié.
          : [
              for (var day = 8; day <= 14; day++)
                _read(_rules, DateTime.utc(2024, 1, day)),
            ];

  /// Toujours actif.
  factory WeeklySchedule.always() =>
      WeeklySchedule._(const [_Rule.always], mentionsHolidays: false);

  static const int _dayMinutes = 24 * 60;

  final List<_Rule> _rules;

  /// Plages (début, fin) en minutes depuis minuit, par jour (0 = lundi). La
  /// fin peut dépasser 24 h : la plage déborde alors sur le lendemain. Null si
  /// elles changent d'une semaine à l'autre.
  final List<List<(int, int)>>? _week;

  /// Vrai si toutes les semaines se ressemblent.
  bool get isWeekly => _week != null;

  /// Vrai si la règle dit autre chose pour les jours fériés de France, que
  /// l'app sait calculer. Elle s'écrit alors « PH[FR] ».
  late final bool _knowsHolidays = _rules.any((rule) => rule.isFrench);

  List<(int, int)> _rangesOn(DateTime day) =>
      _week == null || _knowsHolidays && FrenchHolidays.contains(day)
      ? _read(_rules, day)
      : _week[day.weekday - 1];

  /// [text], si ses jours fériés sont ceux de la France.
  static String inFrance(String text) =>
      text.replaceAll(RegExp(r'\bPH\b(?!\[)'), 'PH[FR]');

  /// Une règle séparée par « ; » remplace les précédentes pour ses jours ; une
  /// règle séparée par « , » s'y ajoute.
  static List<(int, int)> _read(List<_Rule> rules, DateTime day) {
    var ranges = const <(int, int)>[];
    for (final rule in rules) {
      if (!rule.appliesOn(day)) continue;
      ranges = rule.isOff
          ? const []
          : rule.isAddition
          ? [...ranges, ...rule.ranges]
          : rule.ranges;
    }
    return ranges;
  }

  /// Vrai si la règle dit autre chose pour des jours fériés que l'app ne
  /// connaît pas : il faut le signaler.
  final bool mentionsHolidays;

  static final RegExp _token = RegExp(
    r'\s*(?:(24/7)|(Mo|Tu|We|Th|Fr|Sa|Su|PH(?:\[FR\])?)(?![A-Za-z])'
    r'|(\d{1,2}):(\d{2})|(off|closed)(?![A-Za-z])|(open)(?![A-Za-z])|([-,])'
    r'|\[([-\d,\s]+)\]'
    r'|(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)(?![A-Za-z])'
    r'(?:\s+(\d{1,2})(?!\d|:\d))?:?)',
  );

  static const _dayNames = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
  static const _monthNames = [
    ...['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'],
    ...['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
  ];

  /// Lit [text], ou rend null s'il sort du sous-ensemble compris.
  static WeeklySchedule? tryParse(String text) {
    final source = text.trim();
    if (source.isEmpty) return null;
    final rules = <_Rule>[];
    var mentionsHolidays = false;
    for (final part in source.split(';')) {
      if (part.trim().isEmpty) continue;
      final tokens = _tokenize(part);
      if (tokens == null || tokens.isEmpty) return null;
      final parsed = _parsePart(tokens);
      if (parsed == null) return null;
      for (final rule in parsed) {
        mentionsHolidays = mentionsHolidays || rule.holidays;
        if (rule.days.isNotEmpty || rule.isFrench) rules.add(rule);
      }
    }
    if (rules.isEmpty) return null;
    return WeeklySchedule._(rules, mentionsHolidays: mentionsHolidays);
  }

  static List<_Token>? _tokenize(String part) {
    final tokens = <_Token>[];
    var position = 0;
    final trimmed = part.trimRight();
    while (position < trimmed.length) {
      final match = _token.matchAsPrefix(trimmed, position);
      if (match == null) return null;
      if (match.group(1) != null) {
        tokens.add(const _Token(_TokenKind.always));
      } else if (match.group(2) case final day?) {
        tokens.add(switch (day) {
          'PH' => const _Token(_TokenKind.holiday),
          'PH[FR]' => const _Token(_TokenKind.holiday, _french),
          _ => _Token(_TokenKind.day, _dayNames.indexOf(day)),
        });
      } else if (match.group(3) case final hours?) {
        final minutes = int.parse(match.group(4)!);
        final value = int.parse(hours) * 60 + minutes;
        if (minutes > 59 || value > 48 * 60) return null;
        tokens.add(_Token(_TokenKind.time, value));
      } else if (match.group(5) != null) {
        tokens.add(const _Token(_TokenKind.off));
      } else if (match.group(6) != null) {
        tokens.add(const _Token(_TokenKind.open));
      } else if (match.group(8) case final ranks?) {
        final read = _ranks(ranks);
        if (read == null) return null;
        tokens.add(_Token(_TokenKind.ranks, 0, read));
      } else if (match.group(9) case final month?) {
        final day = int.parse(match.group(10) ?? '0');
        if (day > 31) return null;
        tokens.add(
          _Token(
            _TokenKind.month,
            (_monthNames.indexOf(month) + 1) * 100 + day,
          ),
        );
      } else {
        tokens.add(
          _Token(match.group(7) == '-' ? _TokenKind.dash : _TokenKind.comma),
        );
      }
      position = match.end;
    }
    return tokens;
  }

  /// « 1,3 », « 2-4 », « -1 » (le dernier) ; null si le rang n'existe pas.
  static Set<int>? _ranks(String text) {
    final ranks = <int>{};
    for (final part in text.split(',')) {
      final match = RegExp(r'^\s*(-?\d)(?:-(\d))?\s*$').firstMatch(part);
      if (match == null) return null;
      final first = int.parse(match.group(1)!);
      final last = int.parse(match.group(2) ?? match.group(1)!);
      if (first == 0 || first.abs() > 5 || last > 5 || last < first) {
        return null;
      }
      ranks.addAll([for (var rank = first; rank <= last; rank++) rank]);
    }
    return ranks.contains(0) ? null : ranks;
  }

  static List<_Rule>? _parsePart(List<_Token> tokens) {
    final rules = <_Rule>[];
    var i = 0;
    bool at(_TokenKind kind, [int ahead = 0]) =>
        i + ahead < tokens.length && tokens[i + ahead].kind == kind;
    bool atDay([int ahead = 0]) =>
        at(_TokenKind.day, ahead) || at(_TokenKind.holiday, ahead);

    // « Apr-Nov » : les mois précèdent les jours, et valent pour toute la
    // partie.
    final seasons = <(int, int)>[];
    while (at(_TokenKind.month)) {
      final first = tokens[i].value;
      var last = first;
      i++;
      if (at(_TokenKind.dash) && at(_TokenKind.month, 1)) {
        last = tokens[i + 1].value;
        i += 2;
      }
      seasons.add((first, last % 100 == 0 ? last + 31 : last));
      if (at(_TokenKind.comma) && at(_TokenKind.month, 1)) i++;
    }

    while (i < tokens.length) {
      final days = <int>{};
      final ranks = <int, Set<int>>{};
      var holidays = false;
      var isFrench = false;
      var hasSelector = false;
      final ranges = <(int, int)>[];
      var isOff = false;

      if (at(_TokenKind.always)) {
        i++;
        if (i < tokens.length) return null;
        rules.add(
          _Rule(
            days: _everyDay,
            ranges: const [(0, _dayMinutes)],
            seasons: seasons,
            isAddition: rules.isNotEmpty,
          ),
        );
        break;
      }

      while (atDay()) {
        hasSelector = true;
        if (at(_TokenKind.holiday)) {
          if (tokens[i].value == _french) {
            isFrench = true;
          } else {
            holidays = true;
          }
          i++;
        } else {
          final first = tokens[i].value;
          i++;
          if (at(_TokenKind.dash)) {
            if (!at(_TokenKind.day, 1)) return null;
            final last = tokens[i + 1].value;
            i += 2;
            for (var day = first; ; day = (day + 1) % 7) {
              days.add(day);
              if (day == last) break;
            }
          } else {
            days.add(first);
            if (at(_TokenKind.ranks)) {
              ranks[first] = tokens[i].ranks;
              i++;
            }
          }
        }
        if (at(_TokenKind.comma) && atDay(1)) {
          i++;
          continue;
        }
        break;
      }

      while (at(_TokenKind.time)) {
        final start = tokens[i].value;
        if (!at(_TokenKind.dash, 1) || !at(_TokenKind.time, 2)) return null;
        var end = tokens[i + 2].value;
        if (start >= _dayMinutes) return null;
        if (end <= start) end += _dayMinutes;
        ranges.add((start, end));
        i += 3;
        if (at(_TokenKind.comma) && at(_TokenKind.time, 1)) {
          i++;
          continue;
        }
        break;
      }

      if (at(_TokenKind.off)) {
        isOff = true;
        i++;
      } else if (at(_TokenKind.open)) {
        i++;
      }

      if (!hasSelector && ranges.isEmpty && seasons.isEmpty) return null;
      if (!hasSelector) days.addAll(_everyDay);
      if (ranges.isEmpty && !isOff) ranges.add((0, _dayMinutes));
      // « off » limité à une plage horaire : hors du sous-ensemble compris.
      if (isOff && ranges.isNotEmpty) return null;
      rules.add(
        _Rule(
          days: days,
          ranges: ranges,
          ranks: ranks,
          seasons: seasons,
          isOff: isOff,
          isAddition: rules.isNotEmpty,
          holidays: holidays,
          isFrench: isFrench,
        ),
      );

      if (i < tokens.length) {
        if (!at(_TokenKind.comma) || !atDay(1)) return null;
        i++;
      }
    }
    return rules;
  }

  /// Vrai si la règle s'applique à l'heure murale [wall].
  bool isActiveAt(DateTime wall) {
    final minutes = wall.hour * 60 + wall.minute;
    if (_rangesOn(
      wall,
    ).any((range) => minutes >= range.$1 && minutes < range.$2)) {
      return true;
    }
    final yesterday = _rangesOn(
      DateTime.utc(wall.year, wall.month, wall.day - 1),
    );
    final spilled = minutes + _dayMinutes;
    return yesterday.any((r) => spilled >= r.$1 && spilled < r.$2);
  }

  /// Vrai si la règle s'applique à toute heure.
  bool get isAlways {
    final moment = DateTime.utc(2026);
    return isActiveAt(moment) && nextChange(moment) == null;
  }

  /// Prochain basculement après [wall], en heure murale, ou null si rien ne
  /// change : ni dans les huit jours pour une semaine qui se répète, ni dans
  /// l'année pour les autres.
  DateTime? nextChange(DateTime wall) {
    final now = wallClock(wall);
    final active = isActiveAt(now);
    // Les samedis 1er et 8 mai 2027 sont fériés : le jour où la règle change
    // peut manquer deux semaines de suite.
    final horizon = !isWeekly
        ? 370
        : _knowsHolidays
        ? 22
        : 8;
    for (var offset = -1; offset <= horizon; offset++) {
      final day = DateTime.utc(now.year, now.month, now.day + offset);
      final ranges = _rangesOn(day);
      if (ranges.isEmpty) continue;
      final boundaries = <int>{
        for (final (start, end) in ranges) ...[start, end],
      }.toList()..sort();
      for (final minutes in boundaries) {
        final moment = day.add(Duration(minutes: minutes));
        if (!moment.isAfter(now)) continue;
        if (isActiveAt(moment) != active) return moment;
      }
    }
    return null;
  }

  static String _dayLabel(int day) => grammar.shortWeekdays[day];

  static String _hours(List<(int, int)> ranges) => [
    for (final (start, end) in [
      ...ranges,
    ]..sort((a, b) => a.$1.compareTo(b.$1)))
      if (start == 0 && end == _dayMinutes)
        tr('toute la journée')
      else
        '${grammar.openingHour(start)}–${grammar.openingHour(end)}',
  ].join(' ${grammar.and} ');

  /// « lun.–sam. 9 h–20 h » ; « 24 h/24 » si la règle vaut toujours ;
  /// « 1er et 3e mardi du mois, 9 h–11 h ». Null si elle dépend des mois.
  String? describe() {
    if (isAlways) return '24\u00A0h/24';
    final week = _week;
    if (week == null) return _describeRanks();
    final groups = <({List<int> days, String hours})>[];
    for (var day = 0; day < 7; day++) {
      if (week[day].isEmpty) continue;
      final hours = _hours(week[day]);
      if (groups.isNotEmpty && groups.last.hours == hours) {
        groups.last.days.add(day);
      } else {
        groups.add((days: [day], hours: hours));
      }
    }
    return groups
        .map((group) {
          if (group.days.length == 7) return group.hours;
          final consecutive = group.days.last - group.days.first + 1;
          final days = consecutive == group.days.length && group.days.length > 2
              ? '${_dayLabel(group.days.first)}–${_dayLabel(group.days.last)}'
              : group.days.map(_dayLabel).join(', ');
          return '$days ${group.hours}';
        })
        .join('\u00A0; ');
  }

  /// Des jours donnés par leur rang dans le mois, et rien d'autre.
  String? _describeRanks() {
    final parts = <String>[];
    for (final rule in _rules) {
      if (rule.isOff || rule.seasons.isNotEmpty) return null;
      final days = rule.days.toList()..sort();
      final hours = _hours(rule.ranges);
      for (final day in days) {
        final ranks = rule.ranks[day];
        if (ranks == null || ranks.any((rank) => rank < 0)) return null;
        parts.add(
          '${grammar.daysOfMonth(ranks.toList()..sort(), day)}, $hours',
        );
      }
    }
    return parts.join('\u00A0; ');
  }
}

enum _TokenKind {
  always,
  day,
  holiday,
  ranks,
  month,
  time,
  off,
  open,
  dash,
  comma,
}

const _everyDay = {0, 1, 2, 3, 4, 5, 6};

/// Valeur d'un [_TokenKind.holiday] dont l'app connaît le calendrier.
const _french = 1;

class _Token {
  const _Token(this.kind, [this.value = 0, this.ranks = const {}]);

  final _TokenKind kind;
  final int value;
  final Set<int> ranks;
}

class _Rule {
  const _Rule({
    required this.days,
    required this.ranges,
    this.ranks = const {},
    this.seasons = const [],
    this.isOff = false,
    this.isAddition = false,
    this.holidays = false,
    this.isFrench = false,
  });

  static const always = _Rule(days: _everyDay, ranges: [(0, 24 * 60)]);

  final Set<int> days;
  final List<(int, int)> ranges;

  /// Rangs dans le mois, pour les jours qui en ont : 1 à 5, ou -1 pour le
  /// dernier.
  final Map<int, Set<int>> ranks;

  /// Premier et dernier jour, écrits mois × 100 + jour. Vide : toute l'année.
  final List<(int, int)> seasons;
  final bool isOff;
  final bool isAddition;

  /// Vaut aussi pour des jours fériés que l'app ne connaît pas.
  final bool holidays;

  /// Vaut aussi pour les jours fériés de France.
  final bool isFrench;

  bool get isDated => ranks.isNotEmpty || seasons.isNotEmpty;

  bool appliesOn(DateTime day) {
    final isNamed = days.contains(day.weekday - 1);
    if (!isNamed && !(isFrench && FrenchHolidays.contains(day))) return false;
    if (seasons.isNotEmpty) {
      final date = day.month * 100 + day.day;
      final isIn = seasons.any(
        // « Nov-Mar » passe le Nouvel An.
        (season) => season.$1 <= season.$2
            ? date >= season.$1 && date <= season.$2
            : date >= season.$1 || date <= season.$2,
      );
      if (!isIn) return false;
    }
    final ranks = isNamed ? this.ranks[day.weekday - 1] : null;
    if (ranks == null) return true;
    final last = DateTime.utc(day.year, day.month + 1, 0).day;
    return ranks.contains((day.day - 1) ~/ 7 + 1) ||
        ranks.contains(-((last - day.day) ~/ 7 + 1));
  }
}
