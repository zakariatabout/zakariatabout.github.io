import 'package:latlong2/latlong.dart';

import '../../models/city_insights.dart';
import '../cities/city_feed.dart';
import '../cities/geo_box.dart';
import 'live_feed.dart';

/// Parkings de Hong Kong : une demande pour les fiches, une pour les places.
class HongKongGarages extends LiveFeed {
  const HongKongGarages()
    : super(
        source: const LiveSource(
          id: 'hk',
          place: 'Hong Kong',
          provider: 'Transport Department',
          license: 'DATA.GOV.HK Terms of Use',
          url: 'https://data.gov.hk/en/terms-and-conditions',
          notice:
              'Data source: Transport Department, Government of the Hong Kong '
              'Special Administrative Region, via DATA.GOV.HK. The Government '
              'and the relevant organisations own the intellectual property '
              'rights in the data.',
        ),
        area: const GeoBox(
          south: 22.13,
          north: 22.58,
          west: 113.82,
          east: 114.45,
        ),
      );

  @override
  Future<LiveParkings> fetch(LiveReader reader, LatLng center) async {
    const latitudeSpan = LiveReader.radiusMeters / 111320;
    const longitudeSpan = latitudeSpan / 0.927; // cos(22°)
    Uri uri(String data) =>
        Uri.https('api.data.gov.hk', '/v1/carpark-info-vacancy', {
          'data': data,
          'vehicleTypes': 'privateCar',
          'lang': 'en_US',
          'extent': [
            center.longitude - longitudeSpan,
            center.latitude - latitudeSpan,
            center.longitude + longitudeSpan,
            center.latitude + latitudeSpan,
          ].map((value) => value.toStringAsFixed(4)).join(','),
        });
    final infoUri = uri('info');
    final vacancyUri = uri('vacancy');
    final [info, vacancy] = await Future.wait([
      reader.json(infoUri),
      reader.json(vacancyUri),
    ]);
    final live = {
      for (final row in LiveReader.listIn(vacancy, 'results', vacancyUri))
        row['park_Id']: _live(row['privateCar']),
    };
    return LiveParkings(
      garages: [
        for (final row in LiveReader.listIn(info, 'results', infoUri))
          ?_garage(row, live[row['park_Id']]),
      ],
      attributions: [source.credit],
    );
  }

  ParkingGarage? _garage(Json row, LiveOccupancy? live) {
    final name = textOf(row['name']);
    final position = pointOf(row['latitude'], row['longitude']);
    if (name == null || position == null) return null;
    final isClosed = row['opening_status'] == 'CLOSED';
    return ParkingGarage(
      id: 'hk:${row['park_Id']}',
      name: name,
      position: position,
      address: textOf(row['displayAddress']),
      isPublic: true,
      phone: textOf(row['contactNo']),
      url: webPageOf(row['website']),
      source: GarageSource.liveFeed,
      live: live == null || !isClosed
          ? live
          : occupancyOf(source, live.asOf, isClosed: true),
    );
  }

  /// Type A : nombre exact ; B : seulement « il reste des places » ou non ;
  /// C : fermé. Une valeur négative veut dire « pas de donnée ».
  LiveOccupancy? _live(Object? raw) {
    if (raw is! List) return null;
    for (final item in raw) {
      if (item is! Map) continue;
      final asOf = wallTimeOf(item['lastupdate'], 'Asia/Hong_Kong');
      final vacancy = countOf(item['vacancy']);
      final type = item['vacancy_type'];
      if (asOf == null) continue;
      if (type == 'C') return occupancyOf(source, asOf, isClosed: true);
      if (vacancy == null || (type != 'A' && type != 'B')) continue;
      return LiveOccupancy(
        asOf: asOf,
        provider: source.provider,
        freeSpaces: type == 'A' ? vacancy : null,
        isFull: vacancy == 0,
      );
    }
    return null;
  }
}
