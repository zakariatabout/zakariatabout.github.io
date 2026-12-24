import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/l10n/l10n.dart';
import 'package:parking_app/navigation/road_sign.dart';
import 'package:parking_app/services/routing_service.dart';
import 'package:parking_app/widgets/park_nav_banner.dart';

RoadSign? _sign({String? destinations, String? exits}) =>
    RoadSign.of({'destinations': destinations, 'exits': exits});

void main() {
  test('sépare la route des directions', () {
    expect(
      _sign(destinations: 'A 1: Lille, Charles de Gaulle, Saint-Denis'),
      const RoadSign(
        roads: ['A 1'],
        towards: ['Lille', 'Charles de Gaulle', 'Saint-Denis'],
      ),
    );
    expect(_sign(destinations: 'A 1, E 19')?.roads, ['A 1', 'E 19']);
    expect(_sign(destinations: 'A 1, E 19')?.headline, isNull);
    expect(_sign(destinations: 'Rabat الرباط, طنجة')?.towards, ['Rabat']);
  });

  test('garde un numéro de sortie lisible, ou rien', () {
    expect(_sign(exits: '25b')?.exit, '25b');
    expect(_sign(exits: '3;4')?.exit, '3, 4');
    expect(_sign(exits: '1, 2, 3, 4, 5'), isNull);
    expect(_sign(), isNull);
    expect(_sign(destinations: ' '), isNull);
  });

  test('une route sans nom se dit par son numéro', () {
    expect(RoadSign.numberOf('A 86;E 50'), 'A 86');
    expect(RoadSign.numberOf('Sentier'), isNull);
    expect(grammar.road('A 86'), 'l’A 86');
    expect(grammar.road('D 940'), 'la D 940');
  });

  test('de vraies bretelles, de Paris vers Roissy', () async {
    final steps =
        jsonDecode(File('test/fixtures/osrm_signs.json').readAsStringSync())
            as List;
    final routing = RoutingService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'code': 'Ok',
            'routes': [
              {
                'geometry': {
                  'coordinates': [
                    [2.35, 48.90],
                    [2.36, 48.93],
                  ],
                },
                'distance': 4000,
                'duration': 300,
                'legs': [
                  {'steps': steps},
                ],
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    addTearDown(routing.close);
    final route = (await routing.routeOrThrow(const [
      LatLng(48.90, 2.35),
      LatLng(48.93, 2.36),
    ]))!;

    expect(route.steps.map((step) => step.instruction), [
      'Prenez la bretelle, direction Lille',
      'Prenez la sortie 3 à droite, direction Saint-Denis Centre',
    ]);
    expect(route.steps.map(ParkNavBanner.headline), [
      'Lille, Charles de Gaulle',
      'Saint-Denis Centre, Pierrefitte-sur-Seine',
    ]);
    expect(route.steps.first.sign?.roads, ['A 1']);
  });
}
