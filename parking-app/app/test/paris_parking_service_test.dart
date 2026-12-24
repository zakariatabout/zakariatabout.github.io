import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/network_client.dart';
import 'package:parking_app/services/paris_parking_service.dart';

const paris = LatLng(48.8566, 2.3522);
const ailleurs = LatLng(43.2965, 5.3698); // Marseille

http.Client mockReturning(Object json) {
  return MockClient(
    (req) async => http.Response(
      jsonEncode(json),
      200,
      headers: {'content-type': 'application/json'},
    ),
  );
}

/// Client de la Ville : [records] sert l'inventaire page par page, [export]
/// d'un seul coup (refusé par défaut), [names] la nomenclature des rues, vide
/// par défaut.
http.Client inventoryClient(
  Future<http.Response> Function(http.Request request) records, {
  Future<http.Response> Function(http.Request request)? export,
  Future<http.Response> Function(http.Request request)? names,
}) => MockClient((request) {
  if (request.url.path.endsWith('/records')) return records(request);
  if (request.url.path.contains('denominations')) {
    return names?.call(request) ?? Future.value(http.Response('[]', 200));
  }
  return export?.call(request) ??
      Future.value(http.Response('{"error_code": "ODSQLError"}', 400));
});

Map<String, dynamic> lineFeature(String regpri) => {
  'regpri': regpri,
  'geo_shape': {
    'type': 'Feature',
    'geometry': {
      'type': 'LineString',
      'coordinates': [
        [2.3522, 48.8566],
        [2.3530, 48.8566],
      ],
    },
  },
};

