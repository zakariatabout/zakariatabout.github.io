import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/city_insights.dart';
import '../models/osm_area.dart';
import 'live_parking_service.dart';
import 'osm_area_service.dart';
import 'osm_garage_parser.dart';

/// Données de quartier partout hors de Paris : parkings et bornes
/// d'OpenStreetMap, complétés par les places libres en direct des villes qui
/// les publient.
///
/// Tolérant comme `ParisCityDataService` : [fetchInsights] n'échoue jamais et
/// liste les sources en panne.
class WorldCityDataService {
  WorldCityDataService({
    http.Client? client,
    OsmAreaService? osmArea,
    LiveParkingService? liveParking,
    DateTime Function()? clock,
    this.livePatience = const Duration(seconds: 6),
  }) : _osmArea = osmArea ?? OsmAreaService(client: client, clock: clock),
       _ownsOsmArea = osmArea == null,
       _live = liveParking ?? LiveParkingService(client: client, clock: clock),
       _ownsLive = liveParking == null,
       _clock = clock ?? DateTime.now;

  final OsmAreaService _osmArea;
  final bool _ownsOsmArea;
  final LiveParkingService _live;
  final bool _ownsLive;
  final DateTime Function() _clock;

  /// Temps laissé à la source en direct avant de rendre la fiche sans elle.
  final Duration livePatience;

  Future<CityInsights> fetchInsights(LatLng center) async {
    final unavailable = <CityDataSource>{};
    final liveFuture = LiveParkingService.covers(center)
        ? _live
              .fetch(center)
              .timeout(livePatience)
              .then(
                (value) => value,
                onError: (Object _) {
                  unavailable.add(CityDataSource.liveOccupancy);
                  return LiveParkings.none;
                },
              )
        : Future.value(LiveParkings.none);
    var garages = const <ParkingGarage>[];
    var stations = const <ChargingStation>[];
    try {
      final area = await _osmArea.fetch(center);
      garages = OsmGarageParser.parse(area, center);
      stations = _chargingStations(area, center);
    } catch (_) {
      unavailable
        ..add(CityDataSource.osmGarages)
        ..add(CityDataSource.charging);
    }
    final live = await liveFuture;
    return CityInsights(
      garages: mergeGarages(
        live.garages,
        garages,
        origin: center,
        completing: true,
      ),
      chargingStations: stations,
      unavailableSources: Set.unmodifiable(unavailable),
      attributions: live.attributions,
      fetchedAt: _clock(),
    );
  }

  static List<ChargingStation> _chargingStations(OsmArea area, LatLng center) {
    final stations = [
      for (final feature in area.chargingStations)
        ?ChargingStation.fromOsm(
          feature,
          street: area.streetNameNear(feature.center),
        ),
    ];
    final distances = {
      for (final station in stations) station: station.distanceTo(center),
    };
    return List.unmodifiable(
      stations..sort((a, b) => distances[a]!.compareTo(distances[b]!)),
    );
  }

  void close() {
    if (_ownsOsmArea) _osmArea.close();
    if (_ownsLive) _live.close();
  }

  void dispose() => close();
}
