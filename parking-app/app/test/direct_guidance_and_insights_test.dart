import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/services/geocoding_service.dart';
import 'package:parking_app/services/routing_service.dart';

const _paris = LatLng(48.8566, 2.3522);
const _garagePosition = LatLng(48.8600, 2.3560);

DrivingRoute _routeFor(List<LatLng> waypoints) => DrivingRoute(
  points: waypoints,
  durationSeconds: 120,
  distanceMeters: 500,
  steps: [
    RouteStep(
      instruction: 'Démarrez',
      maneuver: 'depart',
      location: waypoints.first,
      durationSeconds: 120,
      distanceMeters: 500,
    ),
    RouteStep(
      instruction: 'Vous êtes arrivé',
      maneuver: 'arrive',
      location: waypoints.last,
      durationSeconds: 0,
      distanceMeters: 0,
    ),
  ],
);

ParkingMapController _controller({
  RouteFetcher? fetchRoute,
  InsightsFetcher? fetchInsights,
  Future<void> Function()? beforeStreets,
  DateTime Function()? clock,
}) {
  final segment = StreetSegment(
    id: 7,
    name: 'Rue de Test',
    highwayType: 'residential',
    knownCapacity: 5,
    points: const [_paris, LatLng(48.8566, 2.3530)],
  );
  return ParkingMapController(
    searchAddresses: (_) async => const [],
    fetchSegments: (_) async {
      await beforeStreets?.call();
      return [segment];
    },
    fetchSpots: (_) async {
      await beforeStreets?.call();
      return [
        ParkingSpot(
          regime: ParkingRegime.payant,
          points: segment.points,
          capacity: 12,
        ),
      ];
    },
    fetchEvents: (_) async => const [],
    fetchRoute:
        fetchRoute ?? (waypoints, {course}) async => _routeFor(waypoints),
    reportEvent: (_, _) async => true,
    fetchInsights: fetchInsights,
    clock: clock,
    communityPollInterval: Duration.zero,
  );
}

const _garage = ParkingGarage(
  id: 'g1',
  name: 'BASTILLE',
  position: _garagePosition,
  isPublic: true,
  isFree: false,
  isParkAndRide: false,
  notes: [],
);

