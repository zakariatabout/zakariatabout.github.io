import 'package:latlong2/latlong.dart';

import '../../models/parking_spot.dart';
import '../../models/street_source.dart';
import '../curb_rules.dart';
import 'city_feed.dart';
import 'curb_week.dart';
import 'geo_box.dart';

/// Parcmètres de Vancouver : tarif, durée, livraisons, heures de pointe.
class Vancouver extends CityFeed {
  const Vancouver();

  @override
  StreetSource get source => const StreetSource(
    id: 'vancouver',
    city: 'Vancouver',
    publisher: 'City of Vancouver',
    url: 'https://opendata.vancouver.ca/explore/dataset/parking-meters/',
    license: 'Open Government Licence – Vancouver',
    notice:
        'Contains information licensed under the Open Government Licence – '
        'Vancouver.',
    gaps: {
      StreetSourceGap.cleaning,
      StreetSourceGap.bans,
      StreetSourceGap.holidays,
    },
  );

  @override
  GeoBox get area => const GeoBox(
    south: 49.190,
    west: -123.270,
    north: 49.320,
    east: -123.020,
  );

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async {
    final [west, south, east, north] = window.bounds.split(',');
    return curbsOf(
      await reader.opendatasoft(
        'opendata.vancouver.ca',
        'parking-meters',
        select: [
          ...['meter_id', 'vehicle_type', 'geo_point_2d'],
          for (final hours in _paid.keys) ...[
            'rate_$hours',
            'time_limit_$hours',
            'time_limit_weekend_$hours',
          ],
          ...['am_rush_hours', 'pm_rush_hours'],
          for (final number in const [1, 2])
            for (final part in const ['days', 'time', 'zone'])
              'prohibition_${number}_$part',
          ...['time_limit_override', 'prohibition_override'],
        ].join(','),
        // Un parcmètre hors service ou retiré ne dit plus la règle.
        where:
            'service_status="In Service" and '
            'in_bbox(geo_point_2d,$south,$west,$north,$east)',
      ),
    );
  }

  /// Les parcmètres tournent tous les jours, en deux tranches.
  static const _paid = {
    '9am_6pm': (from: 9 * 60, to: 18 * 60),
    '6pm_10pm': (from: 18 * 60, to: 22 * 60),
  };

  static const _everyDay = {0, 1, 2, 3, 4, 5, 6};
  static const _weekend = {5, 6};

  static List<CityCurb> curbsOf(List<Json> rows) => [
    for (final row in rows) ?_curb(row),
  ];

