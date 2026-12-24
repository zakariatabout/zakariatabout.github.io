/// Horaires hebdomadaires lus dans la syntaxe `opening_hours`
/// d'OpenStreetMap, dans un sous-ensemble volontairement strict : jours de la
/// semaine et plages horaires. Tout le reste (mois, saisons, vacances
/// scolaires, commentaires, lever du soleil…) fait échouer la lecture :
/// l'appelant montre alors le texte d'origine au lieu d'en deviner le sens.
class WeeklySchedule {
  WeeklySchedule._(this._days, {required this.mentionsHolidays});

  /// Toujours actif.
  factory WeeklySchedule.always() => WeeklySchedule._(
    List.generate(7, (_) => const [(0, _dayMinutes)]),
    mentionsHolidays: false,
  );

  static const int _dayMinutes = 24 * 60;

  /// Plages (début, fin) en minutes depuis minuit, par jour (0 = lundi). La
  /// fin peut dépasser 24 h : la plage déborde alors sur le lendemain.
  final List<List<(int, int)>> _days;

  /// Vrai si la règle dit autre chose pour les jours fériés : l'app ne
  /// connaît pas les jours fériés de chaque pays, il faut le signaler.
  final bool mentionsHolidays;

  static final RegExp _token = RegExp(
    r'\s*(?:(24/7)|(Mo|Tu|We|Th|Fr|Sa|Su|PH)(?![A-Za-z])'
    r'|(\d{1,2}):(\d{2})|(off|closed)(?![A-Za-z])|(open)(?![A-Za-z])|([-,]))',
  );

