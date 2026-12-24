import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/config.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/geocoding_result.dart';
import 'package:parking_app/models/shared_place.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/compass.dart';
import 'package:parking_app/services/paris_parking_rules.dart';
import 'package:parking_app/services/parking_reminder_service.dart';
import 'package:parking_app/services/parking_session_store.dart';
import 'package:parking_app/services/parking_timer_store.dart';
import 'package:parking_app/services/saved_places_store.dart';
import 'package:parking_app/widgets/park_destination_panel.dart';
import 'package:parking_app/widgets/park_onboarding_sheet.dart';
import 'package:parking_app/widgets/park_shared_car_panel.dart';
import 'package:parking_app/widgets/park_walk_panel.dart';

import 'support/phone.dart';
import 'support/session.dart';
import 'support/share.dart';
import 'support/speech.dart';
import 'support/world.dart';

const _here = LatLng(48.8606, 2.3376);
const _distance = Distance(roundResult: false);

/// Une rue au nord d'ici.
final _car = _distance.offset(_here, 350, 0);
final _street = StreetSegment(
  id: 1,
  name: 'RUE DE RICHELIEU',
  highwayType: 'residential',
  knownCapacity: 4,
  points: [_distance.offset(_car, 60, 270), _distance.offset(_car, 60, 90)],
);

