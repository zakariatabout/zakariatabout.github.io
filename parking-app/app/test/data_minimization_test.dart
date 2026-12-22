import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/services/community_service.dart';
import 'package:parking_app/services/geocoding_service.dart';
import 'package:parking_app/services/osm_area_service.dart';
import 'package:parking_app/services/paris_parking_service.dart';
import 'package:parking_app/services/routing_service.dart';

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

  test('OpenStreetMap : centre arrondi à ~11 m', () async {
    late String body;
    final service = OsmAreaService(
      postpassUrl: 'https://postpass.example.test/api/interpreter',
      overpassUrl: '',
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

  test('inventaire Paris Data : centre arrondi à ~11 m', () async {
    late Uri requested;
    final service = ParisParkingService(
      baseUrl: 'https://paris.example.test/datasets',
      client: MockClient((request) async {
        requested = request.url;
        return http.Response(
          jsonEncode({'total_count': 0, 'results': <Object>[]}),
          200,
        );
      }),
    );

    await service.fetchSpotsOrThrow(_precise);

    final where = requested.queryParameters['where']!;
    expect(where, contains("POINT(2.3522 48.8566)"));
    expect(where, isNot(contains('48.85661')));
  });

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
          ParkingSpot(regime: ParkingRegime.payant, points: segment.points),
        ],
        fetchEvents: (_) async {
          calls++;
          throw StateError('service communautaire non déployé');
        },
        fetchRoute: (_) async => null,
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
        ParkingSpot(regime: ParkingRegime.payant, points: segment.points),
      ],
      fetchEvents: (_) async {
        calls++;
        // Un échec sur deux : jamais trois de suite.
        if (calls.isEven) throw StateError('coupure passagère');
        return const [];
      },
      fetchRoute: (_) async => null,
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
