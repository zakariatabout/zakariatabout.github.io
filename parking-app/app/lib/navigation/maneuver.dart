import '../l10n/l10n.dart';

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

/// Une manœuvre OSRM en quelques mots, sans la voie ni la direction.
///
/// [exit] est le rang de sortie d'un rond-point, lorsqu'OSRM le fournit ;
/// [exitNumber] le numéro écrit sur le panneau.
String maneuverWords(
  String type,
  String? modifier, {
  int? exit,
  String? exitNumber,
}) {
  final isLeft = switch (modifier) {
    'left' || 'sharp left' || 'slight left' => true,
    'right' || 'sharp right' || 'slight right' => false,
    _ => null,
  };

  switch (type) {
    case 'depart':
      return tr('Démarrez');
    case 'arrive':
      return switch (isLeft) {
        null => tr('Vous êtes arrivé'),
        true => tr('Vous êtes arrivé, sur votre gauche'),
        false => tr('Vous êtes arrivé, sur votre droite'),
      };
    case 'roundabout' || 'rotary':
      return exit == null || exit < 1
          ? tr('Prenez le rond-point')
          : tr('Au rond-point, prenez la {ordinal} sortie', {
              'ordinal': grammar.ordinal(exit),
            });
    case 'exit roundabout' || 'exit rotary':
      return tr('Sortez du rond-point');
  }
  if (modifier == 'uturn') return tr('Faites demi-tour');

  switch (type) {
    case 'merge':
      return switch (isLeft) {
        null => tr('Insérez-vous'),
        true => tr('Insérez-vous à gauche'),
        false => tr('Insérez-vous à droite'),
      };
    case 'fork':
      return switch (isLeft) {
        null => tr('Continuez tout droit'),
        true => tr('Restez à gauche'),
        false => tr('Restez à droite'),
      };
    case 'on ramp':
      return switch (isLeft) {
        null => tr('Prenez la bretelle'),
        true => tr('Prenez la bretelle à gauche'),
        false => tr('Prenez la bretelle à droite'),
      };
    case 'off ramp':
      if (exitNumber == null) {
        return switch (isLeft) {
          null => tr('Prenez la sortie'),
          true => tr('Prenez la sortie à gauche'),
          false => tr('Prenez la sortie à droite'),
        };
      }
      final values = {'number': exitNumber};
      return switch (isLeft) {
        null => tr('Prenez la sortie {number}', values),
        true => tr('Prenez la sortie {number} à gauche', values),
        false => tr('Prenez la sortie {number} à droite', values),
      };
    case 'end of road':
      return switch (isLeft) {
        null => tr('Au bout de la rue, continuez'),
        true => tr('Au bout de la rue, tournez à gauche'),
        false => tr('Au bout de la rue, tournez à droite'),
      };
  }

  return switch (modifier) {
    'slight left' => tr('Serrez à gauche'),
    'slight right' => tr('Serrez à droite'),
    'sharp left' when type != 'continue' => tr('Tournez franchement à gauche'),
    'sharp right' when type != 'continue' => tr('Tournez franchement à droite'),
    'left' || 'sharp left' => tr('Tournez à gauche'),
    'right' || 'sharp right' => tr('Tournez à droite'),
    'straight' when type != 'continue' => tr('Continuez tout droit'),
    _ => tr('Continuez'),
  };
}

/// La même, avec la voie sur laquelle on s'engage, [street], telle qu'elle suit
/// « sur », ou la première direction du panneau, [toward].
String maneuverInstruction(
  String type,
  String? modifier,
  String? street, {
  int? exit,
  String? exitNumber,
  String? toward,
}) {
  final words = maneuverWords(
    type,
    modifier,
    exit: exit,
    exitNumber: exitNumber,
  );
  if (type == 'arrive') return words;
  final direction = toward == null ? '' : grammar.toward(toward);
  // Au bord d'une voie rapide, c'est le panneau qu'on lit, pas une plaque.
  final isSigned = type == 'on ramp' || type == 'off ramp';
  if (street == null || street.isEmpty || isSigned && direction.isNotEmpty) {
    return '$words$direction';
  }
  final staysAhead =
      type == 'depart' ||
      !type.contains('roundabout') &&
          !type.contains('rotary') &&
          const {null, 'straight', 'uturn'}.contains(modifier);
  return words + (staysAhead ? grammar.along(street) : grammar.onto(street));
}
