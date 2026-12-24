import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/geocoding_result.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/saved_place.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/compass.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/launch_requests.dart';
import 'package:parking_app/services/parked_curb.dart';
import 'package:parking_app/services/parking_reminder_service.dart';
import 'package:parking_app/services/parking_session_store.dart';
import 'package:parking_app/services/parking_timer_store.dart';
import 'package:parking_app/services/routing_service.dart';
import 'package:parking_app/services/saved_places_store.dart';
import 'package:parking_app/services/trip_store.dart';
import 'package:parking_app/widgets/park_walk_panel.dart';
import 'package:parking_app/widgets/widgets.dart';

import 'support/phone.dart';
import 'support/speech.dart';
import 'support/world.dart';

/// Ce qui se demande d'un seul geste : « Je suis garé », l'icône de l'app,
/// Siri, et le trajet que la fermeture de l'app a interrompu.
const _here = LatLng(48.8606, 2.3376);
const _home = LatLng(48.8720, 2.3560);
const _distance = Distance(roundResult: false);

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

class _Trips implements TripStore {
  _Trips(this.trip);

  OngoingTrip? trip;

  @override
  Future<void> clear() async => trip = null;
  @override
  Future<OngoingTrip?> load() async => trip;
  @override
  Future<void> save(OngoingTrip trip) async => this.trip = trip;
}

class _Requests implements LaunchRequests {
  _Requests(this.first);

  final LaunchRequest? first;
  final offered = <List<LaunchRequest>>[];

  @override
  Stream<LaunchRequest> get asked =>
      first == null ? const Stream.empty() : Stream.value(first!);
  @override
  Future<void> offer(List<LaunchRequest> shortcuts) async =>
      offered.add(shortcuts);
}

