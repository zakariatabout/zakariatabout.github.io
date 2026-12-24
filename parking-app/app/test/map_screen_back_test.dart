import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/geocoding_result.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/saved_place.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/compass.dart';
import 'package:parking_app/services/parking_reminder_service.dart';
import 'package:parking_app/services/parking_session_store.dart';
import 'package:parking_app/services/parking_timer_store.dart';
import 'package:parking_app/services/saved_places_store.dart';
import 'package:parking_app/widgets/park_destination_panel.dart';
import 'package:parking_app/widgets/park_trip_details.dart';
import 'package:parking_app/widgets/park_walk_panel.dart';

import 'support/phone.dart';
import 'support/routes.dart';
import 'support/session.dart';
import 'support/share.dart';
import 'support/speech.dart';
import 'support/world.dart' show controller;

/// « Retour » d'Android, ou du navigateur : il referme ce qui est ouvert, et ne
/// quitte l'app que de l'accueil.
void main() {
  late ParkingMapController map;
  late DrivingPhone phone;
  late List<String> exits;

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(() async {});
    for (var frame = 0; frame < 6; frame++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> open(WidgetTester tester, {LatLng? parked}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    exits = [];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') exits.add(call.method);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    map = controller(
      streets: (_) async => const [],
      spots: (_) async => [
        ParkingSpot(
          regime: ParkingRegime.payant,
          points: [at(3800, 60), at(3900, 60)],
          streetName: 'RUE DE RIVOLI',
          capacity: 6,
        ),
      ],
      route: (waypoints, {course}) async => routeBy([
        waypoints.first,
        at(1000, 0),
        at(2000, 0),
        ...waypoints.skip(1),
      ]),
      clock: DateTime.now,
    );
    addTearDown(map.dispose);
    phone = DrivingPhone();
    await tester.pumpWidget(
      MaterialApp(
        theme: ParkRadarTheme.light,
        home: MapScreen(
          controller: map,
          locationService: phone,
          compass: const NoCompass(),
          parkingSessionStore: InMemoryParkingSessionStore(
            parked == null
                ? null
                : ParkedSession(
                    position: parked,
                    parkedAt: DateTime.now().subtract(const Duration(hours: 1)),
                  ),
          ),
          shareSheet: RecordingShareSheet(),
          speechEngine: RecordingSpeech(),
          timerStore: InMemoryParkingTimerStore(),
          reminderScheduler: const NoopParkingReminderScheduler(),
          settingsStore: InMemoryAppSettingsStore(
            const AppSettings(onboardingSeen: true),
          ),
          savedPlacesStore: InMemorySavedPlacesStore(
            SavedPlaces(
              recents: [
                SavedPlace.fromAddress(
                  displayName: 'Parking Rivoli, Paris',
                  position: at(4000, 0),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    unawaited(phone.gps.close());
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  }

  Future<void> choose(WidgetTester tester) async {
    unawaited(
      map.selectDestination(
        GeocodingResult(displayName: 'Louvre, Paris', location: at(4000, 0)),
      ),
    );
    await settle(tester);
  }

  bool isTyping(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;

  testWidgets('à l’accueil, on quitte l’app', (tester) async {
    await open(tester);
    await back(tester);
    expect(exits, hasLength(1));
    await close(tester);
  });

  testWidgets('la recherche se referme, la question commencée aussi', (
    tester,
  ) async {
    await open(tester);
    final field = find.byType(TextField);
    await tester.tap(field);
    await settle(tester);
    expect(isTyping(tester), isTrue);
    await back(tester);
    expect(isTyping(tester), isFalse);
    expect(exits, isEmpty);

    // L'adresse du domicile, commencée puis abandonnée.
    await tester.tap(find.text('Domicile'));
    await settle(tester);
    await tester.enterText(field, 'rue');
    await settle(tester);
    await back(tester);
    expect(find.text('rue'), findsOneWidget);
    await back(tester);
    final box = tester.widget<TextField>(field);
    expect(box.controller!.text, '');
    expect(box.decoration!.hintText, 'Où allez-vous\u00A0?');
    expect(exits, isEmpty);
    await back(tester);
    expect(exits, hasLength(1));
    await close(tester);
  });

  testWidgets('la recherche, la carte des places, puis la destination', (
    tester,
  ) async {
    await open(tester);
    await choose(tester);
    expect(find.byType(ParkDestinationPanel), findsOneWidget);
    map.toggleLegalLayer();
    await settle(tester);
    expect(find.byKey(const Key('spots-panel')), findsOneWidget);
    await tester.tap(find.byType(TextField));
    await settle(tester);
    expect(isTyping(tester), isTrue);

    await back(tester);
    expect(isTyping(tester), isFalse);
    expect(find.byKey(const Key('spots-panel')), findsOneWidget);

    await back(tester);
    expect(find.byKey(const Key('spots-panel')), findsNothing);
    expect(find.byType(ParkDestinationPanel), findsOneWidget);

    await back(tester);
    expect(map.state.destination, isNull);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    expect(exits, isEmpty);

    await back(tester);
    expect(exits, hasLength(1));
    await close(tester);
  });

  testWidgets('en route, il ne coupe pas le guidage d’un seul geste', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byTooltip('Partir vers Parking Rivoli'));
    await settle(tester);
    expect(map.state.phase, ParkingMapPhase.guiding);
    phone.gps.add(phone.sample(60));
    await settle(tester);

    bool isTripOpen() =>
        find.byType(ParkTripDetails).evaluate().isNotEmpty &&
        tester.widget<ParkTripDetails>(find.byType(ParkTripDetails)).isOpen;
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
    await settle(tester);
    expect(isTripOpen(), isTrue);
    await back(tester);
    expect(isTripOpen(), isFalse);

    await tester.tap(find.byTooltip('Voir tout l’itinéraire'));
    await settle(tester);
    expect(find.byTooltip('Recentrer sur ma position'), findsOneWidget);
    await back(tester);
    expect(find.byTooltip('Voir tout l’itinéraire'), findsOneWidget);
    expect(map.state.phase, ParkingMapPhase.guiding);

    await back(tester);
    expect(find.text('Encore une fois pour arrêter le trajet.'), findsOne);
    expect(map.state.phase, ParkingMapPhase.guiding);
    await back(tester);
    expect(map.state.phase, isNot(ParkingMapPhase.guiding));
    expect(find.textContaining('Encore une fois'), findsNothing);
    expect(exits, isEmpty);
    await close(tester);
  });

  testWidgets('à pied, la fiche de la voiture revient ; là, on quitte', (
    tester,
  ) async {
    await open(tester, parked: at(300, 0));
    await tester.tap(find.text('Retrouver ma voiture'));
    await settle(tester);
    expect(find.byType(ParkWalkPanel), findsOneWidget);
    await back(tester);
    expect(find.byType(ParkWalkPanel), findsNothing);
    expect(find.text('Retrouver ma voiture'), findsOneWidget);
    expect(exits, isEmpty);
    await back(tester);
    expect(exits, hasLength(1));
    await close(tester);
  });

  testWidgets('chercher efface le message de tout à l’heure', (tester) async {
    await open(tester, parked: at(300, 0));
    await tester.tap(find.text('Je libère ma place'));
    await settle(tester);
    expect(find.text('Place libérée.'), findsOneWidget);
    await tester.tap(find.byType(TextField));
    await settle(tester);
    expect(find.text('Place libérée.'), findsNothing);
    await close(tester);
  });
}
