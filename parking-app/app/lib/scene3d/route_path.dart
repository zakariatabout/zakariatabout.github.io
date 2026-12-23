import 'dart:math' as math;
import 'dart:typed_data';

import 'u_turn_lanes.dart';

/// Itinéraire en mètres, aux virages arrondis.
///
/// Une voiture ne tourne pas sur un point : sa place est la moyenne du tracé
/// de part et d'autre d'elle, ce qui change chaque angle en courbe. Tout part
/// de cette courbe — véhicule, caméra et ruban — donc rien ne se décale.
class RoutePath {
  RoutePath(
    List<(double x, double y)> points, {
    this.rounding = 6,
    this.uTurns = const [],
  }) : _x = Float64List(points.length),
       _y = Float64List(points.length),
       _along = Float64List(points.length),
       _sumX = Float64List(points.length),
       _sumY = Float64List(points.length) {
    assert(points.length >= 2, 'Un itinéraire a au moins deux points');
    for (var index = 0; index < points.length; index++) {
      final (x, y) = points[index];
      _x[index] = x;
      _y[index] = y;
      if (index == 0) continue;
      final dx = x - _x[index - 1];
      final dy = y - _y[index - 1];
      final length = math.sqrt(dx * dx + dy * dy);
      _along[index] = _along[index - 1] + length;
      _sumX[index] = _sumX[index - 1] + length * (x + _x[index - 1]) / 2;
      _sumY[index] = _sumY[index - 1] + length * (y + _y[index - 1]) / 2;
    }
  }

  /// Un virage commence et finit à cette distance de son angle, en mètres.
  final double rounding;

  /// Demi-tours du tracé, où l'aller et le retour se côtoient.
  final List<SpreadUTurn> uTurns;

  /// Part de sa largeur que garde un ruban posé sur la courbe : aux
  /// demi-tours, il laisse place à celui du retour.
  double breadthAt(double along) {
    var breadth = 1.0;
    for (final turn in uTurns) {
      final apart = SpreadUTurn.apartAt(along - turn.center);
      breadth = math.min(breadth, 1 - 0.48 * apart);
    }
    return breadth;
  }

  final Float64List _x;
  final Float64List _y;
  final Float64List _along;

  /// Somme des positions depuis le départ : la moyenne sur un tronçon est la
  /// différence de deux d'entre elles.
  final Float64List _sumX;
  final Float64List _sumY;

  double get length => _along.last;

  /// Point du tracé d'origine à [along] mètres du départ, prolongé tout droit
  /// au-delà des deux bouts.
  (double x, double y) rawAt(double along) {
    final index = _segment(along);
    final (dirX, dirY) = _direction(index);
    final t = along - _along[index];
    return (_x[index] + dirX * t, _y[index] + dirY * t);
  }

  /// Point de la courbe à [along] mètres du départ.
  (double x, double y) at(double along) {
    final (fromX, fromY) = _sumAt(along - rounding);
    final (toX, toY) = _sumAt(along + rounding);
    return ((toX - fromX) / (2 * rounding), (toY - fromY) / (2 * rounding));
  }

  /// Direction de la courbe, vecteur de longueur 1. [spread] l'adoucit sur une
  /// plus grande distance.
  (double x, double y) directionAt(double along, {double? spread}) {
    final reach = spread ?? rounding;
    final (fromX, fromY) = rawAt(along - reach);
    final (toX, toY) = rawAt(along + reach);
    final dx = toX - fromX;
    final dy = toY - fromY;
    final length = math.sqrt(dx * dx + dy * dy);
    // Demi-tour sur place : les deux côtés se confondent.
    if (length < 0.05) return _direction(_segment(along));
    return (dx / length, dy / length);
  }

  /// Cap de la courbe : 0 vers le nord, 90 vers l'est.
  double bearingAt(double along, {double? spread}) {
    final (x, y) = directionAt(along, spread: spread);
    return math.atan2(x, y) * 180 / math.pi % 360;
  }

