import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/navigation/speed_reader.dart';
import 'package:parking_app/scene3d/drive_motion.dart';
import 'package:parking_app/scene3d/drive_trip.dart';
import 'package:parking_app/scene3d/local_frame.dart';
import 'package:parking_app/services/route_progress_tracker.dart';
import 'package:parking_app/services/routing_service.dart';

import 'support/drive.dart';

/// Trajets rejoués seconde par seconde, avec le bruit et le retard d'un vrai
/// GPS : ce que le conducteur voit, et quand.
void main() {
  final start = DateTime.utc(2026, 7, 15, 10);
  const origin = LatLng(48.8566, 2.3522);

  /// Quadrillage, vieille ville aux rues courtes, boulevards en courbe.
  final cities = {
    'quadrillage': Track.of(origin, const [
      (260, 90),
      (180, 90),
      (240, -90),
      (320, -90),
      (150, 90),
      (280, 90),
      (190, 0),
    ]),
    'vieille ville': Track.of(origin, const [
      (120, 65),
      (90, -80),
      (140, 55),
      (70, 100),
      (160, -70),
      (110, -95),
      (130, 60),
      (180, 0),
    ]),
    'boulevards': Track.of(origin, const [
      (400, 8),
      (120, 9),
      (120, 9),
      (350, 75),
      (300, -10),
      (300, -8),
      (450, -110),
      (380, 0),
    ]),
  };

  DrivingRoute routeOf(List<LatLng> points) {
    final track = Track(points);
    return DrivingRoute(
      points: points,
      durationSeconds: track.length / 9,
      distanceMeters: track.length,
    );
  }

  /// Conduit [car] avec le vrai contrôleur : instants où l'itinéraire montré
  /// change. Le calculateur répond en 400 ms, depuis là où est la voiture.
  List<double> changesOf(
    Track planned,
    SimulatedCar car, {
    required double noise,
    required int seed,
    double? until,
  }) {
    final changes = <double>[];
    fakeAsync((async) {
      var now = 0.0;
      DrivingRoute? first = routeOf(planned.points);
      final map = ParkingMapController(
        searchAddresses: (_) async => const [],
        fetchSegments: (_) async => const [],
        fetchSpots: (_) async => const [],
        fetchEvents: (_) async => const [],
        fetchRoute: (_, {course}) async {
          if (first case final route?) {
            first = null;
            return route;
          }
          await Future<void>.delayed(const Duration(milliseconds: 400));
          return routeOf(car.track.from(car.alongAt(now)));
        },
        reportEvent: (_, _) async => true,
        clock: () => start.add(Duration(milliseconds: (now * 1000).round())),
      );
      map.startDirectGuidance(origin, planned.points.last, label: 'But');
      async.flushMicrotasks();
      var shown = map.state.route;
      void elapseTo(double next) {
        while (now < next) {
          final step = math.min(0.1, next - now);
          async.elapse(Duration(microseconds: (step * 1e6).round()));
          now += step;
          if (identical(map.state.route, shown)) continue;
          shown = map.state.route;
          changes.add(now);
        }
      }

      final reader = SpeedReader();
      for (final (:at, :sample) in gpsOf(
        car,
        start: start,
        noise: noise,
        seed: seed,
      )) {
        if (at > (until ?? double.infinity)) break;
        elapseTo(at);
        final read = reader.read(sample);
        map.updateUserPosition(
          read.position,
          accuracyMeters: read.accuracyMeters,
          course: read.course,
        );
      }
      map.dispose();
      async.flushMicrotasks();
    });
    return changes;
  }

  test('virage manqué : la suite en quelques secondes', () {
    for (final (kmh, usual, longest) in [(30, 4.6, 6.5), (50, 3.6, 5.5)]) {
      final delays = <double>[];
      for (final MapEntry(key: city, value: planned) in cities.entries) {
        for (var corner = 1; corner < planned.points.length - 1; corner++) {
          final along = planned.alongOf(corner);
          final turn =
              (planned.headingAt(along + 14) -
                      planned.headingAt(along - 14) +
                      540) %
                  360 -
              180;
          if (turn.abs() < 50) continue;
          final car = SimulatedCar(
            planned.missing(corner),
            speed: kmh / 3.6,
            straightFrom: along - 40,
          );
          final missedAt = car.passes(along);
          final changes = changesOf(
            planned,
            car,
            noise: 5,
            seed: corner,
            until: missedAt + 15,
          );
          expect(
            changes.where((at) => at < missedAt),
            isEmpty,
            reason: '$city, virage $corner : rien avant le carrefour',
          );
          expect(changes, isNotEmpty, reason: '$city, virage $corner');
          delays.add(changes.first - missedAt);
        }
      }
      delays.sort();
      expect(delays, hasLength(greaterThan(12)));
      expect(
        delays[delays.length ~/ 2],
        lessThan(usual),
        reason: '$kmh\u00A0km/h',
      );
      expect(delays.last, lessThan(longest), reason: '$kmh\u00A0km/h, au pire');
    }
  });

  test('entre les immeubles, on ne recalcule pas pour rien', () {
    for (final (noise, most) in [(4.0, 0), (8.0, 1)]) {
      var changes = 0;
      for (final planned in cities.values) {
        for (var seed = 0; seed < 12; seed++) {
          final car = SimulatedCar(planned, speed: 12);
          changes += changesOf(planned, car, noise: noise, seed: seed).length;
        }
      }
      // Environ soixante kilomètres de ville.
      expect(
        changes,
        lessThanOrEqualTo(most),
        reason: '$noise\u00A0m de bruit',
      );
    }
  });

  test('la voiture montrée est là où est la vraie', () {
    final gaps = <double>[];
    for (final planned in cities.values) {
      final route = routeOf(planned.points);
      final car = SimulatedCar(planned, speed: 13.9);
      final frame = LocalFrame(origin);
      final trip = DriveTrip.of(route, frame)!;
      final motion = DriveMotion()..follow(trip.path);
      final tracker = RouteProgressTracker();
      final reader = SpeedReader();
      final deliveries = gpsOf(car, start: start, noise: 3, seed: 1).iterator;
      var hasNext = deliveries.moveNext();
      for (var second = 0.0; second < car.seconds; second += 1 / 30) {
        while (hasNext && deliveries.current.at <= second) {
          final read = reader.read(deliveries.current.sample);
          final progress = tracker.update(
            route,
            read.position,
            headingDegrees: read.course?.headingDegrees,
            aheadMeters: read.metersSince(
              start.add(Duration(milliseconds: (second * 1000).round())),
            ),
          );
          final position = progress.snappedPosition!;
          motion.add(
            DriveFix(
              x: frame.x(position.longitude),
              y: frame.y(position.latitude),
              speed: read.speedMetersPerSecond,
              bearing: progress.routeBearingDegrees!,
              along: trip.alongOf(position, frame, progress.alongRouteMeters),
            ),
          );
          hasNext = deliveries.moveNext();
        }
        motion.advance(1 / 30);
        if (second < 8) continue;
        final real = planned.at(car.alongAt(second));
        final dx = frame.x(real.longitude) - motion.x;
        final dy = frame.y(real.latitude) - motion.y;
        gaps.add(math.sqrt(dx * dx + dy * dy));
      }
    }
    gaps.sort();
    // Le bruit du GPS y est pour trois mètres ; sans rattraper le retard des
    // mesures, on en était à neuf.
    expect(gaps.reduce((a, b) => a + b) / gaps.length, lessThan(5));
    expect(gaps[(gaps.length * 0.95).floor()], lessThan(11));
  });
}
