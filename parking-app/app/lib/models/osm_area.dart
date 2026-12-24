import 'package:latlong2/latlong.dart';

import '../services/readable_name.dart';
import 'street_segment.dart';

/// Objet OpenStreetMap utile au stationnement : rue, parking, borne…
class OsmFeature {
  OsmFeature({
    required this.type,
    required this.id,
    required this.tags,
    required this.lines,
    this.isArea = false,
  }) : assert(lines.isNotEmpty && lines.first.isNotEmpty);

  /// `node`, `way` ou `relation`.
  final String type;
  final int id;
  final Map<String, String> tags;

  /// Nom à afficher et à dire, lisible dans notre alphabet si possible.
  late final String? name = readableTag(tags);

  /// Tracés de l'objet : une ou plusieurs lignes, ou les contours extérieurs
  /// d'une surface. Un simple point donne une ligne d'un seul sommet.
  final List<List<LatLng>> lines;

  /// Vrai pour une surface (contour fermé).
  final bool isArea;

  /// « way/123 » : identifiant stable dans OpenStreetMap.
  String get ref => '$type/$id';

  /// Point représentatif : le nœud, le milieu d'une ligne, ou le centre du
  /// cadre d'une surface.
  late final LatLng center = _center();

  LatLng _center() {
    final points = [for (final line in lines) ...line];
    if (points.length == 1) return points.single;
    if (!isArea) return lines.first[lines.first.length ~/ 2];
    var south = 90.0, north = -90.0, west = 180.0, east = -180.0;
    for (final point in points) {
      if (point.latitude < south) south = point.latitude;
      if (point.latitude > north) north = point.latitude;
      if (point.longitude < west) west = point.longitude;
      if (point.longitude > east) east = point.longitude;
    }
    return LatLng((south + north) / 2, (west + east) / 2);
  }
}

/// Ce qu'OpenStreetMap sait du stationnement autour d'un point.
class OsmArea {
  const OsmArea({required this.center, required this.features});

  final LatLng center;
  final List<OsmFeature> features;

  /// Types de voies où l'on peut se garer. Un grand axe (`trunk`) est, en
  /// ville, une avenue comme une autre : Camden Street, Van Ness Avenue.
  static const streetTypes = {
    'residential',
    'living_street',
    'unclassified',
    'tertiary',
    'secondary',
    'primary',
    'trunk',
  };

  /// Emplacements dessinés le long d'une rue (par opposition aux parkings).
  static const curbsideParkingTypes = {
    'street_side',
    'lane',
    'on_kerb',
    'half_on_kerb',
    'shoulder',
    'layby',
  };

  /// Rues ouvertes à tous : on ne conseille ni ne cherche dans une rue privée.
  Iterable<OsmFeature> get streets => features.where(
    (feature) =>
        !feature.isArea &&
        feature.lines.first.length > 1 &&
        streetTypes.contains(feature.tags['highway']) &&
        _isOpenToDrivers(feature.tags),
  );

  /// Du plus précis au plus général : le premier renseigné l'emporte.
  static bool _isOpenToDrivers(Map<String, String> tags) {
    final access =
        tags['motorcar'] ??
        tags['motor_vehicle'] ??
        tags['vehicle'] ??
        tags['access'];
    return access == null || _openAccess.contains(access);
  }

  static const _openAccess = {'yes', 'permissive', 'designated', 'public'};

  /// Nom de la rue la plus proche de [point], pour situer un lieu sans nom ;
  /// null si aucune rue nommée de la zone n'est à moins de [withinMeters].
  String? streetNameNear(LatLng point, {double withinMeters = 60}) {
    String? nearest;
    var shortest = withinMeters;
    for (final street in streets) {
      final name = street.name;
      if (name == null) continue;
      for (final line in street.lines) {
        final distance = StreetSegment(
          id: street.id,
          name: name,
          highwayType: '',
          points: line,
        ).distanceTo(point);
        if (distance <= shortest) {
          shortest = distance;
          nearest = name;
        }
      }
    }
    return nearest;
  }

  Iterable<OsmFeature> get curbsideBays => features.where(
    (feature) =>
        feature.tags['amenity'] == 'parking' &&
        curbsideParkingTypes.contains(feature.tags['parking']),
  );

  Iterable<OsmFeature> get parkingSpaces =>
      features.where((feature) => feature.tags['amenity'] == 'parking_space');

  Iterable<OsmFeature> get motorcycleParkings => features.where(
    (feature) => feature.tags['amenity'] == 'motorcycle_parking',
  );

  /// Parkings hors voirie et entrées de parking.
  Iterable<OsmFeature> get carParks => features.where(
    (feature) => switch (feature.tags['amenity']) {
      'parking' => !curbsideParkingTypes.contains(feature.tags['parking']),
      'parking_entrance' => true,
      _ => false,
    },
  );

  Iterable<OsmFeature> get chargingStations => features.where(
    (feature) => feature.tags['amenity'] == 'charging_station',
  );
}
