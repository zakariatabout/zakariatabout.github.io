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
  mergeLeft,
  mergeRight,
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
      this == mergeLeft ||
      this == rampLeft ||
      this == arriveLeft;
}

/// Classe une manœuvre OSRM normalisée (`type` ou `type:modifier`).
ManeuverKind maneuverKindOf(String? maneuver) {
  if (maneuver == null || maneuver.isEmpty) return ManeuverKind.straight;
  final separator = maneuver.indexOf(':');
  final type = separator == -1 ? maneuver : maneuver.substring(0, separator);
  final modifier = separator == -1 ? null : maneuver.substring(separator + 1);
  ManeuverKind toward({
    required ManeuverKind left,
    required ManeuverKind right,
    ManeuverKind ahead = ManeuverKind.straight,
  }) {
    if (modifier == null) return ahead;
    if (modifier == 'uturn') return ManeuverKind.uTurn;
    if (modifier.contains('left')) return left;
    return modifier.contains('right') ? right : ahead;
  }

  switch (type) {
    case 'depart':
      return ManeuverKind.depart;
    case 'arrive':
      return toward(
        left: ManeuverKind.arriveLeft,
        right: ManeuverKind.arriveRight,
        ahead: ManeuverKind.arrive,
      );
    case 'roundabout' || 'rotary':
      return ManeuverKind.roundabout;
    // La voie du milieu d'une fourche à trois branches va tout droit.
    case 'fork':
      return toward(left: ManeuverKind.forkLeft, right: ManeuverKind.forkRight);
    case 'merge':
      return toward(
        left: ManeuverKind.mergeLeft,
        right: ManeuverKind.mergeRight,
      );
    case 'on ramp' || 'off ramp':
      return toward(left: ManeuverKind.rampLeft, right: ManeuverKind.rampRight);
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
/// [street] est la voie sur laquelle on s'engage, telle qu'elle suit « sur » ;
/// [exit] le rang de sortie d'un rond-point lorsqu'OSRM le fournit. [exitNumber]
/// et [toward] sont le numéro et la première direction du panneau.
String maneuverInstruction(
  String type,
  String? modifier,
  String? street, {
  int? exit,
  String? exitNumber,
  String? toward,
}) {
  final direction = toward == null ? '' : ', direction $toward';
  final road = street == null || street.isEmpty ? direction : ' sur $street';
  // Au bord d'une voie rapide, c'est le panneau qu'on lit, pas une plaque.
  final signed = direction.isEmpty ? road : direction;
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
  }
  if (modifier == 'uturn') return 'Faites demi-tour$road';

  switch (type) {
    case 'merge':
      return side == null ? 'Insérez-vous$road' : 'Insérez-vous à $side$road';
    case 'fork':
      return side == null ? 'Continuez tout droit$road' : 'Restez à $side$road';
    case 'on ramp':
      return side == null
          ? 'Prenez la bretelle$signed'
          : 'Prenez la bretelle à $side$signed';
    case 'off ramp':
      final number = exitNumber == null ? '' : ' $exitNumber';
      return side == null
          ? 'Prenez la sortie$number$signed'
          : 'Prenez la sortie$number à $side$signed';
    case 'end of road':
      return side == null
          ? 'Au bout de la rue, continuez$road'
          : 'Au bout de la rue, tournez à $side$road';
    case 'continue':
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
    'straight' => 'Continuez tout droit$road',
    _ => 'Continuez$road',
  };
}
