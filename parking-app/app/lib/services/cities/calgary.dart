import 'dart:math' as math;

import '../../models/parking_spot.dart';
import '../../models/street_source.dart';
import '../curb_rules.dart';
import 'city_feed.dart';
import 'curb_week.dart';
import 'geo_box.dart';

/// Une période de stationnement ; [isTimed] est faux si la ville en donne le
/// tarif sans dire quand elle finit.
typedef _Slot = ({
  Set<int> days,
  int from,
  int to,
  CurbTerm term,
  bool isTimed,
});

/// Zones de rue de Calgary : tarif, durée, livraisons, heures de pointe.
class Calgary extends CityFeed {
  const Calgary();

  @override
  StreetSource get source => const StreetSource(
    id: 'calgary',
    city: 'Calgary',
    publisher: 'City of Calgary',
    url: 'https://data.calgary.ca/d/45az-7kh9',
    license: 'Open Government Licence – City of Calgary',
    notice:
        'Contains information licensed under the Open Government Licence – '
        'City of Calgary.',
    gaps: {
      StreetSourceGap.cleaning,
      StreetSourceGap.bans,
      StreetSourceGap.holidays,
    },
  );

  /// Le centre et les rues commerçantes : la ville ne tarife pas ailleurs.
  @override
  GeoBox get area => const GeoBox(
    south: 51.000,
    west: -114.220,
    north: 51.095,
    east: -114.020,
  );

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async =>
      curbsOf(
        await reader.socrata(
          'data.calgary.ca',
          '45az-7kh9',
          select:
              'globalid_guid,address_desc,permit_zone,zone_type,stall_type,'
              'seg_cap,max_time,html_zone_rate,parking_restrict_time,the_geom',
          // Une zone inactive ou retirée ne dit plus la règle.
          where: "status='Active' AND intersects(the_geom,'${window.wkt}')",
        ),
      );

  static List<CityCurb> curbsOf(List<Json> rows) => [
    for (final row in rows) ..._curbs(row),
  ];

  static const _weekdays = {0, 1, 2, 3, 4};
  static const _weekend = {5, 6};
  static const _dayEnd = 24 * 60;

  /// Fin du stationnement payant en ville : 18 h.
  static const _closing = 18 * 60;

  static Iterable<CityCurb> _curbs(Json row) sync* {
    final id = textOf(row['globalid_guid']);
    if (id == null) return;
    final type = textOf(row['zone_type']);
    final isDisabled = type == 'Handicapped Zone';
    final isParking = isDisabled || type == 'Parking Zone';
    final html = isParking ? textOf(row['html_zone_rate']) : null;
    final week = CurbWeek();
    final (:slots, :opening, :unread) = _read(
      html,
      numberOf(row['max_time'])?.round(),
    );
    final bans = _bans(textOf(row['parking_restrict_time']), week);
    // Une durée que la ville ne donne pas n'est pas une durée sans limite.
    if (isParking && numberOf(row['max_time']) == null) {
      week.addUnread(const CurbTerm.forbidden(), 'max_time: null');
    }
    for (final (:days, :from, :to, :term, isTimed: _) in slots) {
      week.add(term, days: days, from: from, to: to);
    }
    for (final (:from, :to) in bans) {
      week.add(
        const CurbTerm.forbidden(),
        // La ville ne dit pas quels jours. Seul un tarif propre au samedi ou
        // au dimanche, à ces heures-là, prouve que l'interdiction n'y vaut pas.
        days: {
          ..._weekdays,
          for (final day in _weekend)
            if (!slots.any(
              (slot) =>
                  slot.isTimed &&
                  slot.days.difference(_weekend).isEmpty &&
                  slot.days.contains(day) &&
                  slot.from <= from &&
                  slot.to >= to,
            ))
              day,
        },
        from: from,
        to: to,
      );
    }
    final isRead = slots.any((slot) => slot.days.any(_weekdays.contains));
    if (isRead) _addSilences(week, slots, bans, opening);
    for (final (:title, :value) in unread) {
      // Les heures de cette interdiction-là sont dans leur propre colonne.
      if (title == 'No Parking at this time' && bans.isNotEmpty) continue;
      week.addUnread(const CurbTerm.forbidden(), '$title · $value');
    }
    final otherwise = !isParking
        ? _uses[type] ?? const CurbTerm.reserved('other')
        : html == null
        ? const CurbTerm.paid()
        : isRead
        ? const CurbTerm.free()
        : const CurbTerm.reserved('other');
    final lines = linesOf(row['the_geom']);
    for (final (index, points) in lines.indexed) {
      yield CityCurb.of(
        week.terms,
        id: index == 0 ? id : '$id-$index',
        points: points,
        otherwise: otherwise,
        isPriceOnly: true,
        regime: isDisabled ? ParkingRegime.handicap : null,
        // « 12 Av SW ,  Fr 1 St SW To 2 St SW ».
        streetName: textOf(row['address_desc'])?.split(',').first.trim(),
        // Les places sont celles des morceaux réunis.
        capacity: lines.length > 1 ? null : numberOf(row['seg_cap'])?.round(),
        layout: _layouts[row['stall_type']],
        zone: textOf(row['permit_zone']),
        rawRules: week.unread,
      );
    }
  }

