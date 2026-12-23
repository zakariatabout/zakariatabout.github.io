import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/navigation/maneuver.dart';
import 'package:parking_app/navigation/turn_lane.dart';

/// « -left Vstraight Vstraight/right » : voies de gauche à droite, « V » pour
/// celles que l'itinéraire peut prendre.
Map<String, dynamic> _step(String lanes) => {
  'intersections': [
    {
      'lanes': [
        for (final lane in lanes.split(' '))
          {
            'valid': lane.startsWith('V'),
            'indications': lane.substring(1).replaceAll('_', ' ').split('/'),
          },
      ],
    },
  ],
};

List<TurnLane> _lanes(String lanes, ManeuverKind kind) =>
    turnLanesOf(_step(lanes), kind);

void main() {
  group('voies affichées', () {
    test('de gauche à droite, avec la flèche à suivre dans chacune', () {
      final lanes = _lanes(
        '-straight/left -straight Vstraight/right',
        ManeuverKind.right,
      );
      expect(lanes, const [
        TurnLane([LaneArrow.left, LaneArrow.straight], isValid: false),
        TurnLane([LaneArrow.straight], isValid: false),
        TurnLane([LaneArrow.straight, LaneArrow.right], isValid: true),
      ]);
      expect(lanes.map((lane) => lane.arrowFor(ManeuverKind.right)), [
        null,
        null,
        LaneArrow.right,
      ]);
    });

    test('rien quand elles n’apprennent rien', () {
      for (final lanes in ['Vright', 'Vstraight Vright', '-left -straight']) {
        expect(_lanes(lanes, ManeuverKind.right), isEmpty, reason: lanes);
      }
      expect(turnLanesOf(const {}, ManeuverKind.right), isEmpty);
      expect(
        turnLanesOf(const {
          'intersections': [
            {
              'lanes': ['?', '?'],
            },
          ],
        }, ManeuverKind.right),
        isEmpty,
      );
    });

    test('rien quand elles contredisent la manœuvre', () {
      expect(_lanes('Vstraight -right', ManeuverKind.left), isEmpty);
      expect(_lanes('Vleft -left', ManeuverKind.straight), isEmpty);
      // Une voie sans flèche va partout, une fourche se prend tout droit.
      expect(_lanes('-left Vnone', ManeuverKind.right), hasLength(2));
      expect(_lanes('Vstraight -right', ManeuverKind.forkLeft), hasLength(2));
      expect(_lanes('-left Vleft', ManeuverKind.roundabout), hasLength(2));
    });

    test('rien quand il y en a trop pour être lues', () {
      expect(
        _lanes('Vleft ${List.filled(8, '-straight').join(' ')}', .left),
        isEmpty,
      );
    });
  });

  test('la voix désigne la file, sauf quand le virage y suffit', () {
    String? advice(String lanes, ManeuverKind kind) =>
        laneAdvice(_lanes(lanes, kind), kind);
    expect(
      advice('-left Vstraight Vstraight Vright', ManeuverKind.straight),
      'Tenez les voies de droite.',
    );
    expect(
      advice('Vleft Vleft -straight', ManeuverKind.left),
      'Tenez les voies de gauche.',
    );
    expect(
      advice('-left Vstraight -right', ManeuverKind.straight),
      'Tenez la voie du milieu.',
    );
    expect(
      advice('Vstraight -right -right', ManeuverKind.straight),
      'Tenez la voie de gauche.',
    );
    // Tourner à droite se fait de la voie de droite : personne ne l'ignore.
    expect(advice('-straight -straight Vright', ManeuverKind.right), isNull);
    // Ni la deuxième de quatre, ni deux files séparées n'ont de nom sûr.
    expect(
      advice('-left Vstraight -right -right', ManeuverKind.straight),
      isNull,
    );
    expect(advice('Vstraight -left Vstraight', ManeuverKind.straight), isNull);
    expect(laneAdvice(const [], ManeuverKind.left), isNull);
  });

  test('de vrais carrefours, tels qu’OSRM les décrit', () {
    final raw =
        jsonDecode(File('test/fixtures/osrm_lanes.json').readAsStringSync())
            as Map<String, dynamic>;
    final shown = {
      for (final MapEntry(:key, :value) in raw.entries)
        key: turnLanesOf(
          value as Map<String, dynamic>,
          maneuverKindOf(
            '${value['maneuver']['type']}:${value['maneuver']['modifier']}',
          ),
        ).map((lane) => lane.isValid ? 'V' : '-').join(),
    };
    expect(shown, {
      'Casablanca, avenue Ouled Ziane': '--V',
      'New York, Lafayette Street': '-V',
      'Paris, boulevard Saint-Germain': '',
      'Paris, boulevard de Magenta': 'V---',
      'Paris, porte de La Chapelle': 'V-',
    });
  });
}
