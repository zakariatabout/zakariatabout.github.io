import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../models/street_source.dart';
import '../curb_rules.dart';
import 'city_feed.dart';
import 'curb_week.dart';
import 'geo_box.dart';

/// Parcmètres de Brisbane : heures payantes, prix du jour et du soir, durée
/// maximale, nombre de places, et ce que la rue devient aux heures de pointe
/// (« CLEARWAY 7AM-9AM,4PM-7PM MON-FRI TOWAWAY »).
///
/// La ville publie aussi une occupation, heure par heure : c'est une prévision
/// calculée d'avance, pas un relevé. L'app ne la montre pas.
class Brisbane extends CityFeed {
  const Brisbane();

  static const _host = 'data.brisbane.qld.gov.au';

  @override
  StreetSource get source => const StreetSource(
    id: 'bne',
    city: 'Brisbane',
    publisher: 'Brisbane City Council',
    url:
        'https://data.brisbane.qld.gov.au/explore/dataset/'
        'brisbane-parking-meters/',
    license: 'CC BY 4.0',
    notice: '© Brisbane City Council 2026',
    gaps: {StreetSourceGap.bans, StreetSourceGap.holidays},
  );

  @override
  GeoBox get area =>
      const GeoBox(south: -27.67, west: 152.78, north: -27.24, east: 153.32);

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async {
    final [west, south, east, north] = window.bounds.split(',');
    return curbsOf(
      await reader.opendatasoft(
        _host,
        'brisbane-parking-meters',
        select:
            'meter_no,street,max_stay_hrs,restrictions,operational_day,'
            'operational_time,tar_rate_weekday,tar_rate_ah_we,tar_zone,'
            'max_cap_chg,loc_desc,veh_bays_int,geo_point_2d',
        // Sans place de voiture, le parcmètre est celui des motos.
        where:
            'in_bbox(geo_point_2d,$south,$west,$north,$east) '
            'and veh_bays_int>0',
      ),
    );
  }

  static List<CityCurb> curbsOf(List<Json> rows) {
    final meters = <String, CityCurb>{};
    for (final row in rows) {
      if (_curb(row) case final curb?) meters[curb.id] = curb;
    }
    return meters.values.toList();
  }

  static CityCurb? _curb(Json row) {
    final id = textOf(row['meter_no']);
    if (id == null) return null;
    if (row['geo_point_2d'] case {'lat': final num y, 'lon': final num x}) {
      final week = CurbWeek();
      final other = [
        ..._addPaidHours(week, row),
        ..._addRestrictions(week, textOf(row['restrictions'])),
      ].firstOrNull;
      return CityCurb.of(
        week.terms,
        otherwise: other ?? const CurbTerm.free(),
        isPriceOnly: true,
        rawRules: week.unread,
        id: id,
        points: [LatLng(y.toDouble(), x.toDouble())],
        streetName: textOf(row['street']),
        stretch: textOf(row['loc_desc']),
        capacity: numberOf(row['veh_bays_int'])?.round(),
        isCounted: true,
      );
    }
    return null;
  }

