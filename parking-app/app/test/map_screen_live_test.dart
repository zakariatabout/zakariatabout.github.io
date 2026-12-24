import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/geocoding_result.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/saved_place.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/navigation/maneuver.dart';
import 'package:parking_app/navigation/parking_detector.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/compass.dart';
import 'package:parking_app/services/live_status.dart';
import 'package:parking_app/services/location_service.dart';
import 'package:parking_app/services/parking_reminder_service.dart';
import 'package:parking_app/services/parking_session_store.dart';
import 'package:parking_app/services/parking_timer_store.dart';
import 'package:parking_app/services/routing_service.dart';
import 'package:parking_app/services/saved_places_store.dart';

import 'support/speech.dart';
import 'support/world.dart';

/// Ce que montre l'écran verrouillé : la manœuvre qui vient, puis la fin du
/// ticket.
const _start = LatLng(48.8606, 2.3376);

LatLng _north(double meters, [double east = 0]) =>
    LatLng(_start.latitude + meters / 111195, _start.longitude + east / 73200);

class _LockScreen implements LiveStatus {
  TripStatus? trip;
  TicketStatus? ticket;

  @override
  void showTrip(TripStatus? status) => trip = status;

  @override
  void showTicket(TicketStatus? status) => ticket = status;
}

class _Phone implements LocationService {
  final gps = StreamController<LocationSample>.broadcast();

  @override
  Future<LocationResult> current() async =>
      LocationResult.success(sample(0, speed: 0));
  @override
  Future<bool> openSettings() async => true;
  @override
  Stream<LocationSample> watch() => gps.stream;

  LocationSample sample(double meters, {double speed = 10, double east = 0}) =>
      LocationSample(
        position: _north(meters, east),
        timestamp: DateTime.now(),
        accuracyMeters: 5,
        speedMetersPerSecond: speed,
        headingDegrees: east == 0 ? 360 : 90,
      );
}

class _Session implements ParkingSessionStore {
  _Session(this.parked);

  ParkedSession? parked;

  @override
  Future<void> clear() async => parked = null;
  @override
  Future<ParkedSession?> load() async => parked;
  @override
  Future<void> save(
    LatLng position,
    DateTime parkedAt, {
    bool sharedWithCommunity = false,
  }) async => parked = ParkedSession(position: position, parkedAt: parkedAt);
}

/// Avis dicté par le test : le vrai demande des minutes de trajet.
class _Detector extends ParkingDetector {
  _Detector() : super(DateTime(2026));

  ParkingGuess next = ParkingGuess.none;
  LocationSample? left;
  bool isOver = false;
  ParkingGuess _said = ParkingGuess.none;

  @override
  ParkingGuess get guess => _said;
  @override
  LocationSample? get car => left;
  @override
  ParkingGuess read(LocationSample sample, {required bool isOnRoute}) =>
      _said = next;
  @override
  bool isIdle(DateTime now, {bool hasArrived = false}) =>
      isOver || hasArrived || _said == ParkingGuess.certain;
  @override
  void dismiss() {
    _said = next = ParkingGuess.none;
    left = null;
  }
}

