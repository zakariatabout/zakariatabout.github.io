import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:latlong2/latlong.dart';

/// Pose du véhicule en guidage : où il est, vers où il regarde, et à quel
/// zoom la caméra doit le suivre.
class NavPose {
  const NavPose({
    required this.position,
    required this.bearingDegrees,
    required this.zoom,
  });

  final LatLng position;
  final double bearingDegrees;
  final double zoom;
}

/// Lisse la pose du véhicule entre deux mesures GPS.
///
/// Un GPS donne une position par seconde : afficher ces sauts tels quels
/// fait avancer la flèche par à-coups. Ce lisseur rejoint la dernière mesure
/// par amortissement exponentiel, image par image, pour un glissement
/// continu quelle que soit la cadence des mesures. Le ticker s'arrête dès que
/// la pose a convergé : aucun rafraîchissement à l'arrêt.
class NavPoseAnimator {
  NavPoseAnimator({
    required TickerProvider vsync,
    required this.onPose,
    this.timeConstant = const Duration(milliseconds: 320),
  }) {
    _ticker = vsync.createTicker(_onTick);
  }

  /// Appelé à chaque nouvelle pose lissée.
  final void Function(NavPose pose) onPose;

  /// Constante de temps de l'amortissement (≈ 63 % du chemin parcouru).
  final Duration timeConstant;

  /// Vrai quand l'utilisateur préfère les animations réduites : la pose
  /// saute directement à la mesure.
  bool reduceMotion = false;

  late final Ticker _ticker;
  NavPose? _current;
  NavPose? _target;
  Duration _lastElapsed = Duration.zero;

  NavPose? get current => _current;

  /// Fixe la nouvelle cible. [jump] saute sans animation (première mesure,
  /// reprise après une longue coupure).
  void setTarget(NavPose target, {bool jump = false}) {
    _target = target;
    final current = _current;
    if (jump || reduceMotion || current == null || _isFar(current, target)) {
      _ticker.stop();
      _current = target;
      onPose(target);
      return;
    }
    if (!_ticker.isActive) {
      _lastElapsed = Duration.zero;
      _ticker.start();
    }
  }

  void stop() {
    _ticker.stop();
    _current = null;
    _target = null;
  }

  void dispose() => _ticker.dispose();

  /// Un saut de plus de 250 m n'est pas un déplacement : on téléporte.
  static bool _isFar(NavPose a, NavPose b) {
    const metersPerDegree = 111320.0;
    final dLat = (a.position.latitude - b.position.latitude) * metersPerDegree;
    final dLon =
        (a.position.longitude - b.position.longitude) *
        metersPerDegree *
        math.cos(a.position.latitude * math.pi / 180);
    return dLat * dLat + dLon * dLon > 250 * 250;
  }

  void _onTick(Duration elapsed) {
    final current = _current;
    final target = _target;
    if (current == null || target == null) {
      _ticker.stop();
      return;
    }
    final dt =
        (elapsed - _lastElapsed).inMicroseconds /
        Duration.microsecondsPerSecond;
    _lastElapsed = elapsed;
    if (dt <= 0) return;
    final tau = timeConstant.inMicroseconds / Duration.microsecondsPerSecond;
    final blend = 1 - math.exp(-dt / tau);

    var bearingDelta = (target.bearingDegrees - current.bearingDegrees) % 360;
    if (bearingDelta > 180) bearingDelta -= 360;
    if (bearingDelta < -180) bearingDelta += 360;

    final next = NavPose(
      position: LatLng(
        current.position.latitude +
            (target.position.latitude - current.position.latitude) * blend,
        current.position.longitude +
            (target.position.longitude - current.position.longitude) * blend,
      ),
      bearingDegrees: (current.bearingDegrees + bearingDelta * blend) % 360,
      zoom: current.zoom + (target.zoom - current.zoom) * blend,
    );

    final settled =
        (target.position.latitude - next.position.latitude).abs() < 2e-7 &&
        (target.position.longitude - next.position.longitude).abs() < 2e-7 &&
        bearingDelta.abs() < 0.2 &&
        (target.zoom - next.zoom).abs() < 0.005;
    if (settled) {
      _ticker.stop();
      _current = target;
      onPose(target);
      return;
    }
    _current = next;
    onPose(next);
  }
}
