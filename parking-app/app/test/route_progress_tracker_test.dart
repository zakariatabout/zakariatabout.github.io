import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/route_progress_tracker.dart';
import 'package:parking_app/services/routing_service.dart';

DrivingRoute route() => DrivingRoute(
  points: const [
    LatLng(48.8560, 2.3500),
    LatLng(48.8570, 2.3500),
    LatLng(48.8580, 2.3500),
  ],
  durationSeconds: 120,
  distanceMeters: 222,
  steps: [
    RouteStep(
      instruction: 'Démarrez',
      maneuver: 'depart',
      location: const LatLng(48.8560, 2.3500),
      durationSeconds: 20,
      distanceMeters: 80,
    ),
    RouteStep(
      instruction: 'Continuez',
      maneuver: 'continue',
      location: const LatLng(48.8570, 2.3500),
      durationSeconds: 50,
      distanceMeters: 100,
    ),
    RouteStep(
      instruction: 'Arrivée',
      maneuver: 'arrive',
      location: const LatLng(48.8580, 2.3500),
      durationSeconds: 50,
      distanceMeters: 42,
    ),
  ],
);

void main() {
  test('avance même si le GPS saute le point de manœuvre', () {
    final tracker = RouteProgressTracker();
    final drivingRoute = route();
    tracker.update(drivingRoute, const LatLng(48.8568, 2.3500));
    final result = tracker.update(drivingRoute, const LatLng(48.8573, 2.3500));

    expect(result.stepIndex, 2);
    expect(result.alongRouteMeters, greaterThan(140));
  });

  test('un départ OSRM décalé ne bloque pas la première instruction', () {
    final tracker = RouteProgressTracker();
    final result = tracker.update(route(), const LatLng(48.8560, 2.34945));

    expect(result.distanceToRouteMeters, greaterThan(35));
    expect(result.stepIndex, 1);
  });

  test('la progression ne recule jamais après un bruit GPS', () {
    final tracker = RouteProgressTracker();
    final drivingRoute = route();
    final advanced = tracker.update(
      drivingRoute,
      const LatLng(48.8576, 2.3500),
    );
    final noisy = tracker.update(drivingRoute, const LatLng(48.8565, 2.3500));

    expect(noisy.alongRouteMeters, advanced.alongRouteMeters);
    expect(noisy.stepIndex, advanced.stepIndex);
  });

  test(
    'le chemin fait depuis la mesure compte, sur l’itinéraire seulement',
    () {
      final drivingRoute = route();
      const position = LatLng(48.8564, 2.3500);
      final measured = RouteProgressTracker().update(drivingRoute, position);
      final now = RouteProgressTracker().update(
        drivingRoute,
        position,
        aheadMeters: 9,
      );
      expect(now.alongRouteMeters, closeTo(measured.alongRouteMeters + 9, 0.1));
      expect(
        now.distanceToNextManeuverMeters,
        closeTo(measured.distanceToNextManeuverMeters - 9, 0.1),
      );

      // À soixante mètres de là, on n'avance plus dessus.
      const aside = LatLng(48.8564, 2.3508);
      expect(
        RouteProgressTracker()
            .update(drivingRoute, aside, aheadMeters: 9)
            .alongRouteMeters,
        closeTo(measured.alongRouteMeters, 1),
      );
      // Ni au-delà du bout.
      expect(
        RouteProgressTracker()
            .update(drivingRoute, position, aheadMeters: 5000)
            .remainingRouteMeters,
        closeTo(0, 2),
      );
    },
  );

  test('au sortir d’un tunnel, on revient où l’on est vraiment', () {
    final tracker = RouteProgressTracker();
    final drivingRoute = route();
    const entry = LatLng(48.8561, 2.3500);
    // On croyait avoir passé la deuxième manœuvre.
    final guessed = tracker.update(drivingRoute, entry, aheadMeters: 180);
    expect(guessed.stepIndex, 2);

    final real = tracker.update(drivingRoute, const LatLng(48.8566, 2.3500));
    expect(real.alongRouteMeters, closeTo(67, 2));
    expect(real.stepIndex, 1);
    // Un petit recul, lui, reste du bruit.
    final noisy = tracker.update(drivingRoute, const LatLng(48.8564, 2.3500));
    expect(noisy.alongRouteMeters, real.alongRouteMeters);
  });

  test('une boucle fermée ne projette pas le départ sur l arrivée', () {
    const start = LatLng(48.8560, 2.3500);
    final closedRoute = DrivingRoute(
      points: const [
        start,
        LatLng(48.8570, 2.3500),
        LatLng(48.8570, 2.3510),
        start,
      ],
      durationSeconds: 180,
      distanceMeters: 330,
      steps: [
        RouteStep(
          instruction: 'Démarrez',
          maneuver: 'depart',
          location: start,
          durationSeconds: 20,
          distanceMeters: 100,
        ),
        RouteStep(
          instruction: 'Tournez',
          maneuver: 'turn:right',
          location: const LatLng(48.8570, 2.3500),
          durationSeconds: 80,
          distanceMeters: 120,
        ),
        RouteStep(
          instruction: 'Arrivée',
          maneuver: 'arrive',
          location: start,
          durationSeconds: 80,
          distanceMeters: 110,
        ),
      ],
    );

    final result = RouteProgressTracker().update(closedRoute, start);

    expect(result.alongRouteMeters, closeTo(0, 0.1));
    expect(result.stepIndex, 1);
  });

  group('un tour qui repasse par la même rue', () {
    /// Point à [x] mètres à l'est et [y] mètres au nord du départ.
    LatLng at(double x, double y) =>
        LatLng(48.85 + y / 111195, 2.35 + x / (111195 * 0.65806));

    RouteStep step(String maneuver, LatLng location, double meters) =>
        RouteStep(
          instruction: maneuver,
          maneuver: maneuver,
          location: location,
          durationSeconds: meters / 8,
          distanceMeters: meters,
        );

    // La rue vers l'est, demi-tour à 200 m, un pâté de maisons par le nord,
    // et la même rue pour finir, vers l'ouest.
    final tour = DrivingRoute(
      points: [
        at(0, 0),
        at(200, 0),
        at(80, 0),
        at(80, 150),
        at(400, 150),
        at(400, 0),
        at(150, 0),
      ],
      durationSeconds: 200,
      distanceMeters: 1190,
      steps: [
        step('depart', at(0, 0), 200),
        step('turn:uturn', at(200, 0), 120),
        step('turn:right', at(80, 0), 150),
        step('turn:right', at(80, 150), 320),
        step('turn:right', at(400, 150), 150),
        step('turn:right', at(400, 0), 250),
        step('arrive', at(150, 0), 0),
      ],
    );

    test('chaque manœuvre est à son passage, pas au premier croisement', () {
      final tracker = RouteProgressTracker()..update(tour, at(0, 0));
      final offsets = tracker.stepOffsets;
      for (final (index, expected) in const [
        0,
        200,
        320,
        470,
        790,
        940,
        1190,
      ].indexed) {
        expect(offsets[index], closeTo(expected, 3), reason: 'étape $index');
      }
    });

    test('dépasser le demi-tour ne mène pas à la fin du tour', () {
      final tracker = RouteProgressTracker();
      for (var x = 0.0; x <= 250; x += 10) {
        tracker.update(tour, at(x, 2), headingDegrees: 90);
      }
      final beyond = tracker.update(tour, at(255, 2), headingDegrees: 90);
      expect(beyond.alongRouteMeters, closeTo(200, 2));
      expect(beyond.distanceToRouteMeters, closeTo(55, 2));

      // Il fait demi-tour plus loin et revient : on reprend où l'on en était.
      for (var x = 250.0; x >= 160; x -= 10) {
        tracker.update(tour, at(x, -2), headingDegrees: 270);
      }
      final back = tracker.update(tour, at(150, -2), headingDegrees: 270);
      expect(back.alongRouteMeters, closeTo(250, 3));
      expect(back.stepIndex, 2);
    });

    test('filer tout droit au lieu de tourner, c’est quitter le tour', () {
      final tracker = RouteProgressTracker();
      for (var x = 0.0; x <= 280; x += 10) {
        tracker.update(tour, at(x, 0), headingDegrees: 90);
      }
      // La fin du tour passe ici, mais dans l'autre sens.
      final gone = tracker.update(tour, at(290, 0), headingDegrees: 90);
      expect(gone.alongRouteMeters, closeTo(200, 2));
      expect(gone.distanceToRouteMeters, greaterThan(60));
      expect(gone.isOnRoute, isFalse);
    });

    test('sauter une partie du tour y est accepté dans le bon sens', () {
      final tracker = RouteProgressTracker()
        ..update(tour, at(180, 0), headingDegrees: 90);
      final further = tracker.update(tour, at(330, 0), headingDegrees: 270);
      expect(further.alongRouteMeters, closeTo(1010, 3));
      expect(further.isOnRoute, isTrue);
    });

    test('demi-tour fait plus tôt : la suite du tour reprend', () {
      final tracker = RouteProgressTracker()
        ..update(tour, at(120, 0), headingDegrees: 90);
      // Une mesure ou deux ne suffisent pas à y croire.
      final first = tracker.update(tour, at(110, 0), headingDegrees: 270);
      expect(first.alongRouteMeters, closeTo(120, 2));
      expect(first.isOnRoute, isFalse);
      tracker
        ..update(tour, at(102, 0), headingDegrees: 270)
        ..update(tour, at(94, 0), headingDegrees: 270);
      final early = tracker.update(tour, at(86, 0), headingDegrees: 270);
      expect(early.alongRouteMeters, closeTo(314, 3));
      expect(early.isOnRoute, isTrue);
    });

    test('un écart du GPS ne fait pas sauter une partie du tour', () {
      final tracker = RouteProgressTracker()
        ..update(tour, at(80, 60), headingDegrees: 0);
      tracker.update(tour, at(82, 100), headingDegrees: 0);
      final before = tracker.update(tour, at(82, 110), headingDegrees: 0);
      // Deux mesures renvoyées par une façade, sur la rue d'en face.
      tracker
        ..update(tour, at(160, 148), headingDegrees: 90)
        ..update(tour, at(170, 148), headingDegrees: 90);
      final after = tracker.update(tour, at(80, 135), headingDegrees: 0);
      expect(before.alongRouteMeters, closeTo(430, 3));
      expect(after.alongRouteMeters, lessThan(560));
    });

    test('avec un GPS imprécis, on sait toujours où l’on en est', () {
      final truth = RouteProgressTracker()..follow(tour);
      for (var seed = 0; seed < 20; seed++) {
        final random = math.Random(seed);
        final tracker = RouteProgressTracker();
        var (east, north) = (0.0, 0.0);
        var previous = at(0, 0);
        for (var along = 0.0; along < 1180; along += 8) {
          // Une dérive lente, de six mètres en moyenne et de quinze parfois.
          east = 0.9 * east + 6 * (random.nextDouble() - 0.5);
          north = 0.9 * north + 6 * (random.nextDouble() - 0.5);
          final here = truth.positionAt(along)!;
          final heading = const Distance().bearing(previous, here);
          final seen = tracker.update(
            tour,
            LatLng(
              here.latitude + north / 111195,
              here.longitude + east / 73170,
            ),
            headingDegrees: along == 0 ? null : (heading + 360) % 360,
          );
          previous = here;
          expect(
            seen.alongRouteMeters,
            closeTo(along, 30),
            reason: 'conduite $seed, à $along\u00A0m',
          );
        }
      }
    });

    test('rouler à contresens n’est pas suivre l’itinéraire', () {
      final straight = DrivingRoute(
        points: [at(0, 0), at(900, 0)],
        durationSeconds: 90,
        distanceMeters: 900,
      );
      final tracker = RouteProgressTracker()
        ..update(straight, at(400, 0), headingDegrees: 90);
      final wrong = tracker.update(straight, at(390, 0), headingDegrees: 270);
      expect(wrong.distanceToRouteMeters, lessThan(1));
      expect(wrong.isBackward, isTrue);
      expect(wrong.isOnRoute, isFalse);
      // Sans cap sûr, au pas, on ne juge pas.
      expect(tracker.update(straight, at(390, 0)).isOnRoute, isTrue);
      // Ni quand on traverse : on tourne, on se gare.
      final across = tracker.update(straight, at(390, 5), headingDegrees: 0);
      expect(across.isBackward, isFalse);
      expect(across.isOnRoute, isTrue);
    });
  });
}
