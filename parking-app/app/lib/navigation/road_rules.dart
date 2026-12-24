/// Bout de route où rien ne change.
class RoadStretch {
  const RoadStretch({required this.end, this.speedLimit, this.isTunnel = false})
    : assert(speedLimit == null || speedLimit > 0);

  /// Où il finit, en mètres depuis le départ de l'itinéraire.
  final double end;

  /// Vitesse permise en km/h, `null` si la carte ne la dit pas.
  final int? speedLimit;
  final bool isTunnel;
}

/// Ce que la carte dit de la route le long d'un itinéraire : vitesse permise
/// et tunnels.
class RoadRules {
  const RoadRules(this.stretches);

  /// Dans l'ordre de l'itinéraire, le premier depuis son départ.
  final List<RoadStretch> stretches;

  /// Au-delà, la carte n'a pas encore été lue.
  double get knownUntil => stretches.lastOrNull?.end ?? 0;

  /// Vitesse permise en km/h à [meters] du départ ; `null` si on l'ignore.
  int? speedLimitAt(double meters) => _at(meters)?.speedLimit;

  bool isTunnelAt(double meters) => _at(meters)?.isTunnel ?? false;

  /// Les mêmes, prolongées de [next], qui commence là où elles s'arrêtent.
  RoadRules followedBy(RoadRules next) =>
      RoadRules([...stretches, ...next.stretches]);

  RoadStretch? _at(double meters) {
    if (meters < 0 || meters > knownUntil) return null;
    var low = 0;
    var high = stretches.length - 1;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (stretches[middle].end < meters) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return stretches.elementAtOrNull(low);
  }
}
