import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/polyline_codec.dart';
import 'package:parking_app/services/walking_route_service.dart';

/// Réponse du serveur public, du quai du Louvre à la rue de Rivoli.
const _answer = <String, dynamic>{
  'trip': {
    'legs': [
      {
        'maneuvers': [
          {
            'type': 1,
            'street_names': ["Rue de l'Amiral de Coligny"],
            'length': 0.171,
          },
          {
            'type': 15,
            'street_names': ['Rue de Rivoli'],
            'length': 0.195,
          },
          {'type': 4, 'length': 0.0},
        ],
        'summary': {'time': 282.448, 'length': 0.366},
        'shape':
            r'{uce|AepymCqYyLeAe@iL{EaLiEgDqAaRgHw@[a@OiBq@sAe@_Bo@}CbL[vAsD`PkHd[aH`[}@zD[vAuAfGcBtHyIh`@',
      },
    ],
  },
};

void main() {
  const from = LatLng(48.859494, 2.340126);
  const to = LatLng(48.861749, 2.338463);

  Future<WalkingRoute?> ask(Object? answer, {int status = 200}) =>
      WalkingRouteService(
        endpoint: 'https://pied.test/route',
        client: MockClient(
          (_) async => http.Response(
            answer is String ? answer : jsonEncode(answer),
            status,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
      ).between(from, to);

  test('demande un chemin à pied, au mètre près', () async {
    late http.Request sent;
    await WalkingRouteService(
      endpoint: 'https://pied.test/route',
      client: MockClient((request) async {
        sent = request;
        return http.Response(jsonEncode(_answer), 200);
      }),
    ).between(from, to);
    expect(sent.method, 'POST');
    expect(sent.headers['X-Client-Id'], isNotEmpty);
    expect(jsonDecode(sent.body), {
      'locations': [
        {'lat': 48.85949, 'lon': 2.34013},
        {'lat': 48.86175, 'lon': 2.33846},
      ],
      'costing': 'pedestrian',
      'units': 'kilometers',
      'directions_type': 'maneuvers',
    });
  });

  test('lit le chemin, sa durée et ses virages', () async {
    final route = (await ask(_answer))!;
    expect(route.meters, 366);
    expect(route.seconds, 282.448);
    const distance = Distance();
    expect(distance(route.points.first, from), lessThan(60));
    expect(distance(route.points.last, to), lessThan(15));
    final turn = route.turns.single;
    expect(turn.move, WalkingMove.left);
    expect(turn.along, 171);
    expect(turn.street, 'Rue de Rivoli');
  });

  test('une réponse inattendue ne donne aucun chemin', () async {
    expect(await ask('panne', status: 503), isNull);
    expect(await ask('<html>'), isNull);
    expect(await ask({'trip': <String, dynamic>{}}), isNull);
    expect(
      await ask({
        'trip': {
          'legs': [
            {
              'shape': '',
              'summary': {'length': 1, 'time': 1},
              'maneuvers': <dynamic>[],
            },
          ],
        },
      }),
      isNull,
    );
  });

  group('tracé compressé', () {
    test('se relit comme il s’est écrit', () {
      const points = [
        LatLng(48.85949, 2.34013),
        LatLng(48.86175, 2.33846),
        LatLng(-33.86882, 151.20930),
        LatLng(40.71278, -74.00594),
      ];
      expect(decodePolyline(encodePolyline(points)), points);
    });

    test('abîmé, il est vide', () {
      final whole = encodePolyline(const [
        LatLng(48.85949, 2.34013),
        LatLng(-33.86882, 151.20930),
      ]);
      expect(decodePolyline(whole.substring(0, whole.length - 1)), isEmpty);
      expect(decodePolyline('é$whole'), isEmpty);
      expect(decodePolyline('~~~~~~~~~~~~'), isEmpty);
      expect(decodePolyline(''), isEmpty);
    });
  });
}
