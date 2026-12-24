import 'package:latlong2/latlong.dart';

import '../models/osm_area.dart';
import '../models/parking_spot.dart';
import '../models/street_segment.dart';
import 'cities/city_rules_service.dart';
import 'cities/city_streets.dart';
import 'network_client.dart';
import 'osm_area_service.dart';
import 'osm_curb_parser.dart';
import 'paris_parking_service.dart';
import 'place_context.dart';

/// Règles de stationnement en voirie, où que soit la destination : inventaire
/// officiel là où une ville en publie un d'exploitable, étiquettes
/// d'OpenStreetMap partout ailleurs.
class StreetRulesService {
  StreetRulesService({
    required this._osmArea,
    required this._paris,
    required this._cities,
  });

  final OsmAreaService _osmArea;
  final ParisParkingService _paris;
  final CityRulesService _cities;

  /// Au-delà, une rangée n'est plus à portée de marche de la destination.
  static const double maxWalkMeters = 500;

  Future<List<StreetSegment>> fetchStreets(LatLng center) async =>
      OsmCurbParser.streets(await _osmArea.fetch(center));

  /// Rangées de places autour de [center]. Lève une [NetworkException] si la
  /// source du lieu ne répond pas : une panne n'est pas « aucune place ».
  Future<List<ParkingSpot>> fetchSpots(LatLng center) async {
    final place = PlaceContext.of(center);
    if (place.isParis) return _paris.fetchSpotsOrThrow(center);
    // Les demandes partent ensemble ; une panne d'OpenStreetMap ne retire rien
    // à ce que publie la ville, ni l'inverse.
    final publishing = _cities.fetch(center);
    OsmArea? area;
    NetworkException? failure;
    try {
      area = await _osmArea.fetch(center);
    } on NetworkException catch (error) {
      failure = error;
    }
    final published = await publishing;
    if (failure != null && published.isEmpty) throw failure;
    final streets = CityStreets(area, timeZoneId: place.timeZoneId);
    final official = [
      for (final (:source, :curbs, window: _) in published)
        ...streets.spotsOf(source, curbs),
    ];
    final mapped = area == null
        ? const <ParkingSpot>[]
        : OsmCurbParser(timeZoneId: place.timeZoneId).spots(area);
    return [
      for (final spot in [
        ...official,
        ...streets.withoutPublished(
          mapped,
          official,
          described: [
            for (final (:source, :window, curbs: _) in published)
              if (source.isComplete) window,
          ],
        ),
      ])
        if (_distance(center, spot.anchor) <= maxWalkMeters) spot,
    ];
  }

  static const _distance = Distance(roundResult: false);
}
