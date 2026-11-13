import 'dart:async';
import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../services/location_service.dart';
import '../services/routing_service.dart';

/// Rejoue un itinéraire comme le ferait un GPS : positions successives le
/// long de la géométrie, cap du segment, vitesse plausible et ralentissement
/// à l'approche des manœuvres.
///
/// Sert au mode démonstration (voir le guidage sans rouler) et aux tests de
/// l'écran de conduite. Aucune position simulée n'est jamais transmise à la
/// communauté : c'est l'appelant qui garantit ce cloisonnement.
class RouteSimulator {
  RouteSimulator({
    required this.route,
    this.tick = const Duration(milliseconds: 250),
    this.timeScale = 3,
    this.minSpeedMetersPerSecond = 4,
    this.maxSpeedMetersPerSecond = 12.5,
    DateTime Function()? clock,
  }) : assert(timeScale > 0, 'timeScale doit être positif'),
       _clock = clock ?? DateTime.now {
    final points = route.points;
    final cumulative = List<double>.filled(points.length, 0);
    for (var index = 1; index < points.length; index++) {
      cumulative[index] =
          cumulative[index - 1] + _distance(points[index - 1], points[index]);
    }
    _cumulative = cumulative;
    // Abscisse approximative de chaque manœuvre : cumul des distances
    // d'étapes OSRM, borné à la longueur réelle de la géométrie.
    var offset = 0.0;
    final maneuvers = <double>[];
    for (final step in route.steps) {
      maneuvers.add(math.min(offset, totalMeters));
      offset += step.distanceMeters;
    }
    _maneuverOffsets = maneuvers;
  }

  final DrivingRoute route;

  /// Cadence d'émission réelle.
  final Duration tick;

  /// Accélération du temps simulé (3 = le trajet défile trois fois plus vite
  /// que dans la réalité, à vitesse affichée inchangée).
  final double timeScale;
  final double minSpeedMetersPerSecond;
  final double maxSpeedMetersPerSecond;
  final DateTime Function() _clock;

  static const Distance _distance = Distance();

  late final List<double> _cumulative;
  late final List<double> _maneuverOffsets;

  double get totalMeters => _cumulative.isEmpty ? 0 : _cumulative.last;

  /// Vitesse de croisière déduite de l'itinéraire, bornée pour rester
  /// crédible en ville.
  double get cruiseSpeedMetersPerSecond {
    if (route.durationSeconds <= 0) return minSpeedMetersPerSecond;
    return (route.distanceMeters / route.durationSeconds).clamp(
      minSpeedMetersPerSecond,
      maxSpeedMetersPerSecond,
    );
  }

  /// Vitesse simulée à l'abscisse [along] : on lève le pied dans les
  /// 30 derniers mètres avant une manœuvre et juste après.
  double speedAt(double along) {
    final cruise = cruiseSpeedMetersPerSecond;
    for (final offset in _maneuverOffsets) {
      final gap = offset - along;
      if (gap > -12 && gap < 30) return math.max(3.0, cruise * 0.5);
    }
    return cruise;
  }

  /// Abscisse atteinte après [elapsed] de temps réel depuis [along].
  double advance(double along, Duration elapsed) {
    final seconds = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    return math.min(totalMeters, along + speedAt(along) * seconds * timeScale);
  }

  /// Échantillon GPS simulé à l'abscisse [along].
  LocationSample sampleAt(double along) {
    final points = route.points;
    final target = along.clamp(0.0, totalMeters);
    var index = 0;
    while (index < points.length - 2 && _cumulative[index + 1] < target) {
      index++;
    }
    while (index < points.length - 2 &&
        _cumulative[index + 1] - _cumulative[index] <= 0) {
      index++;
    }
    final a = points[index];
    final b = points[math.min(index + 1, points.length - 1)];
    final length = points.length < 2
        ? 0.0
        : _cumulative[index + 1] - _cumulative[index];
    final fraction = length <= 0
        ? 0.0
        : ((target - _cumulative[index]) / length).clamp(0.0, 1.0);
    final finished = target >= totalMeters;
    return LocationSample(
      position: LatLng(
        a.latitude + (b.latitude - a.latitude) * fraction,
        a.longitude + (b.longitude - a.longitude) * fraction,
      ),
      timestamp: _clock(),
      accuracyMeters: 4,
      speedMetersPerSecond: finished ? 0 : speedAt(target),
      headingDegrees: length <= 0 ? 0 : _bearing(a, b),
    );
  }

  /// Flux de positions : un échantillon immédiat, puis un par [tick] jusqu'à
  /// la fin de l'itinéraire. Le flux reste ouvert à l'arrivée (comme un GPS
  /// à l'arrêt) et se ferme quand l'abonné annule.
  Stream<LocationSample> drive() {
    late final StreamController<LocationSample> controller;
    Timer? timer;
    var along = 0.0;
    controller = StreamController<LocationSample>(
      onListen: () {
        if (route.points.length < 2) return;
        controller.add(sampleAt(0));
        timer = Timer.periodic(tick, (_) {
          if (controller.isClosed) return;
          along = advance(along, tick);
          controller.add(sampleAt(along));
          if (along >= totalMeters) {
            timer?.cancel();
            timer = null;
          }
        });
      },
      onCancel: () {
        timer?.cancel();
        timer = null;
      },
    );
    return controller.stream;
  }

  static double _bearing(LatLng from, LatLng to) {
    const radians = math.pi / 180;
    final lat1 = from.latitude * radians;
    final lat2 = to.latitude * radians;
    final deltaLon = (to.longitude - from.longitude) * radians;
    final y = math.sin(deltaLon) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(deltaLon);
    return (math.atan2(y, x) / radians + 360) % 360;
  }
}
