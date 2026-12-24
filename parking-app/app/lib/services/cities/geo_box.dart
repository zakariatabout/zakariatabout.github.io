import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Rectangle de la carte, en degrés.
class GeoBox {
  const GeoBox({
    required this.south,
    required this.west,
    required this.north,
    required this.east,
  });

  /// Carré qui s'étend à [reach] mètres autour de [center], arrondi à une
  /// centaine de mètres : une ville apprend le quartier, pas l'adresse.
  factory GeoBox.around(LatLng center, double reach) {
    double rounded(double degrees) => (degrees * 1000).round() / 1000;
    final latitude = rounded(center.latitude);
    final longitude = rounded(center.longitude);
    const metersPerDegree = 6371000 * math.pi / 180;
    final height = reach / metersPerDegree;
    final width = height / math.cos(latitude * math.pi / 180);
    return GeoBox(
      south: latitude - height,
      west: longitude - width,
      north: latitude + height,
      east: longitude + width,
    );
  }

  final double south;
  final double west;
  final double north;
  final double east;

  bool contains(LatLng point) =>
      point.latitude >= south &&
      point.latitude <= north &&
      point.longitude >= west &&
      point.longitude <= east;

  /// `POLYGON((ouest sud, est sud, …))`.
  String get wkt {
    final [w, s, e, n] = _edges;
    return 'POLYGON(($w $s, $e $s, $e $n, $w $n, $w $s))';
  }

  /// `ouest,sud,est,nord`.
  String get bounds => _edges.join(',');

  List<String> get _edges => [
    for (final edge in [west, south, east, north]) edge.toStringAsFixed(5),
  ];
}
