/// Distance jusqu'à la manœuvre, à chaque instant entre deux mesures du GPS :
/// elle diminue comme on roule, au lieu de sauter une fois par seconde.
class ManeuverCountdown {
  /// Sans nouvelle mesure, elle s'arrête là : on ne sait plus.
  static const longest = Duration(milliseconds: 1600);

  /// Une mesure un peu en arrière ne fait pas remonter les chiffres.
  static const _slackMeters = 15.0;

  Object? _maneuver;
  double _meters = 0;
  double _speed = 0;

  /// Dernière distance montrée pour cette manœuvre.
  double? _shown;

  /// Nouvelle mesure : [meters] avant [maneuver], à [speed] mètres par seconde.
  void measure(
    Object? maneuver, {
    required double meters,
    required double speed,
  }) {
    final shown = _shown;
    if (!identical(maneuver, _maneuver) ||
        shown != null && meters > shown + _slackMeters) {
      _shown = null;
    }
    _maneuver = maneuver;
    _meters = meters;
    _speed = speed.isFinite && speed > 0 ? speed : 0;
  }

  /// Distance à montrer, [elapsed] après la dernière mesure.
  double metersAfter(Duration elapsed) {
    final seconds =
        (elapsed < longest ? elapsed : longest).inMicroseconds / 1e6;
    var meters = _meters - _speed * seconds;
    if (meters < 0) meters = 0;
    final shown = _shown;
    return _shown = shown != null && shown < meters ? shown : meters;
  }
}