void main() {
  late ParkingMapController map;
  late InMemoryParkingSessionStore session;
  late RecordingShareSheet sheet;
  late StreamController<SharedPlace> links;

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(() async {});
    for (var step = 0; step < 4; step++) {
      await tester.pump(const Duration(milliseconds: 700));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    SharedPlace? link,
    LatLng? parked,
    ParkingTimer timer = ParkingTimer.empty,
    bool isFirstTime = false,
    ShareOutcomeOf outcome = shareShown,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    map = controller(
      streets: (_) async => [_street],
      spots: (_) async => [],
      clock: DateTime.now,
    );
    session = InMemoryParkingSessionStore(
      parked == null
          ? null
          : ParkedSession(position: parked, parkedAt: DateTime.now()),
    );
    sheet = RecordingShareSheet(outcome);
    links = StreamController();
    addTearDown(links.close);
    if (link != null) links.add(link);
    await tester.pumpWidget(
      MaterialApp(
        theme: ParkRadarTheme.light,
        home: MapScreen(
          controller: map,
          locationService: WalkingPhone(_here),
          compass: const NoCompass(),
          parkingSessionStore: session,
          sharedPlaces: links.stream,
          shareSheet: sheet,
          speechEngine: RecordingSpeech(),
          timerStore: InMemoryParkingTimerStore(timer),
          reminderScheduler: const NoopParkingReminderScheduler(),
          settingsStore: InMemoryAppSettingsStore(
            AppSettings(onboardingSeen: !isFirstTime),
          ),
          savedPlacesStore: InMemorySavedPlacesStore(),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder button) async {
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await settle(tester);
  }

  group('partager où est garée la voiture', () {
    testWidgets('le message dit tout ce qu’il faut pour la rejoindre', (
      tester,
    ) async {
      final end = DateTime.now().add(const Duration(hours: 2));
      await open(
        tester,
        parked: _car,
        timer: ParkingTimer(
          note: 'Niveau -2, place 214',
          endsAt: end,
          garage: const ParkedGarage(name: 'Indigo Rivoli'),
        ),
      );
      await tap(tester, find.text('Partager'));
      final [where, note, ticket, link] = sheet.shared.single.text.split('\n');
      expect(where, 'Voiture garée ici (Indigo Rivoli).');
      expect(note, 'Repère\u00A0: Niveau -2, place 214.');
      expect(
        ticket,
        matches(
          RegExp(r'^Ticket jusqu’à (demain )?(\d+\sh(\s\d\d)?|minuit)\.$'),
        ),
      );
      expect(link, startsWith('$kWebAppUrl#voiture='));
      final read = SharedPlace.read(Uri.parse(link).fragment)!;
      expect(_distance(read.position, _car), lessThan(1.5));
      // La feuille a tout dit.
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('dans la rue, son nom', (tester) async {
      await open(tester);
      await map.selectDestination(at('Comédie-Française, Paris', _car));
      await settle(tester);
      map.rememberParkedLocally(_car, parkedAt: DateTime.now());
      await settle(tester);
      await tap(tester, find.text('Partager'));
      expect(
        sheet.shared.single.text,
        startsWith('Voiture garée ici (Rue de Richelieu).\n'),
      );
    });

    testWidgets('une rue bientôt payante n’est pas un ticket', (tester) async {
      var paid = ParisStreetParkingRules.paidAgainAfter(DateTime.now());
      for (var hour = 1; paid == null; hour++) {
        paid = ParisStreetParkingRules.paidAgainAfter(
          DateTime.now().add(Duration(hours: hour)),
        );
      }
      await open(
        tester,
        parked: _car,
        timer: ParkingTimer(endsAt: paid),
      );
      await tap(tester, find.text('Partager'));
      expect(
        sheet.shared.single.text.split('\n')[1],
        matches(RegExp(r'^Payant dès ([a-z]+ )?9\sh\.$')),
      );
    });

    testWidgets('rien d’inventé quand on n’a rien noté', (tester) async {
      await open(
        tester,
        parked: _car,
        // Un ticket fini n'aide plus personne.
        timer: ParkingTimer(
          endsAt: DateTime.now().subtract(const Duration(minutes: 5)),
        ),
      );
      await tap(tester, find.text('Partager'));
      final lines = sheet.shared.single.text.split('\n');
      expect(lines, hasLength(2));
      expect(lines.first, 'Voiture garée ici.');
    });

    testWidgets('sans feuille de partage, on dit où est le message', (
      tester,
    ) async {
      await open(tester, parked: _car, outcome: shareCopied);
      await tap(tester, find.text('Partager'));
      expect(find.textContaining('Message copié'), findsOneWidget);
    });

    testWidgets('un partage qui ne s’ouvre pas se dit', (tester) async {
      await open(tester, parked: _car, outcome: shareFailed);
      await tap(tester, find.text('Partager'));
      expect(find.text('Le partage n’a pas pu s’ouvrir.'), findsOneWidget);
    });
  });

  group('recevoir la voiture d’un proche', () {
    final link = SharedPlace(_car, isCar: true);

    testWidgets('elle est là, et un geste y conduit', (tester) async {
      await open(tester, link: link, isFirstTime: true);
      // On vient voir une voiture, pas découvrir l'app.
      expect(find.byType(ParkOnboardingSheet), findsNothing);
      expect(find.byType(ParkSharedCarPanel), findsOneWidget);
      expect(find.text('Voiture garée ici'), findsWidgets);
      expect(find.textContaining('Rue de Richelieu'), findsOneWidget);
      expect(find.byType(ParkDestinationPanel), findsNothing);
      expect(session.session, isNull, reason: 'ce n’est pas la sienne');
      // Les rues rechargées ne répètent pas son nom.
      await map.retryDestination();
      await settle(tester);
      expect(
        'Rue de Richelieu'.allMatches(map.state.destinationLabel!),
        hasLength(1),
      );

      await tap(tester, find.text('Y aller à pied'));
      expect(find.byType(ParkWalkPanel), findsOneWidget);
      expect(map.state.parkedPosition, isNull);
      await tap(tester, find.text('Arrêter'));
      expect(find.byType(ParkSharedCarPanel), findsOneWidget);
    });

    testWidgets('sans lien, la bienvenue s’affiche', (tester) async {
      await open(tester, isFirstTime: true);
      expect(find.byType(ParkOnboardingSheet), findsOneWidget);
    });

    testWidgets('la garder : elle devient la sienne', (tester) async {
      await open(tester, link: link);
      await tap(tester, find.text('C’est ma voiture'));
      expect(session.session!.position, _car);
      expect(find.text('Stationnement enregistré'), findsOneWidget);
      // La libérer n'y ramène pas.
      await tap(tester, find.text('Je libère ma place'));
      expect(map.state.destination, isNull);
      expect(find.byType(ParkSharedCarPanel), findsNothing);
    });

    testWidgets('venir en voiture : où se garer à côté', (tester) async {
      await open(tester, link: link);
      await tap(tester, find.text('Me garer à côté'));
      expect(find.byType(ParkDestinationPanel), findsOneWidget);
      expect(map.state.destinationKind, GeocodingKind.mapPoint);
      expect(map.state.destination, _car);
    });

    testWidgets('app déjà ouverte, le lien l’emporte', (tester) async {
      await open(tester);
      await tester.longPressAt(const Offset(180, 250));
      await settle(tester);
      expect(find.byType(ParkDestinationPanel), findsOneWidget);
      links.add(link);
      await settle(tester);
      expect(find.byType(ParkSharedCarPanel), findsOneWidget);
    });
  });

  group('recevoir un lieu', () {
    testWidgets('avec son nom, il se lit comme une recherche', (tester) async {
      await open(tester, link: SharedPlace(_car, name: 'Comédie-Française'));
      expect(map.state.destinationLabel, startsWith('Comédie-Française, '));
      expect(find.byType(ParkDestinationPanel), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Comédie-Française',
      );
      // Un nom d'adresse n'est pas « ma voiture est ici ».
      expect(find.text('Ma voiture est ici'), findsNothing);
    });

    testWidgets('la carte s’ouvre sur lui, pas autour de soi', (tester) async {
      LatLng opening() => tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .options
          .initialCenter;
      await open(tester);
      expect(opening(), _here);
      await tester.pumpWidget(const SizedBox());
      await open(tester, link: SharedPlace(_car), parked: _here);
      expect(opening(), _car);
    });

    testWidgets('sans nom, il prend celui de la rue', (tester) async {
      await open(tester, link: SharedPlace(_car));
      expect(map.state.destinationLabel, startsWith('Rue de Richelieu'));
    });
  });
}
