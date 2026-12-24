import '../curb_rules.dart';

/// La semaine d'un trottoir, période par période, telle qu'une ville la
/// publie : « mardi, de 9 h à 11 h, interdit ».
///
/// L'ordre des périodes ne compte pas : la même semaine s'écrit toujours de la
/// même façon, et deux trottoirs voisins se reconnaissent à leur règle. Quand
/// deux périodes se contredisent, la plus stricte l'emporte.
class CurbWeek {
  final _uses =
      <({CurbTerm term, String rank, String season}), List<List<(int, int)>>>{};
  final _unread = <CurbTerm, List<String>>{};

  static const _dayMinutes = 24 * 60;
  static const _names = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su', 'PH'];
  static const _english = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

  /// Les jours fériés, après les sept jours de la semaine.
  static const holidays = 7;

  /// [term] vaut les [days] (0 pour lundi), de [from] à [to] en minutes depuis
  /// minuit ; [weeks] : « 1,3 » pour les 1re et 3e semaines du mois ;
  /// [season] : « May 15-Sep 30 ».
  void add(
    CurbTerm term, {
    required Iterable<int> days,
    required int from,
    required int to,
    String? weeks,
    String? season,
  }) {
    final rank = weeks == null || weeks == '1,2,3,4,5' ? '' : '[$weeks]';
    final use = (term: term, rank: rank, season: season ?? '');
    final week = _uses[use] ??= List.generate(8, (_) => []);
    for (final day in days) {
      if (to > from) {
        week[day].add((from, to));
      } else if (rank.isEmpty && day < holidays) {
        // Une période qui passe minuit finit le lendemain matin.
        week[day].add((from, _dayMinutes));
        if (to > 0) week[(day + 1) % 7].add((0, to));
      } else {
        week[day].add((from, to + _dayMinutes));
      }
    }
  }

  /// Une période que l'app ne sait pas lire : [text] est montré tel quel.
  void addUnread(CurbTerm term, String text) =>
      _unread.putIfAbsent(term, () => []).add(text);

  List<String> get unread => [for (final texts in _unread.values) ...texts];

  /// Les règles de la semaine, de la plus douce à la plus stricte : la
  /// dernière qui s'applique l'emporte. Si elles se partagent la semaine
  /// entière, la première vaut pour les heures que les autres ne prennent
  /// pas.
  List<CurbTerm> get terms {
    final everyWeek = List.generate(7, (_) => <(int, int)>[]);
    var total = 0;
    var widest = 0;
    CurbTerm? usual;
    final uses = <({CurbTerm term, String hours, bool isWeekly})>[];
    for (final MapEntry(key: use, value: week) in _uses.entries) {
      final merged = [for (final spans in week) _merged(spans)];
      final isWeekly = use.rank.isEmpty && use.season.isEmpty;
      if (isWeekly) {
        final minutes = _minutes(merged.take(holidays));
        total += minutes;
        if (minutes > widest) {
          widest = minutes;
          usual = use.term;
        }
        for (final (day, spans) in merged.take(holidays).indexed) {
          everyWeek[day].addAll(spans);
        }
      }
      uses.add((
        term: use.term,
        hours: [
          if (use.season.isNotEmpty) use.season,
          _written(merged, use.rank),
        ].join(' '),
        isWeekly: isWeekly,
      ));
    }
    uses.sort(
      (a, b) => switch (_strictness(a.term).compareTo(_strictness(b.term))) {
        0 => '${a.term} ${a.hours}'.compareTo('${b.term} ${b.hours}'),
        final order => order,
      },
    );
    const whole = 7 * _dayMinutes;
    CurbTerm? base;
    if (_minutes(everyWeek.map(_merged)) == whole) {
      final mildest = uses.firstWhere((use) => use.isWeekly).term;
      if (CurbRules.isBan(mildest.restriction)) return [mildest];
      // Sans chevauchement, la règle la plus longue s'écrit le plus
      // court ; sinon, seule la plus douce s'efface devant toutes les autres.
      final isUsual =
          total == whole &&
          uses.every(
            (use) =>
                use.isWeekly || _strictness(use.term) >= _strictness(usual!),
          );
      base = isUsual ? usual : mildest;
    }
    return [
      ?base,
      for (final (:term, :hours, :isWeekly) in uses)
        if (base == null ||
            (isWeekly ? term != base : _strictness(term) >= _strictness(base)))
          term.during(hours),
      for (final MapEntry(key: term, value: texts) in _unread.entries)
        for (final text in texts) term.during(text),
    ];
  }

  static int _minutes(Iterable<List<(int, int)>> week) => [
    for (final spans in week)
      for (final (from, to) in spans) to - from,
  ].fold(0, (sum, length) => sum + length);

  /// Gratuit, payant, réservé, interdit ; à égalité, le séjour le plus court
  /// est le plus strict.
  static int _strictness(CurbTerm term) {
    final rule = switch (term.restriction) {
      'none' => term.fee == 'no' ? 0 : 1,
      final restriction => CurbRules.isBan(restriction) ? 3 : 2,
    };
    final stay = CurbRules.maxStayMinutes(term.stay) ?? 100000;
    return rule * 1000000 - (stay > 100000 ? 100000 : stay);
  }

  /// Périodes d'un jour, dans l'ordre, celles qui se touchent réunies.
  static List<(int, int)> _merged(List<(int, int)> spans) {
    final result = <(int, int)>[];
    for (final (from, to) in [...spans]..sort((a, b) => a.$1.compareTo(b.$1))) {
      if (result.isNotEmpty && from <= result.last.$2) {
        final (start, end) = result.removeLast();
        result.add((start, to > end ? to : end));
      } else {
        result.add((from, to));
      }
    }
    return result;
  }

  static String _written(List<List<(int, int)>> week, String rank) {
    final days = <String, List<String>>{};
    for (final (day, spans) in week.indexed) {
      if (spans.isEmpty) continue;
      final hours = [
        for (final (from, to) in spans) '${_clock(from)}-${_clock(to)}',
      ].join(',');
      days.putIfAbsent(hours, () => []).add('${_names[day]}$rank');
    }
    return [
      for (final MapEntry(key: hours, value: names) in days.entries)
        '${names.join(',')} $hours',
    ].join(', ');
  }

  static String _clock(int minutes) =>
      '${'${minutes ~/ 60}'.padLeft(2, '0')}:'
      '${'${minutes % 60}'.padLeft(2, '0')}';

  /// « mon,wed,thu » → 0, 2, 3 ; null si un jour n'est pas reconnu.
  static Set<int>? daysIn(String? english) {
    final days = <int>{};
    for (final name in (english ?? '').toLowerCase().split(RegExp('[, ]+'))) {
      final day = name.length < 3 ? -1 : _english.indexOf(name.substring(0, 3));
      if (day < 0) return null;
      days.add(day);
    }
    return days;
  }

  /// Vrai si [weeks] est absent ou se lit « 1,3 ».
  static bool areWeeks(String? weeks) =>
      weeks == null || RegExp(r'^[1-5](,[1-5])*$').hasMatch(weeks);

  /// « 09:30 » → 570 ; null si ce n'est pas une heure. Les villes écrivent
  /// « 23:59 » pour minuit.
  static int? minutesOf(String? clock) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(clock?.trim() ?? '');
    if (match == null) return null;
    final hour = int.parse(match[1]!);
    final minute = int.parse(match[2]!);
    if (hour > 24 || minute > 59) return null;
    return hour == 23 && minute == 59 ? _dayMinutes : hour * 60 + minute;
  }
}