  static CityCurb? _curb(Json row) {
    final id = textOf(row['meter_id']);
    final point = switch (row['geo_point_2d']) {
      {'lon': final num lon, 'lat': final num lat} => linesOf({
        'type': 'Point',
        'coordinates': [lon, lat],
      }),
      _ => const <List<LatLng>>[],
    };
    if (id == null || point.isEmpty) return null;
    final users = textOf(row['vehicle_type']);
    final week = CurbWeek();
    for (final MapEntry(key: hours, value: (:from, :to)) in _paid.entries) {
      final rate = double.tryParse(
        textOf(row['rate_$hours'])?.replaceFirst(r'$', '') ?? '',
      );
      for (final (days, column) in [
        (_everyDay.difference(_weekend), 'time_limit_$hours'),
        (_weekend, 'time_limit_weekend_$hours'),
      ]) {
        final limit = textOf(row[column]);
        final isMeasured = CurbRules.maxStayMinutes(limit) != null;
        // Une durée que la ville ne donne pas n'est pas une durée sans limite.
        if (!isMeasured && limit != 'No Time Limit') {
          week.addUnread(const CurbTerm.forbidden(), '$column: $limit');
        }
        week.add(
          CurbTerm.paid(
            price: rate == null || rate == 0 ? null : hourly(r'$', rate),
            stay: isMeasured ? limit : null,
          ),
          days: days,
          from: from,
          to: to,
        );
      }
    }
    // La ville ne dit pas quels jours : l'app les interdit tous.
    for (final part in const ['am', 'pm']) {
      _addBan(
        week,
        const CurbTerm.forbidden(),
        days: '7 Days a Week',
        time: textOf(row['${part}_rush_hours']),
      );
    }
    for (final number in const [1, 2]) {
      final zone = textOf(row['prohibition_${number}_zone']);
      final time = textOf(row['prohibition_${number}_time']);
      if (zone == null && time == null) continue;
      _addBan(
        week,
        _zones[zone] ?? const CurbTerm.reserved('other'),
        days: textOf(row['prohibition_${number}_days']),
        time: time,
        zone: zone,
      );
    }
    // Une dérogation que la ville signale sans la décrire.
    for (final column in const [
      'time_limit_override',
      'prohibition_override',
    ]) {
      if (textOf(row[column]) == 'Yes') {
        week.addUnread(const CurbTerm.forbidden(), '$column: Yes');
      }
    }
    final isElectric = users == 'Electric Vehicle';
    return CityCurb.of(
      isElectric ? const [] : week.terms,
      id: id,
      points: point.first,
      otherwise: isElectric
          ? const CurbTerm.reserved('charging_only')
          : const CurbTerm.free(),
      isPriceOnly: true,
      regime: switch (users) {
        'Motorcycle' => ParkingRegime.moto,
        'Accessibility' => ParkingRegime.handicap,
        _ => null,
      },
      rawRules: isElectric ? const [] : week.unread,
    );
  }

  static const _zones = {
    'CVLZ': CurbTerm.reserved('loading_only'),
    'LOADING ZONE': CurbTerm.reserved('loading_only'),
    'PASSENGER ZONE': CurbTerm.reserved('passenger_loading'),
    'TAXI ZONE': CurbTerm.reserved('taxi'),
    'TOUR BUS ZONE': CurbTerm.reserved('bus_stop'),
    'PERMIT PARKING ONLY': CurbTerm.reserved('permit'),
    'NO STOPPING': CurbTerm.forbidden(),
  };

  static void _addBan(
    CurbWeek week,
    CurbTerm term, {
    required String? days,
    required String? time,
    String? zone,
  }) {
    if (time == null && zone == null) return;
    final on = days == '7 Days a Week' ? _everyDay : _daysIn(days);
    final hours = _hoursIn(time);
    if (on == null || hours == null) {
      week.addUnread(term, [?zone, ?days, ?time].join(' · '));
      return;
    }
    week.add(term, days: on, from: hours.from, to: hours.to);
  }

  /// « Mon-Sat », « Wednesdays ».
  static Set<int>? _daysIn(String? text) {
    final ends = [
      for (final name in (text ?? '').split('-')) CurbWeek.daysIn(name)?.single,
    ];
    return switch (ends) {
      [final day?] => {day},
      [final first?, final last?] when first < last => {
        for (var day = first; day <= last; day++) day,
      },
      _ => null,
    };
  }

  static final _clock = RegExp(r'^(\d{1,2}):(\d{2})([ap])m$');

  /// « 7:00am to Noon », « 6:00pm to 2:00am » (le lendemain), « Anytime ».
  static ({int from, int to})? _hoursIn(String? text) {
    if (text == 'Anytime') return (from: 0, to: 24 * 60);
    int? minutes(String clock) => switch (clock) {
      'Noon' => 12 * 60,
      'Midnight' => 0,
      _ => switch (_clock.firstMatch(clock)) {
        final match? =>
          int.parse(match[1]!) % 12 * 60 +
              int.parse(match[2]!) +
              (match[3] == 'p' ? 12 * 60 : 0),
        null => null,
      },
    };
    return switch ((text ?? '').split(' to ').map(minutes).toList()) {
      [final from?, final to?] when from != to => (from: from, to: to),
      _ => null,
    };
  }
}
