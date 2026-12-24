import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/course.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/models/availability_estimate.dart';
import 'package:parking_app/models/driving_times.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/navigation/road_rules.dart';
import 'package:parking_app/services/community_service.dart';
import 'package:parking_app/services/geocoding_service.dart';
import 'package:parking_app/services/routing_service.dart';

const firstPoint = LatLng(48.8566, 2.3522);
const secondPoint = LatLng(48.8600, 2.3400);

StreetSegment candidate(int id, LatLng center) => StreetSegment(
  id: id,
  name: 'Rue $id',
  highwayType: 'residential',
  points: [
    LatLng(center.latitude, center.longitude - 0.001),
    LatLng(center.latitude, center.longitude + 0.001),
  ],
);

ParkingSpot eligibleSpot(LatLng center, {DateTime? sourceUpdatedAt}) =>
    ParkingSpot(
      regime: ParkingRegime.payant,
      points: [center, LatLng(center.latitude, center.longitude + 0.0001)],
      capacity: 12,
      sourceUpdatedAt: sourceUpdatedAt,
    );

ParkingMapController controller({
  required Future<List<StreetSegment>> Function(LatLng) segments,
  Future<List<GeocodingResult>> Function(String)? addresses,
  Future<List<ParkingSpot>> Function(LatLng)? spots,
  Future<List<ParkingEvent>> Function(LatLng)? events,
  RouteFetcher? route,
  Future<DrivingTimes?> Function(List<LatLng>)? drivingTimes,
  RoadRulesFetcher? roadRules,
  DateTime Function()? clock,
  Duration communityPollInterval = const Duration(days: 1),
}) {
  return ParkingMapController(
    searchAddresses: addresses ?? (_) async => const [],
    fetchSegments: segments,
    fetchSpots: spots ?? (center) async => [eligibleSpot(center)],
    fetchEvents: events ?? (_) async => const <ParkingEvent>[],
    fetchRoute: route ?? (_, {course}) async => null,
    fetchDrivingTimes: drivingTimes,
    fetchRoadRules: roadRules,
    reportEvent: (_, _) async => true,
    clock: clock,
    searchDebounce: Duration.zero,
    communityPollInterval: communityPollInterval,
  );
}

