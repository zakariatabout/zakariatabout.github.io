import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/config.dart';
import 'package:parking_app/models/osm_area.dart';
import 'package:parking_app/services/network_client.dart';
import 'package:parking_app/services/osm_area_service.dart';

import 'support/osm.dart';

const center = LatLng(52.4870, 13.4250);
const endpoint = 'https://postpass.example.test/api/interpreter';
const backup = 'https://secours.example.test/api/interpreter';

http.Response json(Object? body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, Object?> node(int id) => {
  'id': id,
  'lat': 52.4870,
  'lon': 13.4250,
  'tags': {'amenity': 'parking', 'parking': 'surface'},
};

/// Service branché sur un faux Postpass qui garde les requêtes reçues.
({OsmAreaService service, List<http.Request> requests}) fake(
  FutureOr<http.Response> Function(http.Request request) respond, {
  DateTime Function()? clock,
  String overpassUrl = '',
  String backupUrl = '',
  Duration patience = const Duration(seconds: 7),
}) {
  final requests = <http.Request>[];
  final service = OsmAreaService(
    client: MockClient((request) async {
      requests.add(request);
      return respond(request);
    }),
    postpassUrl: endpoint,
    overpassUrl: overpassUrl,
    backupUrl: backupUrl,
    patience: patience,
    clock: clock,
  );
  addTearDown(service.close);
  return (service: service, requests: requests);
}

/// Une rue, dite à la façon d'Overpass.
http.Response street(String name) => json({
  'elements': [
    {
      'type': 'way',
      'id': 42,
      'tags': {'highway': 'residential', 'name': name},
      'geometry': [
        {'lat': 52.4869, 'lon': 13.4249},
        {'lat': 52.4871, 'lon': 13.4252},
      ],
    },
  ],
});

void main() {
  group('requête', () {
    test('une seule, vers Postpass, sans rien d autre que la zone', () async {
      final api = fake((_) => json(postpassPayload([node(1)])));

      final area = await api.service.fetch(center);

      final request = api.requests.single;
      expect(request.method, 'POST');
      expect(request.url.toString(), endpoint);
      expect(request.url.hasQuery, isFalse);
      expect(request.headers['User-Agent'], kUserAgent);
      expect(request.bodyFields.keys, ['data']);
      final query = request.bodyFields['data']!;
      expect(query, OsmAreaService.postpassQuery(center));
      expect(query, contains("'residential'"));
      expect(query, contains("'parking_entrance','charging_station'"));
      expect(query, contains("'street_side'"));
      expect(query, endsWith('LIMIT 4000'));
      expect(area.features.single.ref, 'node/1');
    });

    test('confidentialité : centre arrondi à ~11 m', () {
      const precise = LatLng(48.856613579, 2.352221987);
      for (final query in [
        OsmAreaService.postpassQuery(precise),
        OsmAreaService.overpassQuery(precise),
      ]) {
        expect(query, isNot(contains('48.85661')));
        expect(query, isNot(contains('2.35222')));
        expect(
          query.replaceAll(RegExp(r'\d+\.\d{1,4}(?!\d)'), ''),
          isNot(matches(RegExp(r'\d+\.\d'))),
          reason: 'jamais plus de quatre décimales',
        );
      }
      expect(
        OsmAreaService.postpassQuery(precise),
        OsmAreaService.postpassQuery(const LatLng(48.8566, 2.3522)),
      );
    });

    test('Overpass prend le relais quand il est configuré', () async {
      final api = fake(
        (_) => json({
          'elements': [
            {
              'type': 'way',
              'id': 42,
              'tags': {'highway': 'residential', 'name': 'Rue de Test'},
              'geometry': [
                {'lat': 48.8565, 'lon': 2.3521},
                {'lat': 48.8567, 'lon': 2.3524},
              ],
            },
          ],
        }),
        overpassUrl: 'https://overpass.example.test/api/interpreter',
      );

      final area = await api.service.fetch(center);

      expect(api.requests.single.url.host, 'overpass.example.test');
      expect(
        api.requests.single.bodyFields['data'],
        allOf(startsWith('[out:json]'), contains('around:450,52.4870,13.4250')),
      );
      expect(area.streets.single.tags['name'], 'Rue de Test');
      expect(area.streets.single.lines.single, hasLength(2));
    });

    test('centre invalide : refusé avant tout appel', () async {
      final api = fake((_) => json(postpassPayload(const [])));

      for (final invalid in const [
        LatLng(89, 2.35),
        LatLng(48.85, 181),
        LatLng(double.nan, 2.35),
      ]) {
        await expectLater(api.service.fetch(invalid), throwsArgumentError);
      }
      expect(api.requests, isEmpty);
    });

    test('adresse non sécurisée refusée', () {
      expect(
        () => OsmAreaService(postpassUrl: 'http://postpass.example.test/api'),
        throwsA(isA<NetworkConfigurationException>()),
      );
    });
  });

  group('lecture', () {
    test('réponses réelles : rues, aires, parkings et bornes', () {
      final kreuzberg = recordedArea('berlin', berlin);
      expect(kreuzberg.streets, hasLength(277));
      expect(kreuzberg.curbsideBays, hasLength(84));
      expect(kreuzberg.carParks, isNotEmpty);
      expect(kreuzberg.chargingStations, hasLength(greaterThan(20)));
      // Une aire dessinée le long d'une rue n'est jamais un parking.
      expect(
        kreuzberg.carParks.toSet().intersection(kreuzberg.curbsideBays.toSet()),
        isEmpty,
      );

      final shibuya = recordedArea('tokyo', tokyo);
      expect(shibuya.streets, hasLength(333));
      expect(shibuya.curbsideBays, isEmpty);
    });

    test('un objet malformé est ignoré, les autres sont gardés', () {
      final features = OsmAreaService.parsePostpass({
        'features': [
          'oops',
          null,
          {'properties': null, 'geometry': null},
          {
            'properties': {
              'osm_type': 'N',
              'osm_id': 'x',
              'tags': {'amenity': 'parking'},
            },
            'geometry': {
              'type': 'Point',
              'coordinates': [2.0, 48.0],
            },
          },
          {
            'properties': {
              'osm_type': 'N',
              'osm_id': 2,
              'tags': {'amenity': 'parking'},
            },
            'geometry': {
              'type': 'Point',
              'coordinates': [2.0, 148.0],
            },
          },
          {
            'properties': {
              'osm_type': 'W',
              'osm_id': 3,
              'tags': {'amenity': 'parking', 'capacity': 12},
            },
            'geometry': {
              'type': 'Polygon',
              'coordinates': [
                [
                  [2.0, 48.0],
                  [2.2, 48.0],
                  [2.2, 48.1],
                  [2.0, 48.1],
                  [2.0, 48.0],
                ],
              ],
            },
          },
        ],
      });

      final parking = features.single;
      expect(parking.ref, 'way/3');
      expect(parking.isArea, isTrue);
      expect(parking.tags['capacity'], '12');
      expect(parking.center.latitude, closeTo(48.05, 1e-9));
      expect(parking.center.longitude, closeTo(2.1, 1e-9));
    });
  });

  group('pannes', () {
    test('erreur HTTP ou réponse illisible : typée, jamais une zone vide', () {
      return Future.wait([
        for (final (response, matcher) in [
          (http.Response('saturé', 503), isA<NetworkHttpException>()),
          (http.Response('<html>', 200), isA<NetworkPayloadException>()),
          (json({'features': 'oops'}), isA<NetworkPayloadException>()),
          (json(const {}), isA<NetworkPayloadException>()),
        ])
          () async {
            final api = fake((_) => response);
            await expectLater(api.service.fetch(center), throwsA(matcher));
            expect(api.requests, hasLength(1), reason: 'jamais rejouée');
          }(),
      ]);
    });

    test('Overpass interrompu côté serveur : une erreur, pas « rien »', () {
      final api = fake(
        (_) => json({
          'elements': const <Object>[],
          'remark': 'runtime error: Query timed out after 26 seconds.',
        }),
        overpassUrl: 'https://overpass.example.test/api/interpreter',
      );

      return expectLater(
        api.service.fetch(center),
        throwsA(isA<NetworkPayloadException>()),
      );
    });

    test('après close : erreur typée, aucun appel', () async {
      final api = fake((_) => json(postpassPayload(const [])));
      api.service.dispose();

      await expectLater(
        api.service.fetch(center),
        throwsA(isA<NetworkClientClosedException>()),
      );
      expect(api.requests, isEmpty);
    });
  });

  group('secours', () {
    bool isBackup(http.Request request) =>
        request.url.host == 'secours.example.test';

    test('la source répond : le secours n’est pas dérangé', () async {
      final api = fake(
        (_) => json(postpassPayload([node(1)])),
        backupUrl: backup,
      );

      await api.service.fetch(center);

      expect(api.requests.single.url.toString(), endpoint);
    });

    test('source en panne : le secours donne la même zone, une fois', () async {
      final api = fake(
        (request) => isBackup(request) ? street('Gasse') : json(null, 503),
        backupUrl: backup,
      );

      final area = await api.service.fetch(center);

      expect(area.streets.single.tags['name'], 'Gasse');
      expect(api.requests.map((request) => request.url.toString()), [
        endpoint,
        backup,
      ]);
      // Sa réponse est gardée comme celle de la source.
      expect(await api.service.fetch(center), same(area));
      expect(api.requests, hasLength(2));
    });

    test('secours par continent : celui de la destination', () async {
      for (final (city, path) in [
        (center, '/api/interpreter'),
        (newYork, '/api-na/interpreter'),
        (const LatLng(33.5903, -7.5912), '/api-af/interpreter'),
      ]) {
        final api = fake(
          (request) => isBackup(request) ? street('Gasse') : json(null, 503),
          backupUrl: 'https://secours.example.test/{region}/interpreter',
        );
        await api.service.fetch(city);
        expect(api.requests.last.url.path, path);
      }

      // Loin de tout, aucun continent à désigner : pas de secours.
      final lost = fake(
        (_) => json(null, 503),
        backupUrl: 'https://secours.example.test/{region}/interpreter',
      );
      await expectLater(
        lost.service.fetch(const LatLng(-45, -130)),
        throwsA(isA<NetworkHttpException>()),
      );
      expect(lost.requests, hasLength(1));
    });

    test('lieu absent du secours : une panne, pas « rien ici »', () async {
      final api = fake(
        (request) => isBackup(request)
            ? json({'elements': const <Object>[]})
            : json(null, 503),
        backupUrl: backup,
      );

      await expectLater(
        api.service.fetch(center),
        throwsA(isA<NetworkHttpException>()),
      );
    });

    test('le secours ne reçoit que le centre arrondi', () async {
      final api = fake(
        (request) => isBackup(request) ? street('Gasse') : json(null, 503),
        backupUrl: backup,
      );

      await api.service.fetch(const LatLng(52.48701234, 13.42498765));

      expect(
        api.requests.last.bodyFields['data'],
        OsmAreaService.overpassQuery(center),
      );
    });

    test('source lente : la première réponse l’emporte', () async {
      for (final isBackupFirst in [true, false]) {
        final usual = Completer<http.Response>();
        final other = Completer<http.Response>();
        final api = fake(
          (request) => isBackup(request) ? other.future : usual.future,
          backupUrl: backup,
          patience: const Duration(milliseconds: 5),
        );

        final area = api.service.fetch(center);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(api.requests, hasLength(2), reason: 'le secours est appelé');
        if (isBackupFirst) {
          other.complete(street('Gasse'));
          expect((await area).streets, hasLength(1));
          usual.complete(json(null, 504));
        } else {
          usual.complete(json(postpassPayload([node(1)])));
          expect((await area).streets, isEmpty);
          other.complete(json(null, 504));
        }
        await pumpEventQueue();
      }
    });

    test('après une panne : les deux ensemble pendant 10 min, sans attendre, '
        'et la source seule dès qu’elle va mieux', () async {
      var now = DateTime.utc(2026, 12, 23, 15);
      var answer = (http.Request request) => isBackup(request)
          ? Future.value(street('Gasse'))
          : Future.value(json(null, 503));
      final api = fake(
        (request) => answer(request),
        backupUrl: backup,
        clock: () => now,
      );
      List<bool> asked() {
        final targets = [for (final request in api.requests) isBackup(request)];
        api.requests.clear();
        return targets;
      }

      await api.service.fetch(center);
      expect(asked(), [false, true]);

      // La source ne répond plus du tout : personne n'attend [patience].
      final silent = Completer<http.Response>();
      answer = (request) =>
          isBackup(request) ? Future.value(street('Gasse')) : silent.future;
      now = now.add(const Duration(minutes: 9));
      await api.service
          .fetch(newYork)
          .timeout(const Duration(milliseconds: 500));
      expect(asked(), unorderedEquals([false, true]));

      // Elle n'a pas fini la demande précédente : elle n'en reçoit pas deux.
      await api.service
          .fetch(const LatLng(48.8566, 2.3522))
          .timeout(const Duration(milliseconds: 500));
      expect(asked(), [true]);

      // La voilà revenue, et prompte : le secours n'est plus dérangé.
      answer = (request) => Future.value(json(postpassPayload([node(1)])));
      silent.complete(json(postpassPayload([node(1)])));
      await pumpEventQueue();
      api.requests.clear();
      await api.service.fetch(const LatLng(35.6595, 139.7005));
      expect(asked(), [false]);
    });

    test('secours en panne aussi : la source lente garde sa chance', () async {
      final usual = Completer<http.Response>();
      final api = fake(
        (request) => isBackup(request) ? json(null, 429) : usual.future,
        backupUrl: backup,
        patience: const Duration(milliseconds: 5),
      );

      final area = api.service.fetch(center);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(api.requests, hasLength(2));
      usual.complete(json(postpassPayload([node(1)])));

      expect((await area).features.single.id, 1);
    });

    test('les deux en panne : l’erreur de la source, rien d’inventé', () async {
      final api = fake(
        (request) => json(null, isBackup(request) ? 429 : 503),
        backupUrl: backup,
      );

      await expectLater(
        api.service.fetch(center),
        throwsA(
          isA<NetworkHttpException>().having(
            (error) => error.statusCode,
            'statut',
            503,
          ),
        ),
      );
      expect(api.requests, hasLength(2), reason: 'une seule fois chacun');
    });

    test('service fermé : le secours n’est pas appelé', () async {
      final api = fake((_) => json(null, 503), backupUrl: backup);
      api.service.dispose();

      await expectLater(
        api.service.fetch(center),
        throwsA(isA<NetworkClientClosedException>()),
      );
      expect(api.requests, isEmpty);
    });
  });

  group('cache et file d attente', () {
    test('une zone lue sert 24 h, à ~11 m près', () async {
      var now = DateTime.utc(2026, 12, 22, 9);
      final api = fake(
        (_) => json(postpassPayload([node(1)])),
        clock: () => now,
      );

      final first = await api.service.fetch(center);
      now = now.add(const Duration(hours: 23));
      final again = await api.service.fetch(const LatLng(52.48701, 13.42498));
      expect(again, same(first));
      expect(api.requests, hasLength(1));

      now = now.add(const Duration(hours: 2));
      await api.service.fetch(center);
      expect(api.requests, hasLength(2));
    });

    test('une erreur n est jamais mémorisée', () async {
      var failing = true;
      final api = fake(
        (_) => failing ? json(null, 504) : json(postpassPayload([node(1)])),
      );

      await expectLater(
        api.service.fetch(center),
        throwsA(isA<NetworkHttpException>()),
      );
      failing = false;
      expect((await api.service.fetch(center)).features, hasLength(1));
      expect(api.requests, hasLength(2));
    });

    test('deux demandes de la même zone partagent la requête', () async {
      final gate = Completer<http.Response>();
      final api = fake((_) => gate.future);

      final first = api.service.fetch(center);
      final second = api.service.fetch(center);
      await pumpEventQueue();
      expect(api.requests, hasLength(1));

      gate.complete(json(postpassPayload([node(1)])));
      expect(await first, same(await second));
    });

    test('deux zones différentes : une requête à la fois', () async {
      final gates = [Completer<http.Response>(), Completer<http.Response>()];
      var calls = 0;
      final api = fake((_) => gates[calls++].future);

      final first = api.service.fetch(center);
      final second = api.service.fetch(newYork);
      await pumpEventQueue();
      expect(api.requests, hasLength(1), reason: 'la seconde attend');

      // Même une panne de la première libère la file.
      gates[0].complete(json(null, 502));
      await expectLater(first, throwsA(isA<NetworkHttpException>()));
      await pumpEventQueue();
      expect(api.requests, hasLength(2));
      gates[1].complete(json(postpassPayload([node(2)])));
      expect((await second).features.single.id, 2);
    });
  });

  test('point représentatif : nœud, milieu d une ligne, centre d une aire', () {
    OsmFeature feature(List<LatLng> line, {bool isArea = false}) => OsmFeature(
      type: 'way',
      id: 1,
      tags: const {'amenity': 'parking'},
      lines: [line],
      isArea: isArea,
    );

    expect(feature(const [LatLng(1, 2)]).center, const LatLng(1, 2));
    expect(
      feature(const [LatLng(0, 0), LatLng(1, 1), LatLng(5, 5)]).center,
      const LatLng(1, 1),
    );
    expect(
      feature(const [
        LatLng(0, 0),
        LatLng(0, 4),
        LatLng(2, 4),
        LatLng(0, 0),
      ], isArea: true).center,
      const LatLng(1, 2),
    );
  });
}
