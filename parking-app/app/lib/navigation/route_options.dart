import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../models/route_via.dart';
import '../services/routing_service.dart';

/// Autre itinéraire à prendre d'où l'on est, jusqu'au même but.
@immutable
class RouteOption {
  const RouteOption({
    required this.route,
    required this.extraSeconds,
    required this.startsAt,
    required this.leavesAt,
    required this.landmark,
    this.hasToll,
  });

  final DrivingRoute route;

  /// Durée en plus de l'itinéraire suivi ; négative si celui-ci est plus long.
  final double extraSeconds;

  /// Abscisses de l'itinéraire suivi, en mètres : où celui-ci commence, et où
  /// les deux se séparent.
  final double startsAt;
  final double leavesAt;

  /// Milieu de ce qui n'appartient qu'à lui : là où on l'étiquette.
  final LatLng landmark;

  /// `null` quand aucun chemin n'est à péage : inutile d'en parler.
  final bool? hasToll;
}

/// Ce qu'on a trouvé d'autres itinéraires, du plus court au plus long.
@immutable
class RouteChoices {
  const RouteChoices({
    this.options = const [],
    this.isComplete = false,
    this.hasFailed = false,
    this.firstStop = 0,
  });

  final List<RouteOption> options;

  /// Faux tant qu'on cherche.
  final bool isComplete;

  /// Vrai si l'on n'a pas pu tout chercher : il en existe peut-être d'autres.
  final bool hasFailed;

  /// Rang de la première rue du tour où ils passent.
  final int firstStop;

  RouteChoices plus(RouteOption option) => _with(
    options: [...options, option]
      ..sort((a, b) => a.extraSeconds.compareTo(b.extraSeconds)),
  );

  RouteChoices get complete => _with(isComplete: true);
  RouteChoices get failed => _with(hasFailed: true);

  /// Sans ceux qui se séparent de l'itinéraire suivi avant [along] mètres.
  RouteChoices beyond(double along) =>
      options.every((option) => option.leavesAt > along)
      ? this
      : _with(
          options: [
            for (final option in options)
              if (option.leavesAt > along) option,
          ],
        );

  RouteChoices _with({
    List<RouteOption>? options,
    bool? isComplete,
    bool? hasFailed,
  }) => RouteChoices(
    options: options ?? this.options,
    isComplete: isComplete ?? this.isComplete,
    hasFailed: hasFailed ?? this.hasFailed,
    firstStop: firstStop,
  );
}

/// Portion d'un tracé qui s'écarte d'un autre.
@immutable
class PathAway {
  const PathAway(this.from, this.to);

  final double from;
  final double to;

  double get meters => to - from;
}

/// Un tracé qu'on parcourt, et la bande de part et d'autre.
class PathLine {
  PathLine(this.points) : _along = _measure(points) {
    // Un point tous les vingt mètres : assez fin pour une rue, assez lâche
    // pour cinq cents kilomètres.
    _step = math.max(20, length / _mostSamples);
    _scale = math.cos(points.first.latitude * math.pi / 180);
    for (var along = 0.0; along <= length; along += _step) {
      final (x, y) = _project(at(along));
      (_cells[_cellOf(x, y)] ??= []).add((x, y));
    }
  }

  final List<LatLng> points;
  final List<double> _along;
  late final double _step;
  late final double _scale;
  final Map<(int, int), List<(double, double)>> _cells = {};

  static const _mostSamples = 25000;

  /// Au-delà, on est dans une autre rue.
  static const _reach = 40.0;

  /// Une portion plus courte n'est qu'un autre côté du même carrefour.
  static const _leastAway = 300.0;

  static const _distance = Distance(roundResult: false);

  double get length => _along.last;

  static List<double> _measure(List<LatLng> points) {
    final along = List<double>.filled(points.length, 0);
    for (var index = 1; index < points.length; index++) {
      along[index] =
          along[index - 1] + _distance(points[index - 1], points[index]);
    }
    return along;
  }

