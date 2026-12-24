import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/geocoding_result.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/saved_place.dart';
import 'package:parking_app/models/shared_place.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/compass.dart';
import 'package:parking_app/services/parking_reminder_service.dart';
import 'package:parking_app/services/parking_timer_store.dart';
import 'package:parking_app/services/saved_places_store.dart';
import 'package:parking_app/widgets/park_nav_bottom_bar.dart';
import 'package:parking_app/widgets/park_responsive_map_panel.dart';
import 'package:parking_app/widgets/park_trip_details.dart';

import 'support/phone.dart';
import 'support/routes.dart';
import 'support/session.dart';
import 'support/share.dart';
import 'support/speech.dart';
import 'support/world.dart' show controller;

/// Deux rues où se garer, au bout.
final _streets = [
  for (final (id, north) in const [(1, 0.0), (2, 300.0)])
    StreetSegment(
      id: id,
      name: 'RUE $id',
      highwayType: 'residential',
      knownCapacity: 6,
      points: [at(3800, north), at(4000, north)],
    ),
];

/// La fiche de conduite qu'on tire vers le haut : la suite du trajet, et
/// prévenir ceux qui attendent.
void main() {
  late ParkingMapController map;
  late DrivingPhone phone;
  late RecordingShareSheet sheet;

  Future<void> settle(WidgetTester tester, {int seconds = 1}) async {
    await tester.pump();
    await tester.runAsync(() async {});
    for (var frame = 0; frame < 4 * seconds; frame++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    List<StreetSegment> streets = const [],
    SavedPlaces places = SavedPlaces.empty,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    map = controller(
      streets: (_) async => streets,
      spots: (_) async => [
        for (final street in streets)
          ParkingSpot(
            regime: ParkingRegime.payant,
            points: street.points,
            streetName: street.name,
            capacity: 12,
          ),
      ],
      route: (waypoints, {course}) async => routeBy([
        waypoints.first,
        at(1000, 0),
        at(2000, 0),
        at(3000, 0),
        for (final stop in waypoints.skip(1)) ...[
          // On tourne dans une rue, puis on y roule.
          for (final street in streets)
            if (street.midpoint == stop) street.points.first,
          stop,
        ],
      ]),
      clock: DateTime.now,
    );
    addTearDown(map.dispose);
    phone = DrivingPhone();
    sheet = RecordingShareSheet();
    await tester.pumpWidget(
      MaterialApp(
        theme: ParkRadarTheme.light,
        home: MapScreen(
          controller: map,
          locationService: phone,
          compass: const NoCompass(),
          parkingSessionStore: InMemoryParkingSessionStore(),
          shareSheet: sheet,
          speechEngine: RecordingSpeech(),
          timerStore: InMemoryParkingTimerStore(),
          reminderScheduler: const NoopParkingReminderScheduler(),
          settingsStore: InMemoryAppSettingsStore(
            const AppSettings(onboardingSeen: true),
          ),
          savedPlacesStore: InMemorySavedPlacesStore(places),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> go(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Partir vers Parking Rivoli'));
    await settle(tester);
    expect(map.state.phase, ParkingMapPhase.guiding);
  }

  /// En route vers un parking, tout droit.
  Future<void> leaveFor(
    WidgetTester tester, {
    Size size = const Size(390, 844),
  }) async {
    await open(
      tester,
      size: size,
      places: SavedPlaces(
        recents: [
          SavedPlace.fromAddress(
            displayName: 'Parking Rivoli, Paris',
            position: at(4000, 0),
          ),
        ],
      ),
    );
    await go(tester);
  }

  Future<void> drive(
    WidgetTester tester,
    double along, {
    double speed = 10,
  }) async {
    phone.gps.add(phone.sample(along, speed: speed));
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    unawaited(phone.gps.close());
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
  }

  final hour = find.descendant(
    of: find.byType(ParkNavBottomBar),
    matching: find.byIcon(Icons.keyboard_arrow_up),
  );
  final details = find.byType(ParkTripDetails);
  final share = find.text('Partager mon arrivée');

  bool isOpen(WidgetTester tester) =>
      details.evaluate().isNotEmpty &&
      tester.widget<ParkTripDetails>(details).isOpen;

  /// Vrai si l'on peut le toucher.
  bool isShown(Finder finder) => finder.hitTestable().evaluate().isNotEmpty;

  Future<void> tapHour(WidgetTester tester) async {
    await tester.tap(hour);
    await settle(tester);
  }

  group('la suite du trajet', () {
    testWidgets('un toucher sur l’heure la montre, un autre la range', (
      tester,
    ) async {
      await leaveFor(tester);
      await drive(tester, 50);
      expect(isShown(share), isFalse);
      final low = tester.getRect(find.byType(ParkResponsiveMapPanel));

      await tapHour(tester);
      expect(isShown(share), isTrue);
      expect(isShown(find.text('Ensuite')), isTrue);
      expect(find.byType(ParkNavBottomBar).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tapHour(tester);
      expect(isShown(share), isFalse);
      expect(tester.getRect(find.byType(ParkResponsiveMapPanel)), low);
      await close(tester);
    });

    testWidgets('chaque étape, et la distance depuis celle d’avant', (
      tester,
    ) async {
      await leaveFor(tester);
      await drive(tester, 50);
      await tapHour(tester);
      List<(String, String)> steps() => [
        for (final step in tester.widget<ParkTripDetails>(details).steps)
          (step.title, step.distanceLabel),
      ];
      // La première est dans le bandeau.
      expect(steps(), [
        ('Étape 2', '1,0\u00A0km'),
        ('Étape 3', '1,0\u00A0km'),
        ('Parking Rivoli', '1,0\u00A0km'),
      ]);
      for (var along = 100.0; along <= 1100; along += 50) {
        await drive(tester, along);
      }
      expect(steps(), [
        ('Étape 3', '1,0\u00A0km'),
        ('Parking Rivoli', '1,0\u00A0km'),
      ]);
      await close(tester);
    });

    testWidgets('en roulant, elle se range d’elle-même ; à l’arrêt, non', (
      tester,
    ) async {
      await leaveFor(tester);
      var along = 50.0;
      Future<void> go({required int seconds, required double speed}) async {
        for (var second = 0; second < seconds; second++) {
          await drive(tester, along += speed, speed: speed);
        }
      }

      await go(seconds: 1, speed: 0);
      await tapHour(tester);
      await go(seconds: 25, speed: 0);
      expect(isOpen(tester), isTrue, reason: 'arrêté, on a le temps de lire');
      // On repart : la route reprend sa place.
      await go(seconds: 5, speed: 10);
      expect(isOpen(tester), isFalse);

      await tapHour(tester);
      await go(seconds: 11, speed: 10);
      expect(isOpen(tester), isTrue);
      // Un doigt dessus : on lit encore.
      await tester.tap(find.text('Ensuite'));
      await go(seconds: 11, speed: 10);
      expect(isOpen(tester), isTrue);
      await go(seconds: 5, speed: 10);
      expect(isOpen(tester), isFalse);

      // Sous un tunnel, on roule sans doute encore.
      await tapHour(tester);
      await settle(tester, seconds: 16);
      expect(isOpen(tester), isFalse);
      await close(tester);
    });

    testWidgets('« Autres itinéraires » range la fiche et montre la carte', (
      tester,
    ) async {
      await leaveFor(tester);
      await drive(tester, 50);
      await tapHour(tester);
      await tester.tap(find.text('Autres itinéraires'));
      await settle(tester);
      expect(isOpen(tester), isFalse);
      expect(find.byTooltip('Recentrer sur ma position'), findsOneWidget);
      await close(tester);
    });

    testWidgets('téléphone couché : la même, sans rien prendre avant', (
      tester,
    ) async {
      await leaveFor(tester, size: const Size(844, 390));
      await drive(tester, 50);
      expect(details, findsNothing);
      await tapHour(tester);
      expect(isShown(share), isTrue);
      expect(tester.takeException(), isNull);
      await tapHour(tester);
      expect(details, findsNothing);
      await close(tester);
    });

    testWidgets('un nouveau trajet part fiche baissée', (tester) async {
      await leaveFor(tester);
      await drive(tester, 50, speed: 0);
      await tapHour(tester);
      expect(isOpen(tester), isTrue);
      await tester.tap(find.byTooltip('Arrêter le guidage'));
      await settle(tester);
      await tester.tap(find.text('Aller à l’adresse'));
      await settle(tester);
      expect(map.state.phase, ParkingMapPhase.guiding);
      expect(isOpen(tester), isFalse);
      await close(tester);
    });

    testWidgets('arrivé, il n’y a plus de suite', (tester) async {
      await leaveFor(tester);
      await drive(tester, 50);
      for (var along = 100.0; along <= 4000; along += 50) {
        phone.gps.add(phone.sample(along));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await drive(tester, 4000, speed: 0);
      expect(find.text('Arrivé'), findsOneWidget);
      expect(hour, findsNothing);
      expect(details, findsNothing);
      await close(tester);
    });
  });

  group('partager son arrivée', () {
    List<String> message() => sheet.shared.single.text.split('\n');
    final time = r'\d{1,2}\sh(\s\d\d)?';

    testWidgets('vers une adresse : l’heure, le nom, le lieu', (tester) async {
      await leaveFor(tester);
      await drive(tester, 50);
      await tapHour(tester);
      await tester.tap(share);
      await settle(tester);
      final [text, link] = message();
      expect(text, matches('^J’arrive vers $time \\(Parking Rivoli\\)\\.\$'));
      final place = SharedPlace.read(Uri.parse(link).fragment)!;
      expect(place.name, 'Parking Rivoli');
      expect(place.isCar, isFalse);
      expect(const Distance()(place.position, at(4000, 0)), lessThan(3));
      expect(find.byType(SnackBar), findsNothing);
      await close(tester);
    });

    testWidgets('à la recherche d’une place : il faut encore se garer', (
      tester,
    ) async {
      await open(tester, streets: _streets);
      await map.selectDestination(
        GeocodingResult(
          displayName: 'Comédie-Française, Place Colette, Paris',
          location: at(4000, 100),
        ),
      );
      await settle(tester);
      await tester.tap(find.textContaining('Y aller').first);
      await settle(tester);
      expect(map.state.phase, ParkingMapPhase.guiding);
      await drive(tester, 50);
      await tapHour(tester);
      // Le virage qui mène dans chaque rue le dit, et lui seul.
      expect(
        [
          for (final step in tester.widget<ParkTripDetails>(details).steps)
            step.isSearched,
        ],
        [false, false, true, false, true, false, false],
      );
      expect(
        find.text('On y cherche une place', skipOffstage: false),
        findsWidgets,
      );
      await tester.tap(share);
      await settle(tester);
      expect(
        message().first,
        matches(
          '^J’arrive vers $time \\(Comédie-Française\\), '
          r'le temps de me garer\.$',
        ),
      );

      // Dans la première rue, l'heure ne dirait plus rien.
      sheet.shared.clear();
      for (var along = 100.0; along <= 4000; along += 50) {
        phone.gps.add(phone.sample(along));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await settle(tester);
      if (!isOpen(tester)) await tapHour(tester);
      await tester.tap(share);
      await settle(tester);
      expect(
        message().first,
        'Je suis sur place (Comédie-Française), je cherche où me garer.',
      );
      await close(tester);
    });

    testWidgets('un point sans nom ne s’appelle pas', (tester) async {
      await open(tester);
      await map.selectDestination(
        GeocodingResult(
          displayName: 'Point sur la carte, Paris',
          location: at(4000, 0),
          kind: GeocodingKind.mapPoint,
        ),
      );
      await settle(tester);
      await tester.tap(find.text('Aller à l’adresse'));
      await settle(tester);
      expect(map.state.isDirectGuidance, isTrue);
      await drive(tester, 50);
      await tapHour(tester);
      await tester.tap(share);
      await settle(tester);
      final [text, link] = message();
      expect(text, matches('^J’arrive vers $time\\.\$'));
      expect(SharedPlace.read(Uri.parse(link).fragment)!.name, isNull);
      await close(tester);
    });

    testWidgets('en démonstration, personne n’arrive nulle part', (
      tester,
    ) async {
      await open(tester, streets: _streets);
      await map.selectDestination(
        GeocodingResult(displayName: 'Arrivée', location: at(4000, 100)),
      );
      await settle(tester);
      await tester.tap(find.byTooltip('Voir une démo du guidage'));
      await settle(tester);
      await tapHour(tester);
      expect(share, findsNothing);
      expect(isShown(find.text('Tout le trajet')), isTrue);
      await close(tester);
    });
  });
}
