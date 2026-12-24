import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Plan local en mètres autour d'un point : exact au centimètre à l'échelle
/// d'une rue.
class LocalPlane {
  LocalPlane(this.origin)
    : _scale = math.max(1e-6, math.cos(origin.latitude * _radians));

  static const double _radians = math.pi / 180;
  static const double _earthMeters = 6371000;

  final LatLng origin;
  final double _scale;

  (double, double) toMeters(LatLng point) => (
    (point.longitude - origin.longitude) * _radians * _earthMeters * _scale,
    (point.latitude - origin.latitude) * _radians * _earthMeters,
  );

  LatLng toLatLng((double, double) point) => LatLng(
    origin.latitude + point.$2 / _earthMeters / _radians,
    origin.longitude + point.$1 / (_earthMeters * _scale) / _radians,
  );

  double length(List<LatLng> line) {
    var total = 0.0;
    var previous = toMeters(line.first);
    for (final point in line.skip(1)) {
      final current = toMeters(point);
      total += _norm(current.$1 - previous.$1, current.$2 - previous.$2);
      previous = current;
    }
    return total;
  }

  static double _norm(double x, double y) => math.sqrt(x * x + y * y);

  /// Direction générale de [line], en degrés depuis le nord.
  double bearing(List<LatLng> line) {
    final start = toMeters(line.first);
    final end = toMeters(line.last);
    return math.atan2(end.$1 - start.$1, end.$2 - start.$2) / _radians;
  }

  /// Décale [line] de [meters] vers la droite (à gauche si négatif).
  List<LatLng> offset(List<LatLng> line, double meters) {
    final points = [for (final point in line) toMeters(point)];
    return [
      for (var i = 0; i < points.length; i++)
        () {
          final before = points[math.max(0, i - 1)];
          final after = points[math.min(points.length - 1, i + 1)];
          final dx = after.$1 - before.$1;
          final dy = after.$2 - before.$2;
          final norm = _norm(dx, dy);
          if (norm == 0) return line[i];
          return toLatLng((
            points[i].$1 + dy / norm * meters,
            points[i].$2 - dx / norm * meters,
          ));
        }(),
    ];
  }

  /// Retire [start] mètres au début et [end] à la fin ; null s'il ne reste
  /// rien.
  List<LatLng>? trim(List<LatLng> line, double start, double end) {
    final total = length(line);
    if (total - start - end <= 0) return null;
    final points = [for (final point in line) toMeters(point)];
    final result = <LatLng>[];
    var walked = 0.0;
    for (var i = 0; i < points.length - 1; i++) {
      final (ax, ay) = points[i];
      final (bx, by) = points[i + 1];
      final step = _norm(bx - ax, by - ay);
      if (step == 0) continue;
      LatLng at(double distance) {
        final ratio = ((distance - walked) / step).clamp(0.0, 1.0);
        return toLatLng((ax + (bx - ax) * ratio, ay + (by - ay) * ratio));
      }

      if (result.isEmpty && walked + step >= start) result.add(at(start));
      if (result.isNotEmpty) {
        if (walked + step >= total - end) {
          result.add(at(total - end));
          break;
        }
        result.add(line[i + 1]);
      }
      walked += step;
    }
    return result.length < 2 ? null : result;
  }

  /// Pied de la perpendiculaire menée de l'origine du plan à [line].
  LineFoot footOn(List<LatLng> line) {
    var best = const LineFoot._(double.infinity, 0, 0, 0, false);
    var walked = 0.0;
    var previous = toMeters(line.first);
    for (final point in line.skip(1)) {
      final current = toMeters(point);
      final dx = current.$1 - previous.$1;
      final dy = current.$2 - previous.$2;
      final step = _norm(dx, dy);
      final ratio = step == 0
          ? 0.0
          : (-(previous.$1 * dx + previous.$2 * dy) / (step * step)).clamp(
              0.0,
              1.0,
            );
      final x = previous.$1 + dx * ratio;
      final y = previous.$2 + dy * ratio;
      final distance = _norm(x, y);
      if (distance < best.distance) {
        best = LineFoot._(
          distance,
          math.atan2(-x, -y) / _radians,
          walked + step * ratio,
          math.atan2(dx, dy) / _radians,
          // À droite de la marche : le produit vectoriel est négatif.
          dx * -y - dy * -x < 0,
        );
      }
      walked += step;
      previous = current;
    }
    return best;
  }
}

/// Le point d'une ligne le plus proche d'un lieu, et comment on y va.
class LineFoot {
  const LineFoot._(
    this.distance,
    this.bearing,
    this.along,
    this.heading,
    this.isRight,
  );

  /// Distance de la ligne au lieu, en mètres.
  final double distance;

  /// Direction de la ligne vers le lieu, en degrés depuis le nord.
  final double bearing;

  /// Mètres parcourus sur la ligne pour y arriver.
  final double along;

  /// Direction de la ligne à cet endroit, en degrés depuis le nord.
  final double heading;

  /// Vrai si le lieu est à droite quand on suit la ligne.
  final bool isRight;
}
