import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/osm_area.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/geocoding_service.dart';
import 'package:parking_app/services/osm_curb_parser.dart';
import 'package:parking_app/services/parking_eligibility_service.dart';
import 'package:parking_app/services/place_context.dart';
import 'package:parking_app/services/routing_service.dart';

import 'support/osm.dart';

const losAngeles = LatLng(34.0463, -118.2551);
final now = DateTime.utc(2026, 12, 22, 15);

GeocodingResult at(String name, LatLng location) =>
    GeocodingResult(displayName: name, location: location);

ParkingMapController controller({
  required Future<List<StreetSegment>> Function(LatLng) streets,
  required Future<List<ParkingSpot>> Function(LatLng) spots,
  Future<CityInsights> Function(LatLng)? insights,
  Future<DrivingRoute?> Function(List<LatLng>)? route,
  Duration liveRefreshInterval = const Duration(minutes: 2),
}) => ParkingMapController(
  searchAddresses: (_) async => const [],
  fetchSegments: streets,
  fetchSpots: spots,
  fetchEvents: (_) async => const [],
  fetchRoute: route ?? (_) async => null,
  reportEvent: (_, _) async => true,
  fetchInsights: insights,
  clock: () => now,
  searchDebounce: Duration.zero,
  communityPollInterval: Duration.zero,
  liveRefreshInterval: liveRefreshInterval,
);

/// Contrôleur branché sur la vraie réponse enregistrée d'une ville.
ParkingMapController recordedCity(OsmArea area) => controller(
  streets: (_) async => OsmCurbParser.streets(area),
  spots: (center) async =>
      OsmCurbParser(timeZoneId: PlaceContext.of(center).timeZoneId).spots(area),
);

ParkingSpot meters(int block, {List<bool?> states = const [null, null]}) {
  final latitude = losAngeles.latitude + block * 0.0008;
  final points = [
    LatLng(latitude, losAngeles.longitude - 0.0005),
    LatLng(latitude, losAngeles.longitude + 0.0005),
  ];
  return ParkingSpot(
    origin: StreetRulesOrigin.losAngelesMeters,
    regime: ParkingRegime.payant,
    points: points,
    streetName: 'Block $block',
    capacity: states.length,
    sourceId: 'la:$block',
    timeZoneId: 'America/Los_Angeles',
    rules: const CurbRules(fee: TimedValue(base: 'yes')),
    occupancyAsOf: states.any((state) => state != null) ? now : null,
    block: CurbBlock(id: 'la:$block', points: points),
    spaces: [
      for (final (index, state) in states.indexed)
        CurbSpace(id: '$block-$index', position: points.first, isVacant: state),
    ],
  );
}

