import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/compass.dart';
import 'package:parking_app/services/location_service.dart';

import 'routes.dart';

/// Téléphone d'un piéton : on lui dit où il est.
class WalkingPhone implements LocationService, QuietLocation {
  WalkingPhone(this.position, {this.isAllowed = true});

  LatLng position;
  final bool isAllowed;

  /// Âge de ses mesures : trop vieilles, elles ne valent plus rien.
  Duration age = Duration.zero;
  StreamController<LocationSample>? _steps;

  /// Suivis demandés, « de près » ou non.
  final followed = <bool>[];

  LocationSample get _sample => LocationSample(
    position: position,
    timestamp: DateTime.now().subtract(age),
    accuracyMeters: 5,
  );

  Future<void> walkTo(WidgetTester tester, LatLng place) async {
    position = place;
    _steps?.add(_sample);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
  }

  @override
  bool get measuresWhileFollowing => true;
  @override
  Future<LocationResult> current() async => isAllowed
      ? LocationResult.success(_sample)
      : const LocationResult.failure(LocationFailure.permissionDenied);
  @override
  Future<LocationSample?> lastKnown() async => isAllowed ? _sample : null;
  @override
  Future<bool> openSettings() async => true;
  @override
  Stream<LocationSample> watch() => const Stream.empty();
  @override
  Stream<LocationSample> follow({bool closely = false}) {
    followed.add(closely);
    final steps = _steps = StreamController<LocationSample>();
    return steps.stream;
  }
}

class TestCompass implements Compass {
  final needle = StreamController<double>.broadcast();

  /// Où on lui a dit être, à chaque lecture.
  final placed = <LatLng?>[];

  @override
  bool get needsTap => false;
  @override
  Stream<double> headings({LatLng? around}) {
    placed.add(around);
    return needle.stream;
  }

  Future<void> face(WidgetTester tester, double heading) async {
    needle.add(heading);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
  }
}

/// Téléphone d'un conducteur qui file vers l'est depuis la place du Châtelet.
class DrivingPhone implements LocationService {
  DrivingPhone([this.start = 0]);

  final double start;
  final gps = StreamController<LocationSample>.broadcast();

  LocationSample sample(double along, {double speed = 10}) => LocationSample(
    position: at(along, 0),
    timestamp: DateTime.now(),
    accuracyMeters: 5,
    speedMetersPerSecond: speed,
    headingDegrees: 90,
  );

  @override
  Future<LocationResult> current() async =>
      LocationResult.success(sample(start, speed: 0));
  @override
  Future<bool> openSettings() async => true;
  @override
  Stream<LocationSample> watch() => gps.stream;
}