  /// Distance, depuis le départ, du point du tracé le plus proche de ([x], [y]).
  ///
  /// On ne le cherche qu'à [within] mètres de [around] : une boucle repasse par
  /// les mêmes rues.
  double project(
    double x,
    double y, {
    required double around,
    double within = 80,
  }) {
    var best = around.clamp(0.0, length);
    var least = double.infinity;
    final last = _segment(around + within);
    for (var index = _segment(around - within); index <= last; index++) {
      final segment = _along[index + 1] - _along[index];
      final (dirX, dirY) = _direction(index);
      final reach = (x - _x[index]) * dirX + (y - _y[index]) * dirY;
      final t = reach.clamp(0.0, segment);
      final dx = _x[index] + dirX * t - x;
      final dy = _y[index] + dirY * t - y;
      final along = _along[index] + t;
      // Un demi-tour repasse au même endroit : à égalité, le plus près de
      // l'endroit attendu.
      final cost = math.sqrt(dx * dx + dy * dy) + 0.05 * (along - around).abs();
      if (cost >= least) continue;
      least = cost;
      best = along;
    }
    return best;
  }

  /// Points de la courbe à dessiner, serrés dans les virages.
  late final RouteSamples samples = _sample();

  RouteSamples _sample() {
    final stops = <double>[];
    for (var index = 0; index < _x.length; index++) {
      final along = _along[index];
      final isEnd = index == 0 || index == _x.length - 1;
      if (!isEnd) {
        final (inX, inY) = _direction(index - 1);
        final (outX, outY) = _direction(index);
        if (inX * outX + inY * outY < 0.9986) {
          for (final part in const [-1, -0.66, -0.33, 0, 0.33, 0.66, 1]) {
            stops.add(along + part * rounding);
          }
          continue;
        }
      }
      stops.add(along);
    }
    stops.sort();
    final kept = <double>[];
    for (final stop in stops) {
      final along = stop.clamp(0.0, length);
      if (kept.isEmpty) {
        kept.add(along);
        continue;
      }
      final gap = along - kept.last;
      if (gap < 0.8) continue;
      final pieces = (gap / 30).ceil();
      final from = kept.last;
      for (var piece = 1; piece <= pieces; piece++) {
        kept.add(from + gap * piece / pieces);
      }
    }
    final count = kept.length;
    final samples = RouteSamples._(
      Float64List.fromList(kept),
      Float32List(2 * count),
      Float32List(2 * count),
    );
    for (var index = 0; index < count; index++) {
      final (x, y) = at(kept[index]);
      final (dirX, dirY) = directionAt(kept[index]);
      samples.xy[2 * index] = x;
      samples.xy[2 * index + 1] = y;
      samples.normals[2 * index] = -dirY;
      samples.normals[2 * index + 1] = dirX;
    }
    return samples;
  }

  /// Dernier segment commencé avant [along].
  int _segment(double along) {
    var low = 0;
    var high = _along.length - 2;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (_along[middle] <= along) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }

  /// Direction du segment [index], ou du plus proche qui ait une longueur.
  (double, double) _direction(int index) {
    for (var gap = 0; gap < _x.length; gap++) {
      for (final candidate in gap == 0 ? [index] : [index - gap, index + gap]) {
        if (candidate < 0 || candidate > _x.length - 2) continue;
        final length = _along[candidate + 1] - _along[candidate];
        if (length < 1e-6) continue;
        return (
          (_x[candidate + 1] - _x[candidate]) / length,
          (_y[candidate + 1] - _y[candidate]) / length,
        );
      }
    }
    return (0, 1);
  }

  (double, double) _sumAt(double along) {
    // Au-delà de l'arrivée, on prolonge le dernier segment.
    final index = along >= length ? _x.length - 1 : _segment(along);
    final (dirX, dirY) = _direction(math.min(index, _x.length - 2));
    final t = along - _along[index];
    return (
      _sumX[index] + t * _x[index] + t * t / 2 * dirX,
      _sumY[index] + t * _y[index] + t * t / 2 * dirY,
    );
  }
}

/// Points de la courbe : distance depuis le départ, place, et direction de la
/// gauche.
class RouteSamples {
  const RouteSamples._(this.along, this.xy, this.normals);

  final Float64List along;
  final Float32List xy;
  final Float32List normals;

  int get length => along.length;

  /// Premier point situé après [meters].
  int firstAfter(double meters) {
    var low = 0;
    var high = along.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (along[middle] <= meters) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }
}
