import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../models/street_segment.dart';

/// Décote d'une rue à [meters] d'une rue déjà vue : voisines, elles sont
/// souvent pleines en même temps. Les compter comme deux essais indépendants
/// gonflerait fortement les chances.
double correlationDiscount(double meters) => switch (meters) {
  < 75 => 0.25,
  < 150 => 0.40,
  < 300 => 0.65,
  _ => 0.85,
};

/// Longueur d'une portion, et vide admis entre deux rangées, en mètres.
const double _maxLength = 160;
const double _maxGap = 90;

/// Écart admis de part et d'autre de la rue : ses deux trottoirs, mais pas
/// l'autre chaussée d'un boulevard.
const double _maxOffset = 12;

/// Réunit les rangées d'une même rue en portions que l'on parcourt d'un trait.
///
/// La Ville de Paris publie un point par rangée : prises une à une, trois
/// rangées voisines occuperaient trois des étapes du tour.
List<ScoredSegment> streetPortions(List<ScoredSegment> rows) {
  final result = <ScoredSegment>[];
  final streets = <String, List<ScoredSegment>>{};
  for (final row in rows) {
    final isPoint =
        row.segment.parkingSourceKey != null && row.segment.lengthMeters < 10;
    isPoint
        ? streets.putIfAbsent(row.segment.name, () => []).add(row)
        : result.add(row);
  }
  for (final street in streets.values) {
    result.addAll(street.length == 1 ? street : _split(street));
  }
  return result;
}

/// Une rangée, repérée en mètres le long de sa rue et en travers.
typedef _Row = ({ScoredSegment scored, double along, double across});

List<ScoredSegment> _split(List<ScoredSegment> street) {
  final plane = _Plane.along([for (final row in street) row.segment.midpoint]);
  final rows = [for (final scored in street) plane.place(scored)]
    ..sort((a, b) => a.along.compareTo(b.along));
  final portions = <List<_Row>>[];
  for (final row in rows) {
    final portion = portions
        .where(
          (portion) =>
              row.along - portion.first.along <= _maxLength &&
              row.along - portion.last.along <= _maxGap &&
              (row.across - _mean(portion, (other) => other.across)).abs() <=
                  _maxOffset,
        )
        .firstOrNull;
    portion == null ? portions.add([row]) : portion.add(row);
  }
  return [for (final portion in portions) _merged(portion, plane)];
}

ScoredSegment _merged(List<_Row> rows, _Plane plane) {
  if (rows.length == 1) return rows.single.scored;
  final ranked = [...rows]
    ..sort(
      (a, b) => b.scored.probabilityFree.compareTo(a.scored.probabilityFree),
    );
  var missed = 1.0;
  for (final (index, row) in ranked.indexed) {
    final discount = index == 0
        ? 1.0
        : correlationDiscount(
            ranked
                .take(index)
                .map((other) => (other.along - row.along).abs())
                .reduce(math.min),
          );
    missed *= 1 - row.scored.probabilityFree * discount;
  }
  final best = ranked.first.scored;
  final capacity = rows.fold(0, (sum, row) => sum + row.scored.capacity);
  return ScoredSegment(
    segment: StreetSegment(
      id: best.segment.id,
      name: best.segment.name,
      highwayType: best.segment.highwayType,
      points: plane.lineThrough(rows) ?? best.segment.points,
      parkingSides: best.segment.parkingSides,
      knownCapacity: capacity,
      parkingSourceKey: best.segment.parkingSourceKey,
    ),
    capacity: capacity,
    occupancy: _mean(rows, (row) => row.scored.occupancy),
    probabilityFree: 1 - missed,
    parts: [for (final row in rows) row.scored.segment],
  );
}

double _mean(List<_Row> rows, double Function(_Row row) value) =>
    rows.fold(0.0, (sum, row) => sum + value(row)) / rows.length;

/// Plan local, en mètres, dont le premier axe suit la rue.
class _Plane {
  _Plane._(this._origin, this._angle);

  factory _Plane.along(List<LatLng> points) {
    final plane = _Plane._(points.first, 0);
    final flat = [for (final point in points) plane._project(point)];
    final count = flat.length;
    final meanX = flat.fold(0.0, (sum, point) => sum + point.$1) / count;
    final meanY = flat.fold(0.0, (sum, point) => sum + point.$2) / count;
    var xx = 0.0, yy = 0.0, xy = 0.0;
    for (final (x, y) in flat) {
      xx += (x - meanX) * (x - meanX);
      yy += (y - meanY) * (y - meanY);
      xy += (x - meanX) * (y - meanY);
    }
    return _Plane._(points.first, math.atan2(2 * xy, xx - yy) / 2);
  }

  static const double _metersPerDegree = 111320;

  final LatLng _origin;

  /// Direction de la rue, depuis l'est.
  final double _angle;

  late final double _metersPerLongitude =
      _metersPerDegree * math.cos(_origin.latitude * math.pi / 180);

  (double, double) _project(LatLng point) {
    final x = (point.longitude - _origin.longitude) * _metersPerLongitude;
    final y = (point.latitude - _origin.latitude) * _metersPerDegree;
    final cos = math.cos(_angle);
    final sin = math.sin(_angle);
    return (x * cos + y * sin, y * cos - x * sin);
  }

  LatLng _unproject(double along, double across) {
    final cos = math.cos(_angle);
    final sin = math.sin(_angle);
    return LatLng(
      _origin.latitude + (along * sin + across * cos) / _metersPerDegree,
      _origin.longitude + (along * cos - across * sin) / _metersPerLongitude,
    );
  }

  _Row place(ScoredSegment scored) {
    final (along, across) = _project(scored.segment.midpoint);
    return (scored: scored, along: along, across: across);
  }

  /// Droite la plus proche de [rows] ; null si elles se font face.
  List<LatLng>? lineThrough(List<_Row> rows) {
    final start = rows.first.along;
    final end = rows.last.along;
    if (end - start < 10) return null;
    final middle = _mean(rows, (row) => row.along);
    final across = _mean(rows, (row) => row.across);
    var spread = 0.0, tilt = 0.0;
    for (final row in rows) {
      spread += math.pow(row.along - middle, 2);
      tilt += (row.along - middle) * (row.across - across);
    }
    final slope = tilt / spread;
    return [
      _unproject(start, across + slope * (start - middle)),
      _unproject(end, across + slope * (end - middle)),
    ];
  }
}
