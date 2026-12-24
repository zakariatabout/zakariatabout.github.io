import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/saved_place.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/navigation/parking_detector.dart';
import 'package:parking_app/navigation/road_rules.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/geocoding_service.dart';
import 'package:parking_app/services/location_service.dart';
import 'package:parking_app/services/paris_parking_rules.dart';
import 'package:parking_app/services/paris_time.dart';
import 'package:parking_app/services/parking_eligibility_service.dart';
import 'package:parking_app/services/parked_curb.dart';
import 'package:parking_app/services/parking_reminder_service.dart';
import 'package:parking_app/services/parking_session_store.dart';
import 'package:parking_app/services/parking_timer_store.dart';
import 'package:parking_app/services/routing_service.dart';
import 'package:parking_app/services/saved_places_store.dart';
import 'package:parking_app/services/trip_store.dart';
import 'package:parking_app/services/voice_guidance_service.dart';
import 'package:parking_app/widgets/park_curb_spots.dart';
import 'package:parking_app/widgets/park_lens_bar.dart';
import 'package:parking_app/widgets/park_nav_banner.dart';
import 'package:parking_app/widgets/park_nav_bottom_bar.dart';
import 'package:parking_app/widgets/park_place_rows.dart';
import 'package:parking_app/widgets/park_responsive_map_panel.dart';
import 'package:parking_app/widgets/park_speedometer.dart';
import 'package:parking_app/widgets/park_vehicle_arrow.dart';

import 'support/speech.dart';

const _destination = LatLng(48.8566, 2.3522);
const _garagePosition = LatLng(48.8580, 2.3540);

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
  final controller = StreamController<LocationSample>.broadcast();

  /// Fois où l'écran s'est mis à l'écouter.
  int listens = 0;

  @override
  Stream<LocationSample> watch() {
    listens++;
    return controller.stream;
  }
}

class _Trips implements TripStore {
  OngoingTrip? trip;

  @override
  Future<OngoingTrip?> load() async => trip;
  @override
  Future<void> save(OngoingTrip trip) async => this.trip = trip;
  @override
  Future<void> clear() async => trip = null;
}

/// Avis dicté par le test : le vrai demande des minutes de trajet.
class _ScriptedDetector extends ParkingDetector {
  _ScriptedDetector() : super(DateTime(2026));

  ParkingGuess next = ParkingGuess.none;
  LocationSample? left;
  bool isOver = false;

  /// Vrai une fois que l'écran n'écoute plus le GPS.
  bool isAway = false;
  ParkingGuess _said = ParkingGuess.none;

  @override
  ParkingGuess get guess => _said;

  @override
  LocationSample? get car => left;

  @override
  bool isCarHidden = false;

  @override
  void lookAway() => isAway = true;

  @override
  void stayAwake(DateTime now) => isOver = false;

  @override
  ParkingGuess read(LocationSample sample, {required bool isOnRoute}) =>
      _said = next;

  @override
  bool isIdle(DateTime now, {bool hasArrived = false}) =>
      isOver || _said == ParkingGuess.certain;

  @override
  void dismiss() {
    _said = next = ParkingGuess.none;
    left = null;
  }
}

/// Planificateur de rappels qui enregistre ce qu'on lui demande.
class _RecordingReminders implements ParkingReminderScheduler {
  final List<DateTime> scheduled = [];
  final List<StreetChange?> changes = [];
  final List<String?> notes = [];
  int cancels = 0;

  @override
  bool get isSupported => true;

  @override
  Future<bool> schedule({
    required DateTime endsAt,
    StreetChange? change,
    String? placeNote,
  }) async {
    scheduled.add(endsAt);
    changes.add(change);
    notes.add(placeNote);
    return true;
  }

  @override
  Future<void> cancel() async => cancels++;

  final List<({DateTime at, String title, String body})> marketAlerts = [];
  int marketCancels = 0;

  @override
  Future<bool> scheduleMarketAlert({
    required DateTime at,
    required String title,
    required String body,
  }) async {
    marketAlerts.add((at: at, title: title, body: body));
    return true;
  }

  @override
  Future<void> cancelMarketAlert() async => marketCancels++;
}

