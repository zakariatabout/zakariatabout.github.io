import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../models/street_segment.dart';
import 'routing_service.dart';

class RouteProgressSnapshot {
  const RouteProgressSnapshot({
    required this.alongRouteMeters,
    required this.distanceToRouteMeters,
    required this.stepIndex,
    required this.distanceToNextManeuverMeters,
    required this.remainingRouteMeters,
    required this.remainingDurationSeconds,
    this.snappedPosition,
    this.routeBearingDegrees,
    this.segmentIndex = 0,
  });

  final double alongRouteMeters;
  final double distanceToRouteMeters;
  final int stepIndex;

  /// Distance restante avant le point de manœuvre de l'étape courante.
  /// Vaut 0 lorsque la manœuvre est atteinte ou dépassée.
  final double distanceToNextManeuverMeters;

  /// Distance restante jusqu'à la fin de l'itinéraire.
  final double remainingRouteMeters;

  /// Durée restante estimée, au prorata de la distance parcourue. C'est une
  /// estimation (pas une re-évaluation trafic) : suffisante pour un ETA
  /// honnête, à recaler à chaque reroutage.
  final double remainingDurationSeconds;

  /// Position recalée sur l'itinéraire, à l'abscisse [alongRouteMeters].
  /// Sert à dessiner le véhicule SUR la route (pas à côté, bruit GPS) et à
  /// effacer la partie déjà parcourue. Null si l'itinéraire est dégénéré.
  final LatLng? snappedPosition;

  /// Cap de l'itinéraire au point recalé (0 = nord, sens horaire). Plus
  /// stable que le cap GPS à basse vitesse.
  final double? routeBearingDegrees;

  /// Index du segment de [DrivingRoute.points] qui porte le point recalé.
  final int segmentIndex;

  /// Vrai tant que la mesure GPS reste dans le couloir de l'itinéraire : le
  /// HUD peut alors afficher la position recalée sans mentir.
  bool get isOnRoute => distanceToRouteMeters <= 35;
}

/// Portion d'un itinéraire, entre deux abscisses.
class RouteStretch {
  const RouteStretch(this.fromMeters, this.toMeters);

  final double fromMeters;
  final double toMeters;

  double get meters => toMeters - fromMeters;
}

/// Suit une position par projection sur la géométrie OSRM.
///
/// La progression reste monotone : un saut GPS après une manœuvre fait avancer
/// le HUD, tandis qu'un échantillon légèrement en arrière ne restaure pas une
/// instruction déjà dépassée. Cette logique est plus robuste qu'un simple
/// rayon autour du point de manœuvre, notamment lorsque l'origine OSRM est
/// décalée ou qu'un échantillon manque au niveau d'un virage.
class RouteProgressTracker {
  RouteProgressTracker({
    this.maneuverAdvanceMeters = 8,
    this.allowedBacktrackMeters = 30,
  });

  /// Une manœuvre est faite quand on en est à moins que cette distance : assez
  /// pour le bruit d'un GPS et sa cadence, trop peu pour annoncer la suivante
  /// avant d'avoir tourné.
  final double maneuverAdvanceMeters;
  final double allowedBacktrackMeters;

  static const Distance _distance = Distance();

  DrivingRoute? _route;
  List<double> _stepOffsets = const [];

  /// Abscisse cumulée de chaque point de l'itinéraire (même longueur que
  /// `route.points`), calculée une fois par itinéraire.
  List<double> _cumulative = const [];
  double _alongRouteMeters = 0;
  int _stepIndex = 0;

  void reset() {
    _route = null;
    _stepOffsets = const [];
    _cumulative = const [];
    _alongRouteMeters = 0;
    _stepIndex = 0;
  }

  /// Abscisse de la manœuvre de chaque étape, dans l'ordre des étapes.
  /// Vide tant qu'aucun itinéraire n'a été suivi.
  List<double> get stepOffsets => List.unmodifiable(_stepOffsets);

  /// Portion d'itinéraire restant à parcourir, en partant du point recalé.
  List<LatLng> remainingPoints(
    DrivingRoute route,
    RouteProgressSnapshot snapshot,
  ) {
    final snapped = snapshot.snappedPosition;
    final points = route.points;
    if (snapped == null || points.length < 2) return points;
    final next = (snapshot.segmentIndex + 1).clamp(0, points.length - 1);
    return [snapped, ...points.sublist(next)];
  }

  /// Écart entre l'itinéraire et l'axe d'une rue qu'il emprunte.
  static const _streetCorridorMeters = 20.0;
  static const _sampleMeters = 5.0;

  /// Au-delà, l'itinéraire ne dessert pas la rue : elle n'est pas ouverte aux
  /// voitures, par exemple.
  static const _servedWithinMeters = 60.0;

