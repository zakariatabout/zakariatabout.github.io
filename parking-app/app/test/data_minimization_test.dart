import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/course.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/services/community_service.dart';
import 'package:parking_app/services/geocoding_service.dart';
import 'package:parking_app/services/cities/city_feeds.dart';
import 'package:parking_app/services/cities/city_rules_service.dart';
import 'package:parking_app/services/osm_area_service.dart';
import 'package:parking_app/services/osm_place_search.dart';
import 'package:parking_app/services/paris_parking_service.dart';
import 'package:parking_app/services/routing_service.dart';

import 'support/geo.dart';

/// Position au décimètre, telle que la donne un GPS.
const _precise = LatLng(48.856613579, 2.352221987);

/// Ces tests verrouillent une garantie de confidentialité : aucun service
/// tiers ne reçoit une position plus précise que ce dont il a besoin.
void main() {
  test(
    'itinéraire : coordonnées envoyées au mètre, pas au décimètre',
    () async {
      late Uri requested;
      final service = RoutingService(
        endpoint: 'https://routing.example.test/route/v1/driving',
        client: MockClient((request) async {
          requested = request.url;
          return http.Response(jsonEncode({'routes': <Object>[]}), 200);
        }),
      );

      await service.route(const [_precise, LatLng(48.860000001, 2.360000001)]);

      expect(requested.path, endsWith('/2.35222,48.85661;2.36000,48.86000'));
      expect(requested.toString(), isNot(contains('48.856613')));
    },
  );

  test('en roulant : le départ au mètre, le cap au degré', () async {
    late Uri requested;
    final service = RoutingService(
      endpoint: 'https://routing.example.test/route/v1/driving',
      client: MockClient((request) async {
        requested = request.url;
        return http.Response(jsonEncode({'routes': <Object>[]}), 200);
      }),
    );

    await service.route(
      const [_precise, LatLng(48.860000001, 2.360000001)],
      course: const Course(
        headingDegrees: 41.7382,
        speedMetersPerSecond: 11.2847,
      ),
    );

    final start = requested.pathSegments.last.split(';').first;
    expect(start, matches(RegExp(r'^2\.\d{5},48\.\d{5}$')));
    expect(requested.queryParameters['bearings'], '42,60;');
    expect(requested.toString(), isNot(contains('11.2')));
  });

  test('temps de conduite : les mêmes coordonnées au mètre', () async {
    late Uri requested;
    final service = RoutingService(
      endpoint: 'https://routing.example.test/route/v1/driving',
      client: MockClient((request) async {
        requested = request.url;
        return http.Response(jsonEncode({'code': 'NoTable'}), 200);
      }),
    );

    await service.drivingTimes(const [_precise, LatLng(48.860000001, 2.36)]);

    expect(
      requested.path,
      '/table/v1/driving/2.35222,48.85661;2.36000,48.86000',
    );
    expect(requested.queryParameters, {'skip_waypoints': 'true'});
  });

  group('recherche d’adresse', () {
    GeocodingService serviceFor(FakeSearchServers servers) => GeocodingService(
      client: servers.client,
      endpoint: 'https://data.geopf.fr/geocodage/search',
      worldEndpoint: 'https://photon.example.test/api/',
      placeSearch: OsmPlaceSearch(
        client: servers.client,
        postpassUrl: 'https://postpass.geofabrik.de/api/interpreter',
      ),
    );

    // Deux personnes à Tokyo, à trois kilomètres l'une de l'autre.
    const shibuya = LatLng(35.659512, 139.700567);
    const shinjuku = LatLng(35.689634, 139.700599);

    test('à l’étranger : la région, jamais le quartier', () async {
      Future<List<Uri>> ask(LatLng near) async {
        // Un nom que nous ne savons pas lire : le moteur mondial est demandé
        // en français, puis en anglais.
        final place = photonPlace(
          lat: 35.6605,
          lon: 139.7003,
          name: '渋谷',
          city: 'Tokyo',
          country: 'Japon',
          countrycode: 'JP',
          osmId: 7,
        );
        final servers = FakeSearchServers(
          photon: [place],
          photonInEnglish: [place],
        );
        await serviceFor(servers).search('nowhere crossing', near: near);
        return servers.requests;
      }

      final requests = await ask(shibuya);
      expect(requests.map((uri) => uri.queryParameters['lang']), ['fr', 'en']);
      for (final uri in requests) {
        expect(uri.queryParameters['lat'], '35.7');
        expect(uri.queryParameters['lon'], '139.7');
      }
      expect(await ask(shinjuku), requests);
    });

    test(
      'recherche de secours : autour du centre-ville, pas de vous',
      () async {
        Future<List<String>> ask(LatLng near) async {
          // Le moteur mondial refuse la connexion.
          final servers = FakeSearchServers();
          try {
            await serviceFor(servers).search('nowhere crossing', near: near);
          } on Object catch (_) {
            // Personne ne répond : seule la demande compte ici.
          }
          return servers.placeQueries;
        }

        final queries = await ask(shibuya);
        expect(queries, isNotEmpty);
        expect(await ask(shinjuku), queries);
      },
    );
  });

  group('villes qui publient leurs trottoirs', () {
    for (final (index, feed) in cityFeeds().indexed) {
      test(
        '${feed.source.city} : elle apprend le quartier, pas l’adresse',
        () async {
          Future<List<String>> ask(LatLng place) async {
            final requested = <String>[];
            final service = CityRulesService(
              feeds: [cityFeeds()[index]],
              client: MockClient((request) async {
                requested.add('${request.url} ${request.body}');
                return http.Response('[]', 200);
              }),
            );
            await service.fetch(place);
            service.close();
            return requested;
          }

          final area = feed.area;
          double rounded(double a, double b) =>
              ((a + b) / 2 * 1000).round() / 1000;
          final latitude = rounded(area.south, area.north);
          final longitude = rounded(area.west, area.east);
          // Deux adresses du même quartier donnent la même demande.
          final first = await ask(
            LatLng(latitude + 0.00031, longitude - 0.00031),
          );
          expect(first, isNotEmpty);
          expect(
            await ask(LatLng(latitude - 0.00042, longitude + 0.00042)),
            first,
          );
        },
      );
    }
  });

  test('OpenStreetMap : centre arrondi à ~11\u00A0m', () async {
    late String body;
    final service = OsmAreaService(
      postpassUrl: 'https://postpass.example.test/api/interpreter',
      overpassUrl: '',
      backupUrl: '',
      client: MockClient((request) async {
        body = Uri.decodeQueryComponent(request.body);
        return http.Response(jsonEncode({'features': <Object>[]}), 200);
      }),
    );

    await service.fetch(_precise);

    expect(body, contains('ST_MakeEnvelope('));
    // Le même carré que pour le centre arrondi : la position exacte ne peut
    // pas être retrouvée depuis la requête.
    expect(
      body,
      contains(OsmAreaService.postpassQuery(const LatLng(48.8566, 2.3522))),
    );
  });

  test(
    'Paris Data, places et noms de rue : centre arrondi à ~11\u00A0m',
    () async {
      final requested = <Uri>[];
      final service = ParisParkingService(
        baseUrl: 'https://paris.example.test/datasets',
        client: MockClient((request) async {
          requested.add(request.url);
          return http.Response(
            jsonEncode({'total_count': 0, 'results': <Object>[]}),
            200,
          );
        }),
      );

      await service.fetchSpotsOrThrow(_precise);

      // Les noms, l'inventaire d'un coup, puis page par page en secours.
      expect(requested, hasLength(3));
      for (final uri in requested) {
        final where = uri.queryParameters['where']!;
        expect(where, contains("POINT(2.3522 48.8566)"));
        expect(where, isNot(contains('48.85661')));
      }
    },
  );

  test(
    'communauté : le rectangle de lecture ne trahit pas la destination',
    () async {
      late Map<String, dynamic> sent;
      final service = CommunityService(
        supabaseUrl: 'https://project.supabase.co',
        supabaseAnonKey: 'publishable-test-key',
        clock: () => DateTime.utc(2026, 11, 13, 12),
        clientTokenProvider: () async => List.filled(32, 'x').join(),
        client: MockClient((request) async {
          sent = (jsonDecode(request.body) as Map).cast<String, dynamic>();
          return http.Response('[]', 200);
        }),
      );

      await service.recentEventsNearOrThrow(_precise, radiusMeters: 600);

      double decimals(num value) =>
          (value * 1000) - (value * 1000).roundToDouble();
      for (final key in ['p_min_lat', 'p_max_lat', 'p_min_lon', 'p_max_lon']) {
        expect(
          decimals(sent[key] as num).abs(),
          lessThan(1e-6),
          reason: '$key doit tomber sur la grille de 0,001°',
        );
      }
      // Le rectangle couvre toujours le rayon demandé…
      expect(sent['p_min_lat'] as num, lessThan(_precise.latitude - 0.005));
      expect(sent['p_max_lat'] as num, greaterThan(_precise.latitude + 0.005));
      // …mais son centre n'est plus la destination exacte.
      final centerLat =
          ((sent['p_min_lat'] as num) + (sent['p_max_lat'] as num)) / 2;
      expect((centerLat - _precise.latitude).abs(), greaterThan(1e-5));
    },
  );

  test('communauté : deux destinations de la même cellule envoient la même '
      'requête', () async {
    final bodies = <String>[];
    final service = CommunityService(
      supabaseUrl: 'https://project.supabase.co',
      supabaseAnonKey: 'publishable-test-key',
      clock: () => DateTime.utc(2026, 11, 13, 12),
      clientTokenProvider: () async => List.filled(32, 'x').join(),
      client: MockClient((request) async {
        bodies.add(request.body);
        return http.Response('[]', 200);
      }),
    );

    // Deux points distants d'une centaine de mètres, dans la même cellule
    // de 0,001° (centre 48.857 / 2.352).
    await service.recentEventsNearOrThrow(const LatLng(48.85661, 2.35171));
    await service.recentEventsNearOrThrow(const LatLng(48.85742, 2.35243));
    // Un point de la cellule voisine : la requête change.
    await service.recentEventsNearOrThrow(const LatLng(48.85861, 2.35171));

    expect(bodies[0], bodies[1], reason: 'le serveur ne voit que la cellule');
    expect(bodies[2], isNot(bodies[0]));

    // Le rectangle couvre le rayon autour de n'importe quel point de la
    // cellule : ici, 600 m autour des deux points.
    final sent = (jsonDecode(bodies[0]) as Map).cast<String, dynamic>();
    const radiusDegrees = 600 / 111320.0;
    expect(
      sent['p_min_lat'] as num,
      lessThanOrEqualTo(48.85661 - radiusDegrees),
    );
    expect(
      sent['p_max_lat'] as num,
      greaterThanOrEqualTo(48.85742 + radiusDegrees),
    );
  });

  test(
    'communauté injoignable : l’interrogation périodique s’arrête',
    () async {
      var calls = 0;
      final segment = StreetSegment(
        id: 7,
        name: 'Rue de Test',
        highwayType: 'residential',
        knownCapacity: 5,
        points: const [LatLng(48.8566, 2.3522), LatLng(48.8566, 2.3530)],
      );
      final map = ParkingMapController(
        searchAddresses: (_) async => const [],
        fetchSegments: (_) async => [segment],
        fetchSpots: (_) async => [
          ParkingSpot(
            regime: ParkingRegime.payant,
            points: segment.points,
            capacity: 12,
          ),
        ],
        fetchEvents: (_) async {
          calls++;
          throw StateError('service communautaire non déployé');
        },
        fetchRoute: (_, {course}) async => null,
        reportEvent: (_, _) async => true,
        communityPollInterval: const Duration(milliseconds: 20),
      );
      addTearDown(map.dispose);

      await map.selectDestination(
        GeocodingResult(
          displayName: 'Rue de Test, Paris',
          location: const LatLng(48.8566, 2.3522),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));

      expect(map.state.communityStatus, isNot(DataLayerStatus.fresh));
      expect(
        calls,
        ParkingMapController.communityFailureLimit,
        reason: 'un essai initial puis deux relances, pas une de plus',
      );
      // La recherche de place, elle, n'en souffre pas.
      expect(map.state.loop, isNotNull);
    },
  );

  test('communauté rétablie : le compteur d’échecs repart de zéro', () async {
    var calls = 0;
    final segment = StreetSegment(
      id: 7,
      name: 'Rue de Test',
      highwayType: 'residential',
      knownCapacity: 5,
      points: const [LatLng(48.8566, 2.3522), LatLng(48.8566, 2.3530)],
    );
    final map = ParkingMapController(
      searchAddresses: (_) async => const [],
      fetchSegments: (_) async => [segment],
      fetchSpots: (_) async => [
        ParkingSpot(
          regime: ParkingRegime.payant,
          points: segment.points,
          capacity: 12,
        ),
      ],
      fetchEvents: (_) async {
        calls++;
        // Un échec sur deux : jamais trois de suite.
        if (calls.isEven) throw StateError('coupure passagère');
        return const [];
      },
      fetchRoute: (_, {course}) async => null,
      reportEvent: (_, _) async => true,
      communityPollInterval: const Duration(milliseconds: 20),
    );
    addTearDown(map.dispose);

    await map.selectDestination(
      GeocodingResult(
        displayName: 'Rue de Test, Paris',
        location: const LatLng(48.8566, 2.3522),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));

    expect(calls, greaterThan(ParkingMapController.communityFailureLimit + 1));
  });
}
