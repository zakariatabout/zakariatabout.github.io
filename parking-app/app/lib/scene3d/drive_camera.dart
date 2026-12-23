import 'dart:math' as math;
import 'dart:ui';

import 'drive_motion.dart';
import 'route_path.dart';
import 'scene_camera.dart';
import 'triangle_batch.dart';

/// Ce que la caméra doit montrer en ce moment.
enum DriveShot {
  /// On roule : loin devant.
  cruise,

  /// On cherche une place : les trottoirs de près.
  search,

  /// On est arrivé : la voiture et ce qui l'entoure.
  arrived,
}

/// Caméra qui suit la voiture : elle recule avec la vitesse, plonge sur les
/// carrefours et tourne la tête avant le volant.
class DriveCamera {
  final _distance = _Spring(300);
  final _pitch = _Spring(0);
  final _bearing = _Spring(0);
  final _anchor = _Spring(0.5);
  final _anchorX = _Spring(0.5);

  /// Écart entre le point visé et la voiture : nul en suivi.
  final _shiftX = _Spring(0);
  final _shiftY = _Spring(0);

  /// Temps depuis le dernier départ de caméra : elle prend son élan.
  double _since = 0;
  bool _hasStarted = false;

  /// Part de cette vue pour rejoindre la voiture.
  void startFrom(SceneCamera camera, {required double x, required double y}) {
    _hasStarted = true;
    _since = 0;
    _distance.reset(math.log(camera.distance));
    _pitch.reset(camera.pitch);
    _bearing.reset(camera.bearing);
    _anchor.reset(camera.anchor);
    _anchorX.reset(camera.anchorX);
    _shiftX.reset(camera.x - x);
    _shiftY.reset(camera.y - y);
  }

  /// Avance de [seconds] et rend la nouvelle vue. [turnIn] : distance avant la
  /// prochaine manœuvre, en mètres. [glance] : angle dont la caméra se tourne
  /// à côté de la route.
  SceneCamera advance(
    double seconds, {
    required DriveMotion motion,
    required Size size,
    RoutePath? path,
    double? turnIn,
    DriveShot shot = DriveShot.cruise,
    double glance = 0,
    double anchorX = 0.5,
    double anchor = 0.7,
  }) {
    final speed = motion.speed;
    var distance = switch (shot) {
      DriveShot.cruise => 122 + 5.6 * (speed - 6).clamp(0.0, 24.0),
      DriveShot.search => 104.0,
      DriveShot.arrived => 96.0,
    };
    var pitch = switch (shot) {
      DriveShot.cruise => 60 + 0.35 * (speed - 6).clamp(0.0, 18.0),
      DriveShot.search => 55.0,
      DriveShot.arrived => 52.0,
    };
    if (turnIn != null && shot != DriveShot.arrived) {
      // On voit tout le carrefour avant de s'y engager.
      final near = 1 - smoothStep(35, 120, turnIn);
      distance += (math.min(distance, 104) - distance) * near;
      pitch += (50 - pitch) * near;
    }
    // Un écran couché voit moins loin en hauteur : on se rapproche.
    if (size.width > size.height) distance *= 0.86;

    final along = motion.along;
    final double heading;
    if (path != null && along != null) {
      final ahead = 20 + 1.1 * speed;
      final road = path.bearingAt(along + ahead / 2, spread: ahead / 2);
      // Dans un demi-tour, la route part derrière : la voiture tourne d'abord.
      heading =
          motion.bearing +
          SceneCamera.turn(motion.bearing, road).clamp(-70.0, 70.0);
    } else {
      heading = motion.bearing;
    }

    if (!_hasStarted) {
      _hasStarted = true;
      _since = 10;
      _distance.reset(math.log(distance));
      _pitch.reset(pitch);
      _bearing.reset(heading);
      _anchor.reset(anchor);
      _anchorX.reset(anchorX);
    }
    _since += seconds;
    // Au départ, la caméra s'élance doucement au lieu de bondir.
    final eager = 0.35 + 0.65 * smoothStep(0, 2.2, _since);
    final bearing = _bearing.value;
    _bearing.advance(
      bearing + SceneCamera.turn(bearing, heading + glance),
      seconds,
      (shot == DriveShot.arrived ? 1.4 : 4.2) * eager,
    );
    _distance.advance(math.log(distance), seconds, 2.4 * eager);
    _pitch.advance(pitch, seconds, 2.4 * eager);
    _anchor.advance(anchor, seconds, 3 * eager);
    _anchorX.advance(anchorX, seconds, 3 * eager);
    _shiftX.advance(0, seconds, 3.4 * eager);
    _shiftY.advance(0, seconds, 3.4 * eager);
    return SceneCamera(
      x: motion.x + _shiftX.value,
      y: motion.y + _shiftY.value,
      distance: math.exp(_distance.value),
      pitch: _pitch.value,
      bearing: _bearing.value % 360,
      anchor: _anchor.value,
      anchorX: _anchorX.value,
    );
  }

  /// Vrai quand la caméra ne bouge plus.
  bool get isSettled => [
    _distance,
    _pitch,
    _bearing,
    _anchor,
    _anchorX,
    _shiftX,
    _shiftY,
  ].every((spring) => spring.isSettled);
}

/// Ressort sans rebond : rejoint sa cible vite et s'y pose.
class _Spring {
  _Spring(this.value);

  double value;
  double _velocity = 0;
  double _gap = 0;

  bool get isSettled => _gap.abs() < 0.002 && _velocity.abs() < 0.01;

  void reset(double value) {
    this.value = value;
    _velocity = 0;
    _gap = 0;
  }

  void advance(double target, double seconds, double stiffness) {
    final gap = value - target;
    final push = (_velocity + stiffness * gap) * seconds;
    final rest = math.exp(-stiffness * seconds);
    value = target + (gap + push) * rest;
    _velocity = (_velocity - stiffness * push) * rest;
    _gap = value - target;
  }
}
