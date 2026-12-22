import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/network_client.dart';
import 'package:parking_app/services/routing_service.dart';

/// Réponse d'un serveur OSRM : une étape par manœuvre, 80 m et 20 s chacune.
String _routeBody(
  List<LatLng> waypoints,
  Iterable<Map<String, Object?>> maneuvers, {
  List<String> names = const [],
}) => jsonEncode({
  'routes': [
    {
      'duration': 90,
      'distance': 420,
      'geometry': {
        'coordinates': [
          for (final point in waypoints) [point.longitude, point.latitude],
        ],
      },
      'legs': [
        {
          'steps': [
            for (final (index, maneuver) in maneuvers.indexed)
              {
                'duration': 20,
                'distance': 80,
                'name': names.elementAtOrNull(index) ?? '',
                'maneuver': {
                  ...maneuver,
                  'location': [
                    waypoints.first.longitude,
                    waypoints.first.latitude,
                  ],
                },
              },
          ],
        },
      ],
    },
  ],
});

void main() {
  const waypoints = [LatLng(48.8566, 2.3522), LatLng(48.8570, 2.3540)];

  test(
    'un tour ne compte qu’une arrivée, et va au bout de chaque rue',
    () async {
      late Map<String, String> asked;
      final service = RoutingService(
        endpoint: 'https://routing.example.test/route/v1/driving',
        client: MockClient((request) async {
          asked = request.url.queryParameters;
          return http.Response(
            _routeBody(waypoints, const [
              {'type': 'depart'},
              {'type': 'arrive'},
            ]),
            200,
          );
        }),
      );

      await service.routeOrThrow([...waypoints, ...waypoints, waypoints.first]);
      expect(asked['waypoints'], '0;4');
      expect(asked['continue_straight'], 'true');

      await service.routeOrThrow(waypoints);
      expect(asked['waypoints'], '0;1');
    },
  );

  test('une rue qui change de nom n’est pas une manœuvre', () async {
    final service = RoutingService(
      endpoint: 'https://routing.example.test/route/v1/driving',
      client: MockClient(
        (request) async => http.Response(
          _routeBody(
            waypoints,
            const [
              {'type': 'depart'},
              {'type': 'turn', 'modifier': 'right'},
              // La rue tourne d'elle-même : on ne peut que la suivre.
              {'type': 'new name', 'modifier': 'left'},
              {'type': 'notification', 'modifier': 'straight'},
              {'type': 'continue', 'modifier': 'left'},
              {'type': 'arrive'},
            ],
            names: const ['Rue A', 'Rue B', 'Rue C', 'Rue C', 'Rue C'],
          ),
          200,
        ),
      ),
    );

    final steps = (await service.routeOrThrow(waypoints))!.steps;

    expect(steps.map((step) => step.instruction), [
      'Démarrez sur Rue A',
      'Tournez à droite sur Rue B',
      'Tournez à gauche sur Rue C',
      'Vous êtes arrivé',
    ]);
    expect(steps[1].distanceMeters, 240);
    expect(steps[1].durationSeconds, 60);
    expect(steps[2].distanceMeters, 80);
  });

  test('demande et parse les étapes OSRM sans casser DrivingRoute', () async {
    late Uri requestedUri;
    final service = RoutingService(
      endpoint: 'https://routing.example.test/route/v1/driving',
      client: MockClient((request) async {
        requestedUri = request.url;
        return http.Response(
          jsonEncode({
            'routes': [
              {
                'duration': 90,
                'distance': 420,
                'geometry': {
                  'coordinates': [
                    [2.3522, 48.8566],
                    [2.3540, 48.8570],
                  ],
                },
                'legs': [
                  {
                    'steps': [
                      {
                        'duration': 20,
                        'distance': 80,
                        'name': 'Rue de Rivoli',
                        'maneuver': {
                          'type': 'turn',
                          'modifier': 'right',
                          'location': [2.3522, 48.8566],
                        },
                      },
                      {
                        'duration': 70,
                        'distance': 340,
                        'name': '',
                        'maneuver': {
                          'type': 'arrive',
                          'location': [2.3540, 48.8570],
                        },
                      },
                    ],
                  },
                ],
              },
            ],
          }),
          200,
        );
      }),
    );

    final route = await service.routeOrThrow(waypoints);

    expect(requestedUri.host, 'routing.example.test');
    expect(requestedUri.queryParameters['steps'], 'true');
    expect(route, isNotNull);
    expect(route!.steps, hasLength(2));
    expect(route.steps.first.maneuver, 'turn:right');
    expect(route.steps.first.instruction, contains('Rue de Rivoli'));
    expect(route.steps.last.instruction, 'Vous êtes arrivé');
    expect(route.distanceMeters, 420);
  });

  group('rond-point', () {
    // Caps et modificateurs relevés sur le serveur public le 22/12/2026.
    Future<List<RouteStep>> steps(
      List<LatLng> waypoints,
      List<(String type, String modifier, int before, int after)> maneuvers,
    ) async {
      final service = RoutingService(
        endpoint: 'https://routing.example.test/route/v1/driving',
        client: MockClient(
          (request) async => http.Response(
            _routeBody(waypoints, [
              for (final (type, modifier, before, after) in maneuvers)
                {
                  'type': type,
                  'modifier': modifier,
                  'exit': 6,
                  'bearing_before': before,
                  'bearing_after': after,
                },
            ]),
            200,
          ),
        ),
      );
      return (await service.routeOrThrow(waypoints))!.steps;
    }

    const etoile = [LatLng(48.8755, 2.2915), LatLng(48.8725, 2.2990)];

    test('tout droit à l’Étoile, même si l’on y entre par la droite', () async {
      final [entry, exit, arrival] = await steps(etoile, const [
        ('rotary', 'right', 115, 209),
        ('exit rotary', 'right', 29, 115),
        ('arrive', 'left', 159, 0),
      ]);

      expect(entry.roundaboutExitAngle, 0);
      expect(entry.roundaboutExit, 6);
      expect(entry.drivesOnLeft, isFalse);
      expect(exit.roundaboutExitAngle, isNull);
      expect(arrival.roundaboutExitAngle, isNull);
    });

    test('à Londres, on tourne dans l’autre sens', () async {
      const shepherdsBush = [LatLng(51.5050, -0.2280), LatLng(51.5040, -0.215)];
      final [entry, _] = await steps(shepherdsBush, const [
        ('rotary', 'slight left', 45, 5),
        ('exit rotary', 'straight', 111, 97),
      ]);

      expect(entry.roundaboutExitAngle, 52);
      expect(entry.drivesOnLeft, isTrue);
    });

    test('l’angle reste le plus court de part et d’autre du nord', () async {
      final [entry, _] = await steps(etoile, const [
        ('roundabout', 'right', 350, 40),
        ('exit roundabout', 'right', 300, 20),
      ]);

      expect(entry.roundaboutExitAngle, 30);
    });

    test('aucune direction inventée si l’on s’arrête dans l’anneau', () async {
      final [entry, _] = await steps(etoile, const [
        ('roundabout', 'right', 115, 209),
        ('arrive', 'left', 159, 0),
      ]);

      expect(entry.roundaboutExitAngle, isNull);
    });
  });

  test('route reste tolérante mais routeOrThrow expose le statut', () async {
    final service = RoutingService(
      client: MockClient((_) async => http.Response('down', 503)),
    );

    expect(await service.route(waypoints), isNull);
    await expectLater(
      service.routeOrThrow(waypoints),
      throwsA(isA<NetworkHttpException>()),
    );
  });

  test('refuse une géométrie trop courte pour guider', () async {
    final service = RoutingService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'routes': [
              {
                'duration': 10,
                'distance': 40,
                'geometry': {
                  'coordinates': [
                    [2.3522, 48.8566],
                  ],
                },
                'legs': const [],
              },
            ],
          }),
          200,
        ),
      ),
    );

    await expectLater(
      service.routeOrThrow(waypoints),
      throwsA(isA<NetworkPayloadException>()),
    );
    expect(await service.route(waypoints), isNull);
  });

  group('temps de conduite', () {
    const points = [
      LatLng(48.856612, 2.352219),
      LatLng(48.8570, 2.3540),
      LatLng(48.8580, 2.3550),
    ];

    test('interroge le service table, une fois par heure au plus', () async {
      final asked = <Uri>[];
      final service = RoutingService(
        endpoint: 'https://routing.example.test/route/v1/driving',
        client: MockClient((request) async {
          asked.add(request.url);
          return http.Response(
            jsonEncode({
              'durations': [
                [0, 61.5, 90],
                [120, 0, null],
                [30, 45, 0],
              ],
            }),
            200,
          );
        }),
      );

      final times = (await service.drivingTimes(points))!;
      await service.drivingTimes(points);

      expect(
        asked.single.toString(),
        'https://routing.example.test/table/v1/driving/'
        '2.35222,48.85661;2.35400,48.85700;2.35500,48.85800'
        '?skip_waypoints=true',
      );
      expect(times.covers(points), isTrue);
      expect(times.covers([const LatLng(0, 0)]), isFalse);
      // Le sens compte, et l'absence de route se dit.
      expect(times.seconds(points[0], points[1]), 61.5);
      expect(times.seconds(points[1], points[0]), 120);
      expect(times.seconds(points[1], points[2]), double.infinity);
    });

    test('une panne ou une réponse incomplète ne donne aucun temps', () async {
      for (final answer in [
        http.Response('down', 503),
        http.Response('{}', 200),
        http.Response('{"durations": [[0, 1, 2]]}', 200),
        http.Response('{"durations": [[0, 1], [1, 0], [1, 1]]}', 200),
      ]) {
        final service = RoutingService(client: MockClient((_) async => answer));
        expect(await service.drivingTimes(points), isNull, reason: answer.body);
      }
    });

    test('un serveur qui n’est pas OSRM n’est pas interrogé', () async {
      final service = RoutingService(
        endpoint: 'https://routing.example.test/driving',
        client: MockClient((_) => fail('aucun appel attendu')),
      );
      expect(await service.drivingTimes(points), isNull);
      expect(await service.drivingTimes(points.take(1).toList()), isNull);
    });
  });
}
