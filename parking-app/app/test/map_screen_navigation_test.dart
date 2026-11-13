import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:parking_app/services/geocoding_service.dart';
import 'package:parking_app/services/location_service.dart';
import 'package:parking_app/services/paris_parking_service.dart';
import 'package:parking_app/services/parking_session_store.dart';
import 'package:parking_app/services/routing_service.dart';
import 'package:parking_app/services/voice_guidance_service.dart';
import 'package:parking_app/widgets/park_insights.dart';
import 'package:parking_app/widgets/park_nav_banner.dart';
import 'package:parking_app/widgets/park_speedometer.dart';
import 'package:parking_app/widgets/park_vehicle_arrow.dart';

const _destination = LatLng(48.8566, 2.3522);
const _garagePosition = LatLng(48.8580, 2.3540);

class _SilentEngine implements SpeechEngine {
  final List<String> spoken = [];

  @override
  Future<void> speak(String text) async => spoken.add(text);

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

class _FixedLocation implements LocationService {
  int currentCalls = 0;

  @override
  Future<LocationResult> current() async {
    currentCalls++;
    return LocationResult.success(
      LocationSample(
        position: _destination,
        timestamp: DateTime.now(),
        accuracyMeters: 5,
      ),
    );
  }

  @override
  Future<bool> openSettings() async => true;

  @override
  Stream<LocationSample> watch() => const Stream.empty();
}

/// GPS piloté par le test : les mesures sont poussées à la main.
class _ScriptedLocation extends _FixedLocation {
  final controller = StreamController<LocationSample>();

  @override
  Stream<LocationSample> watch() => controller.stream;
}

class _MemoryStore implements ParkingSessionStore {
  ParkedSession? session;

  @override
  Future<void> clear() async => session = null;

  @override
  Future<ParkedSession?> load() async => session;

