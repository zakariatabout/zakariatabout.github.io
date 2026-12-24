import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/scene3d/drive_trip.dart';
import 'package:parking_app/scene3d/local_frame.dart';
import 'package:parking_app/scene3d/scene_frame.dart';
import 'package:parking_app/services/routing_service.dart';

final _frame = LocalFrame(const LatLng(48.8738, 2.295));

/// On arrive par le sud, on prend le rond-point de [radius] mètres par la
/// droite jusqu'à la sortie ouest, puis 200 m vers l'ouest.
DrivingRoute _roundabout({required double radius, bool drivesOnLeft = false}) {
  final side = drivesOnLeft ? -1.0 : 1.0;
  final ring = [
    for (var angle = 180; angle >= -90; angle -= 10)
      (
        side * radius * math.sin(angle * math.pi / 180),
        radius * math.cos(angle * math.pi / 180),
      ),
  ];
  final points = [(0.0, -300.0), ...ring, (ring.last.$1 - side * 200, 0.0)];
  RouteStep step(String maneuver, (double, double) at, double meters) =>
      RouteStep(
        instruction: maneuver,
        maneuver: maneuver,
        location: _frame.toLatLng(at.$1, at.$2),
        durationSeconds: meters / 8,
        distanceMeters: meters,
        drivesOnLeft: drivesOnLeft,
      );
  final arc = radius * 1.5 * math.pi;
  return DrivingRoute(
    points: [for (final (x, y) in points) _frame.toLatLng(x, y)],
    steps: [
      step('depart', points.first, 300 - radius),
      step('roundabout', ring.first, arc),
      step('exit roundabout', ring.last, 200),
      step('arrive', points.last, 0),
    ],
    distanceMeters: 500 - radius + arc,
    durationSeconds: 90,
  );
}

DriveTurn _turnOf(DrivingRoute route) =>
    DriveTrip.of(route, _frame)!.turns.single;

void main() {
  test('un petit rond-point se montre d’un trait, de l’entrée à la sortie', () {
    final turn = _turnOf(_roundabout(radius: 11));
    expect(turn.along, closeTo(289, 3));
    expect(turn.end - turn.along, closeTo(52, 4));

    final stage = turn.stageAt(turn.along - 60);
    expect(stage.start, turn.along);
    expect(stage.from, lessThan(turn.along));
    expect(stage.to, greaterThan(turn.end));
    // La même flèche tant qu'on y est.
    expect(turn.stageAt(turn.along + 30), stage);
    expect(turn.arrowAt(turn.along + 30), 1);
  });

  test('un grand se prend en deux temps : y entrer, puis en sortir', () {
    final turn = _turnOf(_roundabout(radius: 60));
    expect(turn.end - turn.along, greaterThan(250));

    final entering = turn.stageAt(turn.along - 60);
    expect(entering.start, turn.along);
    expect(entering.to, lessThan(turn.along + 60));

    final leaving = turn.stageAt(turn.along + 80);
    expect(leaving.start, turn.end);
    expect(leaving.from, greaterThan(turn.end - 60));
    expect(leaving.to, greaterThan(turn.end));
  });

  test('la flèche paraît à l’approche et ne saute jamais', () {
    for (final radius in const [11.0, 60.0]) {
      final turn = _turnOf(_roundabout(radius: radius));
      expect(turn.arrowAt(turn.along - 260), 0);
      expect(turn.arrowAt(turn.along - 100), 1);
      expect(turn.arrowAt(turn.end + 20), 0);

      var before = turn.stageAt(0);
      for (var at = 1.0; at < turn.end + 30; at++) {
        final now = turn.stageAt(at);
        if (now != before) {
          // Elle ne change de place qu'une fois effacée.
          expect(turn.arrowAt(at), lessThan(0.1), reason: 'à $at\u00A0m');
        }
        before = now;
      }
    }
  });

  test('on clignote pour sortir, du côté où l’on roule', () {
    for (final (drivesOnLeft, side) in const [
      (false, Blinker.right),
      (true, Blinker.left),
    ]) {
      final turn = _turnOf(_roundabout(radius: 60, drivesOnLeft: drivesOnLeft));
      expect(turn.blinkerAt(turn.along - 30), Blinker.none);
      expect(turn.blinkerAt(turn.along + 20), Blinker.none);
      expect(turn.blinkerAt(turn.end - 20), side);
    }
  });
}