void main() {
  test('hors de Paris : aucun appel, liste vide', () async {
    final service = ParisParkingService(
      client: mockReturning({
        'results': [lineFeature('Payant')],
      }),
    );
    expect(await service.fetchSpots(ailleurs), isEmpty);
  });

  test('classe correctement les régimes', () async {
    final service = ParisParkingService(
      client: mockReturning({
        'results': [
          lineFeature('Payant rotatif'),
          lineFeature('Zone résidentielle'),
          lineFeature('Gratuit'),
          lineFeature('Deux roues motorisées'),
          lineFeature('Livraison'),
          lineFeature('GIG-GIC'),
        ],
      }),
    );
    final spots = await service.fetchSpots(paris);
    final regimes = spots.map((s) => s.regime).toList();
    expect(regimes, contains(ParkingRegime.payant));
    expect(regimes, contains(ParkingRegime.resident));
    expect(regimes, contains(ParkingRegime.gratuit));
    expect(regimes, contains(ParkingRegime.moto));
    expect(regimes, contains(ParkingRegime.livraison));
    expect(regimes, contains(ParkingRegime.handicap));
  });

  test('valeurs réelles du dataset Paris (majuscules)', () async {
    final service = ParisParkingService(
      client: mockReturning({
        'results': [
          lineFeature('2 ROUES'),
          lineFeature('LIVRAISON'),
          lineFeature('PAYANT'),
          lineFeature('TAXI'),
          lineFeature('AUTOCAR'),
        ],
      }),
    );
    final regimes = (await service.fetchSpots(
      paris,
    )).map((s) => s.regime).toList();
    expect(regimes, contains(ParkingRegime.moto)); // « 2 ROUES »
    expect(regimes, contains(ParkingRegime.livraison));
    expect(regimes, contains(ParkingRegime.payant));
    expect(regimes, contains(ParkingRegime.taxi));
    expect(regimes, contains(ParkingRegime.autocar));
    expect(regimes, isNot(contains(ParkingRegime.autre)));
  });

  test(
    'enregistrement réel : point, régime détaillé, numéro, relevé',
    () async {
      // Enregistrement relevé sur l'API de la Ville le 13/11/2026 (abrégé).
      final service = ParisParkingService(
        client: mockReturning({
          'results': [
            {
              'regpri': '2 ROUES',
              'regpar': 'Motos payant Mixte',
              'typsta': 'Bataille',
              'arrond': 11,
              'placal': 5,
              'plarel': 5,
              'zoneres': '11G',
              'numvoie': 2,
              'typevoie': 'RUE',
              'nomvoie': 'AMELOT',
              'compnumvoie': null,
              'mtlast_edit_date_field': '2023-06-22',
              'datereleve': '2022-08-31',
              'geo_shape': {
                'type': 'Feature',
                'geometry': {
                  'type': 'Point',
                  'coordinates': [2.3693967347072653, 48.85532979256698],
                },
                'properties': <String, dynamic>{},
              },
            },
            {
              'regpri': 'PAYANT MIXTE',
              'regpar': 'Mixte',
              'arrond': 0,
              'numvoie': 12,
              'compnumvoie': 'BIS',
              'datereleve': '2022-02-31',
              'geo_shape': {
                'type': 'Feature',
                'geometry': {
                  'type': 'LineString',
                  'coordinates': [
                    [2.3522, 48.8566],
                    [2.3530, 48.8566],
                  ],
                },
              },
            },
          ],
        }),
      );
      final spots = await service.fetchSpots(paris);
      expect(spots, hasLength(2));

      final moto = spots.first;
      expect(
        moto.position,
        const LatLng(48.85532979256698, 2.3693967347072653),
      );
      expect(moto.anchor, moto.position);
      expect(moto.primaryRegime, '2 ROUES');
      expect(moto.detailedRegime, 'Motos payant Mixte');
      expect(moto.layout, 'Bataille');
      expect(moto.houseNumber, '2');
      expect(moto.arrondissement, 11);
      expect(moto.residentialZone, '11G');
      expect(moto.capacity, 5);
      expect(moto.surveyedAt, DateTime.utc(2022, 8, 31));
      expect(moto.streetName, 'RUE AMELOT');

      // Tracé sans point publié : l'ancre est le milieu du tracé ; un
      // arrondissement ou une date impossibles sont écartés.
      final line = spots.last;
      expect(line.position, isNull);
      expect(line.anchor, const LatLng(48.8566, 2.3526));
      expect(line.houseNumber, '12 bis');
      expect(line.arrondissement, isNull);
      expect(line.surveyedAt, isNull);
      expect(line.layout, isNull);
    },
  );

  test('gère MultiLineString', () async {
    final service = ParisParkingService(
      client: mockReturning({
        'results': [
          {
            'regpri': 'Payant',
            'geo_shape': {
              'type': 'Feature',
              'geometry': {
                'type': 'MultiLineString',
                'coordinates': [
                  [
                    [2.35, 48.85],
                    [2.351, 48.85],
                  ],
                  [
                    [2.352, 48.856],
                    [2.353, 48.856],
                  ],
                ],
              },
            },
          },
        ],
      }),
    );
    final spots = await service.fetchSpots(paris);
    expect(spots.length, 2);
  });

  test('champ de régime alternatif (typsta) reconnu', () async {
    final service = ParisParkingService(
      client: mockReturning({
        'results': [
          {
            'typsta': 'Gratuit',
            'geo_shape': {
              'type': 'LineString',
              'coordinates': [
                [2.3522, 48.8566],
                [2.3530, 48.8566],
              ],
            },
          },
        ],
      }),
    );
    final spots = await service.fetchSpots(paris);
    expect(spots.single.regime, ParkingRegime.gratuit);
  });

  test('réponse invalide : dégradation propre (liste vide)', () async {
    final service = ParisParkingService(
      client: mockReturning({'results': 'oops'}),
    );
    expect(await service.fetchSpots(paris), isEmpty);
  });

  test('erreur HTTP : liste vide, pas d exception', () async {
    final service = ParisParkingService(
      client: MockClient((req) async => http.Response('nope', 500)),
    );
    expect(await service.fetchSpots(paris), isEmpty);
  });

  group('l’inventaire en une seule requête', () {
    Future<http.Response> noPage(http.Request request) =>
        fail('page demandée : ${request.url}');

    test('les champs utiles seuls, sans page', () async {
      final asked = <Uri>[];
      final service = ParisParkingService(
        client: inventoryClient(
          noPage,
          export: (request) async {
            asked.add(request.url);
            return http.Response(
              jsonEncode([
                lineFeature('Payant')..addAll({
                  'typevoie': 'RUE',
                  'nomvoie': 'AMELOT',
                  'plarel': 4,
                  'plage_hor1_debut': null,
                }),
                lineFeature('Gratuit')..addAll({'plage_hor1_debut': '08:00'}),
              ]),
              200,
            );
          },
        ),
      );
      final spots = await service.fetchSpotsOrThrow(paris);
      expect(spots.map((spot) => spot.regime), [
        ParkingRegime.payant,
        // Une plage horaire non lue : la règle reste inconnue.
        ParkingRegime.autre,
      ]);
      expect(spots.first.capacity, 4);
      final fields = asked.single.queryParameters['select']!.split(',');
      expect(
        fields,
        containsAll(['geo_shape', 'regpar', 'plarel', 'plage_hor3_fin']),
      );
    });

    test('un champ a changé de nom : page par page', () async {
      final service = ParisParkingService(
        client: inventoryClient(
          (_) async => http.Response(
            jsonEncode({
              'total_count': 1,
              'results': [lineFeature('Payant')],
            }),
            200,
          ),
        ),
      );
      expect(await service.fetchSpotsOrThrow(paris), hasLength(1));
    });

    test('la Ville en panne : l’erreur se dit, sans tout redemander', () async {
      final service = ParisParkingService(
        client: inventoryClient(
          noPage,
          export: (_) async => http.Response('nope', 503),
        ),
      );
      await expectLater(
        service.fetchSpotsOrThrow(paris),
        throwsA(isA<NetworkHttpException>()),
      );
    });

    test('un inventaire coupé à la limite est refusé', () async {
      final service = ParisParkingService(
        client: inventoryClient(
          noPage,
          export: (request) async => http.Response(
            jsonEncode(
              List.filled(
                int.parse(request.url.queryParameters['limit']!),
                const <String, Object?>{},
              ),
            ),
            200,
          ),
        ),
      );
      await expectLater(
        service.fetchSpotsOrThrow(paris),
        throwsA(isA<NetworkPayloadException>()),
      );
    });
  });

  group('pages de l’inventaire', () {
    test('les suivantes partent ensemble et restent dans l’ordre', () async {
      final pages = {
        for (final offset in ['2', '4']) offset: Completer<http.Response>(),
      };
      final asked = <String>[];
      http.Response answer(List<String> regimes) => http.Response(
        jsonEncode({
          'total_count': 5,
          'results': [for (final regime in regimes) lineFeature(regime)],
        }),
        200,
      );
      final service = ParisParkingService(
        client: inventoryClient((request) {
          final offset = request.url.queryParameters['offset']!;
          asked.add(offset);
          return pages[offset]?.future ??
              Future.value(answer(['Payant', 'Gratuit']));
        }),
      );

      final spots = service.fetchSpotsOrThrow(paris, limit: 2);
      await pumpEventQueue();
      expect(asked, ['0', '2', '4']);
      // La dernière page répond avant la précédente.
      pages['4']!.complete(answer(['Taxi']));
      pages['2']!.complete(answer(['Livraison', 'GIG-GIC']));

      expect((await spots).map((spot) => spot.regime), [
        ParkingRegime.payant,
        ParkingRegime.gratuit,
        ParkingRegime.livraison,
        ParkingRegime.handicap,
        ParkingRegime.taxi,
      ]);
    });

    test('sans total publié, une page après l’autre', () async {
      final asked = <String>[];
      final service = ParisParkingService(
        client: inventoryClient((request) async {
          final offset = request.url.queryParameters['offset']!;
          asked.add(offset);
          return http.Response(
            jsonEncode({
              'results': [
                for (var i = 0; i < (offset == '4' ? 1 : 2); i++)
                  lineFeature('Payant'),
              ],
            }),
            200,
          );
        }),
      );

      final spots = await service.fetchSpotsOrThrow(paris, limit: 2);

      expect(asked, ['0', '2', '4']);
      expect(spots, hasLength(5));
    });

    test('une seule page en panne : l’inventaire est refusé', () async {
      final service = ParisParkingService(
        client: inventoryClient(
          (request) async => request.url.queryParameters['offset'] == '2'
              ? http.Response('nope', 503)
              : http.Response(
                  jsonEncode({
                    'total_count': 3,
                    'results': [lineFeature('Payant'), lineFeature('Payant')],
                  }),
                  200,
                ),
        ),
      );

      await expectLater(
        service.fetchSpotsOrThrow(paris, limit: 2),
        throwsA(isA<NetworkHttpException>()),
      );
    });

    test('un total aberrant est refusé avant tout téléchargement', () async {
      var asked = 0;
      final service = ParisParkingService(
        client: inventoryClient((request) async {
          asked++;
          return http.Response(
            jsonEncode({
              'total_count': 10000000,
              'results': [lineFeature('Payant')],
            }),
            200,
          );
        }),
      );

      await expectLater(
        service.fetchSpotsOrThrow(paris, limit: 1),
        throwsA(isA<NetworkPayloadException>()),
      );
      expect(asked, 1);
    });
  });

  group('orthographe officielle des rues', () {
    final inventory = jsonEncode({
      'total_count': 1,
      'results': [
        lineFeature('Payant')
          ..addAll({'typevoie': 'BD', 'nomvoie': 'RICHARD LENOIR'}),
      ],
    });

    test('remplace les capitales de l’inventaire', () async {
      late Uri asked;
      final service = ParisParkingService(
        client: inventoryClient(
          (_) async => http.Response(inventory, 200),
          names: (request) async {
            asked = request.url;
            return http.Response(
              jsonEncode([
                {'typo_min': 'boulevard Richard-Lenoir'},
                {'typo_min': null},
                'illisible',
              ]),
              200,
            );
          },
        ),
      );

      final spots = await service.fetchSpotsOrThrow(
        const LatLng(48.856612, 2.352219),
      );

      expect(spots.single.streetName, 'Boulevard Richard-Lenoir');
      expect(
        asked.path,
        endsWith('/denominations-emprises-voies-actuelles/exports/json'),
      );
      // Point arrondi à une dizaine de mètres, et seulement les noms.
      expect(asked.queryParameters, {
        'where':
            "within_distance(geo_shape, geom'POINT(2.3522 48.8566)', 460m)",
        'select': 'typo_min',
      });
    });

    test('indisponible : l’inventaire garde ses noms', () async {
      final service = ParisParkingService(
        client: inventoryClient(
          (_) async => http.Response(inventory, 200),
          names: (_) async => http.Response('nope', 500),
        ),
      );

      final spots = await service.fetchSpotsOrThrow(paris);

      expect(spots.single.streetName, 'BD RICHARD LENOIR');
    });

    test('trop lente : les rues n’attendent pas plus de trois secondes', () {
      fakeAsync((async) {
        final service = ParisParkingService(
          client: inventoryClient(
            (_) async => http.Response(inventory, 200),
            names: (_) => Completer<http.Response>().future,
          ),
        );
        List<ParkingSpot>? spots;
        service.fetchSpotsOrThrow(paris).then((value) => spots = value);

        async.elapse(const Duration(milliseconds: 2900));
        expect(spots, isNull);
        async.elapse(const Duration(milliseconds: 200));
        expect(spots!.single.streetName, 'BD RICHARD LENOIR');
      });
    });
  });

  test('conserve voie, capacité et identifiant du référentiel', () async {
    final feature = lineFeature(
      'Payant',
    )..addAll({'id': 42, 'typevoie': 'RUE', 'nomvoie': 'DE TEST', 'placal': 8});
    final service = ParisParkingService(
      client: mockReturning({
        'results': [feature],
      }),
    );

    final spot = (await service.fetchSpotsOrThrow(paris)).single;

    expect(spot.streetName, 'RUE DE TEST');
    expect(spot.capacity, 8);
    expect(spot.capacitySource, ParkingCapacitySource.calculated);
    expect(spot.sourceId, '42');
  });

  test('préfère les places réelles et conserve leur provenance', () async {
    final feature = lineFeature('Payant')..addAll({'plarel': 3, 'placal': 8});
    final service = ParisParkingService(
      client: mockReturning({
        'results': [feature],
      }),
    );

    final spot = (await service.fetchSpotsOrThrow(paris)).single;

    expect(spot.capacity, 3);
    expect(spot.capacitySource, ParkingCapacitySource.actual);
  });

  test('conserve la date métier et le champ source Paris Data', () async {
    final feature = lineFeature('Payant')
      ..addAll({
        'mtlast_edit_date_field': '2025-03-10',
        'datereleve': '2024-12-01',
      });
    final service = ParisParkingService(
      client: mockReturning({
        'results': [feature],
      }),
    );

    final spot = (await service.fetchSpotsOrThrow(paris)).single;

    expect(spot.sourceUpdatedAt, DateTime.utc(2025, 3, 10));
    expect(spot.sourceUpdatedField, 'mtlast_edit_date_field');
  });

  test('les régimes de marché restent inconnus et échouent fermés', () async {
    final mixte = lineFeature('PAYANT')..['regpar'] = 'Mixte Marché';
    final rotatif = lineFeature('PAYANT')..['regpar'] = 'Rotatif Marché';
    final service = ParisParkingService(
      client: mockReturning({
        'results': [mixte, rotatif],
      }),
    );

    final spots = await service.fetchSpotsOrThrow(paris);

    expect(spots.map((spot) => spot.regime), everyElement(ParkingRegime.autre));
    expect(spots.first.rawLabel, contains('Mixte Marché'));
  });

  test('une plage horaire non interprétée reste inconnue', () async {
    final feature = lineFeature('PAYANT')
      ..addAll({'regpar': 'Rotatif', 'plage_hor1_debut': '08:00'});
    final service = ParisParkingService(
      client: mockReturning({
        'results': [feature],
      }),
    );

    final spot = (await service.fetchSpotsOrThrow(paris)).single;

    expect(spot.regime, ParkingRegime.autre);
  });

  test('regpar distingue les vélos des motos sous 2 ROUES', () async {
    final velos = lineFeature('2 ROUES')..['regpar'] = 'Vélos';
    final velib = lineFeature('2 ROUES')..['regpar'] = 'Vélib vélo-cargo';
    final motos = lineFeature('2 ROUES')..['regpar'] = 'Motos payant Mixte';
    final service = ParisParkingService(
      client: mockReturning({
        'results': [velos, velib, motos],
      }),
    );

    final regimes = (await service.fetchSpotsOrThrow(
      paris,
    )).map((spot) => spot.regime).toList();

    expect(regimes, [
      ParkingRegime.velo,
      ParkingRegime.velo,
      ParkingRegime.moto,
    ]);
  });

  test('la variante diagnostique expose l erreur HTTP typée', () async {
    final service = ParisParkingService(
      client: MockClient((_) async => http.Response('nope', 503)),
    );

    await expectLater(
      service.fetchSpotsOrThrow(paris),
      throwsA(
        isA<NetworkHttpException>().having(
          (error) => error.statusCode,
          'statusCode',
          503,
        ),
      ),
    );
  });

  test('isInParis borne correctement', () {
    expect(ParisParkingService.isInParis(paris), isTrue);
    expect(ParisParkingService.isInParis(ailleurs), isFalse);
  });
}