  /// Portion de l'itinéraire dans chacune des [streets], parcourues dans cet
  /// ordre ; `null` pour une rue où il ne passe pas.
  List<RouteStretch?> stretchesAlong(
    DrivingRoute route,
    Iterable<StreetSegment> streets,
  ) {
    if (!identical(_route, route)) _resetForRoute(route);
    if (route.points.length < 2) return [for (final _ in streets) null];
    final samples = [
      for (var along = 0.0; along <= _cumulative.last; along += _sampleMeters)
        (meters: along, position: _locate(route.points, along)!.position),
    ];
    final stretches = <RouteStretch?>[];
    var reached = 0.0;
    for (final street in streets) {
      final stretch =
          _stretchIn(
            street,
            samples.skipWhile((sample) => sample.meters < reached),
          ) ??
          _stretchBeside(street, route.points, after: reached);
      stretches.add(stretch);
      if (stretch != null) reached = stretch.toMeters;
    }
    return stretches;
  }

  /// Premier passage par le milieu de la rue, celui par où l'itinéraire a été
  /// demandé ; à défaut, le plus long. Couper la rue par le travers n'en est
  /// pas un.
  static RouteStretch? _stretchIn(
    StreetSegment street,
    Iterable<({double meters, LatLng position})> samples,
  ) {
    final middle = street.midpoint;
    final passages = <({RouteStretch stretch, bool middle})>[];
    double? from;
    var to = 0.0;
    var passesMiddle = false;
    void leave() {
      if (from case final start?
          when to - start > 2.2 * _streetCorridorMeters) {
        passages.add((stretch: RouteStretch(start, to), middle: passesMiddle));
      }
      from = null;
      passesMiddle = false;
    }

    for (final (:meters, :position) in samples) {
      if (street.distanceTo(position) > _streetCorridorMeters) {
        leave();
        continue;
      }
      from ??= meters;
      to = meters;
      passesMiddle |= _distance(position, middle) <= _streetCorridorMeters;
    }
    leave();

    final main = passages.where((passage) => passage.middle).firstOrNull;
    if (main != null || passages.isEmpty) return main?.stretch;
    return passages
        .map((passage) => passage.stretch)
        .reduce((a, b) => b.meters > a.meters ? b : a);
  }

  /// Portion la plus proche du milieu de la rue, quand ses places sont loin
  /// de la chaussée (grand boulevard, contre-allée).
  RouteStretch? _stretchBeside(
    StreetSegment street,
    List<LatLng> points, {
    required double after,
  }) {
    final middle = _project(
      points,
      street.midpoint,
      minimumAlongMeters: after,
      referenceAlongMeters: after,
    );
    if (middle.distanceToRouteMeters > _servedWithinMeters) return null;
    final reach = street.lengthMeters / 2;
    return RouteStretch(
      math.max(after, middle.alongRouteMeters - reach),
      math.max(after, middle.alongRouteMeters + reach),
    );
  }

  RouteProgressSnapshot update(DrivingRoute route, LatLng position) {
    if (!identical(_route, route)) _resetForRoute(route);
    final projection = _project(
      route.points,
      position,
      minimumAlongMeters: math.max(
        0,
        _alongRouteMeters - allowedBacktrackMeters,
      ),
      referenceAlongMeters: _alongRouteMeters,
    );
    _alongRouteMeters = math.max(
      _alongRouteMeters,
      projection.alongRouteMeters,
    );

    while (_stepIndex < _stepOffsets.length - 1 &&
        _alongRouteMeters + maneuverAdvanceMeters >= _stepOffsets[_stepIndex]) {
      _stepIndex++;
    }

    final maneuverOffset = _stepIndex < _stepOffsets.length
        ? _stepOffsets[_stepIndex]
        : _alongRouteMeters;
    final remainingMeters = math.max(
      0.0,
      route.distanceMeters - _alongRouteMeters,
    );
    // Prorata distance : simple et honnête tant qu'OSRM n'est pas requestionné.
    final remainingSeconds = route.distanceMeters <= 0
        ? 0.0
        : route.durationSeconds * remainingMeters / route.distanceMeters;

    final located = _locate(route.points, _alongRouteMeters);

    return RouteProgressSnapshot(
      alongRouteMeters: _alongRouteMeters,
      distanceToRouteMeters: projection.distanceToRouteMeters,
      stepIndex: _stepIndex,
      distanceToNextManeuverMeters: math.max(
        0.0,
        maneuverOffset - _alongRouteMeters,
      ),
      remainingRouteMeters: remainingMeters,
      remainingDurationSeconds: remainingSeconds,
      snappedPosition: located?.position,
      routeBearingDegrees: located?.bearingDegrees,
      segmentIndex: located?.segmentIndex ?? 0,
    );
  }

  /// Point de l'itinéraire situé à l'abscisse [along], avec le cap du
  /// segment qui le porte.
  _RouteLocation? _locate(List<LatLng> points, double along) {
    if (points.length < 2 || _cumulative.length != points.length) return null;
    final target = along.clamp(0.0, _cumulative.last);
    // Recherche dichotomique du segment [index, index + 1] contenant target.
    var low = 0;
    var high = points.length - 2;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_cumulative[middle + 1] < target) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    // Un segment de longueur nulle n'a pas de cap : on avance jusqu'au
    // premier segment mesurable.
    var index = low;
    while (index < points.length - 2 &&
        _cumulative[index + 1] - _cumulative[index] <= 0) {
      index++;
    }
    final a = points[index];
    final b = points[index + 1];
    final length = _cumulative[index + 1] - _cumulative[index];
    final fraction = length <= 0
        ? 0.0
        : ((target - _cumulative[index]) / length).clamp(0.0, 1.0);
    return _RouteLocation(
      position: LatLng(
        a.latitude + (b.latitude - a.latitude) * fraction,
        a.longitude + (b.longitude - a.longitude) * fraction,
      ),
      bearingDegrees: length <= 0 ? null : _bearing(a, b),
      segmentIndex: index,
    );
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