void main() {
  group('guidage direct', () {
    test('conduit à une cible sans boucle ni inventaire', () async {
      final requested = <List<LatLng>>[];
      final map = _controller(
        fetchRoute: (waypoints, {course}) async {
          requested.add(waypoints);
          return _routeFor(waypoints);
        },
      );
      addTearDown(map.dispose);

      final started = await map.startDirectGuidance(
        _paris,
        _garagePosition,
        label: 'Parking BASTILLE',
      );

      expect(started, isTrue);
      expect(requested.single, [_paris, _garagePosition]);
      expect(map.state.phase, ParkingMapPhase.guiding);
      expect(map.state.isDirectGuidance, isTrue);
      expect(map.state.directTargetLabel, 'Parking BASTILLE');
      expect(map.state.route!.points.last, _garagePosition);
    });

    test('un itinéraire indisponible ne démarre rien', () async {
      final map = _controller(fetchRoute: (_, {course}) async => null);
      addTearDown(map.dispose);

      final started = await map.startDirectGuidance(
        _paris,
        _garagePosition,
        label: 'Parking',
      );

      expect(started, isFalse);
      expect(map.state.phase, ParkingMapPhase.idle);
      expect(map.state.isDirectGuidance, isFalse);
      expect(map.state.notice, contains('Itinéraire indisponible'));
    });

    test('les rues arrivées en chemin ne l’arrêtent pas', () async {
      for (final isDown in [false, true]) {
        final streets = Completer<void>();
        final map = _controller(beforeStreets: () => streets.future);
        addTearDown(map.dispose);
        final loading = map.selectDestination(
          GeocodingResult(displayName: 'Bastille, Paris', location: _paris),
        );
        await pumpEventQueue();
        expect(map.state.phase, ParkingMapPhase.loading);
        await map.startDirectGuidance(_paris, _garagePosition, label: 'P');
        expect(map.state.phase, ParkingMapPhase.guiding);

        isDown
            ? streets.completeError(StateError('en panne'))
            : streets.complete();
        await loading;
        await pumpEventQueue();
        final reason = isDown ? 'en panne' : 'arrivées';
        expect(map.state.phase, ParkingMapPhase.guiding, reason: reason);
        expect(map.state.isDirectGuidance, isTrue, reason: reason);
        // Au pire, un mot que la fiche dira au retour.
        expect([
          null,
          ...ParkingMapController.sheetNotices,
        ], contains(map.state.notice));
        expect(map.state.rawSegments.isEmpty, isDown, reason: reason);
      }
    });

    test('refuse une coordonnée invalide', () async {
      final map = _controller();
      addTearDown(map.dispose);
      expect(
        await map.startDirectGuidance(
          _paris,
          const LatLng(90, 0) /* pôle : valide */,
          label: 'x',
        ),
        isTrue,
      );
      map.stopGuidance();
      expect(
        await map.startDirectGuidance(
          const LatLng(double.nan, 2.35),
          _garagePosition,
          label: 'x',
        ),
        isFalse,
      );
    });

    test('arrêter le guidage efface la cible directe', () async {
      final map = _controller();
      addTearDown(map.dispose);
      await map.startDirectGuidance(_paris, _garagePosition, label: 'Parking');

      map.stopGuidance();

      expect(map.state.isDirectGuidance, isFalse);
      expect(map.state.directTargetLabel, isNull);
      expect(map.state.route, isNull);
      expect(map.state.phase, ParkingMapPhase.idle);
    });

    test(
      'hors itinéraire, le recalcul vise toujours la cible directe',
      () async {
        var now = DateTime.utc(2026, 11, 13, 12);
        final requested = <List<LatLng>>[];
        final map = _controller(
          clock: () => now,
          fetchRoute: (waypoints, {course}) async {
            requested.add(waypoints);
            return _routeFor(waypoints);
          },
        );
        addTearDown(map.dispose);
        await map.startDirectGuidance(
          _paris,
          _garagePosition,
          label: 'Parking',
        );

        // 40 s plus tard, trois mesures franchement hors itinéraire.
        now = now.add(const Duration(seconds: 40));
        const offRoute = LatLng(48.8500, 2.3400);
        for (var sample = 0; sample < 3; sample++) {
          map.updateUserPosition(offRoute, accuracyMeters: 5);
        }
        await Future<void>.delayed(Duration.zero);

        expect(requested, hasLength(2));
        expect(requested.last, [offRoute, _garagePosition]);
        expect(map.state.isDirectGuidance, isTrue);
        expect(map.state.directTargetLabel, 'Parking');
      },
    );

    test('lancer une boucle après un guidage direct efface la cible', () async {
      final map = _controller();
      addTearDown(map.dispose);
      await map.selectDestination(
        GeocodingResult(displayName: 'Rue de Test, Paris', location: _paris),
      );
      await map.startDirectGuidance(_paris, _garagePosition, label: 'Parking');
      expect(map.state.isDirectGuidance, isTrue);

      expect(await map.startGuidance(_paris), isTrue);
      expect(map.state.isDirectGuidance, isFalse);
      expect(map.state.phase, ParkingMapPhase.guiding);
    });
  });

  group('données de quartier', () {
    test('se chargent en parallèle sans retenir la recherche', () async {
      final gate = Completer<CityInsights>();
      final map = _controller(fetchInsights: (_) => gate.future);
      addTearDown(map.dispose);

      await map.selectDestination(
        GeocodingResult(displayName: 'Rue de Test, Paris', location: _paris),
      );
      // La fiche est utilisable alors que les données de quartier chargent.
      expect(map.state.phase, ParkingMapPhase.ready);
      expect(map.state.loop, isNotNull);
      expect(map.state.insights, isNull);
      expect(map.state.insightsStatus, DataLayerStatus.loading);

      gate.complete(const CityInsights(garages: [_garage]));
      await Future<void>.delayed(Duration.zero);

      expect(map.state.insightsStatus, DataLayerStatus.fresh);
      expect(map.state.insights!.publicGarages.single.name, 'BASTILLE');
    });

    test('une panne laisse la recherche de place intacte', () async {
      final map = _controller(
        fetchInsights: (_) async => throw StateError('Paris Data en panne'),
      );
      addTearDown(map.dispose);

      await map.selectDestination(
        GeocodingResult(displayName: 'Rue de Test, Paris', location: _paris),
      );
      await Future<void>.delayed(Duration.zero);

      expect(map.state.insightsStatus, DataLayerStatus.unavailable);
      expect(map.state.insights, isNull);
      expect(map.state.loop, isNotNull);
      expect(map.state.canStartGuidance, isTrue);
    });

    test(
      'une réponse tardive d’une ancienne destination est ignorée',
      () async {
        final first = Completer<CityInsights>();
        var calls = 0;
        final map = _controller(
          fetchInsights: (_) {
            calls++;
            return calls == 1
                ? first.future
                : Future.value(const CityInsights.empty());
          },
        );
        addTearDown(map.dispose);

        unawaited(
          map.selectDestination(
            GeocodingResult(displayName: 'Ancienne, Paris', location: _paris),
          ),
        );
        await map.selectDestination(
          GeocodingResult(
            displayName: 'Nouvelle, Paris',
            location: const LatLng(48.8600, 2.3600),
          ),
        );
        first.complete(const CityInsights(garages: [_garage]));
        await Future<void>.delayed(Duration.zero);

        expect(map.state.destinationLabel, 'Nouvelle, Paris');
        expect(map.state.insights!.garages, isEmpty);
      },
    );

    test('hors de Paris, les données de quartier se chargent aussi', () async {
      final centers = <LatLng>[];
      final map = _controller(
        fetchInsights: (center) async {
          centers.add(center);
          return const CityInsights(garages: [_garage]);
        },
      );
      addTearDown(map.dispose);

      await map.selectDestination(
        GeocodingResult(
          displayName: 'Lyon',
          location: const LatLng(45.7640, 4.8357),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(centers, [const LatLng(45.7640, 4.8357)]);
      expect(map.state.insights!.garages, hasLength(1));
    });

    test('changer de destination repart sans les anciennes données', () async {
      final map = _controller(
        fetchInsights: (_) async => const CityInsights(garages: [_garage]),
      );
      addTearDown(map.dispose);
      await map.selectDestination(
        GeocodingResult(displayName: 'Rue de Test, Paris', location: _paris),
      );
      await Future<void>.delayed(Duration.zero);
      expect(map.state.insights, isNotNull);

      map.clearDestination();

      expect(map.state.insights, isNull);
      expect(map.state.insightsStatus, DataLayerStatus.idle);
    });
  });
}