  static const _uses = {
    'Loading Zone': CurbTerm.reserved('loading_only'),
    'Registered Loading Zone': CurbTerm.reserved('loading_only'),
    'Taxi Zone': CurbTerm.reserved('taxi'),
  };

  static const _layouts = {
    'Parallel': 'Longitudinal',
    'Angle': 'Epi',
    'Perpendicular': 'Bataille',
  };

  static const _days = {
    'Mon-Thu': {0, 1, 2, 3},
    'Mon-Fri': _weekdays,
    'Weekdays': _weekdays,
    'Mon-Sat': {..._weekdays, 5},
    'Fri': {4},
    'Saturday': {5},
    'Sun': {6},
    // Les jours fériés restent à lire sur place.
    'Sunday/Holidays': {6},
  };

  static final _section = RegExp(r'<b>(.*?)</b>((?:(?!<b>).)*)', dotAll: true);
  static final _title = RegExp(r'^([A-Z][A-Za-z/-]+):?(?: (.+))?$');
  static final _opening = RegExp(
    r'^Free parking to (\d{1,2}?)(\d\d)? ?AM\b',
    caseSensitive: false,
  );
  static final _hours = RegExp(
    r'^(\d{1,2}):(\d\d)(?: ([AP])M)? to (\d{1,2}):(\d\d)(?: ([AP])M)?$',
  );

