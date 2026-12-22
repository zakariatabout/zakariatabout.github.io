import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/config.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/services/live_parking_service.dart';
import 'package:parking_app/services/network_client.dart';

import 'support/live.dart';

const nantes = LatLng(47.21394, -1.55731);
const strasbourg = LatLng(48.5800, 7.7500);
const ghent = LatLng(51.0540, 3.7250);
const hongKong = LatLng(22.2800, 114.1650);
const stuttgart = LatLng(48.7758, 9.1829);

http.Response ok(String body) => http.Response.bytes(
  utf8.encode(body),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// Répond à chaque source avec sa vraie réponse enregistrée.
http.Response recordedAnswer(http.Request request) {
  final url = request.url;
  return ok(
    recorded(switch (url.host) {
      'data.nantesmetropole.fr' => 'nantes',
      'data.strasbourg.eu' => 'strasbourg',
      'data.stad.gent' => 'ghent',
      'api.data.gov.hk' => 'hong_kong_${url.queryParameters['data']}',
      'api.mobidata-bw.de' => 'stuttgart',
      _ => throw StateError('Source inattendue : $url'),
    }),
  );
}

({LiveParkingService service, List<http.Request> requests}) fake({
  FutureOr<http.Response> Function(http.Request request)? respond,
  DateTime Function()? clock,
}) {
  final requests = <http.Request>[];
  final service = LiveParkingService(
    client: MockClient((request) async {
      requests.add(request);
      return (respond ?? recordedAnswer)(request);
    }),
    clock: clock ?? () => recordedAt,
  );
  addTearDown(service.close);
  return (service: service, requests: requests);
}

ParkingGarage named(LiveParkings parkings, String name) =>
    parkings.garages.singleWhere((garage) => garage.name == name);

void main() {
  test('hors des villes en direct, aucune requête ne part', () async {
    final api = fake();
    for (final place in const [
      LatLng(48.8566, 2.3522), // Paris
      LatLng(52.4870, 13.4250), // Berlin
      LatLng(40.7580, -73.9855), // New York
      LatLng(-33.8688, 151.2093), // Sydney
    ]) {
      expect(LiveParkingService.covers(place), isFalse);
      final parkings = await api.service.fetch(place);
      expect(parkings.garages, isEmpty);
      expect(parkings.attributions, isEmpty);
    }
    expect(api.requests, isEmpty);
  });

  group('Nantes', () {
    test('la requête ne porte que la zone, arrondie à ~11 m', () async {
      final api = fake();
      await api.service.fetch(const LatLng(47.2139449, -1.5573123));
      final request = api.requests.single;
      expect(request.method, 'GET');
      expect(request.headers['User-Agent'], kUserAgent);
      expect(request.url.queryParameters, {
        'where':
            "within_distance(location, geom'POINT(-1.5573 47.2139)', 1500m)",
        'limit': '100',
      });
    });

    test('chaque statut publié est respecté', () async {
      final parkings = await fake().service.fetch(nantes);

      final open = named(parkings, 'Les Machines');
      expect(open.source, GarageSource.liveFeed);
      expect(open.totalSpaces, 397);
      expect(open.address, 'Rue Arthur III');
      expect(open.live!.freeSpaces, 283);
      expect(open.live!.isFull, isFalse);
      expect(open.live!.isClosed, isFalse);
      expect(open.live!.asOf, DateTime.utc(2026, 12, 22, 14, 53, 40));
      expect(open.live!.provider, 'Nantes Métropole');

      final subscribersOnlyNow = named(parkings, 'Feydeau');
      expect(subscribersOnlyNow.live!.isClosed, isTrue);
      expect(
        subscribersOnlyNow.live!.freeSpaces,
        isNull,
        reason: '6 places libres, mais pas pour un visiteur en ce moment',
      );

      final outOfService = named(parkings, 'Gloriette 2');
      expect(outOfService.live, isNull);
      expect(outOfService.totalSpaces, isNull);

      expect(named(parkings, 'Chu 2').live!.isFull, isTrue);
      expect(parkings.attributions, ['Nantes Métropole (ODbL)']);
    });

    test('un parking est complet au seuil fixé par la ville', () async {
      final api = fake(
        respond: (_) => ok(
          jsonEncode({
            'results': [
              {
                'grp_identifiant': 1,
                'grp_nom': 'SEUIL',
                'grp_statut': 5,
                'grp_disponible': 9,
                'grp_complet': 10,
                'grp_exploitation': 490,
                'grp_horodatage': '2026-12-22T14:55:00+00:00',
                'location': {'lon': -1.5573, 'lat': 47.2139},
              },
            ],
          }),
        ),
      );
      final garage = (await api.service.fetch(nantes)).garages.single;
      expect(garage.live!.isFull, isTrue);
      expect(garage.live!.freeSpaces, 9);
    });
  });

  test('Strasbourg : l’heure du relevé est relue en heure locale', () async {
    final parkings = await fake().service.fetch(strasbourg);

    final rivetoile = named(parkings, 'Parking Rivetoile');
    expect(rivetoile.live!.freeSpaces, 808);
    expect(
      rivetoile.live!.asOf.isAtSameMomentAs(
        DateTime.utc(2026, 12, 22, 14, 54, 30),
      ),
      isTrue,
      reason: '« 15:54:30+00:00 » publié à 14:54:30 UTC',
    );
    // Une place restante, mais la ville l'affiche complet à l'entrée.
    expect(named(parkings, 'Parking Bateliers').live!.isFull, isTrue);
    final closed = named(parkings, 'Parking Gutenberg');
    expect(closed.live!.isClosed, isTrue);
    expect(closed.live!.freeSpaces, isNull);
  });

  test('Gand : places, horaires et exploitant', () async {
    final parkings = await fake().service.fetch(ghent);
    final reep = named(parkings, 'Reep');
    expect(reep.live!.freeSpaces, 40);
    expect(reep.totalSpaces, 455);
    expect(reep.hoursLabel, '24/7');
    expect(reep.operatorName, 'Mobiliteitsbedrijf Gent');
    expect(reep.hasFee, isNull);
    expect(parkings.garages, hasLength(7));
  });

  test('Hong Kong : nombre exact, simple « oui » ou pas de donnée', () async {
    final api = fake();
    final parkings = await api.service.fetch(hongKong);

    expect(api.requests, hasLength(2));
    expect(
      api.requests.first.url.queryParameters['extent'],
      '114.1505,22.2665,114.1795,22.2935',
    );
    expect(named(parkings, 'City Hall Car Park').live!.freeSpaces, 115);
    expect(
      named(
        parkings,
        'City Hall Car Park',
      ).live!.asOf.isAtSameMomentAs(DateTime.utc(2026, 12, 22, 14, 54, 18)),
      isTrue,
    );
    // Relevé d'il y a plus d'une heure : la fiche reste, sans places.
    expect(named(parkings, 'Hopewell Carpark').live, isNull);
    // -1 veut dire « pas de donnée », jamais « complet ».
    expect(named(parkings, 'Wu Chung House').live, isNull);
    final closed = named(parkings, 'Sun Hung Kai Centre');
    expect(closed.live!.isClosed, isTrue);
    expect(closed.live!.freeSpaces, isNull);
  });

  group('Bade-Wurtemberg', () {
    test('voitures seulement, exploitants nommés', () async {
      final api = fake();
      final parkings = await api.service.fetch(stuttgart);

      expect(
        parkings.garages.map((garage) => garage.name),
        isNot(contains('Anlehnbügel')),
        reason: 'arceaux à vélos',
      );
      final gerber = named(parkings, 'Das Gerber');
      expect(gerber.live!.freeSpaces, 164);
      expect(gerber.totalSpaces, 561);
      expect(gerber.kind, GarageKind.underground);
      expect(named(parkings, 'Börsenplatz').live!.isFull, isTrue);
      expect(parkings.attributions.single, startsWith('MobiData BW'));
    });

    test('un relevé de 1970 ou de l’été dernier n’est pas du direct', () async {
      final parkings = await fake().service.fetch(stuttgart);
      expect(named(parkings, 'Rathausgarage').live, isNull);
      expect(
        named(parkings, 'Schloßgarten (verbunden mit Marstallstraße)').live,
        isNull,
        reason: '244 places « libres » datent du 13 août',
      );
      final breuninger = named(parkings, 'Breuninger (zukünftig Mobility Hub)');
      expect(breuninger.totalSpaces, isNull, reason: 'capacité publiée : 0');
    });

    test('le même parking publié deux fois ne fait qu’une fiche', () async {
      final parkings = await fake().service.fetch(stuttgart);
      expect(
        parkings.garages.where(
          (garage) => garage.name.contains('Landesbibliothek'),
        ),
        hasLength(1),
      );
    });
  });

  test('vingt minutes plus tard, plus rien n’est « en direct »', () async {
    for (final place in [nantes, strasbourg, ghent, hongKong, stuttgart]) {
      final api = fake(
        clock: () => recordedAt.add(const Duration(minutes: 20)),
      );
      final parkings = await api.service.fetch(place);
      expect(parkings.garages, isNotEmpty);
      expect(
        parkings.garages.where((garage) => garage.live != null),
        isEmpty,
        reason: '$place',
      );
    }
  });

  test('cache d’une minute, puis nouvelle lecture', () async {
    var now = recordedAt;
    final api = fake(clock: () => now);
    await api.service.fetch(nantes);
    await api.service.fetch(nantes);
    expect(api.requests, hasLength(1));
    now = now.add(const Duration(seconds: 61));
    await api.service.fetch(nantes);
    expect(api.requests, hasLength(2));
  });

  test('une panne se signale, une réponse illisible aussi', () async {
    final down = fake(respond: (_) => http.Response('non', 503));
    await expectLater(
      down.service.fetch(nantes),
      throwsA(isA<NetworkException>()),
    );
    final broken = fake(respond: (_) => ok('{"results": "?"}'));
    await expectLater(
      broken.service.fetch(nantes),
      throwsA(isA<NetworkPayloadException>()),
    );
  });
}
