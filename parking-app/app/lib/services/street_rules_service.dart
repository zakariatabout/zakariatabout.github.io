import 'package:latlong2/latlong.dart';

import '../models/parking_spot.dart';
import '../models/street_segment.dart';
import 'los_angeles_meters_service.dart';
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
    required this._losAngeles,
  });

  final OsmAreaService _osmArea;
  final ParisParkingService _paris;
  final LosAngelesMetersService _losAngeles;

  /// Au-delà, une rangée n'est plus à portée de marche de la destination.
  static const double maxWalkMeters = 500;

  Future<List<StreetSegment>> fetchStreets(LatLng center) async =>
      OsmCurbParser.streets(await _osmArea.fetch(center));

  /// Rangées de places autour de [center]. Lève une [NetworkException] si la
  /// source du lieu ne répond pas : une panne n'est pas « aucune place ».
  Future<List<ParkingSpot>> fetchSpots(LatLng center) async {
    final place = PlaceContext.of(center);
    switch (place.origin) {
      case StreetRulesOrigin.parisData:
        return _paris.fetchSpotsOrThrow(center);
      case StreetRulesOrigin.openStreetMap:
        return _fromOpenStreetMap(place);
      case StreetRulesOrigin.losAngelesMeters:
        // Les deux requêtes partent ensemble ; une panne d'OpenStreetMap ne
        // retire rien aux parcmètres, ni l'inverse.
        final metersFuture = _orEmpty(_losAngeles.fetchSpots(center));
        final streetsFuture = _orEmpty(_fromOpenStreetMap(place));
        final meters = await metersFuture;
        final streets = await streetsFuture;
        if (meters == null && streets == null) {
          return _losAngeles.fetchSpots(center);
        }
        return [
          ...?meters,
          for (final spot in streets ?? const <ParkingSpot>[])
            if (!_isMetered(spot, meters ?? const [])) spot,
        ];
    }
  }

  static Future<List<ParkingSpot>?> _orEmpty(
    Future<List<ParkingSpot>> source,
  ) async {
    try {
      return await source;
    } on NetworkException {
      return null;
    }
  }

  Future<List<ParkingSpot>> _fromOpenStreetMap(PlaceContext place) async {
    final area = await _osmArea.fetch(place.location);
    return [
      for (final spot in OsmCurbParser(
        timeZoneId: place.timeZoneId,
      ).spots(area))
        if (_distance(place.location, spot.anchor) <= maxWalkMeters) spot,
    ];
  }

  static const _distance = Distance(roundResult: false);

  /// Vrai si des parcmètres officiels décrivent déjà cette bordure : au moins
  /// deux le long du tracé. Un seul est celui du coin, dans la rue d'à côté.
  static bool _isMetered(ParkingSpot spot, List<ParkingSpot> meters) {
    final curb = StreetSegment(
      id: 0,
      name: '',
      highwayType: '',
      points: spot.points,
    );
    return meters
            .expand((meter) => meter.spaces)
            .where((space) => curb.distanceTo(space.position) < 10)
            .take(2)
            .length ==
        2;
  }
}
