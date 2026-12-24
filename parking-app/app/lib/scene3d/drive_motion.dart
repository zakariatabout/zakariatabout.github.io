import 'dart:math' as math;

import 'route_path.dart';
import 'scene_camera.dart';

/// Position mesurée, dans le repère de la scène.
class DriveFix {
  const DriveFix({
    required this.x,
    required this.y,
    required this.speed,
    required this.bearing,
    this.along,
  });

  final double x;
  final double y;

  /// Vitesse, en mètres par seconde.
  final double speed;
  final double bearing;

  /// Distance faite sur l'itinéraire ; null quand on n'est pas dessus.
  final double? along;
}

/// Fait rouler la voiture sans à-coups entre deux mesures.
///
/// Un GPS donne une position par seconde. Plutôt que de la rejoindre puis
/// d'attendre la suivante, la voiture continue à la vitesse mesurée et corrige
/// son avance ou son retard en roulant, comme si de rien n'était.
class DriveMotion {
  /// Sans nouvelle mesure, on continue sur sa lancée ce temps-là…
  static const _coastSeconds = 2.5;

  /// … puis on ralentit jusqu'à l'arrêt pendant celui-ci.
  static const _brakeSeconds = 1.5;

  /// Au-delà de cet écart ce n'est plus un déplacement : on s'y transporte.
  static const _jumpMeters = 120.0;

  /// Au-delà de celui-ci, au sortir d'un tunnel, rattraper en roulant serait
  /// trop long : on y glisse.
  static const _glideMeters = 45.0;

  RoutePath? _path;
  DriveFix? _fix;
  double _age = 0;
  double _rate = 0;

  /// Où la voiture devrait être maintenant.
  double _expectedAlong = 0;
  double _expectedX = 0;
  double _expectedY = 0;

  double _along = 0;
  double _baseX = 0;
  double _baseY = 0;
  double _speed = 0;

  /// Écart avec la position montrée au dernier changement d'itinéraire : il se
  /// résorbe en roulant.
  double _offsetX = 0;
  double _offsetY = 0;

  double x = 0;
  double y = 0;
  double bearing = 0;

  /// Vitesse à laquelle la voiture avance à l'écran.
  double get speed => _speed;

  /// Vrai quand le conducteur ralentit nettement, ou qu'il est à l'arrêt.
  bool get isBraking => _isBraking;
  bool _isBraking = true;

  /// Distance faite sur l'itinéraire, ou null hors de lui.
  double? get along => _isOnPath ? _along : null;

  bool get hasPosition => _fix != null;
  bool get _isOnPath => _path != null && _fix?.along != null;

  /// Vrai quand plus rien ne bouge : inutile de redessiner.
  bool get isSettled =>
      _fix == null ||
      _speed < 0.05 &&
          _rate * _coasting < 0.05 &&
          _offsetX.abs() + _offsetY.abs() < 0.05 &&
          (_isOnPath
              ? _expectedAlong - _along < 0.1
              : (_expectedX - _baseX).abs() + (_expectedY - _baseY).abs() <
                    0.1);

  double get _coasting =>
      1 - ((_age - _coastSeconds) / _brakeSeconds).clamp(0.0, 1.0);

  /// Change d'itinéraire sans déplacer la voiture à l'écran.
  void follow(RoutePath? path) {
    if (identical(path, _path)) return;
    _path = path;
    // La distance faite se compte désormais sur un autre tracé.
    if (_fix case final fix? when fix.along != null) {
      _fix = DriveFix(
        x: fix.x,
        y: fix.y,
        speed: fix.speed,
        bearing: fix.bearing,
      );
      _expectedX = _baseX = x;
      _expectedY = _baseY = y;
      _offsetX = _offsetY = 0;
    }
  }

