import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/navigation/maneuver.dart';

void main() {
  group('maneuverKindOf', () {
    test('classe les virages selon leur intensité', () {
      expect(maneuverKindOf('turn:left'), ManeuverKind.left);
      expect(maneuverKindOf('turn:slight right'), ManeuverKind.slightRight);
      expect(maneuverKindOf('turn:sharp left'), ManeuverKind.sharpLeft);
      expect(maneuverKindOf('continue:uturn'), ManeuverKind.uTurn);
      expect(maneuverKindOf('new name:straight'), ManeuverKind.straight);
    });

    test('reconnaît départ, arrivée, rond-point, fourche et bretelle', () {
      expect(maneuverKindOf('depart'), ManeuverKind.depart);
      expect(maneuverKindOf('arrive'), ManeuverKind.arrive);
      expect(maneuverKindOf('arrive:right'), ManeuverKind.arriveRight);
      expect(maneuverKindOf('roundabout:right'), ManeuverKind.roundabout);
      expect(maneuverKindOf('rotary:straight'), ManeuverKind.roundabout);
      expect(maneuverKindOf('fork:slight left'), ManeuverKind.forkLeft);
      expect(maneuverKindOf('fork:slight right'), ManeuverKind.forkRight);
      expect(maneuverKindOf('off ramp:slight right'), ManeuverKind.rampRight);
      expect(maneuverKindOf('merge:slight left'), ManeuverKind.mergeLeft);
      expect(maneuverKindOf('merge:slight right'), ManeuverKind.mergeRight);
    });

    test('sans côté, ni fourche ni bretelle n’est à droite', () {
      for (final maneuver in [
        // Voie du milieu d'une fourche à trois branches.
        'fork:straight',
        'on ramp',
        'off ramp:straight',
        'merge:straight',
      ]) {
        expect(
          maneuverKindOf(maneuver),
          ManeuverKind.straight,
          reason: maneuver,
        );
      }
      expect(maneuverKindOf('end of road:uturn'), ManeuverKind.uTurn);
    });

    test('une manœuvre inconnue ou absente retombe sur tout droit', () {
      expect(maneuverKindOf(null), ManeuverKind.straight);
      expect(maneuverKindOf(''), ManeuverKind.straight);
      expect(maneuverKindOf('teleport:sideways'), ManeuverKind.straight);
    });

    test('isLeftward sert au miroir des flèches', () {
      expect(ManeuverKind.left.isLeftward, isTrue);
      expect(ManeuverKind.forkLeft.isLeftward, isTrue);
      expect(ManeuverKind.right.isLeftward, isFalse);
      expect(ManeuverKind.uTurn.isLeftward, isFalse);
      expect(ManeuverKind.arriveLeft.isArrival, isTrue);
    });
  });

  group('maneuverInstruction', () {
    test('garde les formulations historiques des virages simples', () {
      expect(
        maneuverInstruction('turn', 'right', 'Rue de Rivoli'),
        'Tournez à droite sur Rue de Rivoli',
      );
      expect(maneuverInstruction('turn', 'left', null), 'Tournez à gauche');
      expect(maneuverInstruction('arrive', null, null), 'Vous êtes arrivé');
      expect(
        maneuverInstruction('depart', null, 'Rue Oberkampf'),
        'Démarrez sur Rue Oberkampf',
      );
    });

    test('nuance les virages légers et serrés', () {
      expect(
        maneuverInstruction('turn', 'slight left', 'Quai de Seine'),
        'Serrez à gauche sur Quai de Seine',
      );
      expect(
        maneuverInstruction('turn', 'sharp right', null),
        'Tournez franchement à droite',
      );
      expect(
        maneuverInstruction('continue', 'uturn', null),
        'Faites demi-tour',
      );
    });

    test('annonce le rang de sortie d’un rond-point', () {
      expect(
        maneuverInstruction('roundabout', 'right', 'Avenue Foch', exit: 2),
        'Au rond-point, prenez la 2e sortie sur Avenue Foch',
      );
      expect(
        maneuverInstruction('rotary', null, null, exit: 1),
        'Au rond-point, prenez la 1re sortie',
      );
      expect(
        maneuverInstruction('roundabout', null, 'Place X'),
        'Prenez le rond-point sur Place X',
      );
    });

    test('couvre fin de rue, fourche, bretelle et arrivée latérale', () {
      expect(
        maneuverInstruction('end of road', 'left', 'Rue A'),
        'Au bout de la rue, tournez à gauche sur Rue A',
      );
      expect(
        maneuverInstruction('fork', 'slight left', null),
        'Restez à gauche',
      );
      expect(
        maneuverInstruction('fork', 'straight', 'Quai B'),
        'Continuez tout droit sur Quai B',
      );
      expect(
        maneuverInstruction('merge', 'slight right', 'Quai B'),
        'Insérez-vous à droite sur Quai B',
      );
      expect(maneuverInstruction('merge', null, null), 'Insérez-vous');
      expect(
        maneuverInstruction('end of road', 'uturn', null),
        'Faites demi-tour',
      );
      expect(
        maneuverInstruction('off ramp', 'slight right', null),
        'Prenez la sortie à droite',
      );
      expect(
        maneuverInstruction('arrive', 'right', null),
        'Vous êtes arrivé, sur votre droite',
      );
    });
  });

  test('ordinaux français écrits et prononcés', () {
    expect(frenchOrdinal(1), '1re');
    expect(frenchOrdinal(3), '3e');
    expect(frenchSpokenOrdinal(1), 'première');
    expect(frenchSpokenOrdinal(4), 'quatrième');
  });
}