void main() {
  test('Berlin : un tour sur les règles, sans promesse de durée', () async {
    final map = recordedCity(recordedArea('berlin', berlin));
    addTearDown(map.dispose);
    await map.selectDestination(at('Kreuzberg, Berlin', berlin));

    final state = map.state;
    expect(state.phase, ParkingMapPhase.ready);
    expect(state.isParis, isFalse);
    expect(state.place!.timeZoneId, 'Europe/Berlin');
    expect(state.trust, StreetRulesTrust.contributors);
    expect(state.hasVerifiedLegalCoverage, isFalse);
    expect(state.legalStatus, DataLayerStatus.stale);
    expect(state.notice, isNull);

    final loop = state.loop!;
    expect(loop.isEstimated, isFalse);
    expect(loop.difficulty, isNull);
    expect(loop.expectedSearchMinutes, isNull);
    expect(loop.places, greaterThan(20));
    expect(loop.orderedSegments, hasLength(inInclusiveRange(2, 6)));
    expect(state.canStartGuidance, isTrue);

    // Aucune probabilité n'existe hors de Paris.
    expect(state.scoredSegments, isEmpty);
    expect(state.availabilityEstimates, isEmpty);
    expect(state.predictionConfidence, isNull);
  });

  test('Berlin : chaque étape du tour est permise à l’arrivée', () async {
    final map = recordedCity(recordedArea('berlin', berlin));
    addTearDown(map.dispose);
    await map.selectDestination(at('Kreuzberg, Berlin', berlin));
    final wall = map.state.place!.localTime(now);
    const service = ParkingEligibilityService();
    for (final step in map.state.loop!.orderedSegments) {
      final rows = map.state.curbSpots.where(
        (spot) => identical(spot.block?.points, step.segment.points),
      );
      expect(rows, isNotEmpty, reason: step.segment.name);
      expect(
        rows.any(
          (spot) => service
              .assessRules(spot, const ParkingUserProfile(), wall)
              .canRecommend,
        ),
        isTrue,
        reason: step.segment.name,
      );
    }
  });

  test('New York et Tokyo : trop peu renseignés pour un tour', () async {
    for (final (name, center) in [('new_york', newYork), ('tokyo', tokyo)]) {
      final map = recordedCity(recordedArea(name, center));
      addTearDown(map.dispose);
      await map.selectDestination(at(name, center));

      final state = map.state;
      expect(state.phase, ParkingMapPhase.ready, reason: name);
      expect(state.loop, isNull, reason: name);
      expect(state.canStartGuidance, isFalse, reason: name);
      expect(
        state.trust,
        isIn([StreetRulesTrust.partial, StreetRulesTrust.none]),
        reason: name,
      );
    }
  });

  test('une ville sans aucune règle n’est pas une panne', () async {
    final map = controller(
      streets: (_) async => const [],
      spots: (_) async => const [],
    );
    addTearDown(map.dispose);
    await map.selectDestination(at('Casablanca', const LatLng(33.59, -7.61)));
    expect(map.state.phase, ParkingMapPhase.ready);
    expect(map.state.legalStatus, DataLayerStatus.unsupported);
    expect(map.state.trust, StreetRulesTrust.none);
    expect(map.state.notice, isNull);
  });

  test('une panne totale se dit, une panne partielle ne bloque rien', () async {
    const place = LatLng(41.0082, 28.9784);
    final down = controller(
      streets: (_) async => throw const FormatException('panne'),
      spots: (_) async => throw const FormatException('panne'),
    );
    addTearDown(down.dispose);
    await down.selectDestination(at('Istanbul', place));
    expect(down.state.phase, ParkingMapPhase.failure);
    expect(down.state.notice, isNotNull);

    final half = controller(
      streets: (_) async => const [],
      spots: (_) async => throw const FormatException('panne'),
    );
    addTearDown(half.dispose);
    await half.selectDestination(at('Istanbul', place));
    expect(half.state.phase, ParkingMapPhase.ready);
    expect(half.state.legalStatus, DataLayerStatus.unavailable);
  });

  test('« 18 h » reste 18 h, à l’heure de la nouvelle ville', () async {
    final map = controller(
      streets: (_) async => const [],
      spots: (_) async => const [],
    );
    addTearDown(map.dispose);
    await map.selectDestination(at('Berlin', berlin));
    map.setArrivalHour(18);
    expect(map.state.plannedArrival!.toUtc(), DateTime.utc(2026, 12, 22, 17));
    await map.selectDestination(at('New York', newYork));
    expect(map.state.plannedArrival!.hour, 18);
    expect(map.state.plannedArrival!.toUtc(), DateTime.utc(2026, 12, 22, 23));
    await map.selectDestination(at('Tokyo', tokyo));
    expect(map.state.plannedArrival!.hour, 18);
    expect(map.state.plannedArrival!.toUtc(), DateTime.utc(2026, 12, 23, 9));
  });

  group('Los Angeles', () {
    test('une place dite libre par son capteur attire le tour', () async {
      final map = controller(
        streets: (_) async => const [],
        spots: (_) async => [
          // Plus proche, mais tout y est occupé.
          meters(0, states: const [false, false, false]),
          meters(2, states: const [true, false, false]),
        ],
      );
      addTearDown(map.dispose);
      await map.selectDestination(at('Los Angeles', losAngeles));
      expect(map.state.trust, StreetRulesTrust.official);
      expect(map.state.loop!.orderedSegments.first.segment.name, 'Block 2');
      expect(map.state.loop!.isEstimated, isFalse);

      // Pour ce soir, l'état d'un capteur à cet instant ne vaut rien.
      map.setArrivalHour(20);
      expect(map.state.loop!.orderedSegments.first.segment.name, 'Block 0');
    });

    test('les capteurs sont relus toutes les deux minutes', () {
      fakeAsync((async) {
        var reads = 0;
        final map = controller(
          streets: (_) async => const [],
          spots: (_) async {
            reads++;
            return [
              meters(1, states: [reads.isEven, false]),
            ];
          },
        );
        unawaited(map.selectDestination(at('Los Angeles', losAngeles)));
        async.elapse(const Duration(seconds: 1));
        expect(reads, 1);
        expect(map.state.curbSpots.single.vacantSpaces, 0);

        async.elapse(const Duration(minutes: 2));
        expect(reads, 2);
        expect(map.state.curbSpots.single.vacantSpaces, 1);

        // Quitter la destination arrête les relectures.
        map.clearDestination();
        async.elapse(const Duration(hours: 1));
        expect(reads, 2);
        map.dispose();
      });
    });

    test('une heure de relecture au plus', () {
      fakeAsync((async) {
        var reads = 0;
        final map = controller(
          streets: (_) async => const [],
          spots: (_) async {
            reads++;
            return [
              meters(1, states: const [true]),
            ];
          },
        );
        unawaited(map.selectDestination(at('Los Angeles', losAngeles)));
        async.elapse(const Duration(hours: 5));
        expect(reads, 31, reason: 'la lecture initiale et trente relectures');
        map.dispose();
      });
    });

    test('un relevé frais ne change pas le tour en cours', () async {
      var first = true;
      final map = controller(
        streets: (_) async => const [],
        spots: (_) async {
          final spots = [
            meters(1, states: [first, false]),
            meters(2, states: [!first, false]),
          ];
          first = false;
          return spots;
        },
        route: (waypoints) async => DrivingRoute(
          points: waypoints,
          distanceMeters: 800,
          durationSeconds: 200,
          steps: const [],
        ),
      );
      addTearDown(map.dispose);
      await map.selectDestination(at('Los Angeles', losAngeles));
      expect(await map.startGuidance(losAngeles), isTrue);
      final loop = map.state.loop;
      final route = map.state.route;
      await map.refreshLiveData();
      expect(map.state.phase, ParkingMapPhase.guiding);
      expect(identical(map.state.loop, loop), isTrue);
      expect(identical(map.state.route, route), isTrue);
      expect(map.state.curbSpots.last.vacantSpaces, 1);
    });
  });

  test('sans donnée en direct, aucune relecture ne part', () {
    fakeAsync((async) {
      var reads = 0;
      final map = controller(
        streets: (_) async => const [],
        spots: (_) async => const [],
        insights: (_) async {
          reads++;
          return const CityInsights(
            garages: [
              ParkingGarage(id: 'a', name: 'Sans direct', position: tokyo),
            ],
          );
        },
      );
      unawaited(map.selectDestination(at('Tokyo', tokyo)));
      async.elapse(const Duration(hours: 1));
      expect(reads, 1);
      map.dispose();
    });
  });

  test('les places libres d’un parking sont relues', () {
    fakeAsync((async) {
      var free = 40;
      final map = controller(
        streets: (_) async => const [],
        spots: (_) async => const [],
        insights: (_) async => CityInsights(
          garages: [
            ParkingGarage(
              id: 'nantes:1',
              name: 'Commerce',
              position: const LatLng(47.2131, -1.5577),
              source: GarageSource.liveFeed,
              live: LiveOccupancy(
                asOf: now,
                provider: 'Nantes Métropole',
                freeSpaces: free--,
              ),
            ),
          ],
        ),
      );
      unawaited(
        map.selectDestination(at('Nantes', const LatLng(47.2139, -1.5573))),
      );
      async.elapse(const Duration(seconds: 1));
      expect(map.state.insights!.garages.single.live!.freeSpaces, 40);
      async.elapse(const Duration(minutes: 4));
      expect(map.state.insights!.garages.single.live!.freeSpaces, 38);
      map.dispose();
    });
  });
}