  static const _dayNames = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];

  /// Lit [text], ou rend null s'il sort du sous-ensemble compris.
  static WeeklySchedule? tryParse(String text) {
    final source = text.trim();
    if (source.isEmpty) return null;
    final days = List.generate(7, (_) => <(int, int)>[]);
    var mentionsHolidays = false;
    var hasRule = false;
    for (final part in source.split(';')) {
      if (part.trim().isEmpty) continue;
      final tokens = _tokenize(part);
      if (tokens == null || tokens.isEmpty) return null;
      final parsed = _parsePart(tokens);
      if (parsed == null) return null;
      for (final (index, rule) in parsed.indexed) {
        mentionsHolidays = mentionsHolidays || rule.holidays;
        if (rule.days.isEmpty) continue;
        hasRule = true;
        for (final day in rule.days) {
          // Une règle séparée par « ; » remplace les précédentes pour ses
          // jours ; une règle séparée par « , » s'y ajoute.
          if (index == 0) days[day] = [];
          if (rule.isOff) {
            days[day] = [];
          } else {
            days[day] = [...days[day], ...rule.ranges];
          }
        }
      }
    }
    if (!hasRule) return null;
    return WeeklySchedule._(days, mentionsHolidays: mentionsHolidays);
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
        tokens.add(
          day == 'PH'
              ? const _Token(_TokenKind.holiday)
              : _Token(_TokenKind.day, _dayNames.indexOf(day)),
        );
      } else if (match.group(3) case final hours?) {
        final minutes = int.parse(match.group(4)!);
        final value = int.parse(hours) * 60 + minutes;
        if (minutes > 59 || value > 48 * 60) return null;
        tokens.add(_Token(_TokenKind.time, value));
      } else if (match.group(5) != null) {
        tokens.add(const _Token(_TokenKind.off));
      } else if (match.group(6) != null) {
        tokens.add(const _Token(_TokenKind.open));
      } else {
        tokens.add(
          _Token(match.group(7) == '-' ? _TokenKind.dash : _TokenKind.comma),
        );
      }
      position = match.end;
    }
    return tokens;
  }

  static List<_Rule>? _parsePart(List<_Token> tokens) {
    final rules = <_Rule>[];
    var i = 0;
    bool at(_TokenKind kind, [int ahead = 0]) =>
        i + ahead < tokens.length && tokens[i + ahead].kind == kind;
    bool atDay([int ahead = 0]) =>
        at(_TokenKind.day, ahead) || at(_TokenKind.holiday, ahead);

    while (i < tokens.length) {
      final days = <int>{};
      var holidays = false;
      var hasSelector = false;
      final ranges = <(int, int)>[];
      var isOff = false;

      if (at(_TokenKind.always)) {
        i++;
        if (i < tokens.length) return null;
        rules.add(
          _Rule(
            days: {for (var day = 0; day < 7; day++) day},
            ranges: const [(0, _dayMinutes)],
          ),
        );
        break;
      }

      while (atDay()) {
        hasSelector = true;
        if (at(_TokenKind.holiday)) {
          holidays = true;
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

      if (!hasSelector && ranges.isEmpty) return null;
      if (!hasSelector) {
        days.addAll([for (var day = 0; day < 7; day++) day]);
      }
      if (ranges.isEmpty && !isOff) ranges.add((0, _dayMinutes));
      // « off » limité à une plage horaire : hors du sous-ensemble compris.
      if (isOff && ranges.isNotEmpty) return null;
      rules.add(
        _Rule(days: days, ranges: ranges, isOff: isOff, holidays: holidays),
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
    final today = _days[wall.weekday - 1];
    if (today.any((r) => minutes >= r.$1 && minutes < r.$2)) return true;
    final yesterday = _days[(wall.weekday + 5) % 7];
    final spilled = minutes + _dayMinutes;
    return yesterday.any((r) => spilled >= r.$1 && spilled < r.$2);
  }

  /// Vrai si la règle s'applique à toute heure.
  bool get isAlways => nextChange(DateTime(2026)) == null && isActiveAt(_epoch);

  static final DateTime _epoch = DateTime(2026);

  /// Prochain basculement après [wall] (heure murale), ou null si rien ne
  /// change dans les huit jours.
  DateTime? nextChange(DateTime wall) {
    final now = DateTime(
      wall.year,
      wall.month,
      wall.day,
      wall.hour,
      wall.minute,
    );
    final active = isActiveAt(now);
    for (var offset = -1; offset <= 8; offset++) {
      final day = DateTime(now.year, now.month, now.day + offset);
      final boundaries = <int>{
        for (final (start, end) in _days[day.weekday - 1]) ...[start, end],
      }.toList()..sort();
      for (final minutes in boundaries) {
        final moment = DateTime(day.year, day.month, day.day, 0, minutes);
        if (!moment.isAfter(now)) continue;
        if (isActiveAt(moment) != active) return moment;
      }
    }
    return null;
  }

  static const _shortDays = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.'];

  static String _dayLabel(int day) => day == 6 ? 'dim.' : _shortDays[day];

  static String _clock(int minutes) {
    final value = minutes % _dayMinutes;
    final hours = minutes == _dayMinutes ? 24 : value ~/ 60;
    final rest = value % 60;
    return rest == 0
        ? '$hours\u00A0h'
        : '$hours\u00A0h\u00A0${rest.toString().padLeft(2, '0')}';
  }

  /// « lun.–sam. 9 h–20 h » ; « 24 h/24 » si la règle vaut toujours.
  String describe() {
    if (isAlways) return '24\u00A0h/24';
    final groups = <({List<int> days, String hours})>[];
    for (var day = 0; day < 7; day++) {
      final ranges = [..._days[day]]..sort((a, b) => a.$1.compareTo(b.$1));
      if (ranges.isEmpty) continue;
      final hours = [
        for (final (start, end) in ranges)
          if (start == 0 && end == _dayMinutes)
            'toute la journée'
          else
            '${_clock(start)}–${_clock(end)}',
      ].join(' et ');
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
}

enum _TokenKind { always, day, holiday, time, off, open, dash, comma }

class _Token {
  const _Token(this.kind, [this.value = 0]);

  final _TokenKind kind;
  final int value;
}

class _Rule {
  const _Rule({
    required this.days,
    required this.ranges,
    this.isOff = false,
    this.holidays = false,
  });

  final Set<int> days;
  final List<(int, int)> ranges;
  final bool isOff;
  final bool holidays;
}
