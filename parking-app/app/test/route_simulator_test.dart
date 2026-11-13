import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/navigation/route_simulator.dart';
import 'package:parking_app/services/location_service.dart';
import 'package:parking_app/services/routing_service.dart';

DrivingRoute _route() => DrivingRoute(
  // ~111 m vers le nord puis ~73 m vers l'est.
  points: const [
    LatLng(48.8560, 2.3500),
    LatLng(48.8570, 2.3500),
    LatLng(48.8570, 2.3510),
  ],
  durationSeconds: 30,
  distanceMeters: 184,
  steps: [
    RouteStep(
      instruction: 'Démarrez',
      maneuver: 'depart',
      location: const LatLng(48.8560, 2.3500),
      durationSeconds: 18,
      distanceMeters: 111,
    ),
    RouteStep(
      instruction: 'Tournez à droite',
      maneuver: 'turn:right',
      location: const LatLng(48.8570, 2.3500),
      durationSeconds: 12,
      distanceMeters: 73,
    ),
    RouteStep(
      instruction: 'Vous êtes arrivé',
      maneuver: 'arrive',
      location: const LatLng(48.8570, 2.3510),
      durationSeconds: 0,
      distanceMeters: 0,
    ),
  ],
);

void main() {
  test('sampleAt suit la géométrie et donne le cap du segment', () {
    final simulator = RouteSimulator(route: _route());
    final start = simulator.sampleAt(0);
    expect(start.position.latitude, closeTo(48.8560, 1e-6));
    expect(start.headingDegrees, closeTo(0, 1)); // plein nord

    final onSecondLeg = simulator.sampleAt(simulator.totalMeters - 10);
    expect(onSecondLeg.position.latitude, closeTo(48.8570, 1e-5));
    expect(onSecondLeg.headingDegrees, closeTo(90, 1)); // plein est

    final end = simulator.sampleAt(simulator.totalMeters + 500);
    expect(end.position.longitude, closeTo(2.3510, 1e-6));
    expect(end.speedMetersPerSecond, 0);
  });

  test('la vitesse reste plausible et ralentit avant une manœuvre', () {
    final simulator = RouteSimulator(route: _route());
    final cruise = simulator.cruiseSpeedMetersPerSecond;
    expect(cruise, inInclusiveRange(4, 12.5));
    expect(simulator.speedAt(50), cruise);
    // 20 m avant le virage (abscisse 111) : on lève le pied.
    expect(simulator.speedAt(91), lessThan(cruise));
  });

  test('advance respecte l’accélération du temps et s’arrête à la fin', () {
    final simulator = RouteSimulator(route: _route(), timeScale: 2);
    final after = simulator.advance(40, const Duration(seconds: 1));
    expect(after, closeTo(40 + simulator.speedAt(40) * 2, 1e-9));
    expect(
      simulator.advance(simulator.totalMeters - 1, const Duration(seconds: 5)),
      simulator.totalMeters,
    );
  });

  test('drive émet tout de suite puis jusqu’à l’arrivée, sans fuite', () {
    fakeAsync((async) {
      final simulator = RouteSimulator(
        route: _route(),
        tick: const Duration(milliseconds: 250),
        timeScale: 4,
      );
      final samples = <LocationSample>[];
      final subscription = simulator.drive().listen(samples.add);
      async.flushMicrotasks();
      expect(samples, hasLength(1), reason: 'position de départ immédiate');

      async.elapse(const Duration(seconds: 30));
      expect(samples.length, greaterThan(5));
      expect(samples.last.position.longitude, closeTo(2.3510, 1e-6));
      final count = samples.length;

      // Arrivé : plus d'émission, comme un GPS à l'arrêt.
      async.elapse(const Duration(seconds: 10));
      expect(samples, hasLength(count));

      subscription.cancel();
      async.flushMicrotasks();
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('un itinéraire dégénéré n’émet rien et ne plante pas', () {
    fakeAsync((async) {
      final simulator = RouteSimulator(
        route: DrivingRoute(
          points: const [LatLng(48.85, 2.35)],
          durationSeconds: 0,
          distanceMeters: 0,
        ),
      );
      final samples = <LocationSample>[];
      final subscription = simulator.drive().listen(samples.add);
      async.elapse(const Duration(seconds: 2));
      expect(samples, isEmpty);
      subscription.cancel();
    });
  });
}
