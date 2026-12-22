import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/geocoding_service.dart';
import 'package:parking_app/services/network_client.dart';
import 'package:parking_app/services/osm_place_search.dart';
import 'package:parking_app/services/world_city_index.dart';

import 'support/geo.dart';

void main() {
  GeocodingService serviceFor(
    FakeSearchServers servers, {
    DateTime Function()? clock,
  }) => GeocodingService(
    client: servers.client,
    endpoint: 'https://data.geopf.fr/geocodage/search',
    worldEndpoint: 'https://photon.example.test/api/',
    placeSearch: OsmPlaceSearch(
      client: servers.client,
      postpassUrl: 'https://postpass.geofabrik.de/api/interpreter',
    ),
    clock: clock,
  );

  List<String> names(List<GeocodingResult> results) => [
    for (final result in results) result.displayName,
  ];

  final times = photonPlace(
    lat: 40.7580,
    lon: -73.9855,
    name: 'Times Square',
    district: 'Manhattan',
    city: 'New York',
    state: 'New York',
    country: 'États-Unis',
    countrycode: 'US',
  );

  group('France', () {
    test(
      'une adresse de Paris arrive en tête, sans le moteur mondial',
      () async {
        final servers = FakeSearchServers();
        final results = await serviceFor(servers).search('10 rue de rivoli');

        expect(results.first.displayName, '10 Rue de Rivoli, 75004 Paris');
        expect(results.first.kind, GeocodingKind.address);
        expect(names(results), contains('10 Rue de Rivoli, 59800 Lille'));
        expect(servers.ign.single.queryParameters, {
          'q': '10 rue de rivoli',
          'index': 'address,poi',
          'limit': '6',
          'lat': '48.8566',
          'lon': '2.3522',
        });
        expect(servers.world, isEmpty);
      },
    );

    test('un monument, un musée, une gare', () async {
      final service = serviceFor(FakeSearchServers());
      expect(
        names(await service.search('tour eiffel')).first,
        'Tour Eiffel, 75007 Paris',
      );
      // « Louvres » (Val-d'Oise) commence comme « louvre » : elle passe
      // après le musée.
      final louvre = names(await service.search('louvre'));
      expect(
        louvre.indexOf('Musée du Louvre, 75001 Paris'),
        lessThan(louvre.indexOf("Louvres, Val-d'Oise")),
      );
      // La gare et sa station de métro n'occupent qu'une ligne.
      final gare = await service.search('gare de lyon');
      expect(gare.first.displayName, 'Gare de Lyon, 75012 Paris');
      expect(gare.first.kind, GeocodingKind.station);
      expect(
        names(gare).where((name) => name == 'Gare de Lyon, 75012 Paris'),
        hasLength(1),
      );
    });

    test('une rue d’une autre ville se trouve depuis Paris', () async {
      final servers = FakeSearchServers();
      final results = await serviceFor(servers).search('place bellecour');
      expect(results.first.displayName, 'Place Bellecour, 69002 Lyon');
      expect(servers.world, isEmpty);
    });

    test('la ville citée devient le centre de la recherche', () async {
      final servers = FakeSearchServers();
      final results = await serviceFor(servers).search('aeroport nice');
      expect(servers.ign.single.queryParameters['lat'], '43.7');
      expect(servers.ign.single.queryParameters['lon'], '7.3');
      expect(
        names(results),
        contains("Aéroport de Nice-Côte d'Azur, 06000 Nice"),
      );
    });

    test('la position envoyée est arrondie à onze kilomètres', () async {
      final servers = FakeSearchServers(onIgn: (_) => {'features': <Object>[]});
      final service = serviceFor(servers);
      await service.search(
        'rue inconnue',
        near: const LatLng(45.764043, 4.835659),
      );
      expect(servers.ign.single.queryParameters['lat'], '45.8');
      expect(servers.ign.single.queryParameters['lon'], '4.8');
      for (final uri in servers.requests) {
        expect('$uri', isNot(contains('45.76')));
        expect('$uri', isNot(contains('4.83')));
      }
      // À Paris, toujours le même point : le centre de la ville.
      expect(
        GeocodingService.coarse(const LatLng(48.8841, 2.3322)),
        const LatLng(48.8566, 2.3522),
      );
    });
  });

  group('grandes villes', () {
    test('« londres » répond sans moteur mondial ni hameau breton', () async {
      final servers = FakeSearchServers();
      final results = await serviceFor(servers).search('londres');
      expect(names(results), ['Londres, Royaume-Uni']);
      expect(results.single.kind, GeocodingKind.city);
      expect(servers.world, isEmpty);
    });

    test('les villes homonymes françaises restent proposées', () async {
      final service = serviceFor(FakeSearchServers());
      expect(names(await service.search('vienne')), [
        'Vienne, Autriche',
        'Vienne, Isère',
      ]);
      final valence = names(await service.search('valence'));
      expect(valence.first, 'Valence, Espagne');
      expect(valence, contains('Valence, Drôme'));
    });

    test('hors ligne, l’annuaire embarqué répond encore', () async {
      final service = serviceFor(FakeSearchServers(ignDown: true));
      expect(names(await service.search('barcel')).first, 'Barcelone, Espagne');
      expect(names(await service.search('lyon')).first, 'Lyon, France');
      await expectLater(
        service.search('10 rue de rivoli'),
        throwsA(isA<NetworkException>()),
      );
    });

    test('suggestions immédiates pendant la frappe', () {
      final service = serviceFor(FakeSearchServers());
      expect(names(service.suggestCities('tok')), ['Tokyo, Japon']);
      expect(names(service.suggestCities('riv')), isEmpty);
      expect(names(service.suggestCities('12 rue')), isEmpty);
    });
  });

  group('monde', () {
    test('un lieu célèbre se trouve depuis Paris', () async {
      final servers = FakeSearchServers(photon: [times]);
      final service = serviceFor(servers);
      final results = await service.search('times square');
      expect(
        results.first.displayName,
        'Times Square, Manhattan, New York, États-Unis',
      );
      expect(service.worldSearchUnavailable, isFalse);
      expect(servers.world.single.queryParameters, {
        'q': 'times square',
        'limit': '7',
        'lang': 'fr',
        'lat': '48.8566',
        'lon': '2.3522',
      });
    });

    test('un homonyme français ne cache pas le vrai Central Park', () async {
      final servers = FakeSearchServers(
        photon: [
          photonPlace(
            lat: 40.7825,
            lon: -73.9655,
            name: 'Central Park',
            district: 'Manhattan',
            city: 'New York',
            country: 'États-Unis',
            countrycode: 'US',
            osmKey: 'leisure',
            osmValue: 'park',
          ),
        ],
      );
      final results = names(await serviceFor(servers).search('central park'));
      expect(
        results,
        contains('Central Park, Manhattan, New York, États-Unis'),
      );
    });

    test('le numéro suit l’usage du pays', () async {
      Map<String, Object?> address(
        String street,
        String number,
        String city,
        String country,
        String code,
      ) => photonPlace(
        lat: 0,
        lon: 0,
        housenumber: number,
        street: street,
        city: city,
        country: country,
        countrycode: code,
        osmKey: 'building',
        osmValue: 'yes',
      );
      Future<String> find(Map<String, Object?> place) async => names(
        await serviceFor(
          FakeSearchServers(photon: [place]),
        ).search('adresse à londres'),
      ).first;
      expect(
        await find(
          address('5th Avenue', '350', 'New York', 'États-Unis', 'US'),
        ),
        '350 5th Avenue, New York, États-Unis',
      );
      expect(
        await find(address('Oranienstraße', '40', 'Berlin', 'Allemagne', 'DE')),
        'Oranienstraße 40, Berlin, Allemagne',
      );
    });

    test('un pays ou une région n’est pas une destination', () async {
      final servers = FakeSearchServers(
        photon: [
          photonPlace(
            lat: 43,
            lon: -75,
            name: 'New York',
            country: 'États-Unis',
            countrycode: 'US',
            osmValue: 'state',
          ),
          times,
        ],
      );
      final results = await serviceFor(servers).search('times square ny');
      expect(names(results), ['Times Square, Manhattan, New York, États-Unis']);
    });

    test('depuis Berlin, on cherche d’abord autour de Berlin', () async {
      final servers = FakeSearchServers(
        photon: [
          photonPlace(
            lat: 52.5219,
            lon: 13.4132,
            name: 'Alexanderplatz',
            district: 'Mitte',
            city: 'Berlin',
            country: 'Allemagne',
            countrycode: 'DE',
          ),
        ],
      );
      final results = await serviceFor(
        servers,
      ).search('alexanderplatz', near: const LatLng(52.487, 13.425));
      expect(names(results), ['Alexanderplatz, Mitte, Berlin, Allemagne']);
      expect(servers.ign, isEmpty);
      expect(servers.world.single.queryParameters['lat'], '52.5');
      expect(servers.world.single.queryParameters['lon'], '13.4');
    });
  });

  group('moteur mondial en panne', () {
    test('l’adresse se trouve quand même, dans OpenStreetMap', () async {
      final servers = FakeSearchServers(
        places: recordedPlaces('new_york_350_5th_avenue'),
      );
      final service = serviceFor(servers);
      final results = await service.search('350 5th avenue new york');
      // L'Empire State Building.
      expect(results.first.displayName, '350 5th Avenue, New York, États-Unis');
      expect(results.first.location.latitude, closeTo(40.7484, 0.001));
      expect(results.first.location.longitude, closeTo(-73.9857, 0.001));
      expect(names(results).last, 'New York, États-Unis');
      expect(service.worldSearchUnavailable, isFalse);
    });

    test('Trafalgar Square, un quai de bus ne compte pas', () async {
      final results = names(
        await serviceFor(
          FakeSearchServers(places: recordedPlaces('londres_trafalgar_square')),
        ).search('trafalgar square london'),
      );
      expect(results.first, 'Trafalgar Square, Londres, Royaume-Uni');
      expect(results.where((name) => name == results.first), hasLength(1));
    });

    test('à Tokyo, le nom anglais ou français est lisible', () async {
      final results = names(
        await serviceFor(
          FakeSearchServers(places: recordedPlaces('tokyo_crossing')),
        ).search('shibuya crossing', near: const LatLng(35.66, 139.70)),
      );
      expect(results.first, 'Shibuya Crossing, Shibuya, Japon');
      for (final name in results) {
        expect(name, isNot(matches(RegExp(r'[\u3040-\u9FFF]'))));
      }
    });

    test('à Casablanca et à Dubaï, une seule écriture', () async {
      final casablanca = await serviceFor(
        FakeSearchServers(places: recordedPlaces('casablanca_mohammed_v')),
      ).search('boulevard mohammed v casablanca');
      expect(
        casablanca.first.displayName,
        'Boulevard Mohammed V, Casablanca, Maroc',
      );
      final dubai = await serviceFor(
        FakeSearchServers(places: recordedPlaces('dubai_burj_khalifa')),
      ).search('burj khalifa dubai');
      expect(
        dubai.first.displayName,
        'Burj Khalifa, Dubaï, Émirats arabes unis',
      );
    });

    test('sans ville connue, l’app dit que la recherche est limitée', () async {
      final servers = FakeSearchServers();
      final service = serviceFor(servers);
      expect(await service.search('times square'), isEmpty);
      expect(service.worldSearchUnavailable, isTrue);
      expect(servers.placeQueries, isEmpty);
      // La recherche suivante, en France, n'en garde pas la trace.
      await service.search('10 rue de rivoli');
      expect(service.worldSearchUnavailable, isFalse);
    });

    test('tout en panne : la ville citée reste proposée', () async {
      final service = serviceFor(FakeSearchServers());
      expect(names(await service.search('trafalgar square london')), [
        'Londres, Royaume-Uni',
      ]);
      expect(service.worldSearchUnavailable, isTrue);
    });

    test('le service en panne est laissé tranquille deux minutes', () async {
      var now = DateTime.utc(2026, 12, 22, 12);
      final servers = FakeSearchServers();
      final service = serviceFor(servers, clock: () => now);
      await service.search('times square');
      await service.search('big ben');
      expect(servers.world, hasLength(1));
      now = now.add(GeocodingService.worldPause);
      await service.search('big ben');
      expect(servers.world, hasLength(2));
    });
  });

  test('la même recherche n’est pas envoyée deux fois', () async {
    final servers = FakeSearchServers();
    final service = serviceFor(servers);
    await service.search('10 rue de rivoli');
    await service.search('10 Rue de Rivoli ');
    expect(servers.ign, hasLength(1));
  });

  test('rien d’exploitable : aucune requête', () async {
    final servers = FakeSearchServers();
    final service = serviceFor(servers);
    expect(await service.search('  &é '), isEmpty);
    expect(await service.search('ab'), isEmpty);
    expect(servers.requests, isEmpty);
  });

  test('la requête de secours ne contient que lettres et chiffres saisis', () {
    final sql = OsmPlaceSearch.query([
      "d'); drop table x; --",
      'rivoli',
      '12',
    ], WorldCityIndex.shared.suggest('milan').first.city.location);
    expect(sql, isNot(contains('drop')));
    expect(sql, contains('"addr:housenumber":"12"'));
    expect(sql, contains('ST_MakeEnvelope('));
  });

  group('anciens services injectés', () {
    test('parse encore IGN completion', () async {
      final service = GeocodingService(
        endpoint: 'https://data.geopf.fr/geocodage/completion/',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'status': 'OK',
              'results': [
                {
                  'fulltext': '10 rue de Rivoli 75004 Paris',
                  'x': 2.3572,
                  'y': 48.8555,
                },
              ],
            }),
            200,
          ),
        ),
      );
      final results = await service.search('rue de Rivoli');
      expect(results.single.displayName, contains('Rivoli'));
    });

    test('parse encore Nominatim avec endpoint explicite', () async {
      late Uri requestedUri;
      final service = GeocodingService(
        endpoint: 'https://nominatim.example.test/search',
        client: MockClient((request) async {
          requestedUri = request.url;
          return http.Response(
            jsonEncode([
              {
                'display_name': 'Paris, France',
                'lat': '48.8566',
                'lon': '2.3522',
              },
            ]),
            200,
          );
        }),
      );
      final results = await service.search('Paris');
      expect(requestedUri.queryParameters['q'], 'Paris');
      expect(requestedUri.queryParameters, isNot(contains('text')));
      expect(results.single.displayName, 'Paris, France');
    });
  });
}