  /// Le tarif affiché : des titres (« Mon-Fri 9:00 AM to 11:00 AM ») et leur
  /// valeur (« $1.75 per Hour »).
  static ({
    List<_Slot> slots,
    int opening,
    List<({String title, String value})> unread,
  })
  _read(String? html, int? limit) {
    String plain(String text) => text
        .replaceAll(RegExp(r'<[^>]*>|&nbsp;'), ' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
    final sections = [
      for (final match in _section.allMatches(html ?? ''))
        (title: plain(match[1]!), value: plain(match[2]!)),
    ];
    // « Free parking to 9 AM » ; sans cette phrase, la plus tôt de la ville.
    final opening =
        sections
            .map((section) => _opening.firstMatch(section.title))
            .nonNulls
            .map(
              (match) => int.parse(match[1]!) * 60 + int.parse(match[2] ?? '0'),
            )
            .firstOrNull ??
        6 * 60;
    final slots = <_Slot>[];
    final unread = <({String title, String value})>[];
    for (final section in sections) {
      final (:title, :value) = section;
      if (_opening.hasMatch(title)) continue;
      final match = _title.firstMatch(title);
      final days = _days[match?[1]];
      final hours = _hours.firstMatch(match?[2] ?? '');
      final from = hours == null ? null : _minutes(hours, 1);
      final to = hours == null ? null : _minutes(hours, 4);
      final term = _term(value, limit, until: to);
      if (days == null) {
        unread.add(section);
        continue;
      }
      final isAllDay = match?[2] == null && term == const CurbTerm.free();
      final isTimed = isAllDay || from != null && to != null && from < to;
      if (!isTimed || term == null) unread.add(section);
      slots.add((
        days: days,
        from: isAllDay ? 0 : from ?? opening,
        to: isTimed && !isAllDay ? to! : _dayEnd,
        term: term ?? const CurbTerm.reserved('other'),
        isTimed: isTimed,
      ));
    }
    return (slots: slots, opening: opening, unread: unread);
  }

  /// « 1:30 PM », « 18:00 ».
  static int _minutes(RegExpMatch match, int group) {
    final hour = int.parse(match[group]!);
    final minute = int.parse(match[group + 1]!);
    return switch (match[group + 2]) {
      null => hour * 60 + minute,
      final half => (hour % 12 + (half == 'P' ? 12 : 0)) * 60 + minute,
    };
  }

  static final _free = RegExp(
    r'^free(?: parking| \d+ ?(?:hours?|mins?)(?:, max:\d+ (?:hours?|min))?)?$',
    caseSensitive: false,
  );
  static final _price = RegExp(
    r'^\$?(\d+\.\d\d) per hour',
    caseSensitive: false,
  );
  static final _most = RegExp(r'max \$(\d+\.\d\d)$', caseSensitive: false);
  static final _stay = RegExp(
    r'(?:free|max\W*?) ?(\d+) ?(hour|min)',
    caseSensitive: false,
  );

  /// « $1.75 per Hour », « Free 2 Hours, max:3 Hours » ; null si la valeur dit
  /// autre chose. La durée est la plus courte de celles que la ville écrit.
  static CurbTerm? _term(String value, int? limit, {int? until}) {
    final stays = [
      for (final match in _stay.allMatches(value))
        int.parse(match[1]!) * (match[2]!.toLowerCase() == 'hour' ? 60 : 1),
    ];
    final shortest = [
      ...stays,
      ?limit,
    ].fold<int?>(null, (best, minutes) => math.min(best ?? minutes, minutes));
    final stay = shortest == null ? null : '$shortest minutes';
    if (_free.hasMatch(value) ||
        value == 'Free till 11am' && until == 11 * 60) {
      return CurbTerm.free(stay: stays.isEmpty ? null : stay);
    }
    if (!value.startsWith(RegExp(r'[$\d]'))) return null;
    final price = double.tryParse(_price.firstMatch(value)?[1] ?? '') ?? 0;
    // « $1.75 per hour:Max $13.75 »
    final most = _most.firstMatch(value)?[1];
    return CurbTerm.paid(
      // « $1.005 per Hour », « $0.50 per 1/2 hour » : payant, sans prix.
      price: price > 0
          ? [hourly(r'$', price), if (most != null) 'max \$$most'].join('; ')
          : null,
      stay: stay,
    );
  }

  static final _ban = RegExp(r'^(\d\d):(\d\d) ?- ?(\d\d):(\d\d)$');

  /// « 07:00 - 08:30 , 15:30 - 18:00 » ; ce qui ne se lit pas reste écrit.
  static List<({int from, int to})> _bans(String? text, CurbWeek week) {
    if (text == null || text.toLowerCase() == 'none') return const [];
    final bans = <({int from, int to})>[];
    for (final part in text.split(',')) {
      final match = _ban.firstMatch(part.trim());
      if (match == null) {
        week.addUnread(const CurbTerm.forbidden(), 'No parking · $text');
        continue;
      }
      final [fromHour, from, toHour, to] = [
        for (var group = 1; group <= 4; group++) int.parse(match[group]!),
      ];
      bans.add((from: fromHour * 60 + from, to: toHour * 60 + to));
    }
    return bans;
  }

  /// Les heures de semaine que la ville passe sous silence, entre l'ouverture
  /// et 18 h, ne sont pas gratuites pour autant.
  static void _addSilences(
    CurbWeek week,
    List<_Slot> slots,
    List<({int from, int to})> bans,
    int opening,
  ) {
    for (final day in _weekdays) {
      final busy = [
        for (final slot in slots)
          if (slot.days.contains(day)) (from: slot.from, to: slot.to),
        ...bans,
        (from: _closing, to: _closing),
      ]..sort((a, b) => a.from.compareTo(b.from));
      var reached = opening;
      for (final (:from, :to) in busy) {
        if (from > reached) {
          week.add(
            const CurbTerm.reserved('other'),
            days: {day},
            from: reached,
            to: from,
          );
        }
        reached = math.max(reached, to);
      }
    }
  }
}
