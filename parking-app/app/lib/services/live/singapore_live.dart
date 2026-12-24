import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../models/city_insights.dart';
import '../cities/city_feed.dart';
import '../cities/geo_box.dart';
import '../network_client.dart';
import 'live_feed.dart';

/// Les 2 000 parkings publics du HDB, l'office du logement de Singapour.
///
/// Le service ne sait pas chercher autour d'un point : les compteurs de toute
/// l'île se lisent d'un coup, les fiches une fois par jour.
class SingaporeGarages extends LiveFeed {
  const SingaporeGarages()
    : super(
        source: const LiveSource(
          id: 'singapore',
          place: 'Singapore',
          provider: 'HDB, data.gov.sg',
          license: 'Open Data Licence',
          url: 'https://data.gov.sg/open-data-licence',
          notice:
              'Contains information from HDB Carpark Information and Carpark '
              'Availability, accessed live from data.gov.sg, which is made '
              'available under the terms of the Singapore Open Data Licence '
              'version 1.0.',
        ),
        area: const GeoBox(
          south: 1.20,
          north: 1.48,
          west: 103.60,
          east: 104.05,
        ),
      );

  static final _counters = Uri.https(
    'api.data.gov.sg',
    '/v1/transport/carpark-availability',
  );

  static final _cards =
      Uri.https('data.gov.sg', '/api/action/datastore_search', {
        'resource_id': 'd_23f946fa557947f93a8043bbef41dd09',
        'fields':
            'car_park_no,address,x_coord,y_coord,car_park_type,'
            'short_term_parking,gantry_height',
        'limit': '5000',
      });

  @override
  Future<LiveParkings> fetch(LiveReader reader, LatLng center) async {
    final [counters, cards] = await Future.wait([
      reader.json(_counters),
      reader.lasting(_cards),
    ]);
    final rows = switch (cards) {
      {'result': final Json result} => LiveReader.listIn(
        result,
        'records',
        _cards,
      ),
      _ => throw NetworkPayloadException('Fiches attendues', uri: _cards),
    };
    final near = <Json, LatLng>{
      for (final row in rows)
        if (positionOf(row['x_coord'], row['y_coord']) case final position?)
          if (const Distance()(center, position) <= LiveReader.radiusMeters)
            row: position,
    };
    final counts = _carsByGarage(counters);
    return LiveParkings(
      garages: [
        for (final MapEntry(key: row, value: position) in near.entries)
          ?_garage(row, position, counts[row['car_park_no']]),
      ],
      attributions: [source.credit],
    );
  }

  /// « … MSCP » (multi-storey car park) : le genre du parking, dit à part.
  static final _facility = RegExp(
    r'\s+(?:MSCP|(?:(?:MULTI-STOREY|BASEMENT|SURFACE) )?CAR ?PARK)$',
  );

  /// Compteur des voitures (`C`), le plus récent quand un parking a deux
  /// lignes ; motos et camions sont comptés à part.
  static Map<String, ({DateTime asOf, int free, int? total})> _carsByGarage(
    Object? data,
  ) {
    final lists = switch (data) {
      {'items': [{'carpark_data': final Object? rows}, ...]} => rows,
      _ => null,
    };
    final counts = <String, ({DateTime asOf, int free, int? total})>{};
    for (final row in CityReader.rows(lists, _counters)) {
      final number = textOf(row['carpark_number']);
      final asOf = wallTimeOf(row['update_datetime'], 'Asia/Singapore');
      final lots = row['carpark_info'];
      if (number == null || asOf == null || lots is! List) continue;
      for (final lot in lots) {
        if (lot is! Json || lot['lot_type'] != 'C') continue;
        final free = countOf(lot['lots_available']);
        final known = counts[number];
        if (free == null || (known != null && known.asOf.isAfter(asOf))) {
          continue;
        }
        counts[number] = (
          asOf: asOf,
          free: free,
          total: capacityOf(lot['total_lots']),
        );
      }
    }
    return counts;
  }

  ParkingGarage? _garage(
    Json row,
    LatLng position,
    ({DateTime asOf, int free, int? total})? count,
  ) {
    final address = textOf(row['address']);
    if (address == null) return null;
    final visitors = textOf(row['short_term_parking']) ?? '';
    final type = textOf(row['car_park_type']) ?? '';
    return ParkingGarage(
      id: 'singapore:${row['car_park_no']}',
      name: calmName(address.replaceFirst(_facility, '')),
      position: position,
      // « NO » : abonnés seulement.
      isPublic: visitors != 'NO',
      isSubscribersOnly: visitors == 'NO',
      totalSpaces: count?.total,
      heightLimitCm: heightOf(row['gantry_height']),
      hoursLabel: _hours(visitors),
      operatorName: 'HDB',
      hasFee: true,
      source: GarageSource.liveFeed,
      kind: switch (type) {
        _ when type.contains('BASEMENT') => GarageKind.underground,
        _ when type.contains('MULTI-STOREY') => GarageKind.multiStorey,
        _ when type.contains('SURFACE') => GarageKind.surface,
        _ => null,
      },
      live: count == null
          ? null
          : occupancyOf(
              source,
              count.asOf,
              free: count.free,
              total: count.total,
            ),
    );
  }

  /// « 7AM-10.30PM » → `Mo-Su 07:00-22:30`, « WHOLE DAY » → `24/7`.
  static String? _hours(String visitors) {
    if (visitors == 'WHOLE DAY') return '24/7';
    final match = RegExp(
      r'^(\d+)(?:\.(\d+))?([AP])M-(\d+)(?:\.(\d+))?([AP])M$',
    ).firstMatch(visitors);
    if (match == null) return null;
    String time(int group) {
      final hour =
          int.parse(match[group]!) % 12 + (match[group + 2] == 'P' ? 12 : 0);
      return '${'$hour'.padLeft(2, '0')}:${match[group + 1] ?? '00'}';
    }

    return 'Mo-Su ${time(1)}-${time(4)}';
  }

  /// Point de la grille SVY21 (EPSG:3414), Mercator transverse de Singapour.
  static LatLng? positionOf(Object? easting, Object? northing) {
    final (x, y) = (numberOf(easting), numberOf(northing));
    if (x == null || y == null || x <= 0 || y <= 0) return null;
    const semiMajor = 6378137.0;
    const flattening = 1 / 298.257223563;
    const e2 = flattening * (2 - flattening);
    const radians = math.pi / 180;
    const originLatitude = (1 + 22 / 60) * radians;
    const originLongitude = (103 + 50 / 60) * radians;
    double arc(double latitude) =>
        semiMajor *
        ((1 - e2 / 4 - 3 * e2 * e2 / 64) * latitude -
            (3 * e2 / 8 + 3 * e2 * e2 / 32) * math.sin(2 * latitude) +
            15 * e2 * e2 / 256 * math.sin(4 * latitude));
    final target = arc(originLatitude) + y - 38744.572;
    var foot = target / semiMajor;
    for (var i = 0; i < 4; i++) {
      foot += (target - arc(foot)) / semiMajor;
    }
    final sine = math.sin(foot);
    final prime = semiMajor / math.sqrt(1 - e2 * sine * sine);
    final meridian = semiMajor * (1 - e2) / math.pow(1 - e2 * sine * sine, 1.5);
    final d = (x - 28001.642) / prime;
    final tangent = math.tan(foot);
    final latitude = foot - prime * tangent / meridian * d * d / 2;
    final longitude =
        originLongitude +
        (d - (1 + 2 * tangent * tangent) * d * d * d / 6) / math.cos(foot);
    return LatLng(latitude / radians, longitude / radians);
  }
}