  /// Ajoute les heures payantes, et rend ce qui vaut le reste du temps si
  /// elles ne se lisent pas.
  static Iterable<CurbTerm> _addPaidHours(CurbWeek week, Json row) sync* {
    // « 4P-12P » : la durée la plus courte.
    final stay = switch (RegExp(
      r'^\d+',
    ).stringMatch(textOf(row['max_stay_hrs']) ?? '')) {
      final hours? when hours != '0' => '$hours hours',
      _ => null,
    };
    // « Zone 1, 15 min free » ; « 18.25/14.25 » : le jour, puis l'autre tarif.
    final free = RegExp(
      r'(\d+) min free$',
    ).firstMatch(textOf(row['tar_zone']) ?? '')?[1];
    final [day, ...others] = (textOf(row['max_cap_chg']) ?? '').split('/');
    CurbTerm paid(Object? rate, {String? most}) {
      final amount = numberOf(rate) ?? 0;
      final cap = double.tryParse(most ?? '');
      return CurbTerm.paid(
        price: amount > 0
            ? [
                hourly(r'A$', amount),
                if (free != null) '$free minutes free',
                if (cap != null) 'max A\$${cap.toStringAsFixed(2)}',
              ].join('; ')
            : null,
        stay: stay,
      );
    }

    final text = textOf(row['operational_time']) ?? '';
    final open = _daysOf(textOf(row['operational_day']));
    // Sans heures écrites, rien ne dit que la rue est payante toute la journée.
    final uses = text.contains(RegExp(r'\d'))
        ? _read('PAID $text', open ?? const [])
        : null;
    if (uses == null ||
        uses.isEmpty ||
        uses.any((use) => use.days.isEmpty || !open!.containsAll(use.days))) {
      week.addUnread(
        const CurbTerm.forbidden(),
        '${row['operational_day']} $text',
      );
      yield paid(null);
      return;
    }
    for (final use in uses) {
      for (final weekday in use.days) {
        // « Weekday hours between 7am-7pm » ; après, et le week-end, l'autre.
        final evening = weekday > 4 ? use.from : math.max(use.from, _evening);
        if (use.from < evening) {
          week.add(
            paid(row['tar_rate_weekday'], most: day),
            days: [weekday],
            from: use.from,
            to: math.min(use.to, evening),
          );
        }
        if (evening < use.to) {
          week.add(
            paid(row['tar_rate_ah_we'], most: others.firstOrNull),
            days: [weekday],
            from: evening,
            to: use.to,
          );
        }
      }
    }
  }

  static const _evening = 19 * 60;

  /// Ajoute les restrictions, et rend celle qui vaut « ALL OTHER TIMES ».
  static Iterable<CurbTerm> _addRestrictions(
    CurbWeek week,
    String? text,
  ) sync* {
    if (text == null || text == 'NONE' || text == 'NIL') return;
    final uses = _read(text, const {0, 1, 2, 3, 4, 5, 6});
    if (uses == null || uses.isEmpty) {
      week.addUnread(const CurbTerm.forbidden(), text);
      return;
    }
    for (final use in uses) {
      final term = switch (use.name) {
        'BUS ZONE' => const CurbTerm.reserved('bus_stop'),
        'LOADING ZONE' => const CurbTerm.reserved('loading_only'),
        'PASSENGER LOADING ZONE' => const CurbTerm.reserved(
          'passenger_loading',
        ),
        'TAXI' || 'TAXI ZONE' => const CurbTerm.reserved('taxi'),
        _ => const CurbTerm.forbidden(),
      };
      if (use.to == 0) {
        yield term;
      } else {
        week.add(term, days: use.days, from: use.from, to: use.to);
      }
    }
  }

  static const _day = 24 * 60;
  static const _names = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

  static Set<int>? _daysOf(String? text) => switch (text) {
    '7 DAYS' => {0, 1, 2, 3, 4, 5, 6},
    'MON-FRI' => {0, 1, 2, 3, 4},
    'MON-SAT' => {0, 1, 2, 3, 4, 5},
    'SAT-SUN' => {5, 6},
    _ => null,
  };

  /// Abréviations des parcmètres, dans l'ordre où les écrire en clair.
  static final _short = {
    RegExp(r'\s+'): ' ',
    RegExp('12 ?NOON'): '12PM',
    RegExp(' (?=[AP]M\\b)'): '',
    RegExp(r"\b(TOWAWAY|T'AWAY)\b"): '',
    RegExp(r'\bC/W(AY)?\b'): 'CLEARWAY',
    RegExp(r'\bN/S\b'): 'NO STOPPING',
    RegExp(r'\b(LZ|LOAD ZONE)\b'): 'LOADING ZONE',
    RegExp(r'\bBZ\b'): 'BUS ZONE',
    RegExp(r'\bAOT\b'): 'ALL OTHER TIMES',
    RegExp(r'\bM-F(RI)?\b'): 'MON-FRI',
    RegExp(r'\bS[-&]S\b'): 'SAT-SUN',
    RegExp(r'^\dMIN '): '',
  };