  void _resetForRoute(DrivingRoute route) {
    _route = route;
    _alongRouteMeters = 0;
    _stepIndex = 0;
    final cumulative = List<double>.filled(route.points.length, 0);
    for (var index = 1; index < route.points.length; index++) {
      cumulative[index] =
          cumulative[index - 1] +
          _distance(route.points[index - 1], route.points[index]);
    }
    _cumulative = cumulative;
    final offsets = <double>[];
    var minimum = 0.0;
    for (final step in route.steps) {
      final projected = _project(
        route.points,
        step.location,
        minimumAlongMeters: math.max(0, minimum - allowedBacktrackMeters),
        referenceAlongMeters: minimum,
      );
      final offset = math.max(minimum, projected.alongRouteMeters);
      offsets.add(offset);
      minimum = offset;
    }
    _stepOffsets = offsets;
  }

  _RouteProjection _project(
    List<LatLng> points,
    LatLng position, {
    required double minimumAlongMeters,
    required double referenceAlongMeters,
  }) {
    if (points.length < 2) {
      return const _RouteProjection(
        alongRouteMeters: 0,
        distanceToRouteMeters: double.infinity,
      );
    }

    const earthRadiusMeters = 6371000.0;
    final radians = math.pi / 180;
    final cosLatitude = math
        .cos(position.latitude * radians)
        .abs()
        .clamp(1e-6, 1.0);
    double x(LatLng point) =>
        (point.longitude - position.longitude) *
        radians *
        earthRadiusMeters *
        cosLatitude;
    double y(LatLng point) =>
        (point.latitude - position.latitude) * radians * earthRadiusMeters;

    var bestDistanceSquared = double.infinity;
    var bestAlong = minimumAlongMeters;
    var bestReferenceDelta = double.infinity;
    var cumulative = 0.0;
    for (var index = 0; index < points.length - 1; index++) {
      final a = points[index];
      final b = points[index + 1];
      final length = _cumulative.length == points.length
          ? _cumulative[index + 1] - _cumulative[index]
          : _distance(a, b).toDouble();
      final segmentEnd = cumulative + length;
      if (segmentEnd + allowedBacktrackMeters < minimumAlongMeters) {
        cumulative = segmentEnd;
        continue;
      }

      final ax = x(a);
      final ay = y(a);
      final bx = x(b);
      final by = y(b);
      final dx = bx - ax;
      final dy = by - ay;
      final squaredLength = dx * dx + dy * dy;
      final fraction = squaredLength == 0
          ? 0.0
          : (-(ax * dx + ay * dy) / squaredLength).clamp(0.0, 1.0);
      final projectedAlong = cumulative + length * fraction;
      if (projectedAlong + allowedBacktrackMeters < minimumAlongMeters) {
        cumulative = segmentEnd;
        continue;
      }
      final qx = ax + fraction * dx;
      final qy = ay + fraction * dy;
      final distanceSquared = qx * qx + qy * qy;
      final distanceMeters = math.sqrt(distanceSquared);
      final bestDistanceMeters = math.sqrt(bestDistanceSquared);
      // Aux croisements et au point commun d'une boucle, plusieurs segments
      // peuvent être presque équidistants. On choisit alors l'abscisse la plus
      // proche de la progression connue au lieu de sauter arbitrairement vers
      // la fin de l'itinéraire. Reculer est moins plausible qu'avancer : après
      // un demi-tour, l'aller et le retour se superposent.
      final advance = projectedAlong - referenceAlongMeters;
      final referenceDelta = advance >= 0 ? advance : -3 * advance;
      final clearlyCloser = distanceMeters + 8 < bestDistanceMeters;
      final sameCorridor =
          (distanceMeters - bestDistanceMeters).abs() <= 8 &&
          referenceDelta < bestReferenceDelta;
      if (clearlyCloser || sameCorridor) {
        bestDistanceSquared = distanceSquared;
        bestAlong = projectedAlong;
        bestReferenceDelta = referenceDelta;
      }
      cumulative = segmentEnd;
    }

    return _RouteProjection(
      alongRouteMeters: bestAlong,
      distanceToRouteMeters: math.sqrt(bestDistanceSquared),
    );
  }
}

class _RouteLocation {
  const _RouteLocation({
    required this.position,
    required this.bearingDegrees,
    required this.segmentIndex,
  });

  final LatLng position;
  final double? bearingDegrees;
  final int segmentIndex;
}

class _RouteProjection {
  const _RouteProjection({
    required this.alongRouteMeters,
    required this.distanceToRouteMeters,
  });

  final double alongRouteMeters;
  final double distanceToRouteMeters;
}
