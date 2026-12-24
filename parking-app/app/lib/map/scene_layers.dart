// Les couches de la carte à plat, posées sur la ville en relief : les deux
// cartes disent la même chose, avec les mêmes couleurs.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/parking_spot.dart';
import '../scene3d/city_scene.dart';
import '../scene3d/city_scene_controller.dart';
import '../scene3d/flat_view.dart';
import '../scene3d/local_frame.dart';
import '../scene3d/scene_frame.dart';

/// Ce que montre une carte à plat, pour la scène.
FlatView flatViewOf(MapCamera camera) => FlatView(
  center: camera.center,
  zoom: camera.zoom,
  bearing: -camera.rotation,
  size: camera.nonRotatedSize,
);

/// Largeurs au sol, en mètres : un trottoir, son liseré, la rue d'un tour.
const double _curbWidth = 2.6;
const double _closedCurbWidth = 1.3;
const double _casingWidth = 1.3;
const double _bandWidth = 11;
const double _pathWidth = 2.6;
const double _otherRouteWidth = 7;
const double _spaceRadius = 1.2;

/// Traits et pastilles à poser dans la rue.
SceneContent sceneContent(
  LocalFrame frame, {
  Object? subject,
  List<Polyline> bands = const [],
  List<Polyline<ParkingSpot>> curbs = const [],
  List<CircleMarker> spaces = const [],
  Polyline? path,
  List<Polyline> otherRoutes = const [],
  LatLng? destination,
  Color accent = const Color(0xFFFF6B3D),
}) {
  final casings = <SceneRibbon>[];
  final lines = <SceneRibbon>[];
  final dots = <SceneDot>[];
  final glows = bands.isNotEmpty;
  for (final curb in curbs) {
    final line = _line(frame, curb.points);
    final isOpen = curb.borderStrokeWidth > 0;
    if (_lengthOf(line) < 3) {
      // Un point par rangée : plus gros quand elle compte plus de places.
      dots.add(
        SceneDot(
          line[0],
          line[1],
          curb.color.toARGB32(),
          0.8 + curb.strokeWidth * 0.16,
        ),
      );
      continue;
    }
    if (isOpen) {
      final casing = SceneRibbon.tryCreate(
        line,
        color: curb.borderColor,
        width: _curbWidth + _casingWidth,
        leastPixels: 5.4,
      );
      if (casing != null) casings.add(casing);
    }
    final ribbon = SceneRibbon.tryCreate(
      line,
      color: curb.color,
      width: isOpen ? _curbWidth : _closedCurbWidth,
      leastPixels: isOpen ? 3.4 : 1.4,
      isDashed: curb.pattern != const StrokePattern.solid(),
      // Vu de biais et de loin, un trait au sol disparaît derrière les
      // immeubles : une lueur le signale.
      curtain: isOpen && glows ? 7 : 0,
    );
    if (ribbon != null) lines.add(ribbon);
  }
  for (final space in spaces) {
    dots.add(
      SceneDot(
        frame.x(space.point.longitude),
        frame.y(space.point.latitude),
        space.color.toARGB32(),
        _spaceRadius,
      ),
    );
  }
  final target = destination == null
      ? null
      : (frame.x(destination.longitude), frame.y(destination.latitude));
  return SceneContent(
    subject: subject,
    ribbons: [
      for (final band in bands)
        ?SceneRibbon.tryCreate(
          _line(frame, band.points),
          color: band.color.withValues(alpha: 0.6),
          width: _bandWidth,
          leastPixels: 8,
          through: 0.55,
        ),
      ...casings,
      ...lines,
      // Tous les liserés d'abord : là où deux itinéraires se rejoignent, aucun
      // ne coupe l'autre.
      for (final (isCasing, width, pixels) in [
        (true, _otherRouteWidth + 2, 11.0),
        (false, _otherRouteWidth, 7.0),
      ])
        for (final other in otherRoutes)
          ?SceneRibbon.tryCreate(
            _line(frame, other.points),
            color: isCasing ? other.borderColor : other.color,
            width: width,
            leastPixels: pixels,
            through: 0.6,
          ),
      if (path != null)
        for (final (color, width, pixels) in [
          (path.borderColor, _pathWidth + 1.6, 10.5),
          (path.color, _pathWidth, 6.5),
        ])
          ?SceneRibbon.tryCreate(
            _line(frame, path.points),
            color: color,
            width: width,
            leastPixels: pixels,
            through: 0.6,
          ),
    ],
    dots: dots,
    beacons: [
      if (target case (final x, final y)?) SceneBeacon(x, y, accent.toARGB32()),
    ],
    landmark: target,
  );
}

/// Hauteur d'un repère sous lequel on passe en voiture.
const double _raisedMeters = 9;

/// Les mêmes repères que sur la carte à plat, plantés dans la ville. Celui de
/// [raised] flotte au bout d'une tige : la voiture qui y arrive reste visible.
/// Un repère qui a une clé se déplace ; les autres surgissent.
List<ScenePin> scenePins(Iterable<Marker> markers, {LatLng? raised}) => [
  for (final marker in markers)
    ScenePin(
      id: marker.key,
      point: marker.point,
      size: Size(marker.width, marker.height),
      alignment: marker.alignment ?? Alignment.center,
      lift: marker.point == raised ? _raisedMeters : 0,
      child: marker.child,
    ),
];

/// Ce que désigne le trait de [lines] touché en [point], à [reach] mètres près.
T? touchedAt<T extends Object>(
  Iterable<Polyline<T>> lines,
  LatLng point, {
  required double reach,
}) {
  final frame = LocalFrame(point);
  T? nearest;
  var least = reach;
  for (final touchable in lines) {
    final line = _line(frame, touchable.points);
    for (var index = 0; index + 3 < line.length; index += 2) {
      final gap = _gapToOrigin(
        line[index],
        line[index + 1],
        line[index + 2],
        line[index + 3],
      );
      if (gap > least) continue;
      least = gap;
      nearest = touchable.hitValue;
    }
  }
  return nearest;
}

/// Distance de l'origine au segment.
double _gapToOrigin(double x0, double y0, double x1, double y1) {
  final dx = x1 - x0;
  final dy = y1 - y0;
  final length = dx * dx + dy * dy;
  final t = length == 0 ? 0.0 : (-(x0 * dx + y0 * dy) / length).clamp(0.0, 1.0);
  final x = x0 + dx * t;
  final y = y0 + dy * t;
  return math.sqrt(x * x + y * y);
}

Float32List _line(LocalFrame frame, List<LatLng> points) {
  final line = Float32List(points.length * 2);
  for (final (index, point) in points.indexed) {
    line[2 * index] = frame.x(point.longitude);
    line[2 * index + 1] = frame.y(point.latitude);
  }
  return line;
}

double _lengthOf(Float32List line) {
  var length = 0.0;
  for (var index = 0; index + 3 < line.length; index += 2) {
    final dx = line[index + 2] - line[index];
    final dy = line[index + 3] - line[index + 1];
    length += math.sqrt(dx * dx + dy * dy);
  }
  return length;
}
