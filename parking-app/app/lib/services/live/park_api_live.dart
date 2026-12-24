import 'package:latlong2/latlong.dart';

import '../../models/city_insights.dart';
import '../cities/city_feed.dart';
import '../cities/geo_box.dart';
import 'live_feed.dart';

/// ParkAPI (MobiData BW) : les villes du Bade-Wurtemberg, et quelques voisines.
class ParkApiGarages extends LiveFeed {
  const ParkApiGarages()
    : super(
        source: const LiveSource(
          id: 'parkapi',
          place: 'Baden-Württemberg',
          provider: 'MobiData BW',
          license: 'ParkAPI',
          url: 'https://www.mobidata-bw.de/',
        ),
        area: const GeoBox(south: 47.53, north: 49.80, west: 7.51, east: 10.50),
      );

  @override
  bool get mayRepeat => true;

  /// Contributeurs qui demandent à être nommés, par identifiant de source
  /// (`/sources`, relevé du 22/12/2026).
  static const _contributors = {
    2: 'Stadt Freiburg',
    3: 'Stadt Heidelberg',
    12: 'Stadt Karlsruhe',
    27: 'Stadt Herrenberg',
    37: 'Stadt Konstanz',
    40: 'Verband Region Stuttgart',
    41: 'Verband Region Stuttgart',
    42: 'Verband Region Stuttgart',
    43: 'Verband Region Stuttgart',
    56: 'Stadt Freiburg',
  };

  static const _kinds = {
    'UNDERGROUND': GarageKind.underground,
    'CAR_PARK': GarageKind.multiStorey,
    'OFF_STREET_PARKING_GROUND': GarageKind.surface,
  };

  @override
  Future<LiveParkings> fetch(LiveReader reader, LatLng center) async {
    final uri = Uri.https(
      'api.mobidata-bw.de',
      '/park-api/api/public/v3/parking-sites',
      {
        'lat': '${center.latitude}',
        'lon': '${center.longitude}',
        'radius': '${LiveReader.radiusMeters}',
        'purpose': 'CAR',
        'limit': '200',
      },
    );
    final contributors = <String>{};
    final garages = <ParkingGarage>[];
    for (final row in LiveReader.listIn(await reader.json(uri), 'items', uri)) {
      final garage = _garage(row);
      if (garage == null) continue;
      garages.add(garage);
      if (_contributors[row['source_id']] case final name?) {
        contributors.add(name);
      }
    }
    return LiveParkings(
      garages: garages,
      attributions: [
        contributors.isEmpty
            ? source.provider
            : '${source.provider} (${contributors.join(', ')})',
      ],
    );
  }

  ParkingGarage? _garage(Json row) {
    final name = textOf(row['name']);
    final position = pointOf(row['lat'], row['lon']);
    final kind = _kinds[row['type']];
    if (name == null ||
        position == null ||
        kind == null ||
        row['purpose'] != 'CAR') {
      return null;
    }
    int? reserved(String type) {
      final restrictions = row['restrictions'];
      if (restrictions is! List) return null;
      for (final item in restrictions) {
        if (item is Map && item['type'] == type) {
          return countOf(item['capacity']);
        }
      }
      return null;
    }

    return ParkingGarage(
      id: 'parkapi:${row['id']}',
      name: name,
      position: position,
      address: textOf(row['address']),
      isPublic: true,
      totalSpaces: capacityOf(row['capacity']),
      pmrSpaces: reserved('DISABLED'),
      evSpaces: reserved('CHARGING'),
      heightLimitCm: heightOf(row['max_height']),
      hoursLabel: textOf(row['opening_hours']),
      operatorName: textOf(row['operator_name']),
      url: webPageOf(row['public_url']),
      isParkAndRide: const {
        'YES',
        'TRAIN',
        'BUS',
        'TRAM',
      }.contains(row['park_and_ride_type']),
      source: GarageSource.liveFeed,
      kind: kind,
      hasFee: switch (row['has_fee']) {
        final bool fee => fee,
        _ => null,
      },
      chargeLabel: textOf(row['fee_description']),
      live: row['has_realtime_data'] != true
          ? null
          : occupancyOf(
              source,
              DateTime.tryParse(textOf(row['realtime_data_updated_at']) ?? ''),
              free: countOf(row['realtime_free_capacity']),
              isClosed: row['realtime_opening_status'] == 'CLOSED',
            ),
    );
  }
}
