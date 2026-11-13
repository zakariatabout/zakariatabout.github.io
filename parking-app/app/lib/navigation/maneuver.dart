/// Vocabulaire de manœuvres de ParkRadar, dérivé des types OSRM.
///
/// Le HUD (flèche dessinée), la voix et les tests partagent cette seule
/// classification : une manœuvre OSRM inconnue retombe sur [straight], jamais
/// sur une flèche trompeuse.
enum ManeuverKind {
  depart,
  straight,
  slightLeft,
  left,
  sharpLeft,
  slightRight,
  right,
  sharpRight,
  uTurn,
  roundabout,
  forkLeft,
  forkRight,
  merge,
  rampLeft,
  rampRight,
  arrive,
  arriveLeft,
  arriveRight;

  bool get isArrival =>
      this == arrive || this == arriveLeft || this == arriveRight;

  /// Vrai si la manœuvre part vers la gauche (sert au miroir des icônes).
  bool get isLeftward =>
      this == slightLeft ||
      this == left ||
      this == sharpLeft ||
      this == forkLeft ||
      this == rampLeft ||
      this == arriveLeft;
}

/// Classe une manœuvre OSRM normalisée (`type` ou `type:modifier`).
ManeuverKind maneuverKindOf(String? maneuver) {
  if (maneuver == null || maneuver.isEmpty) return ManeuverKind.straight;
  final separator = maneuver.indexOf(':');
  final type = separator == -1 ? maneuver : maneuver.substring(0, separator);
  final modifier = separator == -1 ? null : maneuver.substring(separator + 1);
  final toLeft = modifier != null && modifier.contains('left');
  final toRight = modifier != null && modifier.contains('right');

  switch (type) {
    case 'depart':
      return ManeuverKind.depart;
    case 'arrive':
      if (toLeft) return ManeuverKind.arriveLeft;
      if (toRight) return ManeuverKind.arriveRight;
      return ManeuverKind.arrive;
    case 'roundabout' || 'rotary':
      return ManeuverKind.roundabout;
    case 'fork':
      return toLeft ? ManeuverKind.forkLeft : ManeuverKind.forkRight;
    case 'merge':
      return ManeuverKind.merge;
    case 'on ramp' || 'off ramp':
      return toLeft ? ManeuverKind.rampLeft : ManeuverKind.rampRight;
  }

  return switch (modifier) {
    'uturn' => ManeuverKind.uTurn,
    'sharp left' => ManeuverKind.sharpLeft,
    'left' => ManeuverKind.left,
    'slight left' => ManeuverKind.slightLeft,
    'sharp right' => ManeuverKind.sharpRight,
    'right' => ManeuverKind.right,
    'slight right' => ManeuverKind.slightRight,
    _ => ManeuverKind.straight,
  };
}

/// « 1re », « 2e », « 3e »… pour les sorties de rond-point.
String frenchOrdinal(int rank) => rank == 1 ? '1re' : '${rank}e';

/// Variante prononçable de [frenchOrdinal] pour la synthèse vocale.
String frenchSpokenOrdinal(int rank) => switch (rank) {
  1 => 'première',
  2 => 'deuxième',
  3 => 'troisième',
  4 => 'quatrième',
  5 => 'cinquième',
  6 => 'sixième',
  7 => 'septième',
  8 => 'huitième',
  _ => '$rankᵉ',
};

/// Formulation courte d'une manœuvre OSRM, en français.
///
/// [street] est la voie sur laquelle on s'engage ; [exit] le rang de sortie
/// d'un rond-point lorsqu'OSRM le fournit.
String maneuverInstruction(
  String type,
  String? modifier,
  String? street, {
  int? exit,
}) {
  final road = street == null || street.isEmpty ? '' : ' sur $street';
  final side = switch (modifier) {
    'left' || 'sharp left' || 'slight left' => 'gauche',
    'right' || 'sharp right' || 'slight right' => 'droite',
    _ => null,
  };

  switch (type) {
    case 'depart':
      return 'Démarrez$road';
    case 'arrive':
      return side == null
          ? 'Vous êtes arrivé'
          : 'Vous êtes arrivé, sur votre $side';
    case 'roundabout' || 'rotary':
      return exit == null || exit < 1
          ? 'Prenez le rond-point$road'
          : 'Au rond-point, prenez la ${frenchOrdinal(exit)} sortie$road';
    case 'exit roundabout' || 'exit rotary':
      return 'Sortez du rond-point$road';
    case 'merge':
      return 'Insérez-vous$road';
    case 'fork':
      return side == 'gauche' ? 'Restez à gauche$road' : 'Restez à droite$road';
    case 'on ramp':
      return side == null
          ? 'Prenez la bretelle$road'
          : 'Prenez la bretelle à $side$road';
    case 'off ramp':
      return side == null
          ? 'Prenez la sortie$road'
          : 'Prenez la sortie à $side$road';
    case 'end of road':
      return side == null
          ? 'Au bout de la rue, continuez$road'
          : 'Au bout de la rue, tournez à $side$road';
    case 'continue' || 'new name' || 'notification':
      if (modifier == 'uturn') return 'Faites demi-tour$road';
      if (modifier == 'slight left' || modifier == 'slight right') {
        return 'Serrez à $side$road';
      }
      if (side != null && modifier != null && !modifier.startsWith('slight')) {
        return 'Tournez à $side$road';
      }
      return 'Continuez$road';
  }

  return switch (modifier) {
    'slight left' || 'slight right' => 'Serrez à $side$road',
    'sharp left' || 'sharp right' => 'Tournez franchement à $side$road',
    'left' || 'right' => 'Tournez à $side$road',
    'uturn' => 'Faites demi-tour$road',
    'straight' => 'Continuez tout droit$road',
    _ => 'Continuez$road',
  };
}
