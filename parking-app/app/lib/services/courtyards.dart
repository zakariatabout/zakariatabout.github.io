import 'package:latlong2/latlong.dart';

import '../navigation/maneuver.dart';
import 'route_progress_tracker.dart';
import 'routing_service.dart';

/// Remplace les demi-tours faits dans une cour ou une entrée de garage par un
/// demi-tour dans la rue.
///
/// Le calculateur d'itinéraires n'en connaît qu'au bout d'une voie : il envoie
/// donc dans la première cour venue, souvent fermée. Un conducteur fait
/// demi-tour dans la rue, dès qu'il le peut.
DrivingRoute turnInTheStreet(DrivingRoute route) {
  if (!route.steps.any((step) => step.kind == ManeuverKind.uTurn)) return route;
  final tracker = RouteProgressTracker()..follow(route);
  final offsets = tracker.stepOffsets;
  final points = <LatLng>[];
  final steps = <RouteStep>[];
  var dropped = 0.0;
  var copied = 0;
  for (var index = 0; index < route.steps.length; index++) {
    final step = route.steps[index];
    final out = _streetAfterCourtyard(route.steps, index);
    if (out == null) {
      steps.add(step);
      continue;
    }
    final from = tracker.pointIndexAt(offsets[index]);
    final to = tracker.pointIndexAt(offsets[index + 2]);
    if (!_turnsBack(route.points, from, to)) {
      steps.add(step);
      continue;
    }
    points.addAll(route.points.sublist(copied, from + 1));
    copied = to + 1;
    dropped += offsets[index + 2] - offsets[index];
    steps.add(
      RouteStep(
        instruction: maneuverInstruction('continue', 'uturn', out.streetName),
        brief: maneuverWords('continue', 'uturn'),
        maneuver: 'continue:uturn',
        location: step.location,
        durationSeconds:
            step.durationSeconds +
            route.steps[index + 1].durationSeconds +
            out.durationSeconds,
        distanceMeters: out.distanceMeters,
        streetName: out.streetName,
        drivesOnLeft: step.drivesOnLeft,
      ),
    );
    index += 2;
  }
  if (dropped == 0) return route;
  points.addAll(route.points.sublist(copied));
  return DrivingRoute(
    points: points,
    durationSeconds: route.durationSeconds,
    distanceMeters: route.distanceMeters - dropped,
    steps: steps,
  );
}

/// Arrête dans la rue un tour qui finirait dans une cour : on y cherche une
/// place, pas la porte.
DrivingRoute stopInTheStreet(DrivingRoute route) {
  final last = route.steps.length - 2;
  if (last < 1) return route;
  final into = route.steps[last];
  if (into.streetName != null ||
      into.distanceMeters > _deepestCourtyard ||
      into.kind.isArrival ||
      !route.steps.last.kind.isArrival) {
    return route;
  }
  final tracker = RouteProgressTracker()..follow(route);
  final end = tracker.pointIndexAt(tracker.stepOffsets[last]);
  if (end < 1) return route;
  final side = switch (into.maneuver.split(' ').last.split(':').last) {
    'left' => 'left',
    'right' => 'right',
    _ => null,
  };
  return DrivingRoute(
    points: route.points.sublist(0, end + 1),
    durationSeconds: route.durationSeconds - into.durationSeconds,
    distanceMeters: route.distanceMeters - into.distanceMeters,
    steps: [
      ...route.steps.take(last),
      RouteStep(
        instruction: maneuverInstruction('arrive', side, null),
        maneuver: side == null ? 'arrive' : 'arrive:$side',
        location: into.location,
        durationSeconds: 0,
        distanceMeters: 0,
        drivesOnLeft: into.drivesOnLeft,
      ),
    ],
  );
}

/// Plus loin que ça, on s'engage dans une vraie voie.
const _deepestCourtyard = 80.0;

/// Étape qui ressort dans la rue, si celle de rang [index] entre dans une voie
/// sans nom pour y faire aussitôt demi-tour.
RouteStep? _streetAfterCourtyard(List<RouteStep> steps, int index) {
  if (index == 0 || index + 2 >= steps.length) return null;
  final into = steps[index];
  final turn = steps[index + 1];
  final out = steps[index + 2];
  final isCourtyard =
      turn.kind == ManeuverKind.uTurn &&
      into.streetName == null &&
      turn.streetName == null &&
      into.distanceMeters <= _deepestCourtyard &&
      (into.distanceMeters - turn.distanceMeters).abs() <= 5 &&
      const Distance()(into.location, out.location) <= 3;
  return isCourtyard && !out.kind.isArrival ? out : null;
}

/// Vrai si l'on repart d'où l'on venait : à un carrefour, ressortir de la cour
/// peut aussi mener dans une autre rue.
bool _turnsBack(List<LatLng> points, int from, int to) {
  if (from < 1 || to + 1 >= points.length) return false;
  const distance = Distance();
  final before = distance.bearing(points[from - 1], points[from]);
  final after = distance.bearing(points[to], points[to + 1]);
  return ((after - before + 540) % 360 - 180).abs() > 140;
}
