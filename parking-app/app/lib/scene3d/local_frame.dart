import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Repère métrique autour d'un point : `x` vers l'est, `y` vers le nord.
///
/// C'est la projection de Mercator, celle des tuiles, ramenée à l'échelle
/// réelle de cette latitude : à dix kilomètres, l'erreur reste sous 0,2 %.
class LocalFrame {
  LocalFrame(this.origin)
    : _originX = _mercatorX(origin.longitude),
      _originY = _mercatorY(origin.latitude),
      _metersPerUnit =
          _earthCircumference * math.cos(origin.latitude * _radians);

  static const _radians = math.pi / 180;
  static const _earthCircumference = 40075016.686;

  final LatLng origin;
  final double _originX;
  final double _originY;
  final double _metersPerUnit;

  /// Côté d'une tuile du zoom [zoom], en mètres.
  double tileMeters(int zoom) => _metersPerUnit / (1 << zoom);

  /// Mètres par pixel d'une carte à plat au zoom [zoom].
  double metersPerPixel(double zoom) =>
      _metersPerUnit / (256 * math.pow(2, zoom));

  /// Zoom d'une carte à plat qui montre [metersPerPixel].
  double zoomFor(double metersPerPixel) =>
      math.log(_metersPerUnit / (256 * metersPerPixel)) / math.ln2;

  double x(double longitude) =>
      (_mercatorX(longitude) - _originX) * _metersPerUnit;

  double y(double latitude) =>
      (_originY - _mercatorY(latitude)) * _metersPerUnit;

  /// Coin nord-ouest de la tuile [column], [row] du zoom [zoom].
  (double x, double y) tileCorner(int zoom, int column, int row) {
    final tiles = 1 << zoom;
    return (
      (column / tiles - _originX) * _metersPerUnit,
      (_originY - row / tiles) * _metersPerUnit,
    );
  }

  LatLng toLatLng(double x, double y) {
    final mercatorX = _originX + x / _metersPerUnit;
    final mercatorY = _originY - y / _metersPerUnit;
    final n = math.pi * (1 - 2 * mercatorY);
    return LatLng(
      math.atan(0.5 * (math.exp(n) - math.exp(-n))) / _radians,
      (mercatorX - 0.5) * 360,
    );
  }

  static double _mercatorX(double longitude) => longitude / 360 + 0.5;

  static double _mercatorY(double latitude) {
    final sine = math.sin(latitude.clamp(-85.0, 85.0) * _radians);
    return 0.5 - math.log((1 + sine) / (1 - sine)) / (4 * math.pi);
  }
}
