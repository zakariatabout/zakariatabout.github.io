/// Chemin que la voiture a dû faire sur son itinéraire depuis que le GPS s'est
/// tu : un tunnel ne l'arrête pas.
///
/// On suppose qu'elle garde son allure. C'est une estimation : elle s'arrête
/// peu après la sortie du tunnel ou, à ciel ouvert, à la première manœuvre, que
/// le conducteur a pu ne pas suivre.
class DeadReckoning {
  DeadReckoning({required this.speedMetersPerSecond, required this.toManeuver});

  /// Au pas, la voiture a pu s'arrêter : on ne suppose rien.
  static const _slowest = 3.0;

  /// À ciel ouvert, un GPS qui se tait plus longtemps est perdu.
  static const _openSky = Duration(seconds: 10);

  /// À la sortie, il lui faut quelques secondes pour se retrouver.
  static const _afterTunnel = 250.0;

  /// Au-delà, un ralentissement a pu tout fausser.
  static const _longest = Duration(minutes: 5);

  /// Allure à la dernière mesure.
  final double speedMetersPerSecond;

  /// Distance, depuis cette mesure, jusqu'à la manœuvre suivante.
  final double toManeuver;

  double? _lastCovered;

  /// Vrai dès qu'on a roulé sous un tunnel depuis la dernière mesure.
  bool get isInTunnel => _lastCovered != null;

  /// Mètres faits après [silence] ; null quand on ne peut plus le dire.
  /// [isCovered] dit si l'itinéraire est sous un tunnel, tant de mètres après
  /// la dernière mesure.
  double? metersAfter(
    Duration silence, {
    required bool Function(double meters) isCovered,
  }) {
    if (!(speedMetersPerSecond > _slowest) || silence > _longest) return null;
    final meters = speedMetersPerSecond * silence.inMicroseconds / 1e6;
    if (isCovered(meters)) {
      _lastCovered = meters;
      return meters;
    }
    if (_lastCovered case final covered?) {
      return meters - covered <= _afterTunnel ? meters : null;
    }
    return silence < _openSky && meters <= toManeuver ? meters : null;
  }
}