  static final _token = RegExp(
    r'(?<use>PAID|CLEARWAY|NO STOPPING|BUS ZONE|(PASSENGER )?LOADING ZONE|'
    r'TAXI( ZONE)?)\b'
    r'|(?<others>ALL OTHER TIMES)\b'
    '|(?<day>${_names.join('|')})(?:(?<link>[-,])(?<last>${_names.join('|')}))?'
    r'\b'
    r'|(?<from>\d{1,2})(?::(?<fromMinute>\d\d))?(?<fromHalf>AM|PM)?'
    r'-(?<to>\d{1,2})(?::(?<toMinute>\d\d))?(?<toHalf>AM|PM)\b',
  );

  /// Lit « C/WAY 7-9AM & 4-7PM, LZ 9AM-4PM MON-FRI » : un usage, ses heures,
  /// ses jours. Les jours valent pour toutes les heures qui les précèdent et
  /// n'en ont pas ; sans aucun jour, [everyDay]. `to` nul : le reste du temps.
  /// Rend null si un mot reste sans lecture.
  static List<({String name, Set<int> days, int from, int to})>? _read(
    String raw,
    Iterable<int> everyDay,
  ) {
    var text = raw.toUpperCase();
    for (final MapEntry(key: short, value: plain) in _short.entries) {
      text = text.replaceAll(short, plain);
    }
    if (text.replaceAll(_token, '').contains(RegExp('[A-Z0-9]'))) return null;
    final groups = <_Group>[];
    for (final match in _token.allMatches(text)) {
      if (match.namedGroup('use') case final name?) {
        final last = groups.lastOrNull;
        last != null && (last.names.isEmpty || last.isBare)
            ? last.names.add(name)
            : groups.add(_Group([name]));
        continue;
      }
      if (groups.isEmpty) groups.add(_Group([]));
      if (match.namedGroup('day') case final day?) {
        final first = _names.indexOf(day);
        final last = _names.indexOf(match.namedGroup('last') ?? day);
        if (last < first) return null;
        final days = match.namedGroup('link') == ','
            ? {first, last}
            : {for (var i = first; i <= last; i++) i};
        groups.last.days.addAll(days);
        for (final group in groups) {
          if (group.days.isEmpty) group.days.addAll(days);
        }
        continue;
      }
      if (groups.last.days.isNotEmpty) groups.add(_Group(groups.last.names));
      if (match.namedGroup('others') != null) {
        groups.last.spans.add((0, 0));
        // Ce qui suit ne lui donnera pas de jours.
        groups.last.days.addAll(everyDay);
        continue;
      }
      final to = _clock(match, 'to', match.namedGroup('toHalf')!);
      final from = _clock(
        match,
        'from',
        // « 7-10PM » : 19 h.
        match.namedGroup('fromHalf') ?? match.namedGroup('toHalf')!,
      );
      final end = to == 0 ? _day : to;
      if (from == null || end == null || end <= from) return null;
      groups.last.spans.add((from, end));
    }
    return [
      for (final group in groups)
        for (final name in group.names)
          for (final (from, to)
              in group.spans.isEmpty ? const [(0, _day)] : group.spans)
            (
              name: name,
              days: group.days.isEmpty ? everyDay.toSet() : group.days,
              from: from,
              to: to,
            ),
    ];
  }

  static int? _clock(RegExpMatch match, String group, String half) {
    final hour = int.parse(match.namedGroup(group)!);
    final minute = int.parse(match.namedGroup('${group}Minute') ?? '0');
    if (hour < 1 || hour > 12 || minute > 59) return null;
    return hour % 12 * 60 + minute + (half == 'PM' ? 12 * 60 : 0);
  }
}

/// Des usages, et quand ils valent.
class _Group {
  _Group(this.names);

  final List<String> names;
  final spans = <(int, int)>[];
  final days = <int>{};

  /// Un usage nommé juste avant un autre partage ses heures : « C/WAY & N/S
  /// 7AM-7PM ».
  bool get isBare => spans.isEmpty && days.isEmpty;
}
