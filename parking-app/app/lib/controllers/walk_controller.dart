import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../navigation/foot_guide.dart';
import '../services/compass.dart';
import '../services/haptics_service.dart';
import '../services/location_service.dart';
import '../services/walking_route_service.dart';

typedef WalkingRouteFetcher =
    Future<WalkingRoute?> Function(LatLng from, LatLng to);

/// Une marche en cours, vers sa voiture ou vers sa destination.
class WalkController extends ChangeNotifier {
  WalkController({
    required this.target,
    required this.isToCar,
    required this._compass,
    this._fetchRoute,
    DateTime Function()? clock,
  }) : _guide = FootGuide(target),
       _clock = clock ?? DateTime.now {
    _compass.addListener(_onCompass);
  }

  final LatLng target;

  /// Vrai vers la voiture garée, faux vers la destination.
  final bool isToCar;

  final FootGuide _guide;
  final WalkingRouteFetcher? _fetchRoute;
  final DateTime Function() _clock;

  /// Ce que dit la boussole, en degrés depuis le nord ; `null` sans elle.
  final ValueListenable<double?> _compass;

  static const _distance = Distance(roundResult: false);

  FootDirection? _direction;

  /// Où aller ; `null` tant qu'on ne sait pas où l'on est.
  FootDirection? get direction => _direction;

  WalkingRoute? _route;

  /// Ce qui reste du chemin, le lieu au bout ; vide tant qu'il n'est pas connu.
  List<LatLng> get ahead => _ahead;
  List<LatLng> _ahead = const [];
  double _aheadFrom = 0;

  double? _marchHeading;

  /// Vers où est tourné le téléphone, en degrés depuis le nord : ce que dit la
  /// boussole ou, sans elle, la direction de la marche.
  double? get heading => _compass.value ?? _marchHeading;

  /// Angle dont il faut tourner, en degrés, négatif vers la gauche ; `null` si
  /// l'on ne sait pas vers où est tourné le téléphone.
  double? get turn {
    final (direction, heading) = (_direction, this.heading);
    return direction == null || heading == null
        ? null
        : shortestTurn(heading, direction.bearing);
  }

  /// En deçà, on va dans la bonne direction.
  static const aheadDegrees = 20.0;

  /// Durée de ce qui reste, à l'allure du chemin.
  Duration? get timeLeft {
    final (direction, route) = (_direction, _route);
    if (direction == null) return null;
    // 4,7 km/h, comme partout dans l'app.
    final pace = route == null || route.seconds <= 0 || route.meters <= 0
        ? 1.3
        : route.meters / route.seconds;
    return Duration(seconds: (direction.meters / pace).round());
  }

  void _onCompass() {
    _feelDirection();
    notifyListeners();
  }

  // ── Marche ──────────────────────────────────────────────────────────────

  LocationSample? _last;
  LatLng? _steadyFrom;

  /// À moins, la direction entre deux mesures ne veut rien dire.
  static const _shortestLeg = 9.0;

  void moveTo(LocationSample sample) {
    _last = sample;
    final from = _steadyFrom;
    if (from == null) {
      _steadyFrom = sample.position;
    } else if (_distance(from, sample.position) >=
        _shortestLeg + sample.accuracyMeters / 2) {
      _marchHeading = _distance.bearing(from, sample.position) % 360;
      _steadyFrom = sample.position;
    }
    _update();
    _askRoute();
  }

  void _update() {
    final sample = _last;
    if (sample == null) return;
    final before = _direction;
    final direction = _direction = _guide.read(
      sample.position,
      accuracy: sample.accuracyMeters,
    );
    // Le trait se raccourcit par petits bouts : inutile de le refaire à chaque
    // pas.
    if (_route != null &&
        (_ahead.isEmpty || (direction.along - _aheadFrom).abs() > 5)) {
      _aheadFrom = direction.along;
      _ahead = _guide.ahead(_aheadFrom);
    }
    _feelApproach(before, direction);
    _feelDirection();
    notifyListeners();
  }

  // ── Chemin ──────────────────────────────────────────────────────────────

  bool _isAsking = false;
  DateTime? _askedAt;
  bool _isDisposed = false;

  /// Un autre chemin ne se demande pas plus souvent.
  static const _betweenAsks = Duration(seconds: 12);

  /// Plus près, la flèche suffit.
  static const _tooClose = 40.0;

  Future<void> _askRoute() async {
    final (fetch, sample, direction) = (_fetchRoute, _last, _direction);
    final askedAt = _askedAt;
    if (fetch == null ||
        sample == null ||
        direction == null ||
        _isAsking ||
        direction.meters < _tooClose ||
        _route != null && !direction.isAstray ||
        askedAt != null && _clock().difference(askedAt) < _betweenAsks) {
      return;
    }
    _isAsking = true;
    _askedAt = _clock();
    final WalkingRoute? route;
    try {
      route = await fetch(sample.position, target);
    } catch (_) {
      return;
    } finally {
      _isAsking = false;
    }
    if (_isDisposed || route == null) return;
    _route = route;
    _guide.route = route;
    _ahead = const [];
    _update();
  }

  // ── Vibrations ──────────────────────────────────────────────────────────

  bool _wasAhead = false;

  /// Un cran quand le téléphone se tourne du bon côté : on peut marcher sans
  /// regarder l'écran.
  void _feelDirection() {
    final turn = this.turn;
    if (turn == null || (_direction?.isThere ?? true)) return;
    final isAhead = turn.abs() <= (_wasAhead ? 35 : aheadDegrees);
    if (isAhead && !_wasAhead) Haptics.light();
    _wasAhead = isAhead;
  }

  /// Un cran tous les dix mètres sur la fin, puis un plus fort à l'arrivée.
  void _feelApproach(FootDirection? before, FootDirection now) {
    if (before == null) return;
    if (now.isThere) {
      if (!before.isThere) Haptics.medium();
    } else if (now.meters < 60 && now.meters ~/ 10 < before.meters ~/ 10) {
      Haptics.selection();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _compass.removeListener(_onCompass);
    super.dispose();
  }
}