void main() {
  late ParkingMapController map;
  late _Session session;
  late _Trips trips;
  late _Requests requests;
  late InMemoryParkingTimerStore timers;

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    // L'annulation du suivi d'avant se termine hors du temps simulé.
    await tester.runAsync(() async {});
    for (var step = 0; step < 4; step++) {
      await tester.pump(const Duration(milliseconds: 700));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    LaunchRequest? request,
    LatLng? parked,
    ParkingTimer timer = ParkingTimer.empty,
    OngoingTrip? trip,
    bool hasHome = false,
    List<SavedPlace> recents = const [],
    Future<CityInsights>? insights,
    List<ParkingSpot> spots = const [],
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    map = controller(
      streets: (_) async => [],
      spots: (_) async => spots,
      insights: insights == null ? null : (_) => insights,
      route: (waypoints, {course}) async => DrivingRoute(
        points: waypoints,
        distanceMeters: 2000,
        durationSeconds: 400,
        steps: const [],
      ),
    );
    session = _Session(
      parked == null
          ? null
          : ParkedSession(
              position: parked,
              parkedAt: now.subtract(const Duration(minutes: 40)),
            ),
    );
    trips = _Trips(trip);
    requests = _Requests(request);
    timers = InMemoryParkingTimerStore(timer);
    await tester.pumpWidget(
      MaterialApp(
        theme: ParkRadarTheme.light,
        home: MapScreen(
          controller: map,
          clock: () => now,
          locationService: WalkingPhone(_here),
          compass: const NoCompass(),
          parkingSessionStore: session,
          tripStore: trips,
          launchRequests: requests,
          speechEngine: RecordingSpeech(),
          timerStore: timers,
          reminderScheduler: const NoopParkingReminderScheduler(),
          settingsStore: InMemoryAppSettingsStore(
            const AppSettings(onboardingSeen: true),
          ),
          savedPlacesStore: InMemorySavedPlacesStore(
            hasHome
                ? SavedPlaces(
                    home: SavedPlace.fromAddress(
                      displayName: '3 Rue des Petites Écuries, Paris',
                      position: _home,
                      kind: SavedPlaceKind.home,
                    ),
                  )
                : SavedPlaces(recents: recents),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder button) async {
    await tester.tap(button);
    await settle(tester);
  }

  final trip = OngoingTrip(
    target: _home,
    name: 'Parking Bonne Nouvelle',
    isTour: false,
    startedAt: now,
  );

  group('« Je suis garé »', () {
    testWidgets('un geste depuis l’accueil, et la voiture est notée', (
      tester,
    ) async {
      await open(tester);
      expect(requests.offered.last, [LaunchRequest.park, LaunchRequest.around]);
      await tap(tester, find.text('Je suis garé'));
      expect(session.parked!.position, _here);
      expect(find.text('Stationnement enregistré'), findsOneWidget);
      expect(find.byType(ParkDestinationPin), findsNothing);
      expect(requests.offered.last, [LaunchRequest.car, LaunchRequest.around]);

      await tap(tester, find.text('Je libère ma place'));
      expect(session.parked, isNull);
      expect(find.text('Où voulez-vous vous garer\u00A0?'), findsOneWidget);
      expect(map.state.destination, isNull);
    });

    testWidgets('un appui long sur la carte la met au bon endroit', (
      tester,
    ) async {
      await open(
        tester,
        parked: _distance.offset(_here, 60, 90),
        timer: const ParkingTimer(note: 'Devant la boulangerie'),
      );
      final since = session.parked!.parkedAt;
      final place = _distance.offset(_here, 30, 0);
      await map.selectDestination(
        GeocodingResult(
          displayName: 'Point sur la carte',
          location: place,
          kind: GeocodingKind.mapPoint,
        ),
      );
      await settle(tester);
      // On est à 30 m de ce point : c'est « ici ».
      await tap(tester, find.textContaining('garé ici'));
      expect(session.parked!.position, _here);
      expect(session.parked!.parkedAt, since, reason: 'la même voiture');
      expect(map.state.parkedAt, since);
      expect(timers.timer.note, 'Devant la boulangerie');
      expect(find.text('Stationnement enregistré'), findsOneWidget);
    });

    testWidgets('corrigée d’une rue à l’autre : les règles de la bonne', (
      tester,
    ) async {
      const berlin = LatLng(52.5070, 13.4400);
      final other = _distance.offset(berlin, 80, 0);
      ParkingSpot curb(LatLng middle, String fee) => ParkingSpot(
        regime: ParkingRegime.payant,
        origin: StreetRulesOrigin.openStreetMap,
        points: [
          _distance.offset(middle, 50, 270),
          _distance.offset(middle, 50, 90),
        ],
        streetName: 'Simon-Dach-Straße',
        timeZoneId: 'Europe/Berlin',
        rules: CurbRules.fromTags((tag) => {'fee:conditional': fee}[tag]),
      );
      final before = ParkedCurb(
        curb(berlin, 'yes @ (Mo-Su 09:00-20:00); no @ (Mo-Su 20:00-09:00)'),
      );
      final after = curb(
        other,
        'yes @ (Mo-Su 07:00-22:00); no @ (Mo-Su 22:00-07:00)',
      );
      // Cette nuit, la première rue redevient payante à 9 h.
      final paidAgain = StreetChange.after(
        DateTime.utc(2026, 12, 22, 23),
        curb: before,
      )!.at;
      for (final (endsAt, isKept, reason) in [
        (paidAgain, false, '« payant dès 9\u00A0h » ne vaut plus'),
        (paidAgain.add(const Duration(hours: 2)), true, 'un ticket reste'),
      ]) {
        await open(
          tester,
          parked: berlin,
          timer: ParkingTimer(
            endsAt: endsAt,
            note: 'Devant la boulangerie',
            curb: before,
          ),
          spots: [after],
        );
        await map.selectDestination(
          GeocodingResult(
            displayName: 'Point sur la carte',
            location: other,
            kind: GeocodingKind.mapPoint,
          ),
        );
        await settle(tester);
        await tap(tester, find.text('Ma voiture est ici'));
        expect(session.parked!.position, other);
        expect(timers.timer.curb!.spot.rules!.toJson(), after.rules!.toJson());
        expect(timers.timer.note, 'Devant la boulangerie');
        expect(timers.timer.endsAt, isKept ? endsAt : isNull, reason: reason);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('corrigée près d’un parking, elle y reste ; plus loin, non', (
      tester,
    ) async {
      for (final (meters, name) in [(80.0, 'Indigo Rivoli'), (160.0, null)]) {
        await open(
          tester,
          parked: _distance.offset(_here, 900, 0),
          timer: const ParkingTimer(
            garage: ParkedGarage(name: 'Indigo Rivoli'),
          ),
        );
        await map.selectDestination(
          GeocodingResult(
            displayName: 'Point sur la carte',
            location: _distance.offset(_here, 900 + meters, 0),
            kind: GeocodingKind.mapPoint,
          ),
        );
        await settle(tester);
        await tap(tester, find.text('Ma voiture est ici'));
        expect(timers.timer.garage?.name, name, reason: 'à $meters\u00A0m');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('garé ailleurs sans l’avoir dit : une nouvelle place', (
      tester,
    ) async {
      await open(
        tester,
        parked: _distance.offset(_here, 2000, 90),
        timer: const ParkingTimer(note: 'Devant la boulangerie'),
      );
      final since = session.parked!.parkedAt;
      await map.selectDestination(
        GeocodingResult(
          displayName: 'Autour de moi',
          location: _here,
          kind: GeocodingKind.mapPoint,
        ),
      );
      await settle(tester);
      await tap(tester, find.text('Je suis garé ici'));
      expect(session.parked!.position, _here);
      expect(session.parked!.parkedAt.isAfter(since), isTrue);
      expect(timers.timer.note, isNull, reason: 'le repère d’avant');
    });

    testWidgets('le tarif de la rue rejoint la voiture dès qu’il est connu', (
      tester,
    ) async {
      final insights = Completer<CityInsights>();
      await open(tester, insights: insights.future);
      await tap(tester, find.text('Je suis garé'));
      expect(timers.timer.tariff, isNull);
      insights.complete(
        const CityInsights(
          tariff: StreetParkingTariff(zone: '1', hourlyCarWeekday: [6, 6, 12]),
        ),
      );
      await settle(tester);
      expect(timers.timer.tariff!.zone, '1');
      expect(find.textContaining('6\u00A0€/h'), findsOneWidget);
    });

    testWidgets('loin de soi, c’est le point montré qui compte', (
      tester,
    ) async {
      await open(tester);
      final place = _distance.offset(_here, 900, 0);
      await map.selectDestination(
        GeocodingResult(
          displayName: 'Point sur la carte',
          location: place,
          kind: GeocodingKind.mapPoint,
        ),
      );
      await settle(tester);
      await tap(tester, find.text('Ma voiture est ici'));
      expect(session.parked!.position, place);
    });

    testWidgets('une adresse cherchée n’est pas celle de la voiture', (
      tester,
    ) async {
      await open(tester);
      await map.selectDestination(at('Rue de Rivoli, Paris', _here));
      await settle(tester);
      expect(find.textContaining('garé ici'), findsNothing);
      expect(find.text('Ma voiture est ici'), findsNothing);
    });
  });

  group('icône et Siri', () {
    testWidgets('retrouver ma voiture', (tester) async {
      await open(
        tester,
        request: LaunchRequest.car,
        parked: _distance.offset(_here, 400, 0),
      );
      expect(find.byType(ParkWalkPanel), findsOneWidget);
    });

    testWidgets('sans voiture notée, on le dit et on le propose', (
      tester,
    ) async {
      await open(tester, request: LaunchRequest.car);
      expect(find.text('Aucune voiture notée pour le moment.'), findsOneWidget);
      await tap(tester, find.widgetWithText(SnackBarAction, 'Je suis garé'));
      expect(session.parked!.position, _here);
    });

    testWidgets('je suis garé', (tester) async {
      await open(tester, request: LaunchRequest.park);
      expect(session.parked!.position, _here);
    });

    testWidgets('rentrer : le guidage part tout seul', (tester) async {
      await open(tester, request: LaunchRequest.home, hasHome: true);
      expect(requests.offered.last, contains(LaunchRequest.home));
      expect(map.state.phase, ParkingMapPhase.guiding);
      expect(map.state.directTarget, _home);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('sans domicile connu, on demande son adresse', (tester) async {
      await open(tester, request: LaunchRequest.home);
      expect(find.text('Adresse de votre domicile'), findsWidgets);
    });

    testWidgets('autour de moi', (tester) async {
      await open(tester, request: LaunchRequest.around);
      expect(map.state.destination, _here);
    });
  });

  group('trajet interrompu', () {
    testWidgets('il se reprend d’un geste', (tester) async {
      await open(tester, trip: trip);
      expect(find.text('vers Parking Bonne Nouvelle'), findsOneWidget);
      await tap(tester, find.text('Reprendre le trajet'));
      expect(map.state.phase, ParkingMapPhase.guiding);
      expect(map.state.directTarget, _home);
      expect(trips.trip!.name, 'Parking Bonne Nouvelle');

      map.stopGuidance();
      await settle(tester);
      expect(trips.trip, isNull, reason: 'terminé');
      expect(find.text('Reprendre le trajet'), findsNothing);
    });

    testWidgets('sa destination n’est pas redite parmi les récentes', (
      tester,
    ) async {
      SavedPlace recent(String name, LatLng position) =>
          SavedPlace.fromAddress(displayName: name, position: position);
      await open(
        tester,
        trip: trip,
        recents: [
          recent('Parking Bonne Nouvelle', _home),
          recent('Gare de Lyon', _distance.offset(_home, 900, 90)),
        ],
      );
      expect(find.text('Gare de Lyon'), findsOneWidget);
      expect(find.text('Parking Bonne Nouvelle'), findsNothing);

      await tap(tester, find.byTooltip('Oublier ce trajet'));
      expect(find.text('Parking Bonne Nouvelle'), findsOneWidget);
    });

    testWidgets('ou s’oublie', (tester) async {
      await open(tester, trip: trip);
      await tap(tester, find.byTooltip('Oublier ce trajet'));
      expect(find.text('Reprendre le trajet'), findsNothing);
      expect(trips.trip, isNull);
    });

    testWidgets('garé ou déjà sur place, il n’y a rien à reprendre', (
      tester,
    ) async {
      await open(tester, trip: trip, parked: _here);
      expect(trips.trip, isNull);
      await tester.pumpWidget(const SizedBox());
      await open(
        tester,
        trip: OngoingTrip(
          target: _distance.offset(_here, 80, 0),
          name: 'Tout près',
          isTour: false,
          startedAt: now,
        ),
      );
      expect(find.text('Reprendre le trajet'), findsNothing);
    });
  });
}