  /// Nouvelle mesure. [jump] y place la voiture d'un coup.
  void add(DriveFix fix, {bool jump = false}) {
    final previous = _fix;
    final gap = _age;
    final wasOnPath = _isOnPath;
    _fix = fix;
    final isAdrift =
        _isOnPath && wasOnPath && (fix.along! - _along).abs() > _glideMeters;
    _age = 0;
    _rate = fix.speed;
    // Se lit sur la vitesse mesurée : celle de l'écran corrige aussi les
    // petits écarts du GPS.
    _isBraking =
        fix.speed < 0.5 ||
        previous != null &&
            gap > 0.05 &&
            (previous.speed - fix.speed) / gap > 1.1;
    if (previous != null && gap > 0.15 && gap < 4) {
      // Certains récepteurs annoncent une vitesse bien trop basse, et la
      // démonstration défile plus vite qu'elle ne le dit.
      final advance = fix.along != null && previous.along != null
          ? fix.along! - previous.along!
          : _distance(fix.x - previous.x, fix.y - previous.y);
      final measured = advance / gap;
      if (measured > 1.5 * fix.speed &&
          measured < 60 &&
          fix.speed > 0.5 &&
          !isAdrift) {
        _rate = measured;
      }
    }
    _expectedX = fix.x;
    _expectedY = fix.y;
    if (fix.along case final along?) _expectedAlong = along;

    final isFar =
        previous == null ||
        jump ||
        _distance(fix.x - x, fix.y - y) > _jumpMeters;
    if (isFar) {
      _along = fix.along ?? 0;
      _baseX = fix.x;
      _baseY = fix.y;
      _offsetX = _offsetY = 0;
      _speed = fix.speed;
      bearing = _isOnPath ? _path!.bearingAt(_along, spread: 5) : fix.bearing;
      _place();
      return;
    }
    if (_isOnPath != wasOnPath || isAdrift) {
      // On quitte l'itinéraire, ou on y revient : l'écart s'effacera.
      final (shownX, shownY) = (x, y);
      _along = fix.along ?? 0;
      _baseX = fix.x;
      _baseY = fix.y;
      _offsetX = _offsetY = 0;
      _place();
      _offsetX = shownX - x;
      _offsetY = shownY - y;
      x = shownX;
      y = shownY;
    }
  }

  void advance(double seconds) {
    final fix = _fix;
    if (fix == null || seconds <= 0) return;
    _age += seconds;
    final rate = _rate * _coasting;
    if (_isOnPath) {
      final path = _path!;
      _expectedAlong = math.min(path.length, _expectedAlong + rate * seconds);
      final late = _expectedAlong - _along;
      // En avance, on ralentit ; on ne recule jamais.
      final wanted = math.max(0.0, rate + late / 1.4);
      _speed += (wanted - _speed) * _blend(seconds, 0.3);
      _along = math.min(path.length, _along + _speed * seconds);
    } else {
      final heading = fix.bearing * math.pi / 180;
      _expectedX += math.sin(heading) * rate * seconds;
      _expectedY += math.cos(heading) * rate * seconds;
      final pull = _blend(seconds, 0.45);
      final stepX = (_expectedX - _baseX) * pull;
      final stepY = (_expectedY - _baseY) * pull;
      _baseX += stepX;
      _baseY += stepY;
      _speed = _distance(stepX, stepY) / seconds;
    }
    final rest = math.exp(-seconds / 0.6);
    _offsetX *= rest;
    _offsetY *= rest;
    _place();
    final heading = _isOnPath
        ? _path!.bearingAt(_along, spread: 5)
        : fix.bearing;
    bearing =
        (bearing +
            SceneCamera.turn(bearing, heading) *
                _blend(seconds, _isOnPath ? 0.1 : 0.35)) %
        360;
  }

  void _place() {
    if (_isOnPath) {
      final (pathX, pathY) = _path!.at(_along);
      _baseX = pathX;
      _baseY = pathY;
    }
    x = _baseX + _offsetX;
    y = _baseY + _offsetY;
  }

  /// Part du chemin faite en [seconds] vers une cible rejointe en [time].
  static double _blend(double seconds, double time) =>
      1 - math.exp(-seconds / time);

  static double _distance(double dx, double dy) => math.sqrt(dx * dx + dy * dy);
}