class _MemoryStore implements ParkingSessionStore {
  _MemoryStore([this.session]);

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

/// Itinéraire direct par tous les points demandés, sans virage annoncé.
DrivingRoute _routeThrough(List<LatLng> waypoints) {
  const distance = Distance();
  var meters = 0.0;
  for (var index = 1; index < waypoints.length; index++) {
    meters += distance(waypoints[index - 1], waypoints[index]);
  }
  RouteStep step(String instruction, String maneuver, LatLng location) =>
      RouteStep(
        instruction: instruction,
        maneuver: maneuver,
        location: location,
        durationSeconds: maneuver == 'depart' ? meters / 8 : 0,
        distanceMeters: maneuver == 'depart' ? meters : 0,
      );
  return DrivingRoute(
    points: waypoints,
    durationSeconds: meters / 8,
    distanceMeters: meters,
    steps: [
      step('Démarrez', 'depart', waypoints.first),
      step('Vous êtes arrivé', 'arrive', waypoints.last),
    ],
  );
}

Future<ParkingMapController> _readyController({
  DrivingRoute Function(List<LatLng>) route = _routeFor,
  RouteFetcher? fetchRoute,
  RoadRulesFetcher? fetchRoadRules,
  InsightsFetcher? fetchInsights,
  int Function()? onReport,
  bool selectDestination = true,
  EventFetcher? fetchEvents,
  SpotFetcher? fetchSpots,
  Future<List<StreetSegment>> Function(LatLng)? fetchSegments,
  DateTime Function() clock = DateTime.now,
}) async {
  final segment = StreetSegment(
    id: 7,
    name: 'RUE DE TEST',
    highwayType: 'residential',
    knownCapacity: 5,
    points: const [_destination, LatLng(48.8566, 2.3530)],
  );
  final controller = ParkingMapController(
    searchAddresses: (_) async => [
      GeocodingResult(
        displayName: '12 Rue Oberkampf 75011 Paris',
        location: _destination,
      ),
    ],
    searchDebounce: const Duration(milliseconds: 50),
    fetchSegments: fetchSegments ?? (_) async => [segment],
    fetchSpots:
        fetchSpots ??
        (_) async => [
          ParkingSpot(
            regime: ParkingRegime.payant,
            points: segment.points,
            streetName: 'RUE DE TEST',
            capacity: 12,
          ),
        ],
    fetchEvents: fetchEvents ?? (_) async => const [],
    fetchRoute: fetchRoute ?? (waypoints, {course}) async => route(waypoints),
    clock: clock,
    fetchRoadRules: fetchRoadRules,
    fetchInsights: fetchInsights,
    reportEvent: (_, _) async {
      onReport?.call();
      return true;
    },
    communityPollInterval: Duration.zero,
  );
  if (selectDestination) {
    await controller.selectDestination(
      GeocodingResult(
        displayName: 'Rue de Test, Paris',
        location: _destination,
      ),
    );
  }
  return controller;
}

Future<void> _pump(
  WidgetTester tester, {
  required ParkingMapController controller,
  required _MemoryStore store,
  required _FixedLocation location,
  RecordingSpeech? engine,
  ParkingTimerStore? timerStore,
  ParkingReminderScheduler? reminders,
  AppSettingsStore? settingsStore,
  SavedPlacesStore? savedPlacesStore,
  TripStore? tripStore,
  ParkingDetector Function(DateTime) detectParking = ParkingDetector.new,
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
        speechEngine: engine ?? RecordingSpeech(),
        timerStore: timerStore ?? InMemoryParkingTimerStore(),
        reminderScheduler: reminders ?? const NoopParkingReminderScheduler(),
        // Par défaut, l'écran de bienvenue a déjà été vu : il ne doit pas
        // s'interposer dans les tests qui ne le concernent pas.
        settingsStore:
            settingsStore ??
            InMemoryAppSettingsStore(const AppSettings(onboardingSeen: true)),
        savedPlacesStore: savedPlacesStore ?? InMemorySavedPlacesStore(),
        tripStore: tripStore ?? _Trips(),
        detectParking: detectParking,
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

/// Ouvre la fiche du parking Bastille depuis l'onglet « Parkings ».
Future<void> _openBastille(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('lens-garages')));
  await tester.pumpAndSettle();
  expect(find.text('1 parking à proximité'), findsOneWidget);
  // Le titre de la ligne ; le bouton du bas le nomme aussi.
  await tester.ensureVisible(find.text('Parking Bastille'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Parking Bastille'));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('garage-sheet')), findsOneWidget);
}

/// L'annulation d'un flux se résout hors de la zone d'horloge simulée :
/// quelques tours de boucle laissent les `await` correspondants aboutir.
Future<void> _settleAsync(WidgetTester tester) async {
  for (var turn = 0; turn < 5; turn++) {
    await tester.pump();
  }
}

/// Envoie l'app derrière une autre, ou écran éteint.
Future<void> _hide(WidgetTester tester) async {
  for (final state in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await _settleAsync(tester);
}

Future<void> _show(WidgetTester tester) async {
  for (final state in const [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await _settleAsync(tester);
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
    expect(find.byTooltip('Prévisualiser la boucle'), findsOneWidget);
    // Nom de voie de l'inventaire remis en casse normale.
    expect(
      find.descendant(
        of: find.byType(ParkStreetRow),
        matching: find.text('Rue de Test'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Y aller'));
    await tester.pump();
    await tester.pump();

    expect(controller.state.phase, ParkingMapPhase.guiding);
    // La règle de la rue où l'on cherche, à portée de regard.
    final caption = tester
        .widget<ParkNavBottomBar>(find.byType(ParkNavBottomBar))
        .caption;
    final isPaid = ParisStreetParkingRules.isPaidAt(atParis(DateTime.now()));
    expect(caption, startsWith(isPaid ? 'Payant' : 'Gratuit'));
    expect(caption, endsWith(' · 1\u00A0min à pied'));
    expect(location.currentCalls, 1, reason: 'le guidage part d’un vrai GPS');
    expect(find.byType(ParkNavBanner), findsOneWidget);
    expect(find.byType(ParkVehicleArrow), findsOneWidget);
    expect(find.byType(ParkSpeedometer), findsOneWidget);
    expect(find.text('DÉMO'), findsNothing);
    expect(find.text('Place trouvée'), findsOneWidget);
    expect(find.byTooltip('Voir tout l’itinéraire'), findsOneWidget);

    await _dispose(tester, controller);
  });

  testWidgets('un tunnel se voit, un feu rouge non', (tester) async {
    final controller = await _readyController();
    final location = _ScriptedLocation();
    final engine = RecordingSpeech();
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: location,
      engine: engine,
    );
    await tester.tap(find.text('Y aller'));
    await tester.pump();
    await tester.pump();

    var travelled = 0.0;
    Future<void> measure({required double speed}) async {
      travelled += speed;
      location.controller.add(
        LocationSample(
          position: LatLng(
            _destination.latitude + travelled / 111000,
            _destination.longitude,
          ),
          timestamp: DateTime.now(),
          accuracyMeters: 5,
          speedMetersPerSecond: speed,
        ),
      );
      await tester.pump();
      // Le temps que les chiffres du compteur défilent.
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 400));
    }

    final lost = find.textContaining('Signal GPS perdu');

    // Au feu rouge, le téléphone peut se taire : rien n'a bougé.
    await measure(speed: 9);
    await measure(speed: 0);
    await tester.pump(const Duration(minutes: 1));
    expect(lost, findsNothing);
    expect(find.text('0'), findsOneWidget);

    // En roulant, dix secondes de silence : le signal est perdu.
    await measure(speed: 9);
    await tester.pump(const Duration(seconds: 9));
    expect(lost, findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(lost, findsOneWidget);
    expect(find.text('–'), findsOneWidget);
    await tester.pump(const Duration(seconds: 40));
    expect(
      engine.spoken.where((line) => line.contains('GPS perdu')),
      hasLength(1),
    );

    // À la sortie, tout reprend. (L'ancien flux se referme hors de l'horloge
    // simulée.)
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    await measure(speed: 9);
    expect(lost, findsNothing);
    expect(find.text('32'), findsOneWidget);

    await tester.tap(find.byTooltip('Arrêter le guidage'));
    await tester.pump();
    unawaited(location.controller.close());
    await _dispose(tester, controller);
  });

  testWidgets('sous un tunnel, la voiture continue et on le dit', (
    tester,
  ) async {
    // 1 200 m sous terre, puis un virage à la sortie.
    DrivingRoute under(List<LatLng> waypoints) {
      final start = waypoints.first;
      LatLng north(double meters) =>
          LatLng(start.latitude + meters / 111195, start.longitude);
      RouteStep step(
        String instruction,
        String maneuver,
        double from,
        double meters,
        String? street,
      ) => RouteStep(
        instruction: instruction,
        maneuver: maneuver,
        location: north(from),
        durationSeconds: meters / 15,
        distanceMeters: meters,
        streetName: street,
      );
      return DrivingRoute(
        points: [north(0), north(1200), north(2000)],
        durationSeconds: 133,
        distanceMeters: 2000,
        steps: [
          step('Démarrez', 'depart', 0, 1200, 'Tunnel du Test'),
          step('Tournez à droite', 'turn:right', 1200, 800, 'Rue du Virage'),
          step('Vous êtes arrivé', 'arrive', 2000, 0, null),
        ],
      );
    }

    final controller = await _readyController(route: under);
    final location = _ScriptedLocation();
    final engine = RecordingSpeech();
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: location,
      engine: engine,
    );
    await tester.tap(find.text('Y aller'));
    await tester.pump();
    await tester.pump();

    void measure(double meters) => location.controller.add(
      LocationSample(
        position: LatLng(
          _destination.latitude + meters / 111195,
          _destination.longitude,
        ),
        timestamp: DateTime.now(),
        accuracyMeters: 5,
        speedMetersPerSecond: 15,
        headingDegrees: 360,
      ),
    );

    double toTurn() =>
        tester.widget<ParkNavBanner>(find.byType(ParkNavBanner)).metersToTurn!;
    final notice = find.text('Tunnel\u00A0: position estimée');

    for (var meters = 15.0; meters <= 60; meters += 15) {
      measure(meters);
      await tester.pump(const Duration(seconds: 1));
    }
    expect(notice, findsNothing);
    expect(toTurn(), closeTo(1125, 20));

    // Le GPS se tait : la distance continue de fondre, la voix guide.
    await tester.pump(const Duration(seconds: 30));
    await tester.pump(const Duration(milliseconds: 100));
    expect(notice, findsOneWidget);
    expect(toTurn(), closeTo(675, 25));
    expect(find.text('–'), findsOneWidget, reason: 'vitesse inconnue');
    await tester.pump(const Duration(seconds: 30));
    expect(engine.spoken.last, startsWith('Dans 400 mètres, tournez'));
    await tester.pump(const Duration(seconds: 13));
    expect(engine.spoken.last, 'Tournez à droite');
    expect(engine.spoken.where((line) => line.contains('GPS')), isEmpty);

    // Bien après la sortie, on reconnaît ne plus savoir.
    await tester.pump(const Duration(seconds: 25));
    expect(find.textContaining('Signal GPS perdu'), findsOneWidget);
    expect(notice, findsNothing);

    // La mesure suivante remet la voiture à sa vraie place.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    measure(1000);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('GPS'), findsNothing);
    expect(toTurn(), closeTo(200, 5));

    await tester.tap(find.byTooltip('Arrêter le guidage'));
    await tester.pump();
    unawaited(location.controller.close());
    await _dispose(tester, controller);
  });

  LatLng north(double meters) =>
      LatLng(_destination.latitude + meters / 111195, _destination.longitude);

  /// Une rue sans nom, tout droit vers le nord.
  List<RouteStep> straight(double meters) => [
    RouteStep(
      instruction: 'Démarrez',
      maneuver: 'depart',
      location: north(0),
      durationSeconds: meters / 15,
      distanceMeters: meters,
    ),
    RouteStep(
      instruction: 'Vous êtes arrivé',
      maneuver: 'arrive',
      location: north(meters),
      durationSeconds: 0,
      distanceMeters: 0,
    ),
  ];

  testWidgets('la limite de la rue s’affiche, et le compteur rougit', (
    tester,
  ) async {
    final controller = await _readyController(
      route: (waypoints) => DrivingRoute(
        points: [north(0), north(400), north(1200)],
        durationSeconds: 100,
        distanceMeters: 1200,
        steps: straight(1200),
      ),
      fetchRoadRules: (_, {from = 0}) async => const RoadRules([
        RoadStretch(end: 200, speedLimit: 30),
        RoadStretch(end: 270, speedLimit: 50),
        RoadStretch(end: 1200),
      ]),
    );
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

    Future<void> measure(double meters, double speed) async {
      location.controller.add(
        LocationSample(
          position: north(meters),
          timestamp: DateTime.now(),
          accuracyMeters: 5,
          speedMetersPerSecond: speed,
          headingDegrees: 360,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 400));
    }

    int? shownLimit() => tester
        .widgetList<SpeedLimitSign>(find.byType(SpeedLimitSign))
        .lastOrNull
        ?.limit;

    await measure(20, 8);
    expect(shownLimit(), 30);
    expect(
      find.bySemanticsLabel(
        'Vitesse\u00A0: 29 kilomètres par heure, limitée à 30',
      ),
      findsOneWidget,
    );
    // 32 km/h : l'imprécision du GPS. 36 : trop vite.
    await measure(60, 8.9);
    expect(find.bySemanticsLabel(RegExp('au-dessus')), findsNothing);
    await measure(100, 10);
    expect(
      find.bySemanticsLabel(
        'Vitesse\u00A0: 36 kilomètres par heure, au-dessus de la limite, 30',
      ),
      findsOneWidget,
    );
    // Rouge jusqu'à revenir sous la limite, sans clignoter.
    await measure(140, 8.9);
    expect(find.bySemanticsLabel(RegExp('au-dessus')), findsOneWidget);
    await measure(170, 8.2);
    expect(find.bySemanticsLabel(RegExp('au-dessus')), findsNothing);

    // La rue suivante, puis une rue dont la carte ne dit rien.
    await measure(220, 12);
    expect(shownLimit(), 50);
    await measure(255, 12);
    await measure(290, 12);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(SpeedLimitSign), findsNothing);

    await tester.tap(find.byTooltip('Arrêter le guidage'));
    await tester.pump();
    unawaited(location.controller.close());
    await _dispose(tester, controller);
  });

  testWidgets('un tunnel sans nom est connu d’avance', (tester) async {
    final controller = await _readyController(
      route: (_) => DrivingRoute(
        points: [north(0), north(2000)],
        durationSeconds: 133,
        distanceMeters: 2000,
        steps: straight(2000),
      ),
      fetchRoadRules: (_, {from = 0}) async => const RoadRules([
        RoadStretch(end: 100, speedLimit: 50),
        RoadStretch(end: 1500, speedLimit: 50, isTunnel: true),
        RoadStretch(end: 2000, speedLimit: 50),
      ]),
    );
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
    for (var meters = 15.0; meters <= 60; meters += 15) {
      location.controller.add(
        LocationSample(
          position: north(meters),
          timestamp: DateTime.now(),
          accuracyMeters: 5,
          speedMetersPerSecond: 15,
          headingDegrees: 360,
        ),
      );
      await tester.pump(const Duration(seconds: 1));
    }

    await tester.pump(const Duration(seconds: 45));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Tunnel\u00A0: position estimée'), findsOneWidget);
    expect(find.textContaining('Signal GPS perdu'), findsNothing);

    await tester.tap(find.byTooltip('Arrêter le guidage'));
    await tester.pump();
    unawaited(location.controller.close());
    await _dispose(tester, controller);
  });

  group('trajet qu’on ne regarde plus', () {
    late ParkingMapController map;
    late _ScriptedLocation phone;
    late _ScriptedDetector detector;
    late RecordingSpeech voice;
    late _MemoryStore store;
    var routes = 0;
    var minutes = 0;

    /// Tout droit vers le nord sur 2 km, un virage à 1 200 m.
    DrivingRoute north(List<LatLng> waypoints) {
      routes++;
      LatLng at(double meters) => LatLng(
        _destination.latitude + meters / 111195,
        _destination.longitude,
      );
      RouteStep step(
        String text,
        String maneuver,
        double from,
        double meters,
      ) => RouteStep(
        instruction: text,
        maneuver: maneuver,
        location: at(from),
        durationSeconds: meters / 15,
        distanceMeters: meters,
        streetName: 'Rue du Test',
      );
      return DrivingRoute(
        points: [at(0), at(1200), at(2000)],
        durationSeconds: 133,
        distanceMeters: 2000,
        steps: [
          step('Démarrez', 'depart', 0, 1200),
          step('Tournez à droite', 'turn:right', 1200, 800),
          step('Vous êtes arrivé', 'arrive', 2000, 0),
        ],
      );
    }

    LocationSample at(double meters, {double speed = 10, double east = 0}) =>
        LocationSample(
          position: LatLng(
            _destination.latitude + meters / 111195,
            _destination.longitude + east / 73200,
          ),
          timestamp: DateTime.now(),
          accuracyMeters: 5,
          speedMetersPerSecond: speed,
          headingDegrees: 360,
        );

    Future<void> drive(WidgetTester tester) async {
      minutes = 0;
      map = await _readyController(
        route: north,
        clock: () => DateTime.now().add(Duration(minutes: minutes)),
        fetchEvents: (_) async => throw StateError('aucun partage'),
      );
      phone = _ScriptedLocation();
      detector = _ScriptedDetector();
      voice = RecordingSpeech();
      store = _MemoryStore();
      await _pump(
        tester,
        controller: map,
        store: store,
        location: phone,
        engine: voice,
        detectParking: (_) => detector,
      );
      await tester.tap(find.text('Y aller'));
      await _settleAsync(tester);
      phone.controller.add(at(20));
      await _settleAsync(tester);
    }

    Future<void> close(WidgetTester tester) async {
      unawaited(phone.controller.close());
      await _dispose(tester, map);
    }

    testWidgets('écran éteint, la voix guide encore', (tester) async {
      await drive(tester);
      await _hide(tester);
      expect(phone.controller.hasListener, isTrue);
      phone.controller.add(at(850));
      await _settleAsync(tester);
      expect(voice.spoken.last, matches('Dans [34]00 mètres, tournez'));

      // Un GPS relancé écran éteint ne repart plus : celui-ci reste ouvert.
      await tester.pump(const Duration(minutes: 2));
      expect(phone.listens, 1);
      phone.controller.add(at(1090));
      await _settleAsync(tester);
      expect(voice.spoken.last, startsWith('Dans 100 mètres, tournez'));

      await tester.pump(const Duration(minutes: 1));
      await _show(tester);
      expect(phone.listens, 2);
      await close(tester);
    });

    testWidgets('signal perdu, puis écran éteint : on l’écoute encore', (
      tester,
    ) async {
      await drive(tester);
      Future<void> wait(int seconds) async {
        for (var second = 0; second < seconds; second++) {
          await tester.pump(const Duration(seconds: 1));
          await tester.runAsync(() async {});
        }
      }

      final lost = find.textContaining('Signal GPS perdu');
      while (lost.evaluate().isEmpty) {
        await wait(1);
      }
      await wait(4);
      expect(phone.listens, 2, reason: 'à l’écran, on le relance');
      // De nouveau muet : l'écran s'éteint pendant qu'on attend de le relancer.
      await wait(12);
      await _hide(tester);
      await wait(120);
      expect(phone.listens, 2, reason: 'il ne repartirait pas');
      phone.controller.add(at(850));
      await _settleAsync(tester);
      expect(voice.spoken.last, matches('Dans [34]00 mètres, tournez'));
      await close(tester);
    });

    testWidgets('une longue attente l’app ouverte n’est pas un oubli', (
      tester,
    ) async {
      await drive(tester);
      detector.isOver = true;
      await _hide(tester);
      await tester.pump(const Duration(minutes: 2));
      expect(phone.controller.hasListener, isTrue);
      expect(store.session, isNull);
      expect(detector.isAway, isFalse);
      await close(tester);
    });

    testWidgets('garé sans rien toucher : un geste suffit', (tester) async {
      await drive(tester);
      detector
        ..next = ParkingGuess.likely
        ..left = at(500, speed: 0);
      final said = voice.spoken.length;
      phone.controller.add(at(900, speed: 1.4));
      await _settleAsync(tester);
      expect(find.text('Garé\u00A0?'), findsOneWidget);
      expect(find.text('Voiture restée à 400\u00A0m'), findsOneWidget);
      expect(voice.spoken.length, said, reason: 'la voix ne suit pas à pied');
      expect(store.session, isNull);

      await tester.tap(find.text('Oui, garder la place'));
      await _settleAsync(tester);
      expect(map.state.phase, isNot(ParkingMapPhase.guiding));
      expect(
        store.session!.position,
        detector.left?.position ?? at(500).position,
      );
      expect(find.text('Stationnement enregistré'), findsOneWidget);
      await close(tester);
    });

    /// S'écarte de l'itinéraire, bien après l'avoir demandé.
    Future<void> stray(
      WidgetTester tester, {
      required double from,
      required double speed,
    }) async {
      minutes = 5;
      for (var east = 20.0; east <= 160; east += 20) {
        phone.controller.add(at(from, speed: speed, east: east));
        await _settleAsync(tester);
      }
    }

    testWidgets('un piéton n’a manqué aucun virage', (tester) async {
      await drive(tester);
      detector
        ..next = ParkingGuess.likely
        ..left = at(500, speed: 0);
      final asked = routes;
      final said = voice.spoken.length;
      // La voiture est dessinée par-dessus tout le reste.
      double metersFrom(LocationSample place) => const Distance()(
        place.position,
        tester
            .widgetList<MarkerLayer>(find.byType(MarkerLayer))
            .last
            .markers
            .single
            .point,
      );
      await stray(tester, from: 520, speed: 1.4);
      expect(find.text('Garé\u00A0?'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(
        metersFrom(at(500)),
        lessThan(2),
        reason: 'la voiture reste où on l’a laissée',
      );
      expect(find.textContaining('Recalcul'), findsNothing);
      expect(routes, asked);
      expect(voice.spoken.length, said);

      await tester.tap(find.text('Non, je continue'));
      await stray(tester, from: 520, speed: 10);
      expect(routes, greaterThan(asked));
      await tester.pump(const Duration(seconds: 3));
      expect(metersFrom(at(520, east: 160)), lessThan(30));
      await tester.tap(find.byTooltip('Arrêter le guidage'));
      await close(tester);
    });

    testWidgets('arrivé, on s’éloigne à pied sans rien entendre', (
      tester,
    ) async {
      await drive(tester);
      for (final meters in [500.0, 1000.0, 1500.0, 1960.0, 1990.0]) {
        phone.controller.add(at(meters));
        await _settleAsync(tester);
      }
      expect(voice.spoken.last, startsWith('Fin du tour'));
      final asked = routes;
      final said = voice.spoken.length;
      await stray(tester, from: 1995, speed: 1.4);
      expect(find.textContaining('Recalcul'), findsNothing);
      expect(routes, asked);
      expect(voice.spoken.length, said);

      // Repartie en voiture : on la guide de nouveau.
      await stray(tester, from: 1995, speed: 10);
      expect(routes, greaterThan(asked));
      await tester.tap(find.byTooltip('Arrêter le guidage'));
      await close(tester);
    });

    testWidgets('« Non, je continue » rend la voix', (tester) async {
      await drive(tester);
      detector
        ..next = ParkingGuess.likely
        ..left = at(500, speed: 0);
      phone.controller.add(at(840, speed: 1.4));
      await _settleAsync(tester);
      await tester.tap(find.text('Non, je continue'));
      await _settleAsync(tester);
      expect(find.text('Garé\u00A0?'), findsNothing);
      expect(find.text('Place trouvée'), findsOneWidget);
      phone.controller.add(at(850));
      await _settleAsync(tester);
      expect(voice.spoken.last, matches('Dans [34]00 mètres, tournez'));
      await tester.tap(find.byTooltip('Arrêter le guidage'));
      await close(tester);
      expect(store.session, isNull);
    });

    testWidgets('garé puis parti, écran éteint : la voiture est notée', (
      tester,
    ) async {
      await drive(tester);
      await _hide(tester);
      final car = at(500, speed: 0);
      detector
        ..next = ParkingGuess.certain
        ..left = car;
      phone.controller.add(at(700, speed: 1.4));
      await _settleAsync(tester);
      // Le téléphone peut fermer l'app : tout est déjà gardé, et le GPS dort.
      expect(store.session!.position, car.position);
      expect(phone.controller.hasListener, isFalse);

      await _show(tester);
      expect(map.state.phase, isNot(ParkingMapPhase.guiding));
      expect(map.state.parkedPosition, car.position);
      expect(find.text('Stationnement enregistré'), findsOneWidget);
      expect(find.textContaining('là où vous l’avez laissée'), findsOneWidget);
      await close(tester);
    });

    testWidgets('longtemps à l’arrêt, écran éteint : on demande au retour', (
      tester,
    ) async {
      await drive(tester);
      await _hide(tester);
      detector
        ..left = at(500, speed: 0)
        ..isOver = true;
      await tester.pump(const Duration(minutes: 1));
      await _settleAsync(tester);
      expect(store.session, isNotNull);
      expect(phone.controller.hasListener, isFalse);
      expect(detector.isAway, isTrue, reason: 'ce silence est le nôtre');

      await _show(tester);
      expect(map.state.phase, ParkingMapPhase.guiding);
      expect(find.text('Garé\u00A0?'), findsOneWidget);
      expect(phone.controller.hasListener, isTrue);

      // Elle repart : rien à garder, et la voix revient.
      detector.left = null;
      phone.controller.add(at(850));
      await _settleAsync(tester);
      expect(find.text('Garé\u00A0?'), findsNothing);
      expect(store.session, isNull);
      phone.controller.add(at(860));
      await _settleAsync(tester);
      expect(voice.spoken.last, matches('Dans [34]00 mètres, tournez'));
      await close(tester);
    });
  });

  testWidgets('virage manqué : l’écran le montre, la voix attend', (
    tester,
  ) async {
    final asked = <Completer<DrivingRoute?>>[];
    final controller = await _readyController(
      fetchRoute: (waypoints, {course}) {
        if (asked.isEmpty) {
          asked.add(Completer()..complete(_routeFor(waypoints)));
        } else {
          asked.add(Completer());
        }
        return asked.last.future;
      },
    );
    final location = _ScriptedLocation();
    final engine = RecordingSpeech();
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: location,
      engine: engine,
    );
    await tester.tap(find.text('Y aller'));
    await tester.pump();
    await tester.pump();
    final started = controller.state.route;

    // La route monte au nord ; on part plein est.
    var east = 0.0;
    Future<LatLng> stray() async {
      east += 14;
      final position = LatLng(
        _destination.latitude,
        _destination.longitude + east / 73200,
      );
      location.controller.add(
        LocationSample(
          position: position,
          timestamp: DateTime.now(),
          accuracyMeters: 5,
          speedMetersPerSecond: 14,
          headingDegrees: 90,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      return position;
    }

    final searching = find.text('Recalcul de l’itinéraire…');
    // Quatre secondes après le départ, on peut redemander un itinéraire.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 4100)),
    );
    for (var second = 0; second < 5 && searching.evaluate().isEmpty; second++) {
      await stray();
    }
    expect(asked, hasLength(2));
    expect(searching, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    bool isSaid() => engine.spoken.any((line) => line.startsWith('Recalcul'));
    expect(isSaid(), isFalse, reason: 'il arrive presque toujours avant');
    await tester.pump(const Duration(seconds: 1));
    expect(isSaid(), isTrue);

    asked.last.complete(
      _routeFor([
        LatLng(_destination.latitude, _destination.longitude + east / 73200),
      ]),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.state.route, isNot(same(started)));
    expect(searching, findsNothing);
    final change = find.text('Nouvel itinéraire');
    expect(change, findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(change, findsNothing);

    await tester.tap(find.byTooltip('Arrêter le guidage'));
    await tester.pump();
    unawaited(location.controller.close());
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
    final engine = RecordingSpeech();
    await _pump(
      tester,
      controller: controller,
      store: store,
      location: location,
      engine: engine,
    );

    await tester.tap(find.byTooltip('Voir une démo du guidage'));
    await tester.pump();
    await tester.pump();

    expect(controller.state.phase, ParkingMapPhase.guiding);
    expect(location.currentCalls, 0, reason: 'aucune demande de position');
    expect(find.text('DÉMO'), findsOneWidget);
    expect(find.textContaining('Démo\u00A0: trajet simulé'), findsOneWidget);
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
    final controller = await _readyController(route: _routeThrough);
    final engine = RecordingSpeech();
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      engine: engine,
    );

    await tester.tap(find.byTooltip('Voir une démo du guidage'));
    await tester.pump();
    await tester.pump();

    // ~1 km à vitesse de démo : largement parcouru en 60 s simulées.
    for (var second = 0; second < 60; second++) {
      await tester.pump(const Duration(seconds: 1));
    }

    expect(find.text('Pas trouvé de place\u00A0?'), findsOneWidget);
    expect(find.text('Refaire un tour'), findsOneWidget);
    expect(engine.spoken.any((line) => line.startsWith('Fin du tour')), isTrue);
    expect(
      engine.spoken.where((line) => line.contains('cherchez une place')),
      hasLength(1),
    );

    // Un nouveau tour redit tout, et n'est pas un recalcul.
    engine.spoken.clear();
    await tester.tap(find.text('Refaire un tour'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await _settleAsync(tester);
    expect(find.text('Pas trouvé de place\u00A0?'), findsNothing);
    for (var second = 0; second < 60; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(engine.spoken.first, startsWith('Le guidage démarre.'));
    expect(engine.spoken.last, startsWith('Fin du tour'));
    expect(
      engine.spoken.where((line) => line.contains('cherchez une place')),
      hasLength(1),
    );
    expect(engine.spoken, isNot(contains(startsWith('Recalcul'))));
    // La voix du navigateur se débloque dans l'appui, avant tout trajet.
    expect(engine.prepared, 2);

    await tester.tap(find.byTooltip('Arrêter le guidage'));
    await tester.pump();
    expect(controller.state.phase, ParkingMapPhase.ready);

    await _dispose(tester, controller);
  });

  testWidgets('l’onglet « Parkings » mène à un parking couvert', (
    tester,
  ) async {
    final controller = await _readyController(
      fetchInsights: (_) async => const CityInsights(
        garages: [
          ParkingGarage(
            id: 'g1',
            name: 'Parking Bastille',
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

    await _openBastille(tester);
    final sheet = find.byKey(const Key('garage-sheet'));
    expect(
      find.descendant(of: sheet, matching: find.text('1\u00A0h\n4,40\u00A0€')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.textContaining('250 places')),
      findsOneWidget,
    );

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

  testWidgets('garé sous terre : la voiture est au parking, à son tarif', (
    tester,
  ) async {
    final controller = await _readyController(
      fetchInsights: (_) async => const CityInsights(
        garages: [
          ParkingGarage(
            id: 'g1',
            name: 'Parking Bastille',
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
      route: _routeThrough,
    );
    var location = _ScriptedLocation();
    var store = _MemoryStore();
    var timerStore = InMemoryParkingTimerStore();
    final trips = _Trips();
    await _pump(
      tester,
      controller: controller,
      store: store,
      location: location,
      timerStore: timerStore,
      tripStore: trips,
    );
    await tester.pump();
    await _openBastille(tester);
    await tester.tap(find.text('Y aller').last);
    await tester.pumpAndSettle();
    final asked = location.currentCalls;
    final interrupted = trips.trip;

    // Dernière mesure à l'entrée, puis plus rien : la rampe descend.
    Future<void> arrive() async {
      location.controller.add(
        LocationSample(
          position: LatLng(
            _garagePosition.latitude - 0.0001,
            _garagePosition.longitude,
          ),
          timestamp: DateTime.now(),
          accuracyMeters: 8,
          speedMetersPerSecond: 2,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    await arrive();
    expect(find.text('Vous êtes arrivé'), findsOneWidget);
    expect(find.text('Arrivé'), findsOneWidget);

    await tester.tap(find.text('Je suis garé'));
    await _settleAsync(tester);
    expect(location.currentCalls, asked, reason: 'rien à redemander au GPS');
    expect(store.session!.position, _garagePosition);
    expect(timerStore.timer.garage!.name, 'Parking Bastille');
    expect(find.text('Parking Bastille · 4,40\u00A0€/h'), findsOneWidget);
    // Ni les heures ni le paiement de la rue.
    expect(find.textContaining('zone'), findsNothing);
    expect(find.text('Payer'), findsNothing);
    // À côté de la voiture : ni chemin pour y aller, ni point qui la cache.
    expect(find.text('Retrouver ma voiture'), findsNothing);
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.bySemanticsLabel('Votre position'), findsNothing);
    // La carte montre la voiture et la destination.
    expect(find.bySemanticsLabel('Votre voiture est garée ici'), findsOne);
    expect(find.bySemanticsLabel('Destination'), findsWidgets);

    unawaited(location.controller.close());
    await _dispose(tester, controller);

    // Le téléphone a fermé l'app en route : le quartier n'est plus chargé.
    trips.trip = interrupted;
    final reopened = await _readyController(
      selectDestination: false,
      route: _routeThrough,
    );
    location = _ScriptedLocation();
    store = _MemoryStore();
    timerStore = InMemoryParkingTimerStore();
    await _pump(
      tester,
      controller: reopened,
      store: store,
      location: location,
      timerStore: timerStore,
      tripStore: trips,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reprendre le trajet'));
    await tester.pumpAndSettle();
    await arrive();
    await tester.tap(find.text('Je suis garé'));
    await _settleAsync(tester);
    expect(store.session!.position, _garagePosition);
    expect(find.text('Parking Bastille · 4,40\u00A0€/h'), findsOneWidget);
    expect(find.text('Payer'), findsNothing);

    unawaited(location.controller.close());
    await _dispose(tester, reopened);
  });

  testWidgets('parti pour un parking, garé dans la rue : c’est dans la rue', (
    tester,
  ) async {
    for (final (:kind, :meters, :isHidden, :isInside) in [
      // Complet : la voiture est restée à deux rues, le GPS l'a suivie.
      (kind: null, meters: 100, isHidden: false, isInside: false),
      (
        kind: GarageKind.underground,
        meters: 40,
        isHidden: false,
        isInside: false,
      ),
      // La rampe descend, le téléphone se tait.
      (kind: null, meters: 100, isHidden: true, isInside: true),
      // Tout près de l'entrée, et là où le ciel se voit du parking.
      (kind: null, meters: 20, isHidden: false, isInside: true),
      (kind: GarageKind.surface, meters: 100, isHidden: false, isInside: true),
      (kind: GarageKind.rooftop, meters: 50, isHidden: false, isInside: true),
      (kind: GarageKind.rooftop, meters: 90, isHidden: false, isInside: false),
      (kind: null, meters: 200, isHidden: true, isInside: false),
    ]) {
      final reason =
          '$kind à $meters\u00A0m, ${isHidden ? 'sans' : 'avec'} GPS';
      final controller = await _readyController(
        fetchInsights: (_) async => CityInsights(
          garages: [
            ParkingGarage(
              id: 'g1',
              name: 'Parking Bastille',
              position: _garagePosition,
              isPublic: true,
              isFree: false,
              price1h: 4.4,
              kind: kind,
              isParkAndRide: false,
              notes: const [],
            ),
          ],
        ),
        route: _routeThrough,
        selectDestination: false,
      );
      final location = _ScriptedLocation();
      final detector = _ScriptedDetector();
      final reminders = _RecordingReminders();
      final timers = InMemoryParkingTimerStore(
        ParkingTimer(
          endsAt: DateTime.now().add(const Duration(hours: 1)),
          note: 'Rue d’avant',
        ),
      );
      final store = _MemoryStore(
        ParkedSession(
          position: _destination,
          parkedAt: DateTime.now().subtract(const Duration(hours: 2)),
        ),
      );
      await _pump(
        tester,
        controller: controller,
        store: store,
        location: location,
        timerStore: timers,
        reminders: reminders,
        detectParking: (_) => detector,
      );
      await tester.pump();
      await controller.selectDestination(
        GeocodingResult(
          displayName: 'Rue de Test, Paris',
          location: _destination,
        ),
      );
      await tester.pumpAndSettle();
      await _openBastille(tester);
      await tester.tap(find.text('Y aller').last);
      await tester.pumpAndSettle();
      expect(controller.state.isDirectGuidance, isTrue, reason: reason);
      // Partir, c'est quitter sa place : ni voiture, ni ticket, ni rappel.
      expect(controller.state.parkedPosition, isNull, reason: reason);
      expect(store.session, isNull, reason: reason);
      expect(timers.timer.isEmpty, isTrue, reason: reason);
      expect(reminders.cancels, greaterThan(0), reason: reason);

      LocationSample near(double meters) => LocationSample(
        position: LatLng(
          _garagePosition.latitude + meters / 111195,
          _garagePosition.longitude,
        ),
        timestamp: DateTime.now(),
        accuracyMeters: 5,
        speedMetersPerSecond: 1.4,
      );
      // Passer à pied devant l'entrée n'y met pas la voiture.
      location.controller.add(near(3));
      await _settleAsync(tester);
      final car = near(meters.toDouble());
      detector
        ..next = ParkingGuess.likely
        ..left = car
        ..isCarHidden = isHidden;
      location.controller.add(near(5));
      await _settleAsync(tester);
      await tester.tap(find.text('Oui, garder la place'));
      await _settleAsync(tester);
      expect(
        timers.timer.garage?.name,
        isInside ? 'Parking Bastille' : null,
        reason: reason,
      );
      expect(
        store.session!.position,
        isInside ? _garagePosition : car.position,
        reason: reason,
      );
      unawaited(location.controller.close());
      await _dispose(tester, controller);
    }
  });

  testWidgets('« Voir les places autour de moi » : la position devient la '
      'destination et la carte « Places » s’ouvre', (tester) async {
    final controller = await _readyController(selectDestination: false);
    final location = _FixedLocation();
    final savedPlaces = InMemorySavedPlacesStore();
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: location,
      savedPlacesStore: savedPlaces,
    );
    await tester.pump();
    expect(controller.state.destination, isNull);

    await tester.tap(find.byTooltip('Voir les places autour de moi'));
    await _settleAsync(tester);
    await tester.pump(const Duration(milliseconds: 600));

    expect(location.currentCalls, 1);
    expect(controller.state.destination, _destination);
    expect(controller.state.showLegalLayer, isTrue);
    expect(find.byKey(const Key('spots-panel')), findsOneWidget);
    expect(find.text('Places à proximité'), findsOneWidget);
    expect(find.byType(ParkSpotFilterBar), findsOneWidget);
    // L'inventaire n'est pas l'occupation : la fiche le dit.
    expect(
      find.textContaining('rien ne dit s’ils sont libres'),
      findsOneWidget,
    );
    // La position n'est pas rangée dans les lieux récents.
    expect((await savedPlaces.load()).recents, isEmpty);

    // « Fermer » revient à la fiche de la destination.
    await tester.tap(find.text('Fermer'));
    await tester.pump();
    // Laisse finir le fondu entre les deux fiches.
    await tester.pump(const Duration(milliseconds: 600));
    expect(controller.state.showLegalLayer, isFalse);
    expect(find.byKey(const Key('spots-panel')), findsNothing);

    await _dispose(tester, controller);
  });

  testWidgets('se garer sur l’emprise d’un marché : la fiche prévient, le '
      'rappel se demande, libérer l’annule', (tester) async {
    // Marché tenu tous les jours, de 7 h à 23 h : quel que soit le moment
    // du test, un créneau est en cours ou commence dans les huit heures.
    final market = StreetMarket.fromRecord({
      'id_marche': 14,
      'nom_long': 'MARCHÉ DE TEST',
      for (final day in const [
        'lundi',
        'mardi',
        'mercredi',
        'jeudi',
        'vendredi',
        'samedi',
        'dimanche',
      ])
        day: 1,
      'h_deb_sem_1': '07:00',
      'h_fin_sem_1': '23:00',
      'h_deb_sam': '07:00',
      'h_fin_sam': '23:00',
      'h_deb_dim': '07:00',
      'h_fin_dim': '23:00',
      'geo_point_2d': {
        'lon': _destination.longitude,
        'lat': _destination.latitude,
      },
      'geo_shape': {
        'type': 'Polygon',
        'coordinates': [
          [
            [_destination.longitude - 0.0005, _destination.latitude - 0.0005],
            [_destination.longitude + 0.0005, _destination.latitude - 0.0005],
            [_destination.longitude + 0.0005, _destination.latitude + 0.0005],
            [_destination.longitude - 0.0005, _destination.latitude + 0.0005],
          ],
        ],
      },
    })!;
    final controller = await _readyController(
      fetchInsights: (_) async => CityInsights(
        markets: [market],
        garages: const [
          ParkingGarage(
            id: 'g1',
            name: 'Parking Bastille',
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
    final store = _MemoryStore();
    final timerStore = InMemoryParkingTimerStore();
    final reminders = _RecordingReminders();
    await _pump(
      tester,
      controller: controller,
      store: store,
      location: _FixedLocation(),
      timerStore: timerStore,
      reminders: reminders,
    );
    await tester.pump();

    // Guidage direct vers le parking, puis « Je suis garé » : la position
    // simulée est sur l'emprise du marché.
    await _openBastille(tester);
    await tester.tap(find.text('Y aller').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Je suis garé'));
    await _settleAsync(tester);

    final parked = timerStore.timer.markets.single;
    expect(parked.market.id, '14');
    expect(parked.isOnFootprint, isTrue);
    expect(find.textContaining('Marché de Test'), findsOneWidget);
    expect(find.textContaining('fiez-vous aux panneaux'), findsOneWidget);

    // Le bouton de rappel n'existe que si la veille à 19 h est à venir, ce
    // qui dépend de l'heure du test ; la demande elle-même est vérifiée
    // directement ci-dessous quand il est présent.
    final ask = find.text('Me prévenir la veille');
    if (ask.evaluate().isNotEmpty) {
      await tester.ensureVisible(ask);
      await tester.pump();
      await tester.tap(ask);
      await _settleAsync(tester);
      expect(reminders.marketAlerts.single.body, contains('Marché de Test'));
      expect(timerStore.timer.marketAlertAt, reminders.marketAlerts.single.at);
      expect(find.textContaining('Rappel prévu'), findsOneWidget);
    }

    final cancelsBefore = reminders.marketCancels;
    // La fiche de la voiture se déplie.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.ensureVisible(find.text('Je libère ma place'));
    await tester.pump();
    await tester.tap(find.text('Je libère ma place'));
    await _settleAsync(tester);
    expect(reminders.marketCancels, greaterThan(cancelsBefore));
    expect(timerStore.timer.isEmpty, isTrue);

    await _dispose(tester, controller);
  });

  testWidgets('régler la fin du ticket programme les rappels ; libérer les '
      'annule', (tester) async {
    final controller = ParkingMapController(
      searchAddresses: (_) async => const [],
      fetchSegments: (_) async => const [],
      fetchSpots: (_) async => const [],
      fetchEvents: (_) async => const [],
      fetchRoute: (_, {course}) async => null,
      reportEvent: (_, _) async => true,
      communityPollInterval: Duration.zero,
    );
    final parkedAt = DateTime.now().subtract(const Duration(minutes: 10));
    final store = _MemoryStore(
      ParkedSession(
        // À Paris, la nuit, il n'y a pas de ticket à prendre.
        position: const LatLng(45.7640, 4.8357),
        parkedAt: parkedAt,
      ),
    );
    final timerStore = InMemoryParkingTimerStore();
    final reminders = _RecordingReminders();
    await _pump(
      tester,
      controller: controller,
      store: store,
      location: _FixedLocation(),
      timerStore: timerStore,
      reminders: reminders,
    );
    await tester.pump();

    expect(find.text('Stationnement enregistré'), findsOneWidget);
    await tester.ensureVisible(find.text('Fin du ticket'));
    await tester.pump();
    await tester.tap(find.text('Fin du ticket'));
    await tester.pumpAndSettle();
    final before = DateTime.now();
    await tester.tap(find.text('1\u00A0h'));
    await tester.pumpAndSettle();

    final end = reminders.scheduled.single;
    expect(
      end.difference(before).inMinutes,
      inInclusiveRange(59, 60),
      reason: 'fin du ticket = maintenant + 1\u00A0h',
    );
    expect(timerStore.timer.endsAt, end);
    expect(reminders.changes, [null]);
    expect(find.textContaining('Ticket jusqu’à'), findsOneWidget);

    // Un repère est repris dans le rappel reprogrammé.
    await tester.ensureVisible(find.text('Ajouter un repère'));
    await tester.pump();
    await tester.tap(find.text('Ajouter un repère'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Niveau -2');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(timerStore.timer.note, 'Niveau -2');
    expect(reminders.notes.last, 'Niveau -2');
    expect(find.text('Niveau -2'), findsOneWidget);

    // Libérer la place : rappels annulés, minuteur oublié.
    final cancelsBefore = reminders.cancels;
    await tester.ensureVisible(find.text('Je libère ma place'));
    await tester.pump();
    await tester.tap(find.text('Je libère ma place'));
    await _settleAsync(tester);
    expect(reminders.cancels, greaterThan(cancelsBefore));
    expect(timerStore.timer.isEmpty, isTrue);
    expect(controller.state.parkedPosition, isNull);
    expect(store.session, isNull);

    // Touché par erreur : la voiture retrouve sa place, son repère et son
    // rappel.
    final remindersBefore = reminders.scheduled.length;
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Place libérée.'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await _settleAsync(tester);
    expect(controller.state.parkedPosition, const LatLng(45.7640, 4.8357));
    expect(store.session?.position, const LatLng(45.7640, 4.8357));
    expect(store.session?.parkedAt, parkedAt);
    expect(timerStore.timer.note, 'Niveau -2');
    expect(timerStore.timer.endsAt, end);
    expect(reminders.scheduled, hasLength(remindersBefore + 1));
    expect(reminders.scheduled.last, end);
    expect(find.text('Niveau -2'), findsOneWidget);

    await _dispose(tester, controller);
  });

  testWidgets('place partagée : « Annuler » détrompe aussi les autres', (
    tester,
  ) async {
    final signals = <String>[];
    final freed = Completer<bool>();
    final controller = ParkingMapController(
      searchAddresses: (_) async => const [],
      fetchSegments: (_) async => const [],
      fetchSpots: (_) async => const [],
      fetchEvents: (_) async => const [],
      fetchRoute: (_, {course}) async => null,
      reportEvent: (type, _) async {
        signals.add(type);
        return type == 'freed' ? freed.future : true;
      },
      communityPollInterval: Duration.zero,
    );
    final store = _MemoryStore(
      ParkedSession(
        position: _destination,
        parkedAt: DateTime.now(),
        sharedWithCommunity: true,
      ),
    );
    await _pump(
      tester,
      controller: controller,
      store: store,
      location: _FixedLocation(),
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Je libère ma place'));
    await tester.pump();
    await tester.tap(find.text('Je libère ma place'));
    await _settleAsync(tester);
    expect(signals, ['freed']);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Annuler'));
    await _settleAsync(tester);
    // Le réseau traîne : « garé » n'arrive jamais avant « libre ».
    expect(signals, ['freed']);
    freed.complete(true);
    await _settleAsync(tester);
    expect(signals, ['freed', 'parked']);
    expect(controller.state.parkedPosition, _destination);
    expect(store.session?.sharedWithCommunity, isTrue);
    await _dispose(tester, controller);
  });

  testWidgets('« Annuler » reste le temps de viser, puis s’en va', (
    tester,
  ) async {
    final controller = await _readyController(selectDestination: false);
    final store = _MemoryStore(
      ParkedSession(position: _destination, parkedAt: DateTime.now()),
    );
    await _pump(
      tester,
      controller: controller,
      store: store,
      location: _FixedLocation(),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Je libère ma place'));
    await tester.pump();
    await tester.tap(find.text('Je libère ma place'));
    await _settleAsync(tester);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Annuler'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Annuler'), findsNothing);
    expect(store.session, isNull);
    await _dispose(tester, controller);
  });

  testWidgets('garé, on peut préparer le trajet suivant ; repartir libère la '
      'place', (tester) async {
    final controller = await _readyController();
    controller.clearDestination();
    final store = _MemoryStore(
      ParkedSession(
        position: _destination,
        parkedAt: DateTime.now().subtract(const Duration(hours: 2)),
      ),
    );
    final reminders = _RecordingReminders();
    await _pump(
      tester,
      controller: controller,
      store: store,
      location: _FixedLocation(),
      reminders: reminders,
    );
    await tester.pump();
    expect(find.text('Stationnement enregistré'), findsOneWidget);

    // Nouvelle destination choisie alors qu'on est garé : sa fiche prime.
    await controller.selectDestination(
      GeocodingResult(
        displayName: 'Rue de Test, Paris',
        location: _destination,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Stationnement enregistré'), findsNothing);
    expect(find.text('Y aller'), findsOneWidget);
    expect(controller.state.parkedPosition, isNotNull);

    await tester.tap(find.text('Y aller'));
    await _settleAsync(tester);

    expect(controller.state.phase, ParkingMapPhase.guiding);
    expect(controller.state.parkedPosition, isNull, reason: 'place quittée');
    expect(store.session, isNull);
    expect(reminders.cancels, greaterThan(0));
    // Pas de bannière « session terminée » en travers du guidage.
    expect(find.textContaining('Session de stationnement'), findsNothing);

    await _dispose(tester, controller);
  });

  testWidgets('les réglages changent le profil et sont mémorisés', (
    tester,
  ) async {
    final controller = await _readyController();
    final settingsStore = InMemoryAppSettingsStore(
      const AppSettings(onboardingSeen: true),
    );
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      settingsStore: settingsStore,
    );
    await tester.pump();
    expect(controller.profile.vehicleKind, VehicleKind.car);

    await tester.tap(find.byTooltip('Réglages'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Moto, scooter'));
    await tester.pumpAndSettle();

    expect(settingsStore.settings.vehicle, VehicleProfile.motorbike);
    expect(controller.profile.vehicleKind, VehicleKind.motorcycle);

    await tester.tap(find.text('Guidage vocal'));
    await tester.pumpAndSettle();
    expect(settingsStore.settings.voiceMuted, isTrue);

    await _dispose(tester, controller);
  });

  testWidgets('la voix se choisit à l’oreille, par-dessus les réglages', (
    tester,
  ) async {
    final controller = await _readyController();
    final settingsStore = InMemoryAppSettingsStore(
      const AppSettings(onboardingSeen: true),
    );
    final engine = RecordingSpeech()
      ..available = const [
        SpeechVoice(
          id: 'audrey',
          name: 'Audrey',
          locale: 'fr-FR',
          quality: VoiceQuality.premium,
        ),
        SpeechVoice(id: 'thomas', name: 'Thomas', locale: 'fr-FR'),
      ];
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      settingsStore: settingsStore,
      engine: engine,
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Réglages'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Voix et débit'));
    await tester.tap(find.text('Voix et débit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thomas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rapide'));
    await tester.pumpAndSettle();
    expect(engine.configured, (voiceId: 'thomas', pace: SpeechPace.quick));
    expect(engine.spoken, List.filled(2, VoiceGuidanceService.sample));

    // De retour aux réglages, un autre choix ne perd pas la voix.
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ville en 3D'));
    await tester.tap(find.text('Ville en 3D'));
    await tester.pumpAndSettle();
    expect(settingsStore.settings.prefersFlatMap, isTrue);
    expect(settingsStore.settings.voiceId, 'thomas');
    expect(settingsStore.settings.voicePace, SpeechPace.quick);

    await _dispose(tester, controller);
  });

  testWidgets('toucher le bandeau redit l’instruction, sauf son coupé', (
    tester,
  ) async {
    final controller = await _readyController();
    final engine = RecordingSpeech();
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      engine: engine,
    );
    await tester.tap(find.text('Y aller'));
    await tester.pump();
    await tester.pump();
    final said = engine.spoken.length;
    expect(said, greaterThan(0));

    final banner = find.byType(ParkNavBanner);
    final target = tester.getTopLeft(banner) + const Offset(60, 40);
    await tester.tapAt(target);
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.spoken, hasLength(said + 1));

    await tester.tap(find.byTooltip('Couper le guidage vocal'));
    await tester.pump();
    await tester.tapAt(target);
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.spoken, hasLength(said + 1));

    // Rallumée, la voix dit la manœuvre en cours sans attendre.
    await tester.tap(find.byTooltip('Réactiver le guidage vocal'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.spoken, hasLength(said + 2));
    expect(engine.spoken.last, engine.spoken[said]);

    await _dispose(tester, controller);
  });

  testWidgets('les réglages mémorisés sont repris au démarrage', (
    tester,
  ) async {
    final controller = await _readyController();
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      settingsStore: InMemoryAppSettingsStore(
        const AppSettings(
          vehicle: VehicleProfile.motorbike,
          voiceMuted: true,
          onboardingSeen: true,
        ),
      ),
    );
    await tester.pump();

    expect(controller.profile.vehicleKind, VehicleKind.motorcycle);

    // Voix coupée : le guidage démarre en silence, bouton prêt à réactiver.
    await tester.pumpAndSettle();
    await controller.startDirectGuidance(
      _destination,
      _garagePosition,
      label: 'Parking',
    );
    await tester.pump();
    expect(find.byTooltip('Réactiver le guidage vocal'), findsOneWidget);

    await _dispose(tester, controller);
  });

  testWidgets('fermer le clavier renonce à définir le domicile', (
    tester,
  ) async {
    final controller = await _readyController(selectDestination: false);
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('saved-place-home')));
    await tester.pump();
    expect(find.textContaining('puis touchez-la'), findsOneWidget);

    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('puis touchez-la'), findsNothing);
    expect(find.text('Où allez-vous\u00A0?'), findsOneWidget);
    await _dispose(tester, controller);
  });

  testWidgets('définir le domicile passe par la recherche, sans lancer de '
      'trajet', (tester) async {
    final controller = await _readyController(selectDestination: false);
    final places = InMemorySavedPlacesStore();
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      savedPlacesStore: places,
    );
    await tester.pump();

    // Premier lancement : phrase de découverte et deux raccourcis à définir.
    expect(find.textContaining('Cherchez une adresse'), findsOneWidget);
    await tester.tap(find.byKey(const Key('saved-place-home')));
    await tester.pump();
    expect(find.text('Adresse de votre domicile'), findsOneWidget);
    expect(find.textContaining('puis touchez-la'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'rue ober');
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump();
    await tester.tap(find.text('12 Rue Oberkampf 75011 Paris'));
    await tester.pumpAndSettle();

    expect(places.places.home?.position, _destination);
    expect(places.places.home?.kind, SavedPlaceKind.home);
    expect(controller.state.destination, isNull, reason: 'aucun trajet lancé');
    expect(find.textContaining('Domicile enregistré'), findsOneWidget);
    // La phrase de découverte a laissé la place aux raccourcis.
    expect(find.textContaining('Cherchez une adresse'), findsNothing);

    // Toucher « Domicile » lance maintenant la recherche de place, sans
    // attendre que le message de confirmation disparaisse.
    await tester.tap(find.byKey(const Key('saved-place-home')));
    await tester.pumpAndSettle();
    expect(controller.state.destination, _destination);
    expect(find.text('Y aller'), findsOneWidget);

    await _dispose(tester, controller);
  });

  testWidgets(
    'clavier qui se ferme : le message se pose au-dessus de la fiche',
    (tester) async {
      final controller = await _readyController(selectDestination: false);
      await _pump(
        tester,
        controller: controller,
        store: _MemoryStore(),
        location: _FixedLocation(),
        savedPlacesStore: InMemorySavedPlacesStore(),
      );
      await tester.pump();
      addTearDown(tester.view.resetViewInsets);
      void keyboard(double height) => tester.view.viewInsets = FakeViewPadding(
        bottom: height * tester.view.devicePixelRatio,
      );

      await tester.tap(find.byKey(const Key('saved-place-home')));
      keyboard(336);
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'rue ober');
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump();
      await tester.tap(find.text('12 Rue Oberkampf 75011 Paris'));
      for (final height in const [336.0, 200.0, 60.0, 0.0]) {
        keyboard(height);
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.textContaining('Domicile enregistré')).bottom,
        lessThan(tester.getRect(find.byType(ParkMapPanelSurface)).top),
      );
      await _dispose(tester, controller);
    },
  );

  testWidgets('un lieu récent referme le clavier et donne son nom au champ', (
    tester,
  ) async {
    final controller = await _readyController(selectDestination: false);
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      savedPlacesStore: InMemorySavedPlacesStore(
        SavedPlaces.empty.recordRecent(
          SavedPlace.fromAddress(
            displayName: '12 Rue Oberkampf 75011 Paris',
            position: _destination,
          ),
          at: DateTime.now(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(find.text('12 Rue Oberkampf'));
    await tester.pumpAndSettle();
    expect(controller.state.destination, _destination);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      startsWith('12 Rue Oberkampf'),
    );
    await _dispose(tester, controller);
  });

  testWidgets('la flèche d’un lieu enregistré lance le guidage d’un seul '
      'toucher', (tester) async {
    final controller = await _readyController(selectDestination: false);
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      savedPlacesStore: InMemorySavedPlacesStore(
        SavedPlaces.empty.withHome(
          SavedPlace.fromAddress(
            displayName: '12 Rue Oberkampf 75011 Paris',
            position: _destination,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Partir vers le domicile'));
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(controller.state.phase, ParkingMapPhase.guiding);
    expect(find.byTooltip('Arrêter le guidage'), findsOneWidget);

    await tester.tap(find.byTooltip('Arrêter le guidage'));
    await tester.pump();
    await _dispose(tester, controller);
  });

  for (final (isPublic, target) in [
    (true, _garagePosition),
    (false, _destination),
  ]) {
    testWidgets('aucune rue connue : le départ mène '
        '${isPublic ? 'au parking ouvert à tous' : 'à l’adresse, pas à une '
                  'barrière'}', (tester) async {
      final controller = await _readyController(
        selectDestination: false,
        fetchSpots: (_) async => const [],
        fetchInsights: (_) async => CityInsights(
          garages: [
            ParkingGarage(
              id: 'g1',
              name: 'Parking Bastille',
              position: _garagePosition,
              isPublic: isPublic,
              source: GarageSource.openStreetMap,
            ),
          ],
        ),
      );
      await _pump(
        tester,
        controller: controller,
        store: _MemoryStore(),
        location: _FixedLocation(),
        savedPlacesStore: InMemorySavedPlacesStore(
          SavedPlaces.empty.withHome(
            SavedPlace.fromAddress(
              displayName: '12 Rue Oberkampf 75011 Paris',
              position: _destination,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Partir vers le domicile'));
      for (var frame = 0; frame < 8; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(controller.state.phase, ParkingMapPhase.guiding);
      expect(controller.state.directTarget, target);

      await tester.tap(find.byTooltip('Arrêter le guidage'));
      await tester.pump();
      await _dispose(tester, controller);
    });
  }

  testWidgets('sources en panne : le départ mène quand même à l’adresse', (
    tester,
  ) async {
    const casablanca = LatLng(33.5903, -7.5912);
    final controller = await _readyController(
      selectDestination: false,
      fetchSegments: (_) async => throw StateError('panne'),
      fetchSpots: (_) async => throw StateError('panne'),
      fetchInsights: (_) async =>
          const CityInsights(unavailableSources: {CityDataSource.osmGarages}),
    );
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      savedPlacesStore: InMemorySavedPlacesStore(
        SavedPlaces.empty.withHome(
          SavedPlace.fromAddress(
            displayName: 'Casa Voyageurs, Casablanca, Maroc',
            position: casablanca,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Partir vers le domicile'));
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(controller.state.phase, ParkingMapPhase.guiding);
    expect(controller.state.directTarget, casablanca);

    await tester.tap(find.byTooltip('Arrêter le guidage'));
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Rien de connu : l'onglet n'annonce pas « 0 parking ».
    expect(find.text('Règles de rue non chargées'), findsOneWidget);
    expect(
      tester.widget<ParkLensBar>(find.byType(ParkLensBar)).garageCount,
      isNull,
    );
    await _dispose(tester, controller);
  });

  testWidgets('« Y aller » touché pendant le chargement : on part dès que '
      'les rues sont là', (tester) async {
    final spots = Completer<List<ParkingSpot>>();
    final controller = await _readyController(
      selectDestination: false,
      fetchSpots: (_) => spots.future,
    );
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
    );
    await tester.pumpAndSettle();
    unawaited(
      controller.selectDestination(
        GeocodingResult(
          displayName: '12 Rue Oberkampf, Paris',
          location: _destination,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Y aller'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Départ imminent…'), findsOneWidget);
    expect(controller.state.phase, isNot(ParkingMapPhase.guiding));

    spots.complete([
      ParkingSpot(
        regime: ParkingRegime.payant,
        points: const [_destination, LatLng(48.8566, 2.3530)],
        streetName: 'RUE DE TEST',
        capacity: 12,
      ),
    ]);
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(controller.state.phase, ParkingMapPhase.guiding);
    expect(controller.state.directTarget, isNull, reason: 'le tour de rues');

    await tester.tap(find.byTooltip('Arrêter le guidage'));
    await tester.pump();
    await _dispose(tester, controller);
  });

  testWidgets('départ demandé trop vite : on peut y renoncer', (tester) async {
    final controller = await _readyController(
      selectDestination: false,
      fetchSpots: (_) => Completer<List<ParkingSpot>>().future,
    );
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      savedPlacesStore: InMemorySavedPlacesStore(
        SavedPlaces.empty.withHome(
          SavedPlace.fromAddress(
            displayName: '12 Rue Oberkampf 75011 Paris',
            position: _destination,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Partir vers le domicile'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Départ imminent…'), findsOneWidget);
    await tester.tap(find.byTooltip('Ne pas partir tout de suite'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Départ imminent…'), findsNothing);
    expect(controller.state.phase, isNot(ParkingMapPhase.guiding));
    expect(controller.state.destination, _destination);
    await _dispose(tester, controller);
  });

  testWidgets('clavier ouvert : les résultats prennent la place de la fiche', (
    tester,
  ) async {
    final controller = await _readyController(selectDestination: false);
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      savedPlacesStore: InMemorySavedPlacesStore(),
    );
    await tester.pump();
    final sheet = find.text('Où voulez-vous vous garer\u00A0?');
    expect(sheet, findsOneWidget);
    expect(find.byTooltip('Réglages'), findsOneWidget);

    // Champ vide : une liste sous le champ, et rien d'autre.
    addTearDown(tester.view.resetViewInsets);
    await tester.tap(find.byType(TextField));
    tester.view.viewInsets = FakeViewPadding(
      bottom: 336 * tester.view.devicePixelRatio,
    );
    await tester.pump();
    expect(sheet, findsNothing);
    expect(find.text('Autour de moi').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Réglages'), findsNothing);

    await tester.enterText(find.byType(TextField), 'rue ober');
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump();
    expect(find.text('12 Rue Oberkampf 75011 Paris'), findsOneWidget);
    expect(sheet, findsNothing);

    tester.view.resetViewInsets();
    await tester.pump();
    expect(sheet, findsOneWidget);

    await _dispose(tester, controller);
  });

  group('recherche, clavier ouvert', () {
    const republique = LatLng(48.8674, 2.3636);
    const lille = LatLng(50.6292, 3.0573);

    Future<ParkingMapController> open(
      WidgetTester tester, {
      InMemorySavedPlacesStore? store,
      bool selectDestination = false,
    }) async {
      final controller = await _readyController(
        selectDestination: selectDestination,
      );
      await _pump(
        tester,
        controller: controller,
        store: _MemoryStore(),
        location: _FixedLocation(),
        savedPlacesStore:
            store ??
            InMemorySavedPlacesStore(
              SavedPlaces.empty
                  .withHome(
                    SavedPlace.fromAddress(
                      displayName: 'Grand-Place, 59000 Lille',
                      position: lille,
                    ),
                  )
                  .recordRecent(
                    SavedPlace.fromAddress(
                      displayName: 'Place de la République, 75011 Paris',
                      position: republique,
                    ),
                    at: DateTime.now(),
                  ),
            ),
      );
      await tester.pumpAndSettle();
      addTearDown(tester.view.resetViewInsets);
      await tester.tap(find.byType(TextField));
      tester.view.viewInsets = FakeViewPadding(
        bottom: 336 * tester.view.devicePixelRatio,
      );
      await tester.pump();
      return controller;
    }

    testWidgets('tout ce qui est enregistré se lit sous le champ', (
      tester,
    ) async {
      final controller = await open(tester);
      final field = tester.getRect(find.byType(TextField)).bottom;
      final keyboard =
          tester.view.physicalSize.height / tester.view.devicePixelRatio - 336;
      for (final name in [
        'Autour de moi',
        'Domicile',
        'Place de la République',
      ]) {
        final row = tester.getRect(find.text(name).hitTestable());
        expect(row.top, greaterThan(field), reason: name);
        expect(row.bottom, lessThan(keyboard), reason: name);
      }

      await tester.tap(find.byTooltip('Fermer la recherche'));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.text('Où voulez-vous vous garer\u00A0?'), findsOneWidget);
      expect(find.byTooltip('Fermer la recherche'), findsNothing);
      await _dispose(tester, controller);
    });

    testWidgets('trois lettres suffisent, sans attendre le réseau', (
      tester,
    ) async {
      final controller = await open(tester);
      await tester.enterText(find.byType(TextField), 'rép');
      await tester.pump();
      expect(find.text('Place de la République'), findsOneWidget);
      expect(find.text('Domicile'), findsNothing);
      expect(find.text('Autour de moi'), findsNothing);

      // La flèche part tout de suite.
      await tester.tap(
        find.byTooltip('Partir vers Place de la République').hitTestable(),
      );
      tester.view.resetViewInsets();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.state.destination, republique);
      expect(controller.state.phase, ParkingMapPhase.guiding);
      await _dispose(tester, controller);
    });

    testWidgets('un lieu trouvé deux fois ne se montre qu’une fois', (
      tester,
    ) async {
      final controller = await open(
        tester,
        store: InMemorySavedPlacesStore(
          SavedPlaces.empty.recordRecent(
            SavedPlace.fromAddress(
              displayName: '12 Rue Oberkampf 75011 Paris',
              position: _destination,
            ),
            at: DateTime.now(),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'rue ober');
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump();
      expect(controller.state.suggestions, hasLength(1));
      expect(find.text('12 Rue Oberkampf'), findsOneWidget);
      expect(find.text('12 Rue Oberkampf 75011 Paris'), findsNothing);
      await _dispose(tester, controller);
    });

    testWidgets('destination choisie : son nom s’efface à la première lettre', (
      tester,
    ) async {
      final controller = await open(tester, selectDestination: true);
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, isNotEmpty);
      expect(field.controller!.selection.start, 0);
      expect(field.controller!.selection.end, field.controller!.text.length);
      // On repart de ses lieux, pas d'une recherche de son nom.
      expect(find.text('Autour de moi').hitTestable(), findsOneWidget);
      expect(controller.state.destination, isNotNull);
      await _dispose(tester, controller);
    });

    testWidgets('« Là où je suis » devient le domicile', (tester) async {
      final store = InMemorySavedPlacesStore();
      final controller = await open(tester, store: store);
      await tester.tap(find.byTooltip('Fermer la recherche'));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('saved-place-home')));
      tester.view.viewInsets = FakeViewPadding(
        bottom: 336 * tester.view.devicePixelRatio,
      );
      await tester.pump();
      expect(find.textContaining('puis touchez-la'), findsOneWidget);
      expect(find.byTooltip('Partir vers Domicile'), findsNothing);

      await tester.tap(find.text('Là où je suis'));
      await tester.pump();
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(store.places.home, isNotNull);
      expect(store.places.recents, isEmpty);
      expect(controller.state.destination, isNull);
      expect(find.textContaining('Domicile enregistré'), findsOneWidget);
      await _dispose(tester, controller);
    });
  });

  testWidgets('champ quitté avant la réponse : rien d’affirmé, et la question '
      'est reposée au retour', (tester) async {
    final controller = await _readyController(selectDestination: false);
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      savedPlacesStore: InMemorySavedPlacesStore(),
    );
    await tester.pump();
    final answer = find.text('12 Rue Oberkampf 75011 Paris');
    final nothing = find.textContaining('Aucun lieu trouvé');

    await tester.enterText(find.byType(TextField), 'rue ober');
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tapAt(const Offset(180, 330));
    // Le temps qu'un double toucher ne soit plus possible.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(answer, findsNothing);
    expect(nothing, findsNothing);
    expect(find.text('rue ober'), findsOneWidget);

    await tester.tap(find.byType(TextField));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump();
    expect(answer, findsOneWidget);

    await _dispose(tester, controller);
  });

  testWidgets('une destination choisie devient un récent ; l’étoile en fait '
      'un favori', (tester) async {
    final controller = await _readyController(selectDestination: false);
    final places = InMemorySavedPlacesStore();
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      savedPlacesStore: places,
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'rue ober');
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump();
    await tester.tap(find.text('12 Rue Oberkampf 75011 Paris'));
    await tester.pumpAndSettle();

    expect(controller.state.destination, _destination);
    expect(places.places.recents.single.position, _destination);

    await tester.tap(find.byTooltip('Ajouter aux favoris'));
    await tester.pumpAndSettle();
    expect(places.places.favorites.single.position, _destination);
    expect(
      places.places.recents,
      isEmpty,
      reason: 'un favori n’est plus un récent',
    );
    expect(find.byTooltip('Retirer des favoris'), findsOneWidget);

    await tester.tap(find.byTooltip('Retirer des favoris'));
    await tester.pumpAndSettle();
    expect(places.places.favorites, isEmpty);

    await _dispose(tester, controller);
  });

  testWidgets('les lieux enregistrés sont repris au démarrage', (tester) async {
    final controller = await _readyController(selectDestination: false);
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      savedPlacesStore: InMemorySavedPlacesStore(
        SavedPlaces.empty.withHome(
          SavedPlace.fromAddress(
            displayName: '12 Rue Oberkampf 75011 Paris',
            position: _destination,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Domicile'), findsOneWidget);
    expect(find.textContaining('12 Rue Oberkampf'), findsOneWidget);
    expect(find.textContaining('Cherchez une adresse'), findsNothing);

    await _dispose(tester, controller);
  });

  testWidgets('service communautaire injoignable : aucun partage proposé', (
    tester,
  ) async {
    var reports = 0;
    final controller = await _readyController(
      onReport: () => ++reports,
      fetchEvents: (_) async => throw StateError('service non déployé'),
    );
    final store = _MemoryStore();
    await _pump(
      tester,
      controller: controller,
      store: store,
      location: _FixedLocation(),
    );
    expect(controller.state.communityStatus, isNot(DataLayerStatus.fresh));

    await tester.tap(find.text('Y aller'));
    await _settleAsync(tester);
    await tester.tap(find.text('Place trouvée'));
    await _settleAsync(tester);

    // Pas de promesse d'envoi à un service qui ne répond pas : la place est
    // mémorisée sur l'appareil, sans dialogue.
    expect(find.text('Mémoriser votre stationnement'), findsNothing);
    expect(find.text('Partager la zone'), findsNothing);
    expect(store.session, isNotNull);
    expect(store.session!.sharedWithCommunity, isFalse);
    expect(reports, 0);
    expect(find.text('Stationnement enregistré'), findsOneWidget);

    await _dispose(tester, controller);
  });

  testWidgets('« Effacer mes données locales » vide tout, après confirmation', (
    tester,
  ) async {
    final controller = await _readyController(selectDestination: false);
    final store = _MemoryStore(
      ParkedSession(
        position: _destination,
        parkedAt: DateTime.now().subtract(const Duration(hours: 1)),
        sharedWithCommunity: true,
      ),
    );
    final timerStore = InMemoryParkingTimerStore(
      ParkingTimer(
        endsAt: DateTime.now().add(const Duration(hours: 1)),
        note: 'Niveau -2',
      ),
    );
    final settingsStore = InMemoryAppSettingsStore(
      const AppSettings(
        vehicle: VehicleProfile.motorbike,
        onboardingSeen: true,
      ),
    );
    final places = InMemorySavedPlacesStore(
      SavedPlaces.empty.withHome(
        SavedPlace.fromAddress(
          displayName: '12 Rue Oberkampf 75011 Paris',
          position: _destination,
        ),
      ),
    );
    final reminders = _RecordingReminders();
    var reports = 0;
    final reporting = ParkingMapController(
      searchAddresses: (_) async => const [],
      fetchSegments: (_) async => const [],
      fetchSpots: (_) async => const [],
      fetchEvents: (_) async => const [],
      fetchRoute: (_, {course}) async => null,
      reportEvent: (_, _) async {
        reports++;
        return true;
      },
      communityPollInterval: Duration.zero,
    );
    controller.dispose();
    await _pump(
      tester,
      controller: reporting,
      store: store,
      location: _FixedLocation(),
      timerStore: timerStore,
      reminders: reminders,
      settingsStore: settingsStore,
      savedPlacesStore: places,
    );
    await tester.pump();
    expect(find.text('Stationnement enregistré'), findsOneWidget);
    expect(reporting.profile.vehicleKind, VehicleKind.motorcycle);

    await tester.tap(find.byTooltip('Réglages'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Effacer mes données locales'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Effacer mes données locales'));
    await tester.pumpAndSettle();

    // Rien n'est effacé sans confirmation.
    expect(find.text('Effacer mes données locales\u00A0?'), findsOneWidget);
    expect(store.session, isNotNull);
    await tester.tap(find.text('Effacer'));
    await _settleAsync(tester);
    await tester.pumpAndSettle();

    expect(store.session, isNull);
    expect(timerStore.timer.isEmpty, isTrue);
    expect(settingsStore.settings, const AppSettings());
    expect(places.places.isEmpty, isTrue);
    expect(reminders.cancels, greaterThan(0));
    expect(reporting.state.parkedPosition, isNull);
    expect(reporting.profile.vehicleKind, VehicleKind.car);
    // Effacer n'est pas « libérer » : aucun signal n'est envoyé.
    expect(reports, 0);
    expect(find.text('Données locales effacées.'), findsOneWidget);
    expect(find.textContaining('Cherchez une adresse'), findsOneWidget);

    await _dispose(tester, reporting);
  });

  testWidgets('la bienvenue s’affiche une seule fois, au premier lancement', (
    tester,
  ) async {
    final controller = await _readyController(selectDestination: false);
    final settingsStore = InMemoryAppSettingsStore();
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
      settingsStore: settingsStore,
    );
    await tester.pumpAndSettle();

    expect(find.text('Bienvenue dans ParkRadar'), findsOneWidget);
    expect(find.text('Le panneau a le dernier mot'), findsOneWidget);
    expect(settingsStore.settings.onboardingSeen, isFalse);

    await tester.ensureVisible(find.text('Commencer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Commencer'));
    await tester.pumpAndSettle();

    expect(find.text('Bienvenue dans ParkRadar'), findsNothing);
    expect(settingsStore.settings.onboardingSeen, isTrue);
    // L'accueil normal est là, prêt à servir.
    expect(find.text('Où voulez-vous vous garer\u00A0?'), findsOneWidget);

    await _dispose(tester, controller);
  });

  testWidgets('bienvenue déjà vue : rien ne s’interpose au lancement', (
    tester,
  ) async {
    final controller = await _readyController(selectDestination: false);
    await _pump(
      tester,
      controller: controller,
      store: _MemoryStore(),
      location: _FixedLocation(),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bienvenue dans ParkRadar'), findsNothing);

    await _dispose(tester, controller);
  });

  testWidgets('garé loin de la destination : le dernier bout à pied est '
      'proposé', (tester) async {
    final controller = await _readyController();
    final store = _MemoryStore(
      ParkedSession(
        // ~330 m au nord de la destination.
        position: LatLng(_destination.latitude + 0.003, _destination.longitude),
        parkedAt: DateTime.now().subtract(const Duration(minutes: 2)),
      ),
    );
    await _pump(
      tester,
      controller: controller,
      store: store,
      location: _FixedLocation(),
    );
    await tester.pumpAndSettle();

    expect(find.text('Stationnement enregistré'), findsOneWidget);
    expect(find.text('Destination à\u00a0330\u00a0m'), findsOneWidget);

    await _dispose(tester, controller);
  });
}
