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
    this.againstRouteMeters = 0,
    this.awayDegrees,
    this.snappedPosition,
    this.routeBearingDegrees,
    this.segmentIndex = 0,
  });

  final double alongRouteMeters;
  final double distanceToRouteMeters;

  /// Ce que coûte de rouler à contresens de l'itinéraire, en mètres d'écart :
  /// zéro dans le bon sens ou sur le côté.
  final double againstRouteMeters;

  /// Angle entre le cap de la voiture et la route, là où elle devrait être ;
  /// `null` si son cap est inconnu.
  final double? awayDegrees;
  final int stepIndex;

  /// Distance restante avant le point de manœuvre de l'étape courante.
  /// Vaut 0 lorsque la manœuvre est atteinte ou dépassée.
  final double distanceToNextManeuverMeters;

  /// Distance restante jusqu'à la fin de l'itinéraire.
  final double remainingRouteMeters;

  /// Durée restante, d'après celle de chaque étape : on roule moins vite dans
  /// les premières rues que sur l'autoroute qui suit. Sans le trafic, que le
  /// calculateur ne connaît pas.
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

  /// Vrai tant que la voiture suit l'itinéraire : le HUD peut alors afficher
  /// la position recalée sans mentir.
  bool get isOnRoute =>
      distanceToRouteMeters + againstRouteMeters <= corridorMeters;

  /// Vrai quand on parcourt l'itinéraire à contresens.
  bool get isBackward => againstRouteMeters > corridorMeters;

  /// Vrai au bout : passer devant sa destination n'est pas la quitter.
  bool get isOver => remainingRouteMeters < 30;

  static const corridorMeters = 35.0;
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

  /// Durée restante au début de chaque étape, puis à l'arrivée.
  List<({double along, double left})> _timetable = const [];

  /// Abscisse cumulée de chaque point de l'itinéraire (même longueur que
  /// `route.points`), calculée une fois par itinéraire.
  List<double> _cumulative = const [];

  /// Abscisse de la dernière mesure, et celle où la voiture en est depuis.
  double _alongRouteMeters = 0;
  double _reachedMeters = 0;
  LatLng? _lastPosition;
  int _stepIndex = 0;

  void reset() {
    _route = null;
    _stepOffsets = const [];
    _timetable = const [];
    _cumulative = const [];
    _alongRouteMeters = _reachedMeters = 0;
    _lastPosition = null;
    _stepIndex = 0;
    _leapSamples = 0;
  }

  /// Abscisse de la manœuvre de chaque étape, dans l'ordre des étapes.
  /// Vide tant qu'aucun itinéraire n'a été suivi.
  List<double> get stepOffsets => List.unmodifiable(_stepOffsets);

  /// Suit [route] depuis son départ, si ce n'est pas déjà le cas.
  void follow(DrivingRoute route) {
    if (!identical(_route, route)) _resetForRoute(route);
  }

  /// Rang du point du dernier itinéraire suivi le plus proche de l'abscisse
  /// [alongMeters].
  int pointIndexAt(double alongMeters) {
    var best = 0;
    for (var index = 1; index < _cumulative.length; index++) {
      if ((_cumulative[index] - alongMeters).abs() <
          (_cumulative[best] - alongMeters).abs()) {
        best = index;
      }
    }
    return best;
  }

  /// Point du dernier itinéraire suivi, à l'abscisse [alongMeters].
  LatLng? positionAt(double alongMeters) {
    final route = _route;
    return route == null ? null : _locate(route.points, alongMeters)?.position;
  }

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

  /// Le dernier itinéraire suivi, une fois faits ses [along] premiers mètres.
  DrivingRoute? remainderFrom(double along) {
    final route = _route;
    final here = route == null ? null : _locate(route.points, along);
    if (route == null || here == null || along <= 0) return route;
    final left = _secondsLeft(along);
    final current = _stepOffsets.lastIndexWhere((offset) => offset <= along);
    return DrivingRoute(
      points: [here.position, ...route.points.skip(here.segmentIndex + 1)],
      durationSeconds: left,
      distanceMeters: math.max(0, route.distanceMeters - along),
      steps: [
        for (final (index, step) in route.steps.indexed)
          if (index > current)
            step
          else if (index == current)
            // Ce qu'on en a déjà fait ne compte plus.
            step.startingAt(
              here.position,
              _stepOffsets[index] - along,
              left - _secondsLeft(_stepOffsets[index]),
            ),
      ],
    );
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
    follow(route);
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
          _stretchBeside(street, after: reached);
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
  RouteStretch? _stretchBeside(StreetSegment street, {required double after}) {
    final middle = _likeliest(
      _passagesNear(street.midpoint, from: after),
      (passage) => passage.along - after,
    );
    if (middle.distance > _servedWithinMeters) return null;
    final reach = street.lengthMeters / 2;
    return RouteStretch(
      math.max(after, middle.along - reach),
      math.max(after, middle.along + reach),
    );
  }

  /// [headingDegrees] : cap de la voiture quand elle roule. Un tour repasse
  /// souvent par la même rue : c'est lui qui dit de quel passage il s'agit.
  ///
  /// [aheadMeters] : chemin fait depuis la mesure, qui arrive avec un peu de
  /// retard : à 50 km/h, une demi-seconde vaut sept mètres. Dans un tunnel,
  /// c'est tout ce qu'on a parcouru depuis qu'elle date.
  RouteProgressSnapshot update(
    DrivingRoute route,
    LatLng position, {
    double? headingDegrees,
    double aheadMeters = 0,
  }) {
    follow(route);
    final passage = _match(position, headingDegrees);
    final away = headingDegrees == null
        ? null
        : _awayFrom(headingDegrees, position);
    _lastPosition = position;
    _alongRouteMeters = math.max(_alongRouteMeters, passage.along);
    final here = math.min(
      _cumulative.lastOrNull ?? 0,
      // Hors de l'itinéraire, on n'y avance plus.
      _alongRouteMeters +
          (passage.distance <= RouteProgressSnapshot.corridorMeters
              ? aheadMeters
              : 0),
    );
    if (here > _reachedMeters || _reachedMeters - here > _slackMeters) {
      _reachedMeters = here;
    }
    final along = _reachedMeters;

    while (_stepIndex > 0 &&
        along + maneuverAdvanceMeters < _stepOffsets[_stepIndex - 1]) {
      _stepIndex--;
    }
    while (_stepIndex < _stepOffsets.length - 1 &&
        along + maneuverAdvanceMeters >= _stepOffsets[_stepIndex]) {
      _stepIndex++;
    }

    final maneuverOffset = _stepIndex < _stepOffsets.length
        ? _stepOffsets[_stepIndex]
        : along;
    final located = _locate(route.points, along);

    return RouteProgressSnapshot(
      alongRouteMeters: along,
      distanceToRouteMeters: passage.distance,
      againstRouteMeters: _oppositeCost(headingDegrees, passage.dx, passage.dy),
      awayDegrees: away,
      stepIndex: _stepIndex,
      distanceToNextManeuverMeters: math.max(0.0, maneuverOffset - along),
      remainingRouteMeters: math.max(0.0, route.distanceMeters - along),
      remainingDurationSeconds: _secondsLeft(along),
      snappedPosition: located?.position,
      routeBearingDegrees: located?.bearingDegrees,
      segmentIndex: located?.segmentIndex ?? 0,
    );
  }

  /// Durée restante à l'abscisse [along].
  double _secondsLeft(double along) {
    for (var index = 1; index < _timetable.length; index++) {
      final from = _timetable[index - 1];
      final to = _timetable[index];
      if (along > to.along) continue;
      final length = to.along - from.along;
      if (length <= 0) return to.left;
      final done = ((along - from.along) / length).clamp(0.0, 1.0);
      return from.left + (to.left - from.left) * done;
    }
    return 0;
  }

  /// En arrière d'aussi peu, c'est le bruit du GPS : on ne bouge pas. De plus,
  /// c'est qu'on se croyait trop loin, au sortir d'un tunnel.
  static const _slackMeters = 40.0;

  /// Écart entre [heading] et la route, là où la voiture en serait si elle
  /// l'avait suivie : au carrefour manqué, le point le plus proche reste celui
  /// d'où l'on est parti tout droit.
  double? _awayFrom(double heading, LatLng position) {
    final last = _lastPosition;
    final points = _route?.points ?? const <LatLng>[];
    if (last == null || points.length < 2) return null;
    final here = _alongRouteMeters + _distance(last, position);
    double? least;
    for (var at = here - 8; at <= here + 12; at += 5) {
      final from = _locate(points, at - 4)?.position;
      final to = _locate(points, at + 4)?.position;
      if (from == null || to == null || from == to) continue;
      final turn = (_bearing(from, to) - heading + 540) % 360 - 180;
      least = math.min(least ?? 180, turn.abs());
    }
    return least;
  }

  /// Aucune voiture n'avance d'autant entre deux mesures : plus loin, c'est
  /// un raccourci, ou un passage voisin que le GPS confond avec celui-ci.
  static const _leapMeters = 60.0;

  /// Mesures de suite avant de croire à un raccourci…
  static const _leapSamplesRequired = 4;

  /// … sauf si l'on est aussi loin de l'endroit attendu : au sortir d'un
  /// tunnel, par exemple.
  static const _surelyElsewhereMeters = 100.0;

  int _leapSamples = 0;

  /// Endroit de l'itinéraire où se trouve la voiture.
  _RoutePassage _match(LatLng position, double? headingDegrees) {
    final passages = _passagesNear(
      position,
      from: math.max(0, _alongRouteMeters - allowedBacktrackMeters),
      handicap: (along, dx, dy) =>
          _leapCost(along - _alongRouteMeters) +
          _oppositeCost(headingDegrees, dx, dy),
    );
    // Reculer est moins plausible qu'avancer : après un demi-tour, l'aller et
    // le retour se superposent.
    double surprise(_RoutePassage passage) {
      final advance = passage.along - _alongRouteMeters;
      return advance >= 0 ? advance : -3 * advance;
    }

    final best = _likeliest(passages, surprise);
    final isReachable = passages.where(
      (passage) => passage.along <= _alongRouteMeters + _leapMeters,
    );
    if (best.along > _alongRouteMeters + _leapMeters &&
        isReachable.isNotEmpty) {
      final near = _likeliest(isReachable, surprise);
      _leapSamples++;
      if (_leapSamples < _leapSamplesRequired &&
          near.distance < _surelyElsewhereMeters) {
        return near;
      }
    }
    _leapSamples = 0;
    return best;
  }

  /// Bien plus loin sur l'itinéraire, un passage par la même rue ne se croit
  /// que si la voiture a vraiment quitté celui qu'elle suivait : elle a pu
  /// seulement dépasser un virage.
  static double _leapCost(double advanceMeters) =>
      (0.06 * (advanceMeters - 120)).clamp(0.0, 45.0);

  /// Coût, en mètres, d'un tronçon ([dx], [dy]) parcouru à contresens.
  static double _oppositeCost(double? headingDegrees, double dx, double dy) {
    final length = math.sqrt(dx * dx + dy * dy);
    if (headingDegrees == null || length == 0) return 0;
    final heading = headingDegrees * math.pi / 180;
    final alignment =
        (dx * math.sin(heading) + dy * math.cos(heading)) / length;
    return 60 * math.max(0.0, -alignment);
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
    _alongRouteMeters = _reachedMeters = 0;
    _lastPosition = null;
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
    // Un carrefour peut se franchir deux fois : la longueur des étapes dit
    // laquelle est la bonne.
    var expected = 0.0;
    for (final step in route.steps) {
      final passage = _likeliest(
        _passagesNear(
          step.location,
          from: math.max(0, minimum - allowedBacktrackMeters),
        ),
        (passage) => (passage.along - expected).abs(),
      );
      final offset = math.max(minimum, passage.along);
      offsets.add(offset);
      minimum = offset;
      expected = offset + step.distanceMeters;
    }
    _stepOffsets = offsets;
    _timetable = _timetableOf(route, offsets, cumulative.lastOrNull ?? 0);
  }

  static List<({double along, double left})> _timetableOf(
    DrivingRoute route,
    List<double> offsets,
    double length,
  ) {
    final total = route.durationSeconds;
    final timetable = [(along: length, left: 0.0)];
    var left = 0.0;
    for (var index = route.steps.length - 1; index >= 0; index--) {
      // La dernière est l'arrivée elle-même : plus rien à rouler.
      if (offsets[index] >= length) continue;
      left = math.min(total, left + route.steps[index].durationSeconds);
      timetable.add((along: offsets[index], left: left));
    }
    // Ce que les étapes ne disent pas se passe avant la première.
    timetable.add((along: 0, left: total));
    return timetable.reversed.toList();
  }

  /// Passages de l'itinéraire près de [position], après l'abscisse [from], du
  /// premier au dernier : il peut revenir plusieurs fois au même endroit.
  ///
  /// [handicap] ajoute à la distance ce qui rend un tronçon peu plausible,
  /// d'après son abscisse et sa direction.
  List<_RoutePassage> _passagesNear(
    LatLng position, {
    double from = 0,
    double Function(double along, double dx, double dy)? handicap,
  }) {
    final points = _route?.points ?? const <LatLng>[];
    // Projection équirectangulaire locale centrée sur la position : suffisante
    // aux distances urbaines et stable sans dépendance native.
    const metersPerDegreeLatitude = 111320.0;
    final metersPerDegreeLongitude =
        metersPerDegreeLatitude *
        math.cos(position.latitude * math.pi / 180).abs().clamp(0.0001, 1.0);
    double x(LatLng p) =>
        (p.longitude - position.longitude) * metersPerDegreeLongitude;
    double y(LatLng p) =>
        (p.latitude - position.latitude) * metersPerDegreeLatitude;

    final passages = <_RoutePassage>[];
    for (var index = 0; index < points.length - 1; index++) {
      final start = _cumulative[index];
      final length = _cumulative[index + 1] - start;
      if (start + length < from) continue;
      final ax = x(points[index]);
      final ay = y(points[index]);
      final dx = x(points[index + 1]) - ax;
      final dy = y(points[index + 1]) - ay;
      final squaredLength = dx * dx + dy * dy;
      if (squaredLength == 0) continue;
      final fraction = (-(ax * dx + ay * dy) / squaredLength).clamp(
        ((from - start) / length).clamp(0.0, 1.0),
        1.0,
      );
      final along = start + length * fraction;
      final qx = ax + fraction * dx;
      final qy = ay + fraction * dy;
      final distance = math.sqrt(qx * qx + qy * qy);
      final current = _RoutePassage(
        along: along,
        distance: distance,
        dx: dx,
        dy: dy,
        cost: distance + (handicap?.call(along, dx, dy) ?? 0),
      );
      if (passages.isEmpty || !current.continues(passages.last)) {
        passages.add(current);
      } else if (current.cost < passages.last.cost) {
        passages.last = current;
      }
    }
    return passages;
  }

  /// Entre deux passages presque aussi proches, le GPS ne tranche pas : on
  /// garde le moins surprenant.
  static _RoutePassage _likeliest(
    Iterable<_RoutePassage> passages,
    double Function(_RoutePassage passage) surprise,
  ) {
    if (passages.isEmpty) return _RoutePassage.none;
    final least = passages.map((passage) => passage.cost).reduce(math.min);
    return passages
        .where((passage) => passage.cost <= least + 8)
        .reduce((a, b) => surprise(b) < surprise(a) ? b : a);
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

/// Point d'un itinéraire, au plus près d'une position.
class _RoutePassage {
  const _RoutePassage({
    required this.along,
    required this.distance,
    required this.dx,
    required this.dy,
    required this.cost,
  });

  static const none = _RoutePassage(
    along: 0,
    distance: double.infinity,
    dx: 0,
    dy: 0,
    cost: double.infinity,
  );

  /// Abscisse sur l'itinéraire, et distance à la position.
  final double along;
  final double distance;

  /// Direction du tronçon : vers l'est, vers le nord.
  final double dx;
  final double dy;

  /// Distance, alourdie de ce qui rend ce tronçon peu plausible.
  final double cost;

  /// Vrai si l'on n'a pas quitté le passage [before] : à peine plus loin, sans
  /// avoir fait demi-tour.
  bool continues(_RoutePassage before) =>
      along - before.along < 30 && dx * before.dx + dy * before.dy > 0;
}
