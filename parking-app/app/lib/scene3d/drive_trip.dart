import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../navigation/maneuver.dart';
import '../services/routing_service.dart';
import 'local_frame.dart';
import 'route_path.dart';
import 'scene_camera.dart';
import 'scene_frame.dart';
import 'triangle_batch.dart';
import 'u_turn_lanes.dart';

/// Manœuvre à dessiner sur la chaussée.
class DriveTurn {
  const DriveTurn({
    required this.along,
    required this.end,
    required this.side,
    this.exit = Blinker.none,
  });

  /// Où elle commence, en mètres depuis le départ.
  final double along;

  /// Où elle finit : plus loin que son début pour un rond-point.
  final double end;

  /// Clignotant à mettre avant de tourner.
  final Blinker side;

  /// Clignotant à mettre pour sortir d'un rond-point.
  final Blinker exit;

  /// Un grand rond-point se prend en deux temps : y entrer, puis en sortir.
  bool get _isWide => end - along > 60;

  /// Où finit le premier temps.
  double get _entered => along + 35;

  /// Ce qu'il faut montrer à [meters] du départ : où commence le geste, et le
  /// bout de route que couvre sa flèche.
  ({double start, double from, double to}) stageAt(double meters) => !_isWide
      ? (start: along, from: along - 20, to: end + 22)
      : meters < _entered
      ? (start: along, from: along - 20, to: along + 40)
      : (start: end, from: end - 45, to: end + 22);

  /// Netteté de cette flèche : elle paraît à l'approche et s'efface derrière.
  double arrowAt(double meters) =>
      (1 - smoothStep(170, 210, stageAt(meters).start - meters)) *
      smoothStep(-12, -4, end - meters) *
      (_isWide ? smoothStep(0, 10, (meters - _entered).abs()) : 1);

  Blinker blinkerAt(double meters) => exit != Blinker.none
      ? (meters > along && end - meters < 30 ? exit : Blinker.none)
      : (along - meters < 70 ? side : Blinker.none);
}

/// Itinéraire d'OSRM, dans le repère de la scène.
class DriveTrip {
  DriveTrip._(this.route, this.path, this._rawMeters, this.turns);

  /// Null si l'itinéraire n'a pas de longueur.
  static DriveTrip? of(DrivingRoute route, LocalFrame frame) {
    final points = <(double, double)>[];
    for (final point in route.points) {
      final next = (frame.x(point.longitude), frame.y(point.latitude));
      if (points.isEmpty || points.last != next) points.add(next);
    }
    if (points.length < 2) return null;
    final spread = spreadUTurns(
      points,
      drivesOnLeft: route.steps.firstOrNull?.drivesOnLeft ?? false,
    );
    final path = RoutePath(spread.points, uTurns: spread.turns);
    if (path.length < 1) return null;
    final raw = path.length - spread.turns.length * SpreadUTurn.loopMeters;
    final trip = DriveTrip._(route, path, raw, []);
    trip.turns.addAll(trip._findTurns(frame));
    return trip;
  }

  final DrivingRoute route;
  final RoutePath path;

  /// Longueur de l'itinéraire sans les boucles des demi-tours.
  final double _rawMeters;
  final List<DriveTurn> turns;

  /// Distance sur la courbe correspondant à [meters] sur l'itinéraire mesuré
  /// par ailleurs, au plus près de [position].
  double alongOf(LatLng position, LocalFrame frame, double meters) {
    final raw = route.distanceMeters > 0
        ? meters * _rawMeters / route.distanceMeters
        : meters;
    final loops = path.uTurns.where((turn) => turn.before < raw).length;
    final guess = raw + loops * SpreadUTurn.loopMeters;
    return path.project(
      frame.x(position.longitude),
      frame.y(position.latitude),
      around: guess,
      within: 60 + guess * 0.01,
    );
  }

  Iterable<DriveTurn> _findTurns(LocalFrame frame) sync* {
    var meters = 0.0;
    final steps = [
      for (final step in route.steps)
        () {
          final along = alongOf(step.location, frame, meters);
          meters += step.distanceMeters;
          return (step: step, along: along);
        }(),
    ];
    for (final (index, (:step, :along)) in steps.indexed) {
      final kind = step.kind;
      if (kind == ManeuverKind.depart ||
          kind.isArrival ||
          step.leavesRoundabout) {
        continue;
      }
      if (kind == ManeuverKind.uTurn) {
        final loop = path.uTurns
            .where((turn) => (turn.center - along).abs() < 25)
            .firstOrNull;
        yield DriveTurn(
          along: loop?.center ?? along,
          end: loop?.center ?? along,
          side: step.drivesOnLeft ? Blinker.right : Blinker.left,
        );
        continue;
      }
      final next = steps.elementAtOrNull(index + 1);
      final leaves = next != null && next.step.leavesRoundabout;
      final end = leaves ? next.along : along;
      final bend = SceneCamera.turn(
        path.bearingAt(along - 12, spread: 8),
        path.bearingAt(end + 12, spread: 8),
      );
      // « Continuez » tout droit : rien à montrer.
      if (kind == ManeuverKind.straight && bend.abs() < 25) continue;
      yield DriveTurn(
        along: along,
        end: math.max(along, end),
        side: kind == ManeuverKind.roundabout || bend.abs() < 20
            ? Blinker.none
            : bend < 0
            ? Blinker.left
            : Blinker.right,
        exit: !leaves
            ? Blinker.none
            : step.drivesOnLeft
            ? Blinker.left
            : Blinker.right,
      );
    }
  }
}
