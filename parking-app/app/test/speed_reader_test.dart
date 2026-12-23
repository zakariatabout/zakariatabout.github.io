import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/navigation/speed_reader.dart';
import 'package:parking_app/services/location_service.dart';

const _start = LatLng(48.85, 2.35);
final _t0 = DateTime.utc(2026, 12, 22, 9);

/// Mesure à [north] mètres du départ, [seconds] après lui.
LocationSample _at(
  double north,
  double seconds, {
  double east = 0,
  double speed = 0,
  double heading = 0,
  double accuracy = 5,
}) => LocationSample(
  position: LatLng(
    _start.latitude + north / 111195,
    _start.longitude + east / (111195 * math.cos(_start.latitudeInRad)),
  ),
  timestamp: _t0.add(Duration(milliseconds: (seconds * 1000).round())),
  accuracyMeters: accuracy,
  speedMetersPerSecond: speed,
  headingDegrees: heading,
);

void main() {
  test('la vitesse et le cap du GPS passent tels quels', () {
    final read = SpeedReader().read(_at(0, 0, speed: 9.5, heading: 214));
    expect(read.speedMetersPerSecond, 9.5);
    expect(read.headingDegrees, 214);
  });

  test('au feu rouge, le tremblement du GPS ne fait pas rouler', () {
    final reader = SpeedReader()..read(_at(0, 0, speed: 9));
    final jitter = math.Random(7);
    for (var second = 1; second < 60; second++) {
      final read = reader.read(
        _at(
          (jitter.nextDouble() - 0.5) * 24,
          second.toDouble(),
          east: (jitter.nextDouble() - 0.5) * 24,
        ),
      );
      expect(read.speedMetersPerSecond, 0);
    }
  });

  test('un téléphone qui ignore sa vitesse : elle se déduit du chemin', () {
    final reader = SpeedReader();
    expect(reader.read(_at(0, 0)).speedMetersPerSecond, 0);
    for (var second = 1; second < 8; second++) {
      final read = reader.read(_at(11.0 * second, second.toDouble()));
      expect(read.speedMetersPerSecond, closeTo(11, 0.2));
      expect(read.headingDegrees, anyOf(closeTo(0, 0.5), closeTo(360, 0.5)));
    }
    // Vers l'est : le zéro du téléphone voudrait dire « plein nord ».
    final east = reader.read(_at(77, 8, east: 12));
    expect(east.headingDegrees, closeTo(90, 1));
  });

  test('en allant lentement, il faut plusieurs mesures pour le savoir', () {
    final reader = SpeedReader();
    final speeds = [
      for (var second = 0; second < 7; second++)
        reader.read(_at(3.0 * second, second.toDouble())).speedMetersPerSecond,
    ];
    expect(speeds.take(3), everyElement(0));
    expect(speeds.last, closeTo(3, 0.1));
  });

  test('ni doublon ni mesure lointaine ne donnent de vitesse', () {
    final reader = SpeedReader()..read(_at(0, 0));
    expect(reader.read(_at(40, 0.1)).speedMetersPerSecond, 0);
    expect(reader.read(_at(400, 30)).speedMetersPerSecond, 0);
  });
}