  @override
  Future<void> save(
    LatLng position,
    DateTime parkedAt, {
    bool sharedWithCommunity = false,
  }) async {
    session = ParkedSession(
      position: position,
      parkedAt: parkedAt,
      sharedWithCommunity: sharedWithCommunity,
    );
  }
}

/// Itinéraire d'environ 440 m en ligne droite vers le nord, avec un virage
/// annoncé à mi-parcours.
DrivingRoute _routeFor(List<LatLng> waypoints) {
  final start = waypoints.first;
  final middle = LatLng(start.latitude + 0.002, start.longitude);
  final end = LatLng(start.latitude + 0.004, start.longitude);
  return DrivingRoute(
    points: [start, middle, end],
    durationSeconds: 90,
    distanceMeters: 445,
    steps: [
      RouteStep(
        instruction: 'Démarrez sur Rue de Test',
        maneuver: 'depart',
        location: start,
        durationSeconds: 45,
        distanceMeters: 222,
        streetName: 'Rue de Test',
      ),
      RouteStep(
        instruction: 'Tournez à droite sur Rue du Virage',
        maneuver: 'turn:right',
        location: middle,
        durationSeconds: 45,
        distanceMeters: 223,
        streetName: 'Rue du Virage',
      ),
      RouteStep(
        instruction: 'Vous êtes arrivé',
        maneuver: 'arrive',
        location: end,
        durationSeconds: 0,
        distanceMeters: 0,
      ),
    ],
  );
}

Future<ParkingMapController> _readyController({
  InsightsFetcher? fetchInsights,
  int Function()? onReport,
}) async {
  final segment = StreetSegment(
    id: 7,
    name: 'RUE DE TEST',
    highwayType: 'residential',
    knownCapacity: 5,
    points: const [_destination, LatLng(48.8566, 2.3530)],
  );
  final controller = ParkingMapController(
    searchAddresses: (_) async => const [],
    fetchSegments: (_) async => [segment],
    fetchSpots: (_) async => [
      ParkingSpot(
        regime: ParkingRegime.payant,
        points: segment.points,
        streetName: 'RUE DE TEST',
      ),
    ],
    fetchEvents: (_) async => const [],
    fetchRoute: (waypoints) async => _routeFor(waypoints),
    fetchInsights: fetchInsights,
    reportEvent: (_, _) async {
      onReport?.call();
      return true;
    },
    communityPollInterval: Duration.zero,
  );
  await controller.selectDestination(
    GeocodingResult(displayName: 'Rue de Test, Paris', location: _destination),
  );
  return controller;
}

Future<void> _pump(
  WidgetTester tester, {
  required ParkingMapController controller,
  required _MemoryStore store,
  required _FixedLocation location,
  _SilentEngine? engine,
}) async {
  const size = Size(390, 844);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ParkRadarTheme.light,
      home: MapScreen(
        controller: controller,
        locationService: location,
        parkingSessionStore: store,
        speechEngine: engine ?? _SilentEngine(),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _dispose(
  WidgetTester tester,
  ParkingMapController controller,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  controller.dispose();
  // Laisse expirer les minuteries courtes (célébration, bandeau).
  await tester.pump(const Duration(seconds: 3));
}

/// L'annulation d'un flux se résout hors de la zone d'horloge simulée :
/// quelques tours de boucle laissent les `await` correspondants aboutir.
Future<void> _settleAsync(WidgetTester tester) async {
  for (var turn = 0; turn < 5; turn++) {
    await tester.pump();
  }
}

void main() {
  testWidgets('« Y aller » démarre directement le guidage GPS', (tester) async {
    final controller = await _readyController();
    final location = _FixedLocation();
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: location,
    );

    expect(find.text('Y aller'), findsOneWidget);
    expect(find.text('Prévisualiser la boucle'), findsOneWidget);
    // Nom de voie de l'inventaire remis en casse normale.
    expect(find.textContaining('Visez Rue de Test'), findsOneWidget);

    await tester.tap(find.text('Y aller'));
    await tester.pump();
    await tester.pump();

    expect(controller.state.phase, ParkingMapPhase.guiding);
    expect(location.currentCalls, 1, reason: 'le guidage part d’un vrai GPS');
    expect(find.byType(ParkNavBanner), findsOneWidget);
    expect(find.byType(ParkVehicleArrow), findsOneWidget);
    expect(find.byType(ParkSpeedometer), findsOneWidget);
    expect(find.text('DÉMO'), findsNothing);
    expect(find.text('Place trouvée'), findsOneWidget);
    expect(find.byTooltip('Voir tout l’itinéraire'), findsOneWidget);

    await _dispose(tester, controller);
  });

  testWidgets('sans vitesse GPS, le compteur la déduit des positions', (
    tester,
  ) async {
    final controller = await _readyController();
    final location = _ScriptedLocation();
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: location,
    );
    await tester.tap(find.text('Y aller'));
    await tester.pump();
    await tester.pump();
    expect(controller.state.phase, ParkingMapPhase.guiding);

    // Deux mesures à 1 s d'écart, ~11 m plus au nord, vitesse non fournie.
    final t0 = DateTime.now();
    location.controller.add(
      LocationSample(position: _destination, timestamp: t0, accuracyMeters: 5),
    );
    await tester.pump();
    expect(
      tester
          .widget<ParkSpeedometer>(find.byType(ParkSpeedometer))
          .speedMetersPerSecond,
      0,
    );

    location.controller.add(
      LocationSample(
        position: LatLng(
          _destination.latitude + 0.0001,
          _destination.longitude,
        ),
        timestamp: t0.add(const Duration(seconds: 1)),
        accuracyMeters: 5,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final speed = tester
        .widget<ParkSpeedometer>(find.byType(ParkSpeedometer))
        .speedMetersPerSecond;
    expect(speed, closeTo(11.1, 0.5)); // ~40 km/h

    // Une vitesse fournie par le GPS reste prioritaire.
    location.controller.add(
      LocationSample(
        position: LatLng(
          _destination.latitude + 0.0002,
          _destination.longitude,
        ),
        timestamp: t0.add(const Duration(seconds: 2)),
        accuracyMeters: 5,
        speedMetersPerSecond: 5,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      tester
          .widget<ParkSpeedometer>(find.byType(ParkSpeedometer))
          .speedMetersPerSecond,
      5,
    );

    await tester.tap(find.byTooltip('Arrêter le guidage'));
    await tester.pump();
    // Ne pas attendre : la fin du flux se résout hors de l'horloge simulée.
    unawaited(location.controller.close());
    await _dispose(tester, controller);
  });

  testWidgets('la démo rejoue le trajet sans GPS ni enregistrement', (
    tester,
  ) async {
    var reports = 0;
    final controller = await _readyController(onReport: () => ++reports);
    final location = _FixedLocation();
    final store = _MemoryStore();
    final engine = _SilentEngine();
    await _pump(
      tester,
      controller: controller,
      store: store,
      location: location,
      engine: engine,
    );

    await tester.ensureVisible(find.text('Voir une démo du guidage'));
    await tester.pump();
    await tester.tap(find.text('Voir une démo du guidage'));
    await tester.pump();
    await tester.pump();

    expect(controller.state.phase, ParkingMapPhase.guiding);
    expect(location.currentCalls, 0, reason: 'aucune demande de position');
    expect(find.text('DÉMO'), findsOneWidget);
    expect(find.textContaining('Démo : trajet simulé'), findsOneWidget);
    expect(engine.spoken.first, contains('guidage'));

    // Le simulateur fait avancer le véhicule : la position change et le
    // bandeau annonce le virage à venir.
    final start = controller.state.userPosition!;
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(
      controller.state.userPosition!.latitude,
      greaterThan(start.latitude),
    );
    expect(find.text('Rue du Virage'), findsOneWidget);

    // « Place trouvée » en démo : célébration, mais rien n'est mémorisé.
    await tester.tap(find.text('Place trouvée'));
    await _settleAsync(tester);
    expect(find.text('Mémoriser votre stationnement'), findsNothing);
    expect(controller.state.phase, ParkingMapPhase.ready);
    expect(controller.state.parkedPosition, isNull);
    expect(store.session, isNull);
    expect(reports, 0);
    expect(find.textContaining('Démonstration terminée'), findsOneWidget);

    await _dispose(tester, controller);
  });

  testWidgets('la fin de boucle propose un nouveau tour', (tester) async {
    final controller = await _readyController();
    final engine = _SilentEngine();
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      engine: engine,
    );

    await tester.ensureVisible(find.text('Voir une démo du guidage'));
    await tester.pump();
    await tester.tap(find.text('Voir une démo du guidage'));
    await tester.pump();
    await tester.pump();

    // ~445 m à vitesse de démo : largement parcourus en 60 s simulées.
    for (var second = 0; second < 60; second++) {
      await tester.pump(const Duration(seconds: 1));
    }

    expect(find.text('Fin de la boucle'), findsOneWidget);
    expect(find.text('Refaire un tour'), findsOneWidget);
    expect(
      engine.spoken.any((line) => line.startsWith('Fin de la boucle')),
      isTrue,
    );

    await tester.tap(find.byTooltip('Arrêter le guidage'));
    await tester.pump();
    expect(controller.state.phase, ParkingMapPhase.ready);

    await _dispose(tester, controller);
  });

  testWidgets('une pastille de quartier mène à un parking couvert', (
    tester,
  ) async {
    final controller = await _readyController(
      fetchInsights: (_) async => const CityInsights(
        garages: [
          ParkingGarage(
            id: 'g1',
            name: 'BASTILLE',
            address: '53 boulevard de la Bastille',
            position: _garagePosition,
            isPublic: true,
            isFree: false,
            totalSpaces: 250,
            price1h: 4.4,
            hoursLabel: '24h / 24',
            isParkAndRide: false,
            notes: [],
          ),
        ],
      ),
    );
    final location = _FixedLocation();
    final store = _MemoryStore();
    await _pump(
      tester,
      controller: controller,
      store: store,
      location: location,
    );
    await tester.pump();

    expect(find.byType(ParkInsightChips), findsOneWidget);
    expect(find.text('1 parking couvert'), findsOneWidget);

    await tester.tap(find.text('1 parking couvert'));
    await tester.pumpAndSettle();
    expect(find.text('Parkings couverts à proximité'), findsOneWidget);
    expect(find.text('BASTILLE'), findsOneWidget);
    expect(find.textContaining('1 h : 4,40 €'), findsOneWidget);
    expect(find.textContaining('250 places'), findsOneWidget);

    await tester.tap(find.text('Y aller').last);
    await tester.pumpAndSettle();

    expect(controller.state.phase, ParkingMapPhase.guiding);
    expect(controller.state.isDirectGuidance, isTrue);
    expect(controller.state.directTarget, _garagePosition);
    expect(location.currentCalls, 1);
    expect(find.text('Je suis garé'), findsOneWidget);
    expect(find.text('Place trouvée'), findsNothing);

    // Parking couvert : mémorisé sur l'appareil, sans dialogue de partage.
    await tester.tap(find.text('Je suis garé'));
    await _settleAsync(tester);
    expect(find.text('Mémoriser votre stationnement'), findsNothing);
    expect(store.session, isNotNull);
    expect(store.session!.sharedWithCommunity, isFalse);
    expect(controller.state.isDirectGuidance, isFalse);

    await _dispose(tester, controller);
  });
}
