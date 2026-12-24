import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'geo_box.dart';

/// Le quadrillage où New York mesure ses rues : EPSG:2263, une projection
/// conique de Lambert à deux parallèles, en pieds.
abstract final class LongIslandPlane {
  static const double _radians = math.pi / 180;
  static const double _axis = 6378137; // Ellipsoïde GRS80.
  static const double _flattening = 1 / 298.257222101;
  static final double _e = math.sqrt(_flattening * (2 - _flattening));
  static const double _foot = 0.3048006096012192;
  static const double _falseEasting = 300000;
  static const double _originLongitude = -74 * _radians;

  static double _m(double latitude) =>
      math.cos(latitude) / math.sqrt(1 - math.pow(_e * math.sin(latitude), 2));

  static double _t(double latitude) =>
      math.tan(math.pi / 4 - latitude / 2) /
      math.pow(
        (1 - _e * math.sin(latitude)) / (1 + _e * math.sin(latitude)),
        _e / 2,
      );

  static const double _south = (40 + 40 / 60) * _radians;
  static const double _north = (41 + 2 / 60) * _radians;
  static const double _origin = (40 + 10 / 60) * _radians;
  static final double _n =
      (math.log(_m(_north)) - math.log(_m(_south))) /
      (math.log(_t(_north)) - math.log(_t(_south)));
  static final double _scale =
      _axis * _m(_north) / (_n * math.pow(_t(_north), _n));
  static final double _originRadius = _scale * math.pow(_t(_origin), _n);

  static (double, double) toFeet(LatLng point) {
    final radius = _scale * math.pow(_t(point.latitude * _radians), _n);
    final angle = _n * (point.longitude * _radians - _originLongitude);
    return (
      (_falseEasting + radius * math.sin(angle)) / _foot,
      (_originRadius - radius * math.cos(angle)) / _foot,
    );
  }

  static LatLng toLatLng(double x, double y) {
    final east = x * _foot - _falseEasting;
    final north = _originRadius - y * _foot;
    final radius = math.sqrt(east * east + north * north);
    final t = math.pow(radius / _scale, 1 / _n).toDouble();
    var latitude = math.pi / 2 - 2 * math.atan(t);
    for (var i = 0; i < 6; i++) {
      final sine = _e * math.sin(latitude);
      latitude =
          math.pi / 2 -
          2 * math.atan(t * math.pow((1 - sine) / (1 + sine), _e / 2));
    }
    return LatLng(
      latitude / _radians,
      (math.atan2(east, north) / _n + _originLongitude) / _radians,
    );
  }

  /// Rectangle de ce quadrillage qui contient [box], en pieds entiers.
  static ({int west, int east, int south, int north}) boundsOf(GeoBox box) {
    final corners = [
      for (final latitude in [box.south, box.north])
        for (final longitude in [box.west, box.east])
          toFeet(LatLng(latitude, longitude)),
    ];
    final xs = [for (final (x, _) in corners) x];
    final ys = [for (final (_, y) in corners) y];
    return (
      west: xs.reduce(math.min).floor(),
      east: xs.reduce(math.max).ceil(),
      south: ys.reduce(math.min).floor(),
      north: ys.reduce(math.max).ceil(),
    );
  }
}
