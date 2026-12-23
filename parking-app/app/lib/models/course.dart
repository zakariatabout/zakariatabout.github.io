import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Cap et allure d'une voiture qui roule.
class Course {
  const Course({
    required this.headingDegrees,
    required this.speedMetersPerSecond,
  });

  final double headingDegrees;
  final double speedMetersPerSecond;

  static const _distance = Distance(roundResult: false);

  /// Où elle sera dans [after] si elle continue tout droit depuis [position],
  /// sans dépasser la moitié du chemin vers [next].
  LatLng ahead(LatLng position, Duration after, {required LatLng next}) =>
      _distance.offset(
        position,
        math.min(
          speedMetersPerSecond * after.inMilliseconds / 1000,
          _distance(position, next) / 2,
        ),
        headingDegrees,
      );
}
