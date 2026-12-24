import 'package:latlong2/latlong.dart';

import '../../models/city_insights.dart';
import '../cities/city_feed.dart';
import '../cities/geo_box.dart';
import '../network_client.dart';
import 'dutch_garages.dart';
import 'live_feed.dart';

/// Pays-Bas : le registre national répond parking par parking, et seulement
/// aux applications.
class DutchLiveGarages extends LiveFeed {
  const DutchLiveGarages()
    : super(
        source: const LiveSource(
          id: 'nl',
          place: 'Nederland',
          provider: 'Open data parkeren',
          license: 'CC0',
          url: 'https://creativecommons.org/publicdomain/zero/1.0/',
        ),
        area: const GeoBox(south: 50.75, north: 53.56, west: 3.35, east: 7.23),
      );

  /// Un parking, une demande : les plus proches suffisent.
  static const int maxGarages = 12;

  /// Au-delà, le compteur se trompe : le plus grand parking du pays n'a pas la
  /// moitié de ces places.
  static const int _absurdCapacity = 10000;

  @override
  Future<LiveParkings> fetch(LiveReader reader, LatLng center) async {
    const distance = Distance();
    final near = [
      for (final garage in dutchGarages)
        (garage, distance(center, LatLng(garage.latitude, garage.longitude))),
    ]..retainWhere((item) => item.$2 <= LiveReader.radiusMeters);
    if (near.isEmpty) return LiveParkings.none;
    near.sort((a, b) => a.$2.compareTo(b.$2));
    final garages = await Future.wait([
      for (final (garage, _) in near.take(maxGarages))
        _read(reader, garage).catchError(
          (Object _) => _garage(garage, null),
          test: (error) => error is NetworkException,
        ),
    ]);
    return LiveParkings(garages: garages, attributions: [source.credit]);
  }

  Future<ParkingGarage> _read(LiveReader reader, DutchGarage garage) async {
    final answer = await reader.json(
      Uri.https('npropendata.rdw.nl', '/parkingdata/v2/dynamic/${garage.id}'),
    );
    return _garage(garage, switch (answer) {
      {
        'parkingFacilityDynamicInformation': {
          'facilityActualStatus': final Json status,
        },
      } =>
        status,
      _ => null,
    });
  }

  ParkingGarage _garage(DutchGarage garage, Json? status) {
    final capacity = capacityOf(status?['parkingCapacity']);
    final total = (capacity ?? 0) > _absurdCapacity ? null : capacity;
    final seconds = countOf(status?['lastUpdated']);
    final free = countOf(status?['vacantSpaces']);
    final isFull = status?['full'] == true;
    // « Complet » avec 266 places libres sur 289 : la source se contredit.
    final contradicts =
        isFull && free != null && total != null && free > total / 10;
    return ParkingGarage(
      id: 'nl:${garage.id}',
      name: garage.name,
      position: LatLng(garage.latitude, garage.longitude),
      isPublic: true,
      totalSpaces: total,
      heightLimitCm: garage.height,
      isParkAndRide: garage.name.startsWith('P+R'),
      source: GarageSource.liveFeed,
      // Sans capacité, « 0 place » veut dire « pas de compteur ».
      live: status == null || seconds == null || total == null || contradicts
          ? null
          : occupancyOf(
              source,
              DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true),
              free: free,
              total: total,
              isClosed: status['open'] == false,
              isFull: isFull,
            ),
    );
  }
}