void main() {
  late ParkingMapController map;
  late _Phone phone;
  late _LockScreen screen;
  late _Detector detector;
  late InMemoryParkingTimerStore timers;
  late Future<DrivingRoute?> Function(List<LatLng>) fetchRoute;

  RouteStep step(String text, String maneuver, double from, double meters) =>
      RouteStep(
        instruction: text,
        maneuver: maneuver,
        location: _north(from),
        durationSeconds: meters / 10,
        distanceMeters: meters,
        streetName: text,
      );

  /// Tout droit vers le nord, un virage à gauche à 1 200 m, arrivée à 2 km.
  DrivingRoute route({double east = 0}) => DrivingRoute(
    points: [_north(0, east), _north(1200, east), _north(2000)],
    distanceMeters: 2000,
    durationSeconds: 200,
    steps: [
      step('Rue du Départ', 'depart', 0, 1200),
      step('Rue du Virage', 'turn:left', 1200, 800),
      step('Vous êtes arrivé', 'arrive', 2000, 0),
    ],
  );

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(() async {});
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  setUp(() => fetchRoute = (_) async => route());

  Future<void> open(
    WidgetTester tester, {
    bool isParked = false,
    bool isCity = false,
    ParkingTimer timer = ParkingTimer.empty,
    DateTime Function()? clock,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    map = controller(
      streets: (_) async => [
        if (isCity)
          StreetSegment(
            id: 7,
            name: 'RUE DE TEST',
            highwayType: 'residential',
            knownCapacity: 5,
            points: [_north(1900), _north(2000)],
          ),
      ],
      spots: (_) async => [
        if (isCity)
          ParkingSpot(
            regime: ParkingRegime.payant,
            points: [_north(1900), _north(2000)],
            streetName: 'RUE DE TEST',
            capacity: 12,
          ),
      ],
      route: (waypoints, {course}) => fetchRoute(waypoints),
      clock: DateTime.now,
    );
    phone = _Phone();
    screen = _LockScreen();
    detector = _Detector();
    timers = InMemoryParkingTimerStore(timer);
    await tester.pumpWidget(
      MaterialApp(
        theme: ParkRadarTheme.light,
        home: MapScreen(
          controller: map,
          clock: clock,
          locationService: phone,
          compass: const NoCompass(),
          parkingSessionStore: _Session(
            isParked
                ? ParkedSession(
                    position: _start,
                    parkedAt: (clock ?? DateTime.now)().subtract(
                      const Duration(minutes: 5),
                    ),
                  )
                : null,
          ),
          speechEngine: RecordingSpeech(),
          timerStore: timers,
          reminderScheduler: const NoopParkingReminderScheduler(),
          settingsStore: InMemoryAppSettingsStore(
            const AppSettings(onboardingSeen: true),
          ),
          savedPlacesStore: InMemorySavedPlacesStore(
            SavedPlaces.empty.withHome(
              SavedPlace.fromAddress(
                displayName: '12 Rue Oberkampf 75011 Paris',
                position: _north(2000),
              ),
            ),
          ),
          detectParking: (_) => detector,
          liveStatus: screen,
        ),
      ),
    );
    await settle(tester);
    addTearDown(map.dispose);
  }

  Future<void> close(WidgetTester tester) async {
    unawaited(phone.gps.close());
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  }

  Future<void> leave(WidgetTester tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Partir vers le domicile'));
    await settle(tester);
    expect(map.state.phase, ParkingMapPhase.guiding);
  }

  Future<void> driveTo(
    WidgetTester tester,
    double meters, {
    double speed = 10,
    double east = 0,
  }) async {
    phone.gps.add(phone.sample(meters, speed: speed, east: east));
    await settle(tester);
  }

  Future<void> hide(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  Future<void> show(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(tester);
  }

  testWidgets('la manœuvre suit la voiture, écran éteint compris', (
    tester,
  ) async {
    await leave(tester);
    await driveTo(tester, 100);
    expect(screen.trip!.headline, 'Rue du Virage');
    expect(screen.trip!.maneuver, ManeuverKind.left);
    expect(screen.trip!.distance, '1,1\u00A0km');
    expect(screen.trip!.eta, isNotNull);
    expect(screen.trip!.remaining, contains('1,9\u00A0km'));
    expect(screen.trip!.isDone, isFalse);

    await hide(tester);
    await driveTo(tester, 860);
    // De loin, elle ne change que tous les 50 m.
    expect(screen.trip!.distance, '350\u00A0m');
    await driveTo(tester, 1062);
    expect(screen.trip!.distance, '140\u00A0m');

    await show(tester);
    await tester.tap(find.byTooltip('Arrêter le guidage'));
    await settle(tester);
    expect(screen.trip, isNull);
    await close(tester);
  });

  testWidgets('au bout, elle dit qu’on est arrivé', (tester) async {
    await leave(tester);
    await driveTo(tester, 1400);
    await driveTo(tester, 1990, speed: 3);
    expect(screen.trip!.isDone, isTrue);
    expect(screen.trip!.maneuver, ManeuverKind.arrive);
    expect(screen.trip!.distance, isNull);
    await close(tester);
  });

  testWidgets('hors de l’itinéraire, plus de flèche périmée', (tester) async {
    await leave(tester);
    await driveTo(tester, 100);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 4100)),
    );
    final answer = Completer<DrivingRoute?>();
    fetchRoute = (_) => answer.future;
    var east = 0.0;
    while (screen.trip!.maneuver != null && east < 90) {
      east += 14;
      await driveTo(tester, 100, speed: 14, east: east);
    }
    expect(screen.trip!.headline, startsWith('Recalcul'));
    expect(screen.trip!.distance, isNull);

    answer.complete(route(east: east));
    await settle(tester);
    expect(screen.trip!.maneuver, ManeuverKind.left);
    await close(tester);
  });

  testWidgets('sans GPS, on le lit', (tester) async {
    await leave(tester);
    await driveTo(tester, 100);
    expect(screen.trip!.detail, isNull);
    for (var second = 0; second < 40; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(screen.trip!.detail, 'Signal GPS perdu');
    await close(tester);
  });

  testWidgets('l’app s’endort en chemin : aucune flèche ne reste', (
    tester,
  ) async {
    await leave(tester);
    await driveTo(tester, 100);
    await hide(tester);
    expect(screen.trip!.maneuver, ManeuverKind.left);
    detector.isOver = true;
    await tester.pump(const Duration(minutes: 1));
    await settle(tester);
    expect(screen.trip, isNull);

    // De retour, elle reprend.
    await show(tester);
    await driveTo(tester, 200);
    expect(screen.trip!.maneuver, ManeuverKind.left);
    await close(tester);
  });

  testWidgets('garé sans ouvrir l’app : c’est dit, puis ça s’efface', (
    tester,
  ) async {
    await leave(tester);
    await driveTo(tester, 300);
    detector
      ..next = ParkingGuess.likely
      ..left = phone.sample(500, speed: 0);
    await hide(tester);
    await driveTo(tester, 560, speed: 1.4);
    expect(screen.trip!.headline, 'Garé\u00A0?');
    expect(screen.trip!.isLast, isFalse, reason: 'elle peut repartir');

    detector.next = ParkingGuess.certain;
    await driveTo(tester, 700, speed: 1.4);
    expect(screen.trip!.headline, 'Voiture garée');
    expect(screen.trip!.isLast, isTrue);

    await show(tester);
    expect(map.state.parkedPosition, isNotNull);
    expect(screen.trip, isNull);
    await close(tester);
  });

  testWidgets('« Non, je continue » rend la flèche', (tester) async {
    await leave(tester);
    detector
      ..next = ParkingGuess.likely
      ..left = phone.sample(100, speed: 0);
    await driveTo(tester, 200, speed: 1.4);
    expect(screen.trip!.headline, 'Garé\u00A0?');
    await tester.tap(find.text('Non, je continue'));
    await settle(tester);
    expect(screen.trip!.maneuver, ManeuverKind.left);
    await close(tester);
  });

  testWidgets('un tour dit la rue où chercher, une démonstration rien', (
    tester,
  ) async {
    await open(tester, isCity: true);
    await tester.tap(find.byTooltip('Partir vers le domicile'));
    await settle(tester);
    await driveTo(tester, 100);
    expect(screen.trip!.detail, 'Étape 1/1 · Rue de Test');
    await tester.tap(find.byTooltip('Arrêter le guidage'));
    await settle(tester);

    await tester.tap(find.byTooltip('Voir une démo du guidage'));
    await settle(tester);
    expect(map.state.phase, ParkingMapPhase.guiding);
    expect(screen.trip, isNull);
    await close(tester);
  });

  group('la fin du ticket', () {
    // Un mardi à 16 h, à Paris : la rue est payante, le ticket a un sens.
    final end = now.add(const Duration(hours: 2));
    DateTime clock() => now;

    testWidgets('réglée, elle s’affiche ; la place libérée, elle s’en va', (
      tester,
    ) async {
      await open(tester, isParked: true, clock: clock);
      expect(screen.ticket, isNull);
      await tester.tap(find.text('Fin du ticket'));
      await settle(tester);
      await tester.tap(find.text('1\u00A0h').last);
      await settle(tester);
      expect(screen.ticket!.title, startsWith('Jusqu’à'));

      await tester.ensureVisible(find.text('Je libère ma place'));
      await tester.tap(find.text('Je libère ma place'));
      await settle(tester);
      expect(screen.ticket, isNull);

      // Libérée par erreur : elle revient.
      await tester.tap(find.text('Annuler'));
      await settle(tester);
      expect(screen.ticket, isNotNull);
      await close(tester);
    });

    testWidgets('garé ailleurs, celle d’avant s’en va', (tester) async {
      await open(
        tester,
        isParked: true,
        clock: clock,
        timer: ParkingTimer(endsAt: end, note: 'Rue d’avant'),
      );
      expect(screen.ticket, isNotNull);
      await map.selectDestination(
        GeocodingResult(
          displayName: 'Point sur la carte',
          location: _north(900),
          kind: GeocodingKind.mapPoint,
        ),
      );
      await settle(tester);
      await tester.tap(find.text('Ma voiture est ici'));
      await settle(tester);
      expect(map.state.parkedPosition, _north(900));
      expect(screen.ticket, isNull);
      await close(tester);
    });

    testWidgets('elle est redite à la réouverture, avec le repère', (
      tester,
    ) async {
      await open(
        tester,
        isParked: true,
        clock: clock,
        timer: ParkingTimer(endsAt: end, note: 'Niveau -2'),
      );
      expect(screen.ticket!.endsAt, end);
      expect(screen.ticket!.note, 'Niveau -2');
      await close(tester);
    });
  });
}