  /// Point du tracé à [along] mètres de son départ.
  LatLng at(double along) {
    var low = 0;
    var high = points.length - 1;
    while (high - low > 1) {
      final middle = (low + high) >> 1;
      if (_along[middle] <= along) {
        low = middle;
      } else {
        high = middle;
      }
    }
    final span = _along[high] - _along[low];
    final part = span <= 0 ? 0.0 : ((along - _along[low]) / span).clamp(0, 1);
    final a = points[low];
    final b = points[high];
    return LatLng(
      a.latitude + (b.latitude - a.latitude) * part,
      a.longitude + (b.longitude - a.longitude) * part,
    );
  }

  /// Sens dans lequel on y roule à [along] mètres du départ.
  double headingAt(double along) =>
      (_distance.bearing(
            at(math.max(0, along - 10)),
            at(math.min(length, along + 10)),
          ) +
          360) %
      360;

  (double, double) _project(LatLng point) =>
      (point.longitude * _scale * 111320, point.latitude * 111320);

  static (int, int) _cellOf(double x, double y) =>
      ((x / _reach).floor(), (y / _reach).floor());

  bool _isNear(LatLng point) {
    final (x, y) = _project(point);
    final (column, row) = _cellOf(x, y);
    final reach = _reach + _step / 4;
    for (var dx = -1; dx <= 1; dx++) {
      for (var dy = -1; dy <= 1; dy++) {
        for (final (px, py)
            in _cells[(column + dx, row + dy)] ?? const <(double, double)>[]) {
          if ((px - x) * (px - x) + (py - y) * (py - y) < reach * reach) {
            return true;
          }
        }
      }
    }
    return false;
  }

  /// Portions de ce tracé qui s'écartent de [other], de la première à la
  /// dernière.
  List<PathAway> awayFrom(PathLine other) {
    final found = <PathAway>[];
    double? from;
    var last = 0.0;
    void close() {
      if (from case final start? when last - start >= _leastAway) {
        found.add(PathAway(start, last));
      }
      from = null;
    }

    for (var along = 0.0; along <= length; along += _step) {
      if (!other._isNear(at(along))) {
        from ??= along;
        last = along;
      } else if (from != null && along - last > 100) {
        close();
      }
    }
    close();
    return found;
  }

  /// Abscisse où ce tracé quitte [other], parti du même endroit, avant de s'en
  /// être écarté à [away] mètres du départ.
  double forkFrom(PathLine other, double away) {
    for (var along = away; along > 0; along -= 10) {
      if (_distance(at(along), other.at(along)) < _reach / 2) return along;
    }
    return away;
  }

  /// Abscisse où ce tracé passe d'abord au plus près de [place] ; `null` s'il
  /// n'y passe pas.
  double? reaches(LatLng place) {
    double? nearest;
    var least = _reach * 1.5;
    for (var along = 0.0; along <= length; along += _step) {
      final gap = _distance(at(along), place);
      if (gap < least) {
        least = gap;
        nearest = along;
      } else if (nearest != null && along - nearest > 100) {
        break;
      }
    }
    return nearest;
  }

  /// Au bout, chaque calculateur choisit sa rue : elle ne dit rien du chemin.
  static const _lastMeters = 400.0;

  /// Endroits par où passer pour suivre les portions [away] de ce tracé.
  List<RouteVia> viasThrough(List<PathAway> away) => [
    for (final PathAway(:from, :to) in away)
      if (math.min(to, length - _lastMeters) case final end
          when end - from >= _leastAway)
        for (final along in _marksOf(PathAway(from, end)))
          RouteVia(at(along), headingAt(along)),
  ];

  /// Un repère au milieu d'une portion, ou un tous les [_betweenVias] mètres :
  /// entre deux, le calculateur reprendrait le chemin le plus rapide.
  static const _betweenVias = 8000.0;

  static Iterable<double> _marksOf(PathAway part) {
    final count = 1 + part.meters ~/ _betweenVias;
    return [
      for (var index = 0; index < count; index++)
        part.from + part.meters * (index + 0.5) / count,
    ];
  }
}