void main() {
  group('règles de la route', () {
    const start = LatLng(48.8566, 2.3522);
    const distance = Distance(roundResult: false);
    late DateTime now;
    late List<double> asked;
    late RoadRules? Function(double from) answer;
    late double length;

    DrivingRoute route() => DrivingRoute(
      points: [
        for (var along = 0.0; along <= length; along += 500)
          distance.offset(start, along, 0),
      ],
      durationSeconds: length / 20,
      distanceMeters: length,
    );

    ParkingMapController opened() {
      final map = controller(
        segments: (_) async => const [],
        route: (_, {course}) async => route(),
        roadRules: (_, {from = 0}) async {
          asked.add(from);
          return answer(from);
        },
        clock: () => now,
      );
      addTearDown(map.dispose);
      return map;
    }

    Future<void> drive(ParkingMapController map, double along) async {
      now = now.add(const Duration(seconds: 1));
      map.updateUserPosition(
        distance.offset(start, along, 0),
        accuracyMeters: 5,
        course: const Course(headingDegrees: 0, speedMetersPerSecond: 20),
      );
      await Future<void>.delayed(Duration.zero);
    }

    setUp(() {
      now = DateTime(2026, 7, 15, 12);
      asked = [];
      length = 10000;
      answer = (from) => RoadRules([
        RoadStretch(end: from + 10000, speedLimit: from == 0 ? 50 : 90),
      ]);
    });

    test('se lisent une fois, sans retenir le départ', () async {
      final reply = Completer<void>();
      final map = controller(
        segments: (_) async => const [],
        route: (_, {course}) async => route(),
        roadRules: (_, {from = 0}) async {
          asked.add(from);
          await reply.future;
          return answer(from);
        },
        clock: () => now,
      );
      addTearDown(map.dispose);

      await map.startDirectGuidance(start, route().points.last, label: 'P');
      expect(map.state.phase, ParkingMapPhase.guiding);
      expect(map.state.roadRules, isNull);
      await drive(map, 40);
      await drive(map, 60);
      reply.complete();
      await Future<void>.delayed(Duration.zero);
      expect(map.state.roadRules!.speedLimitAt(100), 50);
      await drive(map, 80);
      await drive(map, 9000);
      expect(asked, [0]);
    });

    test('la suite d’un long trajet se lit avant d’y arriver', () async {
      length = 20000;
      final map = opened();
      await map.startDirectGuidance(start, route().points.last, label: 'P');
      await Future<void>.delayed(Duration.zero);
      for (var along = 0.0; along <= 3500; along += 500) {
        await drive(map, along);
      }
      expect(asked, [0]);
      await drive(map, 4000);
      await drive(map, 4500);

      expect(asked, [0, 10000]);
      expect(map.state.roadRules!.speedLimitAt(9900), 50);
      expect(map.state.roadRules!.speedLimitAt(10100), 90);
    });

    test(
      'un service en panne n’est redemandé qu’une demi-minute après',
      () async {
        final map = opened();
        final working = answer;
        answer = (_) => null;
        await map.startDirectGuidance(start, route().points.last, label: 'P');
        await Future<void>.delayed(Duration.zero);
        for (var second = 1; second < 29; second++) {
          await drive(map, second * 20);
        }
        expect(asked, [0]);
        expect(map.state.phase, ParkingMapPhase.guiding);

        answer = working;
        await drive(map, 600);
        await drive(map, 620);
        expect(asked, [0, 0]);
        expect(map.state.roadRules!.speedLimitAt(700), 50);
      },
    );

    test('un autre itinéraire a ses propres règles', () async {
      final map = opened();
      await map.startDirectGuidance(start, route().points.last, label: 'P');
      await Future<void>.delayed(Duration.zero);
      final first = map.state.roadRules;
      expect(first, isNotNull);

      await map.startDirectGuidance(start, route().points.last, label: 'Q');
      expect(map.state.roadRules, isNull);
      await Future<void>.delayed(Duration.zero);
      expect(map.state.roadRules, isNot(same(first)));
      expect(asked, [0, 0]);

      map.stopGuidance();
      expect(map.state.roadRules, isNull);
    });
  });

  test('ignore la réponse tardive de l ancienne destination', () async {
    final first = Completer<List<StreetSegment>>();
    final second = Completer<List<StreetSegment>>();
    final map = controller(
      segments: (center) => center == firstPoint ? first.future : second.future,
    );
    final firstSelection = map.selectDestination(
      GeocodingResult(displayName: '1 rue A, Paris', location: firstPoint),
    );
    final secondSelection = map.selectDestination(
      GeocodingResult(displayName: '2 rue B, Paris', location: secondPoint),
    );

    second.complete([candidate(2, secondPoint)]);
    await secondSelection;
    first.complete([candidate(1, firstPoint)]);
    await firstSelection;

    expect(map.state.destination, secondPoint);
    expect(map.state.rawSegments.single.id, isNegative);
    expect(map.state.rawSegments.single.distanceTo(secondPoint), lessThan(1));
    expect(map.state.query, '2 rue B');
    map.dispose();
  });

  test('vide immédiatement les suggestions devenues obsolètes', () async {
    final searches = <String, Completer<List<GeocodingResult>>>{};
    final map = controller(
      segments: (_) async => const [],
      addresses: (query) => searches.putIfAbsent(query, Completer.new).future,
    );

    map.search('ancienne');
    await Future<void>.delayed(Duration.zero);
    searches['ancienne']!.complete([
      GeocodingResult(displayName: 'Ancienne, Paris', location: firstPoint),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(map.state.suggestions, hasLength(1));

    map.search('nouvelle');

    expect(map.state.suggestions, isEmpty);
    map.dispose();
  });

  test('ce qui répond encore reste affiché pendant la frappe', () async {
    final searches = <String, Completer<List<GeocodingResult>>>{};
    final map = controller(
      segments: (_) async => const [],
      addresses: (query) => searches.putIfAbsent(query, Completer.new).future,
    );
    List<String> shown() => [
      for (final result in map.state.suggestions) result.title,
    ];

    map.search('gare');
    await Future<void>.delayed(Duration.zero);
    searches['gare']!.complete([
      GeocodingResult(displayName: 'Gare de Lyon, Paris', location: firstPoint),
      GeocodingResult(
        displayName: 'Gare de l’Est, Paris',
        location: secondPoint,
      ),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(shown(), ['Gare de Lyon', 'Gare de l’Est']);

    map.search('gare de ly');
    expect(shown(), ['Gare de Lyon']);
    expect(map.state.searching, isTrue);

    // La réponse, elle, fait foi.
    await Future<void>.delayed(Duration.zero);
    searches['gare de ly']!.complete(const []);
    await Future<void>.delayed(Duration.zero);
    expect(shown(), isEmpty);
    map.dispose();
  });

  test('une recherche tardive ne remplace jamais la plus récente', () async {
    final oldSearch = Completer<List<GeocodingResult>>();
    final newSearch = Completer<List<GeocodingResult>>();
    final map = controller(
      segments: (_) async => const [],
      addresses: (query) =>
          query == 'ancienne' ? oldSearch.future : newSearch.future,
    );

    map.search('ancienne');
    await Future<void>.delayed(Duration.zero);
    map.search('nouvelle');
    await Future<void>.delayed(Duration.zero);
    newSearch.complete([
      GeocodingResult(displayName: 'Nouvelle, Paris', location: secondPoint),
    ]);
    await Future<void>.delayed(Duration.zero);
    oldSearch.complete([
      GeocodingResult(displayName: 'Ancienne, Paris', location: firstPoint),
    ]);
    await Future<void>.delayed(Duration.zero);

    expect(map.state.suggestions.single.displayName, 'Nouvelle, Paris');
    map.dispose();
  });

  test('bloque les recommandations quand le régime est réservé', () async {
    final map = controller(
      segments: (center) async => [candidate(1, center)],
      spots: (center) async => [
        ParkingSpot(
          regime: ParkingRegime.livraison,
          points: [center, LatLng(center.latitude, center.longitude + 0.0001)],
        ),
      ],
    );
    await map.selectDestination(
      GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
    );

    expect(map.state.legalStatus, DataLayerStatus.stale);
    expect(map.state.hasVerifiedLegalCoverage, isTrue);
    expect(map.state.scoredSegments.single.probabilityFree, 0);
    expect(map.state.loop, isNull);
    expect(map.state.canStartGuidance, isFalse);
    map.dispose();
  });

  test(
    'conserve estimation, incertitude, fraîcheur et versions au state',
    () async {
      final now = DateTime.utc(2026, 7, 15, 12);
      final sourceAsOf = now.subtract(const Duration(minutes: 5));
      final map = controller(
        segments: (center) async => [candidate(1, center)],
        spots: (center) async => [
          eligibleSpot(center, sourceUpdatedAt: sourceAsOf),
        ],
        clock: () => now,
      );

      await map.selectDestination(
        GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
      );

      final score = map.state.scoredSegments.single;
      final estimate = map.state.estimateForSegment(score.segment.id)!;
      expect(map.state.availabilityEstimates, hasLength(1));
      expect(estimate.probability, score.probabilityFree);
      expect(estimate.interval.contains(estimate.probability), isTrue);
      expect(estimate.confidence, AvailabilityConfidence.low);
      expect(estimate.generatedAt, now);
      expect(estimate.dataAsOf, sourceAsOf);
      expect(estimate.versions.model, isNotEmpty);
      expect(estimate.versions.data, contains('source-dated'));
      expect(estimate.versions.calibration, isNotEmpty);
      expect(map.state.predictionGeneratedAt, now);
      expect(map.state.predictionDataAsOf, sourceAsOf);
      expect(map.state.predictionVersions, estimate.versions);
      expect(map.state.predictionConfidence, AvailabilityConfidence.low);
      expect(map.state.predictionFreshnessAt(now), AvailabilityFreshness.live);
      expect(map.state.legalDataAgeAt(now), const Duration(minutes: 5));
      expect(map.state.legalDataTimestampCoverage, 1);
      expect(map.state.legalStatus, DataLayerStatus.fresh);
      map.dispose();
    },
  );

  test(
    'un inventaire ancien reste utilisable mais jamais qualifié frais',
    () async {
      final now = DateTime.utc(2026, 7, 15, 12);
      final sourceAsOf = now.subtract(const Duration(days: 90));
      final map = controller(
        segments: (center) async => [candidate(1, center)],
        spots: (center) async => [
          eligibleSpot(center, sourceUpdatedAt: sourceAsOf),
        ],
        clock: () => now,
      );

      await map.selectDestination(
        GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
      );

      expect(map.state.legalStatus, DataLayerStatus.stale);
      expect(map.state.hasVerifiedLegalCoverage, isTrue);
      expect(map.state.canStartGuidance, isTrue);
      expect(map.state.loop, isNotNull);
      expect(map.state.predictionDataAsOf, sourceAsOf);
      expect(map.state.legalDataAgeAt(now), const Duration(days: 90));
      expect(
        map.state.predictionFreshnessAt(now),
        AvailabilityFreshness.expired,
      );
      expect(
        map.state.availabilityEstimates.values.single.dataAsOf,
        sourceAsOf,
      );
      map.dispose();
    },
  );

  test(
    'une date source inconnue reste explicite sans bloquer les régimes',
    () async {
      final now = DateTime.utc(2026, 7, 15, 12);
      final map = controller(
        segments: (center) async => [candidate(1, center)],
        clock: () => now,
      );

      await map.selectDestination(
        GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
      );

      expect(map.state.legalStatus, DataLayerStatus.stale);
      expect(map.state.hasVerifiedLegalCoverage, isTrue);
      expect(map.state.hasKnownLegalDataAsOf, isFalse);
      expect(map.state.predictionDataAsOf, isNull);
      expect(map.state.legalDataAgeAt(now), isNull);
      expect(map.state.predictionFreshnessAt(now), isNull);
      expect(map.state.legalDataTimestampCoverage, 0);
      expect(
        map.state.predictionVersions?.data,
        contains('source-date-unknown'),
      );
      expect(map.state.canStartGuidance, isTrue);
      map.dispose();
    },
  );

  test(
    'la date du lot est conservative et exige une couverture complète',
    () async {
      final now = DateTime.utc(2026, 7, 15, 12);
      final older = now.subtract(const Duration(days: 5));
      final newer = now.subtract(const Duration(days: 1));
      var includeUnknown = false;
      final map = controller(
        segments: (center) async => [candidate(1, center)],
        spots: (center) async => [
          eligibleSpot(center, sourceUpdatedAt: older),
          eligibleSpot(
            LatLng(center.latitude + 0.001, center.longitude),
            sourceUpdatedAt: includeUnknown ? null : newer,
          ),
        ],
        clock: () => now,
      );

      await map.selectDestination(
        GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
      );
      expect(map.state.predictionDataAsOf, older);
      expect(map.state.legalDataTimestampCoverage, 1);

      includeUnknown = true;
      await map.retryDestination();
      expect(map.state.predictionDataAsOf, isNull);
      expect(map.state.legalDataTimestampCoverage, 0.5);
      expect(map.state.legalStatus, DataLayerStatus.stale);
      map.dispose();
    },
  );

  test(
    'la prévisualisation route toutes les rues et revient à destination',
    () async {
      List<LatLng>? routedWaypoints;
      final map = controller(
        segments: (center) async => [
          candidate(1, center),
          candidate(2, LatLng(center.latitude + 0.001, center.longitude)),
        ],
        spots: (center) async => [
          eligibleSpot(center),
          eligibleSpot(LatLng(center.latitude + 0.001, center.longitude)),
        ],
        route: (waypoints, {course}) async {
          routedWaypoints = waypoints;
          return DrivingRoute(
            points: waypoints,
            durationSeconds: 120,
            distanceMeters: 600,
          );
        },
      );
      await map.selectDestination(
        GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
      );
      final success = await map.previewRoute(origin: secondPoint);

      expect(success, isTrue);
      expect(routedWaypoints!.first, secondPoint);
      expect(routedWaypoints!.last, firstPoint);
      expect(
        routedWaypoints,
        hasLength(map.state.loop!.orderedSegments.length + 2),
      );
      expect(map.state.phase, ParkingMapPhase.preview);
      map.dispose();
    },
  );

  test('un rafraîchissement communautaire conserve la route active', () async {
    var eventCalls = 0;
    final map = controller(
      segments: (center) async => [candidate(1, center)],
      events: (_) async {
        eventCalls++;
        return const <ParkingEvent>[];
      },
      route: (waypoints, {course}) async => DrivingRoute(
        points: waypoints,
        durationSeconds: 120,
        distanceMeters: 600,
      ),
    );
    await map.selectDestination(
      GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
    );
    expect(await map.previewRoute(origin: secondPoint), isTrue);
    final route = map.state.route;

    await map.refreshCommunity();

    expect(eventCalls, 2);
    expect(map.state.phase, ParkingMapPhase.preview);
    expect(identical(map.state.route, route), isTrue);
    map.dispose();
  });

  test('seule la dernière route concurrente peut devenir active', () async {
    final firstRoute = Completer<DrivingRoute?>();
    final secondRoute = Completer<DrivingRoute?>();
    var calls = 0;
    final map = controller(
      segments: (center) async => [candidate(1, center)],
      route: (_, {course}) =>
          ++calls == 1 ? firstRoute.future : secondRoute.future,
    );
    await map.selectDestination(
      GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
    );

    final firstPreview = map.previewRoute(origin: firstPoint);
    await Future<void>.delayed(Duration.zero);
    final secondPreview = map.previewRoute(origin: secondPoint);
    final winning = DrivingRoute(
      points: const [secondPoint, firstPoint],
      durationSeconds: 80,
      distanceMeters: 300,
    );
    secondRoute.complete(winning);
    expect(await secondPreview, isTrue);
    firstRoute.complete(
      DrivingRoute(
        points: const [firstPoint, secondPoint],
        durationSeconds: 120,
        distanceMeters: 600,
      ),
    );

    expect(await firstPreview, isFalse);
    expect(identical(map.state.route, winning), isTrue);
    expect(map.state.phase, ParkingMapPhase.preview);
    map.dispose();
  });

  test('arrêter pendant une route en vol ignore sa réponse tardive', () async {
    final pending = Completer<DrivingRoute?>();
    final map = controller(
      segments: (center) async => [candidate(1, center)],
      route: (_, {course}) => pending.future,
    );
    await map.selectDestination(
      GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
    );

    final preview = map.previewRoute(origin: secondPoint);
    await Future<void>.delayed(Duration.zero);
    map.stopGuidance();
    pending.complete(
      DrivingRoute(
        points: const [secondPoint, firstPoint],
        durationSeconds: 100,
        distanceMeters: 500,
      ),
    );

    expect(await preview, isFalse);
    expect(map.state.route, isNull);
    expect(map.state.routing, isFalse);
    expect(map.state.phase, ParkingMapPhase.ready);
    map.dispose();
  });

  test('des rues qui changent pendant le calcul : la route est refaite vers '
      'les nouvelles', () async {
    final pendingRoute = Completer<DrivingRoute?>();
    final routes = <DrivingRoute>[
      for (final seconds in [90.0, 80.0, 70.0])
        DrivingRoute(
          points: const [secondPoint, firstPoint],
          durationSeconds: seconds,
          distanceMeters: 600,
        ),
    ];
    var routeCalls = 0;
    var eventCalls = 0;
    final map = controller(
      segments: (center) async => [candidate(1, center)],
      events: (_) async {
        eventCalls++;
        return eventCalls == 1
            ? const <ParkingEvent>[]
            : [
                ParkingEvent(
                  type: 'freed',
                  position: firstPoint,
                  createdAt: DateTime.now(),
                ),
              ];
      },
      route: (_, {course}) => routeCalls++ == 0
          ? pendingRoute.future
          : Future.value(routes[routeCalls - 2]),
    );
    await map.selectDestination(
      GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
    );

    final preview = map.previewRoute(origin: secondPoint);
    await Future<void>.delayed(Duration.zero);
    await map.refreshCommunity();
    pendingRoute.complete(
      DrivingRoute(
        points: const [secondPoint, firstPoint],
        durationSeconds: 120,
        distanceMeters: 600,
      ),
    );

    expect(await preview, isTrue);
    expect(routeCalls, 2);
    expect(map.state.route, same(routes.first), reason: 'pas la périmée');
    expect(map.state.routing, isFalse);
    expect(map.state.notice, isNull);
    map.dispose();
  });

  test(
    'retire les signaux expirables après une panne de rafraîchissement',
    () async {
      var calls = 0;
      final now = DateTime(2026, 7, 15, 12);
      final map = controller(
        segments: (center) async => [candidate(1, center)],
        events: (_) async {
          calls++;
          if (calls > 1) throw StateError('communauté indisponible');
          return [
            ParkingEvent(
              type: 'freed',
              position: firstPoint,
              createdAt: now,
              reportCount: 4,
            ),
          ];
        },
        clock: () => now,
      );
      await map.selectDestination(
        GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
      );
      final boosted = map.state.scoredSegments.single.probabilityFree;
      expect(
        map.state.availabilityEstimates.values.single.probability,
        boosted,
      );

      await map.refreshCommunity();

      expect(map.state.communityStatus, DataLayerStatus.stale);
      expect(map.state.communityEvents, isEmpty);
      expect(
        map.state.scoredSegments.single.probabilityFree,
        lessThan(boosted),
      );
      expect(
        map.state.availabilityEstimates.values.single.probability,
        map.state.scoredSegments.single.probabilityFree,
      );
      map.dispose();
    },
  );

  test(
    'une panne communautaire en guidage conserve la route seulement',
    () async {
      var calls = 0;
      final map = controller(
        segments: (center) async => [candidate(1, center)],
        events: (_) async {
          if (++calls > 1) throw StateError('communauté indisponible');
          return [
            ParkingEvent(
              type: 'freed',
              position: firstPoint,
              createdAt: DateTime.now(),
            ),
          ];
        },
        route: (waypoints, {course}) async => DrivingRoute(
          points: waypoints,
          durationSeconds: 120,
          distanceMeters: 600,
        ),
      );
      await map.selectDestination(
        GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
      );
      expect(await map.startGuidance(secondPoint), isTrue);
      final activeRoute = map.state.route;

      await map.refreshCommunity();

      expect(map.state.phase, ParkingMapPhase.guiding);
      expect(identical(map.state.route, activeRoute), isTrue);
      expect(map.state.communityEvents, isEmpty);
      expect(map.state.communityStatus, DataLayerStatus.stale);
      map.dispose();
    },
  );

  test('deux rafraîchissements communautaires ne se chevauchent pas', () async {
    final pending = Completer<List<ParkingEvent>>();
    var eventCalls = 0;
    final map = controller(
      segments: (center) async => [candidate(1, center)],
      events: (_) {
        eventCalls++;
        return eventCalls == 1
            ? Future.value(const <ParkingEvent>[])
            : pending.future;
      },
    );
    await map.selectDestination(
      GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
    );

    final firstRefresh = map.refreshCommunity();
    final secondRefresh = map.refreshCommunity();
    await Future<void>.delayed(Duration.zero);

    expect(eventCalls, 2);
    pending.complete(const <ParkingEvent>[]);
    await Future.wait([firstRefresh, secondRefresh]);
    expect(eventCalls, 2);
    map.dispose();
  });

  test('le reroutage attend un véritable écart à la polyligne', () async {
    var now = DateTime(2026, 7, 15, 12);
    final routedWaypoints = <List<LatLng>>[];
    final map = controller(
      segments: (center) async => [
        candidate(1, center),
        candidate(2, LatLng(center.latitude + 0.002, center.longitude)),
      ],
      spots: (center) async => [
        eligibleSpot(center),
        eligibleSpot(LatLng(center.latitude + 0.002, center.longitude)),
      ],
      route: (waypoints, {course}) async {
        routedWaypoints.add(List.of(waypoints));
        return DrivingRoute(
          points: waypoints,
          durationSeconds: 180,
          distanceMeters: 900,
        );
      },
      clock: () => now,
    );
    await map.selectDestination(
      GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
    );
    final origin = LatLng(firstPoint.latitude, firstPoint.longitude - 0.002);
    expect(await map.startGuidance(origin), isTrue);

    now = now.add(const Duration(seconds: 31));
    map.updateUserPosition(firstPoint);
    await Future<void>.delayed(Duration.zero);
    expect(routedWaypoints, hasLength(1));

    final offRoute = LatLng(firstPoint.latitude + 0.003, firstPoint.longitude);
    final followed = map.state.route;
    Future<void> stray() async {
      map.updateUserPosition(offRoute);
      await Future<void>.delayed(Duration.zero);
    }

    // Un point isolé hors itinéraire est du bruit GPS urbain.
    await stray();
    expect(routedWaypoints, hasLength(1));
    expect(map.isLeavingRoute, isFalse);
    // Au second, on prépare la suite sans rien changer à l'écran.
    await stray();
    expect(routedWaypoints, hasLength(2));
    expect(routedWaypoints.last.first, offRoute);
    expect(map.isLeavingRoute, isTrue);
    expect(map.state.route, same(followed));
    expect(map.state.routing, isFalse);
    // Au troisième, c'est sûr : le nouvel itinéraire est déjà là.
    await stray();
    expect(routedWaypoints, hasLength(2));
    expect(map.state.route, isNot(same(followed)));
    expect(map.state.route!.points.first, offRoute);
    expect(map.isLeavingRoute, isFalse);
    map.dispose();
  });

  group('à l’arrêt, loin de toute rue', () {
    // Une cour, un parking, le milieu d'une grande place : l'itinéraire
    // commence dans la rue, à 45 m.
    const parked = LatLng(48.8532, 2.3692);
    const distance = Distance(roundResult: false);
    late DateTime now;
    late List<LatLng> askedFrom;
    late ParkingMapController map;

    setUp(() async {
      now = DateTime(2026, 7, 15, 12);
      askedFrom = [];
      map = controller(
        segments: (_) async => const [],
        route: (waypoints, {course}) async {
          askedFrom.add(waypoints.first);
          final street = distance.offset(waypoints.first, 45, 0);
          return DrivingRoute(
            points: [street, distance.offset(street, 400, 90)],
            durationSeconds: 60,
            distanceMeters: 400,
          );
        },
        clock: () => now,
      );
      expect(
        await map.startDirectGuidance(
          parked,
          distance.offset(parked, 500, 80),
          label: 'Parking',
        ),
        isTrue,
      );
    });

    tearDown(() => map.dispose());

    /// Une minute sans bouger, au bruit du GPS près.
    Future<void> waitAt(LatLng place) async {
      for (var second = 0; second < 60; second++) {
        now = now.add(const Duration(seconds: 1));
        map.updateUserPosition(
          distance.offset(place, second % 4 * 2.0, second * 77 % 360),
          accuracyMeters: 8,
        );
        await Future<void>.delayed(Duration.zero);
      }
    }

    test('l’itinéraire part déjà d’ici : on n’en redemande pas', () async {
      await waitAt(parked);
      expect(askedFrom, [parked]);
      expect(map.isLeavingRoute, isFalse);
      expect(map.state.routing, isFalse);
    });

    test('plus loin, on en redemande un, une seule fois', () async {
      final exit = distance.offset(parked, 70, 180);
      await waitAt(exit);
      expect(askedFrom, hasLength(2));
      expect(distance(askedFrom.last, exit), lessThan(10));
      expect(map.isLeavingRoute, isFalse);
      expect(
        map.state.route!.points.first,
        isNot(distance.offset(parked, 45, 0)),
      );
    });
  });

  group('virage manqué', () {
    // L'itinéraire va vers l'est puis tourne au nord ; la voiture, elle, file
    // tout droit, une mesure par seconde.
    const corner = LatLng(48.8566, 2.3522);
    const distance = Distance(roundResult: false);
    final start = distance.offset(corner, 300, 270);
    final planned = DrivingRoute(
      points: [start, corner, distance.offset(corner, 400, 0)],
      durationSeconds: 80,
      distanceMeters: 700,
    );
    late DateTime now;
    late List<Completer<DrivingRoute?>> asked;
    late ParkingMapController map;

    DrivingRoute onwards(LatLng from) => DrivingRoute(
      points: [from, distance.offset(from, 500, 90)],
      durationSeconds: 60,
      distanceMeters: 500,
    );

    setUp(() async {
      now = DateTime(2026, 7, 15, 12);
      asked = [];
      var isFirst = true;
      map = controller(
        segments: (_) async => const [],
        route: (waypoints, {course}) {
          if (isFirst) {
            isFirst = false;
            return Future.value(planned);
          }
          return (asked..add(Completer())).last.future;
        },
        clock: () => now,
      );
      expect(
        await map.startDirectGuidance(
          start,
          planned.points.last,
          label: 'Parking',
        ),
        isTrue,
      );
    });

    tearDown(() => map.dispose());

    /// Une seconde de route : [past] mètres après le carrefour, tout droit.
    Future<LatLng> drive(
      double past, {
      double headingDegrees = 90,
      double aside = 0,
    }) async {
      now = now.add(const Duration(seconds: 1));
      final position = distance.offset(
        distance.offset(corner, past.abs(), past < 0 ? 270 : 90),
        aside.abs(),
        aside < 0 ? 180 : 0,
      );
      map.updateUserPosition(
        position,
        accuracyMeters: 5,
        course: Course(
          headingDegrees: headingDegrees,
          speedMetersPerSecond: 14,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      return position;
    }

    Future<void> approach() async {
      for (var past = -84.0; past < 0; past += 14) {
        await drive(past);
      }
    }

    test('la suite est prête deux mesures après le carrefour', () async {
      await approach();
      expect(asked, isEmpty);
      final astray = await drive(14);
      expect(asked, hasLength(1), reason: 'demandé au premier doute');
      expect(map.state.route, same(planned));
      expect(map.state.routing, isFalse);

      final next = onwards(astray);
      asked.single.complete(next);
      await drive(28);
      expect(map.state.route, same(next));
      expect(asked, hasLength(1));
    });

    test('elle s’affiche dès qu’elle arrive, si elle tarde', () async {
      await approach();
      final astray = await drive(14);
      await drive(28);
      expect(map.state.route, same(planned));
      expect(map.state.routing, isTrue, reason: 'l’écran dit qu’on cherche');

      final next = onwards(astray);
      asked.single.complete(next);
      await Future<void>.delayed(Duration.zero);
      expect(map.state.route, same(next));
      expect(map.state.routing, isFalse);
    });

    test('un écart du GPS se corrige sans un mot', () async {
      await approach();
      // Une mesure de travers, puis la voiture tourne bien au nord.
      await drive(16);
      expect(map.isLeavingRoute, isTrue);
      asked.single.complete(onwards(corner));
      for (var along = 20.0; along < 120; along += 14) {
        await drive(0, headingDegrees: 1, aside: along);
      }
      expect(map.state.route, same(planned));
      expect(map.isLeavingRoute, isFalse);
      expect(asked, hasLength(1));
    });

    test('un itinéraire qui ne passe pas par ici n’est pas pris', () async {
      await approach();
      await drive(14);
      // Il part à l'opposé : on a encore tourné entre-temps.
      asked.single.complete(
        DrivingRoute(
          points: [
            distance.offset(corner, 300, 180),
            distance.offset(corner, 900, 180),
          ],
          durationSeconds: 60,
          distanceMeters: 600,
        ),
      );
      await drive(28);
      expect(map.state.route, same(planned));
      expect(asked, hasLength(1), reason: 'quatre secondes entre deux');
      await drive(42);
      await drive(56);
      final here = await drive(70);
      expect(asked, hasLength(2));
      final next = onwards(here);
      asked.last.complete(next);
      await Future<void>.delayed(Duration.zero);
      expect(map.state.route, same(next));
    });

    test('un échec ne coupe pas le guidage : on redemande', () async {
      await approach();
      await drive(14);
      asked.single.completeError(StateError('réseau'));
      await drive(28);
      expect(map.state.route, same(planned));
      expect(map.state.phase, ParkingMapPhase.guiding);
      await drive(42);
      await drive(56);
      final here = await drive(70);
      expect(asked, hasLength(2));
      final next = onwards(here);
      asked.last.complete(next);
      await Future<void>.delayed(Duration.zero);
      expect(map.state.route, same(next));
    });
  });

  group('recalcul en cours de tour', () {
    const step = 0.002; // ~220 m entre deux rues
    late DateTime now;
    late List<List<LatLng>> routed;
    late List<double?> headings;
    late ParkingMapController map;

    LatLng north(int rank) =>
        LatLng(firstPoint.latitude + rank * step, firstPoint.longitude);

    Future<void> startTour() async {
      now = DateTime(2026, 7, 15, 12);
      routed = [];
      headings = [];
      map = controller(
        segments: (_) async => [
          for (var rank = 0; rank < 4; rank++) candidate(rank + 1, north(rank)),
        ],
        spots: (_) async => [
          for (var rank = 0; rank < 4; rank++) eligibleSpot(north(rank)),
        ],
        route: (waypoints, {course}) async {
          routed.add(List.of(waypoints));
          headings.add(course?.headingDegrees);
          return DrivingRoute(
            points: waypoints,
            durationSeconds: 180,
            distanceMeters: 900,
          );
        },
        clock: () => now,
      );
      await map.selectDestination(
        GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
      );
      expect(
        await map.startGuidance(
          LatLng(firstPoint.latitude, firstPoint.longitude - step),
        ),
        isTrue,
      );
      expect(map.state.loop!.orderedSegments.length, greaterThan(2));
    }

    /// Trois mesures GPS à [position], [after] le dernier itinéraire.
    Future<void> strayTo(
      LatLng position, {
      Duration? after,
      double? headingDegrees,
    }) async {
      now = now.add(after ?? const Duration(seconds: 11));
      for (var sample = 0; sample < 3; sample++) {
        map.updateUserPosition(
          position,
          course: headingDegrees == null
              ? null
              : Course(headingDegrees: headingDegrees, speedMetersPerSecond: 8),
        );
      }
      await Future<void>.delayed(Duration.zero);
    }

    tearDown(() => map.dispose());

    test('ne renvoie pas aux rues déjà faites', () async {
      await startTour();
      final stops = [
        for (final stop in map.state.loop!.orderedSegments)
          stop.segment.midpoint,
      ];
      expect(routed.single, containsAllInOrder(stops));
      expect(map.state.routeFirstStop, 0);

      // Les deux premières rues sont faites ; le conducteur dévie tout près de
      // la première.
      map.searchedStops = 2;
      final astray = LatLng(
        stops.first.latitude,
        stops.first.longitude + 0.0012,
      );
      await strayTo(astray);

      expect(routed, hasLength(2));
      expect(routed.last.first, astray);
      expect(routed.last, isNot(contains(stops[0])));
      expect(routed.last, isNot(contains(stops[1])));
      expect(map.state.routeFirstStop, greaterThanOrEqualTo(2));
      expect(routed.last.last, firstPoint);
    });

    test('loin du quartier, dévier ne fait sauter aucune rue', () async {
      await startTour();
      final stops = map.state.loop!.orderedSegments;
      // Deux kilomètres au-delà du tour, plus près de sa dernière rue.
      final last = stops.last.segment.midpoint;
      final first = stops.first.segment.midpoint;
      final far = LatLng(
        last.latitude + (last.latitude - first.latitude).sign * 0.02,
        last.longitude,
      );
      await strayTo(far);

      expect(map.state.routeFirstStop, 0);
      expect(
        routed.last,
        containsAllInOrder([for (final stop in stops) stop.segment.midpoint]),
      );
    });

    test('au bord de la rue suivante, une seule est sautée', () async {
      await startTour();
      final stops = map.state.loop!.orderedSegments;
      final second = stops[1].segment.midpoint;
      await strayTo(LatLng(second.latitude, second.longitude + 0.0015));

      expect(map.state.routeFirstStop, 1);

      // Et près de la dernière, on ne saute pas celles d'entre-deux.
      final last = stops.last.segment.midpoint;
      await strayTo(LatLng(last.latitude, last.longitude + 0.0015));
      expect(map.state.routeFirstStop, 0, reason: 'aucune rue encore faite');
    });

    test('à contresens, on repart dans le sens où l’on roule', () async {
      await startTour();
      // Sur l'itinéraire, qui part vers l'est.
      final onRoute = LatLng(
        firstPoint.latitude,
        firstPoint.longitude - step / 2,
      );
      await strayTo(onRoute, headingDegrees: 88);
      await strayTo(onRoute);
      expect(routed, hasLength(1), reason: 'bon sens, ou sens inconnu');

      await strayTo(onRoute, headingDegrees: 271);
      expect(routed, hasLength(2));
      expect(routed.last.first, onRoute);
      expect(headings, [null, 271]);
    });

    test('toutes les rues faites, il ne reste que la destination', () async {
      await startTour();
      map.searchedStops = map.state.loop!.orderedSegments.length;
      await strayTo(LatLng(firstPoint.latitude, firstPoint.longitude + 0.004));

      expect(routed.last, hasLength(2));
      expect(routed.last.last, firstPoint);
    });

    test('un nouveau tour repart de la première rue', () async {
      await startTour();
      map.searchedStops = 3;
      await map.startGuidance(north(0));

      expect(map.searchedStops, 0);
      expect(map.state.routeFirstStop, 0);
      expect(routed.last, hasLength(routed.first.length));
    });

    test('vient vite, puis s’espace loin de toute route', () async {
      await startTour();
      // L'itinéraire part de la position, mais le conducteur s'en éloigne à
      // chaque fois : une grande cour, par exemple.
      var away = 0.004;
      LatLng further() =>
          LatLng(firstPoint.latitude, firstPoint.longitude + (away += 0.004));

      await strayTo(further(), after: const Duration(seconds: 3));
      expect(routed, hasLength(1), reason: 'pas avant quatre secondes');
      for (var rank = 2; rank <= 4; rank++) {
        await strayTo(further(), after: const Duration(seconds: 4));
        expect(routed, hasLength(rank));
      }

      await strayTo(further(), after: const Duration(seconds: 7));
      expect(routed, hasLength(4), reason: 'l’attente a doublé');
      await strayTo(further(), after: const Duration(seconds: 1));
      expect(routed, hasLength(5));
      await strayTo(further(), after: const Duration(seconds: 15));
      expect(routed, hasLength(5), reason: 'et double encore');
      await strayTo(further(), after: const Duration(seconds: 1));
      expect(routed, hasLength(6));

      // Un moment de retour sur la route, et le recalcul redevient rapide.
      for (var sample = 0; sample < 8; sample++) {
        map.updateUserPosition(routed.last[1]);
      }
      await strayTo(further(), after: const Duration(seconds: 4));
      expect(routed, hasLength(7));
    });
  });

  test(
    'un retour sur l itinéraire remet le compteur d écarts à zéro',
    () async {
      var now = DateTime(2026, 7, 15, 12);
      final routedWaypoints = <List<LatLng>>[];
      final map = controller(
        segments: (center) async => [
          candidate(1, center),
          candidate(2, LatLng(center.latitude + 0.002, center.longitude)),
        ],
        spots: (center) async => [
          eligibleSpot(center),
          eligibleSpot(LatLng(center.latitude + 0.002, center.longitude)),
        ],
        route: (waypoints, {course}) async {
          routedWaypoints.add(List.of(waypoints));
          return DrivingRoute(
            points: waypoints,
            durationSeconds: 180,
            distanceMeters: 900,
          );
        },
        clock: () => now,
      );
      await map.selectDestination(
        GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
      );
      final origin = LatLng(firstPoint.latitude, firstPoint.longitude - 0.002);
      expect(await map.startGuidance(origin), isTrue);
      now = now.add(const Duration(seconds: 31));

      final offRoute = LatLng(
        firstPoint.latitude + 0.003,
        firstPoint.longitude,
      );
      final followed = map.state.route;
      map.updateUserPosition(offRoute);
      map.updateUserPosition(offRoute);
      // Retour sur l'itinéraire : la série d'écarts est interrompue, et la
      // suite préparée entre-temps oubliée.
      map.updateUserPosition(firstPoint);
      map.updateUserPosition(firstPoint);
      await Future<void>.delayed(Duration.zero);
      expect(routedWaypoints, hasLength(2));
      now = now.add(const Duration(seconds: 5));
      map.updateUserPosition(offRoute);
      map.updateUserPosition(offRoute);
      await Future<void>.delayed(Duration.zero);
      expect(map.state.route, same(followed));
      map.updateUserPosition(offRoute);
      await Future<void>.delayed(Duration.zero);
      expect(map.state.route, isNot(same(followed)));
      expect(routedWaypoints, hasLength(3));
      map.dispose();
    },
  );

  test('un reroutage en vol est unique et invalidé par l arrêt', () async {
    var now = DateTime(2026, 7, 15, 12);
    final reroute = Completer<DrivingRoute?>();
    var routeCalls = 0;
    final map = controller(
      segments: (center) async => [candidate(1, center)],
      route: (waypoints, {course}) {
        routeCalls++;
        if (routeCalls == 1) {
          return Future.value(
            DrivingRoute(
              points: waypoints,
              durationSeconds: 120,
              distanceMeters: 600,
            ),
          );
        }
        return reroute.future;
      },
      clock: () => now,
    );
    await map.selectDestination(
      GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
    );
    expect(await map.startGuidance(secondPoint), isTrue);

    now = now.add(const Duration(seconds: 31));
    const offRouteA = LatLng(48.87, 2.37);
    const offRouteB = LatLng(48.871, 2.371);
    // Trois écarts consécutifs déclenchent le reroutage ; les suivants
    // n'empilent pas de second appel tant que le premier est en vol.
    map.updateUserPosition(offRouteA);
    map.updateUserPosition(offRouteB);
    map.updateUserPosition(offRouteA);
    map.updateUserPosition(offRouteB);
    await Future<void>.delayed(Duration.zero);
    expect(routeCalls, 2);

    map.stopGuidance();
    reroute.complete(
      DrivingRoute(
        points: const [offRouteA, firstPoint],
        durationSeconds: 100,
        distanceMeters: 500,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(map.state.route, isNull);
    expect(map.state.phase, ParkingMapPhase.ready);
    map.dispose();
  });

  test('une heure déjà passée est planifiée au lendemain', () async {
    final now = DateTime.utc(2026, 7, 15, 16, 30); // 18 h 30 à Paris.
    final map = controller(
      segments: (center) async => [candidate(1, center)],
      clock: () => now,
    );
    await map.selectDestination(
      GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
    );
    map.setArrivalHour(17);

    expect(map.state.plannedArrival?.year, 2026);
    expect(map.state.plannedArrival?.month, 7);
    expect(map.state.plannedArrival?.day, 16);
    expect(map.state.plannedArrival?.hour, 17);
    map.dispose();
  });

  test('effacer invalide un chargement de destination encore en vol', () async {
    final pending = Completer<List<StreetSegment>>();
    final map = controller(segments: (_) => pending.future);
    final selection = map.selectDestination(
      GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
    );

    map.clearDestination();
    pending.complete([candidate(1, firstPoint)]);
    await selection;

    expect(map.state.phase, ParkingMapPhase.idle);
    expect(map.state.destination, isNull);
    expect(map.state.rawSegments, isEmpty);
    map.dispose();
  });

  test('réessayer recharge exactement la destination courante', () async {
    var calls = 0;
    final map = controller(
      segments: (center) async {
        calls++;
        if (calls == 1) throw StateError('panne temporaire');
        return [candidate(1, center)];
      },
      spots: (_) async => const [],
    );
    await map.selectDestination(
      GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
    );
    expect(map.state.phase, ParkingMapPhase.failure);

    await map.retryDestination();

    expect(calls, 2);
    expect(map.state.phase, ParkingMapPhase.ready);
    expect(map.state.destination, firstPoint);
    map.dispose();
  });

  test(
    'Paris Data maintient la recherche quand Overpass est en panne',
    () async {
      final map = controller(
        segments: (_) async => throw StateError('Overpass indisponible'),
        spots: (center) async => [
          ParkingSpot(
            regime: ParkingRegime.payant,
            points: [
              center,
              LatLng(center.latitude, center.longitude + 0.0001),
            ],
            streetName: 'RUE DE SECOURS',
            capacity: 12,
            sourceId: 'official-1',
          ),
        ],
      );

      await map.selectDestination(
        GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
      );

      expect(map.state.phase, ParkingMapPhase.ready);
      expect(map.state.rawSegments.single.name, 'RUE DE SECOURS');
      expect(map.state.scoredSegments.single.capacity, 12);
      expect(map.state.loop, isNotNull);
      expect(map.state.notice, contains('Ville de Paris'));
      map.dispose();
    },
  );

  test('la couche légale rend la carte prête sans attendre Overpass', () async {
    final streets = Completer<List<StreetSegment>>();
    final spots = Completer<List<ParkingSpot>>();
    final map = controller(
      segments: (_) => streets.future,
      spots: (_) => spots.future,
    );
    final selection = map.selectDestination(
      GeocodingResult(displayName: 'Rue test, Paris', location: firstPoint),
    );

    spots.complete([eligibleSpot(firstPoint)]);
    await Future<void>.delayed(Duration.zero);

    expect(map.state.phase, ParkingMapPhase.ready);
    expect(map.state.loop, isNotNull);
    expect(map.state.notice, contains('Ville de Paris'));

    streets.complete([candidate(99, firstPoint)]);
    await selection;
    expect(map.state.rawSegments.single.id, isNegative);
    expect(map.state.rawSegments.single.knownCapacity, 12);
    expect(map.state.notice, contains('Ville de Paris'));
    map.dispose();
  });

  test(
    'le cycle garé puis libéré est explicite et conservé au reset',
    () async {
      final map = controller(segments: (_) async => const []);

      expect(await map.report('parked', firstPoint), isTrue);
      expect(map.state.parkedPosition, firstPoint);
      expect(map.state.parkedAt, isNotNull);

      map.clearDestination();
      expect(map.state.parkedPosition, firstPoint);

      expect(await map.report('freed', firstPoint), isTrue);
      expect(map.state.parkedPosition, isNull);
      expect(map.state.parkedAt, isNull);
      map.dispose();
    },
  );

  test('une panne communautaire ne supprime pas la session locale', () async {
    final map = ParkingMapController(
      searchAddresses: (_) async => const [],
      fetchSegments: (_) async => const [],
      fetchSpots: (_) async => const [],
      fetchEvents: (_) async => const [],
      fetchRoute: (_, {course}) async => null,
      reportEvent: (_, _) async => throw StateError('Supabase indisponible'),
      communityPollInterval: const Duration(days: 1),
    );
    map.rememberParkedLocally(firstPoint);

    expect(await map.shareCommunityEvent('parked', firstPoint), isFalse);
    expect(map.state.parkedPosition, firstPoint);
    expect(map.state.parkedAt, isNotNull);
    map.dispose();
  });

  test('refuse de libérer une session inexistante', () async {
    final map = controller(segments: (_) async => const []);

    expect(await map.report('freed', firstPoint), isFalse);
    expect(map.state.notice, contains('Aucun stationnement'));
    map.dispose();
  });

  group('temps de conduite du tour', () {
    // Mardi 22 décembre 2026, 16 h à Paris.
    DateTime tuesday() => DateTime.utc(2026, 12, 22, 15);
    final streets = [
      for (var i = 0; i < 3; i++)
        eligibleSpot(LatLng(firstPoint.latitude + i * 0.001, 2.3522)),
    ];
    final here = GeocodingResult(
      displayName: '1 rue A, Paris',
      location: firstPoint,
    );

    /// Une minute entre deux points quelconques.
    DrivingTimes minuteApart(List<LatLng> points) => DrivingTimes(points, [
      for (final from in points) [for (final to in points) from == to ? 0 : 60],
    ]);

    test('le tour attend sa durée, demandée une seule fois', () async {
      final asked = <List<LatLng>>[];
      final answer = Completer<DrivingTimes?>();
      final map = controller(
        segments: (_) async => const [],
        spots: (_) async => streets,
        clock: tuesday,
        drivingTimes: (points) {
          asked.add(points);
          return answer.future;
        },
      );
      addTearDown(map.dispose);
      await map.selectDestination(here);

      // La destination et les rues en lice, jamais la position du conducteur.
      expect(asked.single.first, firstPoint);
      expect(asked.single, hasLength(4));
      expect(map.state.isTourPending, isTrue);
      expect(map.state.loop!.tourDuration, isNull);
      expect(map.state.loop!.searchMinutes, isNull);

      answer.complete(minuteApart(asked.single));
      await pumpEventQueue();

      expect(map.state.isTourPending, isFalse);
      expect(map.state.loop!.tourDuration, const Duration(minutes: 4));
      expect(map.state.loop!.searchMinutes, greaterThan(1));

      // Une autre heure change les chances, pas les rues en lice.
      map.setArrivalHour(21);
      await pumpEventQueue();
      expect(asked, hasLength(1));
      expect(map.state.loop!.tourDuration, isNotNull);
    });

    test('au bout de trois secondes, il s’affiche sans', () {
      fakeAsync((async) {
        final late = Completer<DrivingTimes?>();
        late List<LatLng> asked;
        final map = controller(
          segments: (_) async => const [],
          spots: (_) async => streets,
          clock: tuesday,
          drivingTimes: (points) {
            asked = points;
            return late.future;
          },
        );
        unawaited(map.selectDestination(here));
        async.elapse(const Duration(milliseconds: 2900));
        expect(map.state.isTourPending, isTrue);
        async.elapse(const Duration(milliseconds: 200));
        expect(map.state.isTourPending, isFalse);
        final shown = map.state.loop;
        expect(shown, isNotNull);

        // La réponse tardive ne réécrit pas ce que le conducteur lit déjà.
        late.complete(minuteApart(asked));
        async.elapse(const Duration(seconds: 1));
        expect(map.state.loop, same(shown));
        map.dispose();
      });
    });

    test(
      'en panne : ni durée, ni insistance, jusqu’au prochain choix',
      () async {
        var asked = 0;
        final map = controller(
          segments: (_) async => const [],
          spots: (_) async => streets,
          clock: tuesday,
          drivingTimes: (_) async {
            asked++;
            throw StateError('Itinéraires en panne');
          },
        );
        addTearDown(map.dispose);
        await map.selectDestination(here);
        await pumpEventQueue();

        expect(map.state.isTourPending, isFalse);
        expect(map.state.loop, isNotNull);
        expect(map.state.loop!.searchMinutes, isNull);
        expect(map.state.canStartGuidance, isTrue);

        map.setArrivalHour(21);
        await pumpEventQueue();
        expect(asked, 1);

        await map.selectDestination(here);
        await pumpEventQueue();
        expect(asked, 2);
      },
    );

    test('la réponse d’une ancienne destination est ignorée', () async {
      final answers = <Completer<DrivingTimes?>>[];
      final asked = <List<LatLng>>[];
      final map = controller(
        segments: (_) async => const [],
        spots: (center) async => [eligibleSpot(center)],
        clock: tuesday,
        drivingTimes: (points) {
          asked.add(points);
          answers.add(Completer<DrivingTimes?>());
          return answers.last.future;
        },
      );
      addTearDown(map.dispose);
      await map.selectDestination(here);
      await map.selectDestination(
        GeocodingResult(displayName: '2 rue B, Paris', location: secondPoint),
      );
      expect(asked, hasLength(2));

      answers.first.complete(minuteApart(asked.first));
      await pumpEventQueue();
      expect(map.state.isTourPending, isTrue);

      answers.last.complete(minuteApart(asked.last));
      await pumpEventQueue();
      expect(map.state.isTourPending, isFalse);
      expect(map.state.loop!.tourDuration, isNotNull);
    });

    test('un trajet déjà affiché ne change plus d’étapes', () async {
      final answer = Completer<DrivingTimes?>();
      late List<LatLng> asked;
      final map = controller(
        segments: (_) async => const [],
        spots: (_) async => streets,
        clock: tuesday,
        route: (points, {course}) async => DrivingRoute(
          points: points,
          distanceMeters: 1000,
          durationSeconds: 300,
        ),
        drivingTimes: (points) {
          asked = points;
          return answer.future;
        },
      );
      addTearDown(map.dispose);
      await map.selectDestination(here);
      expect(await map.previewRoute(origin: secondPoint), isTrue);
      final followed = map.state.loop;

      answer.complete(minuteApart(asked));
      await pumpEventQueue();

      expect(map.state.isTourPending, isFalse);
      expect(map.state.loop, same(followed));
    });
  });
}
