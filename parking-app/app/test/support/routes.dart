import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/routing_service.dart';

const _distance = Distance(roundResult: false);

/// Point à tant de mètres à l'est et au nord de la place du Châtelet.
LatLng at(double east, double north) {
  const origin = LatLng(48.8575, 2.3470);
  final up = _distance.offset(origin, north.abs(), north < 0 ? 180 : 0);
  return _distance.offset(up, east.abs(), east < 0 ? 270 : 90);
}

/// Itinéraire par ces points, à [speed] mètres par seconde, avec un virage à
/// chacun d'eux.
DrivingRoute routeBy(List<LatLng> points, {double speed = 10}) {
  final lengths = [
    for (var index = 1; index < points.length; index++)
      _distance(points[index - 1], points[index]),
  ];
  final meters = lengths.fold(0.0, (sum, length) => sum + length);
  return DrivingRoute(
    points: points,
    durationSeconds: meters / speed,
    distanceMeters: meters,
    steps: [
      for (final (index, point) in points.indexed)
        RouteStep(
          instruction: index == points.length - 1
              ? 'Vous êtes arrivé'
              : 'Étape $index',
          maneuver: switch (index) {
            0 => 'depart',
            _ when index == points.length - 1 => 'arrive',
            _ => 'turn:right',
          },
          location: point,
          durationSeconds: (lengths.elementAtOrNull(index) ?? 0) / speed,
          distanceMeters: lengths.elementAtOrNull(index) ?? 0,
        ),
    ],
  );
}
