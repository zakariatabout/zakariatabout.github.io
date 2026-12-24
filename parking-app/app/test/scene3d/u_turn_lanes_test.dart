import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/scene3d/route_path.dart';
import 'package:parking_app/scene3d/u_turn_lanes.dart';

/// Rue de 200 m vers le nord, demi-tour au bout, retour jusqu'à 100 m.
const _street = [(0.0, 0.0), (0.0, 200.0), (0.0, 100.0)];

RoutePath _path({bool drivesOnLeft = false}) {
  final spread = spreadUTurns(_street, drivesOnLeft: drivesOnLeft);
  return RoutePath(spread.points, uTurns: spread.turns);
}

void main() {
  test('sans demi-tour, le tracé ne change pas', () {
    const corner = [(0.0, 0.0), (0.0, 100.0), (80.0, 100.0), (70.0, 30.0)];
    final spread = spreadUTurns(corner, drivesOnLeft: false);
    expect(spread.points, same(corner));
    expect(spread.turns, isEmpty);
  });

  test('l’aller tient sa droite, le retour aussi', () {
    final path = _path();
    final turn = path.uTurns.single;
    expect(turn.before, 200);

    // Loin du demi-tour, au milieu de la rue.
    expect(path.at(120).$1, closeTo(0, 0.05));
    final (going, goingNorth) = path.at(turn.center - 15);
    final (coming, comingNorth) = path.at(turn.center + 15);
    expect(going, greaterThan(2.8));
    expect(coming, lessThan(-2.8));
    expect(goingNorth, closeTo(comingNorth, 0.5));
    // La boucle dépasse à peine : on tourne dans la rue.
    for (var along = 0.0; along < path.length; along++) {
      expect(path.at(along).$2, lessThan(204));
    }
    // De retour au milieu, à la fin.
    expect(path.at(path.length).$1, closeTo(0, 0.05));
    expect(path.length, closeTo(300 + SpreadUTurn.loopMeters, 1));
  });

  test('à gauche à Londres : la boucle part de l’autre côté', () {
    final path = _path(drivesOnLeft: true);
    final center = path.uTurns.single.center;
    expect(path.at(center - 15).$1, lessThan(-2.8));
    expect(path.at(center + 15).$1, greaterThan(2.8));
  });

  test('la voiture tourne sans à-coup', () {
    final path = _path();
    final center = path.uTurns.single.center;
    var before = path.bearingAt(center - 25, spread: 5);
    expect(before, anyOf(lessThan(15), greaterThan(345)));
    for (var along = center - 24; along <= center + 25; along++) {
      final bearing = path.bearingAt(along, spread: 5);
      final change = ((bearing - before + 540) % 360 - 180).abs();
      expect(change, lessThan(28), reason: 'à ${along - center}\u00A0m');
      before = bearing;
    }
    expect(before, closeTo(180, 15));
  });

  test('le ruban s’affine pour laisser passer le retour', () {
    final path = _path();
    final center = path.uTurns.single.center;
    expect(path.breadthAt(center), closeTo(0.52, 0.001));
    expect(path.breadthAt(center - 60), 1);
    expect(path.breadthAt(center + 60), 1);
    // Les deux rubans, de 5,3 m de chaque côté, ne se touchent pas.
    for (final gap in [10.0, 12.0]) {
      final left = path.at(center + gap).$1;
      final right = path.at(center - gap).$1;
      expect(right - left, greaterThan(2 * 5.3 * path.breadthAt(center - gap)));
    }
  });

  test('deux demi-tours de suite, dans une rue qui tourne', () {
    final spread = spreadUTurns(const [
      (0, 0),
      (0, 60),
      (50, 90),
      (0, 60),
      (0, 20),
      (0, 60),
      (50, 90),
      (120, 90),
    ], drivesOnLeft: false);
    expect(spread.turns, hasLength(2));
    final path = RoutePath(spread.points, uTurns: spread.turns);
    expect(spread.turns[0].before, closeTo(60 + math.sqrt(3400), 0.01));
    for (var along = 0.0; along < path.length; along += 2) {
      final (x, y) = path.at(along);
      expect(x.isFinite && y.isFinite, isTrue);
      expect(x, inInclusiveRange(-6, 121));
      expect(y, inInclusiveRange(-1, 98));
    }
  });
}
