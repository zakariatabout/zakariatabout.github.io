import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/compass.dart';
import 'package:parking_app/services/parking_reminder_service.dart';
import 'package:parking_app/services/parking_session_store.dart';
import 'package:parking_app/services/parking_timer_store.dart';
import 'package:parking_app/services/saved_places_store.dart';
import 'package:parking_app/services/walking_route_service.dart';
import 'package:parking_app/widgets/park_walk_panel.dart';
import 'package:parking_app/widgets/widgets.dart';

import 'support/phone.dart';
import 'support/speech.dart';
import 'support/world.dart';

/// Retrouver sa voiture à pied, sans quitter l'app.
const _car = LatLng(48.8606, 2.3376);
const _distance = Distance(roundResult: false);

/// À [north] et [east] mètres de la voiture.
LatLng _at(double north, double east) =>
    _distance.offset(_distance.offset(_car, north, 0), east, 90);

class _Session implements ParkingSessionStore {
  @override
  Future<void> clear() async {}
  @override
  Future<ParkedSession?> load() async => ParkedSession(
    position: _car,
    parkedAt: now.subtract(const Duration(minutes: 5)),
  );
  @override
  Future<void> save(
    LatLng position,
    DateTime parkedAt, {
    bool sharedWithCommunity = false,
  }) async {}
}

/// Vers le nord par la rue, puis à droite jusqu'à la voiture.
final _street = WalkingRoute(
  points: [_at(-200, -100), _at(0, -100), _car],
  meters: 300,
  seconds: 230,
  turns: const [
    WalkingTurn(along: 200, move: WalkingMove.right, street: 'Rue de Rivoli'),
  ],
);

void main() {
  late ParkingMapController map;
  late TestCompass compass;
  late List<(LatLng, LatLng)> asked;

  Future<WalkingPhone> open(
    WidgetTester tester, {
    LatLng? from,
    Duration age = Duration.zero,
    bool isAllowed = true,
    bool hasCompass = true,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final phone = WalkingPhone(from ?? _at(-200, -100), isAllowed: isAllowed)
      ..age = age;
    map = controller(streets: (_) async => [], spots: (_) async => []);
    compass = TestCompass();
    asked = [];
    await tester.pumpWidget(
      MaterialApp(
        theme: ParkRadarTheme.light,
        home: MapScreen(
          controller: map,
          locationService: phone,
          compass: hasCompass ? compass : const NoCompass(),
          fetchWalkingRoute: (from, to) async {
            asked.add((from, to));
            return _street;
          },
          parkingSessionStore: _Session(),
          speechEngine: RecordingSpeech(),
          timerStore: InMemoryParkingTimerStore(
            const ParkingTimer(note: 'Niveau -2, place 214'),
          ),
          reminderScheduler: const NoopParkingReminderScheduler(),
          settingsStore: InMemoryAppSettingsStore(
            const AppSettings(onboardingSeen: true),
          ),
          savedPlacesStore: InMemorySavedPlacesStore(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    return phone;
  }

  /// Touche [button], puis laisse la carte et la fiche se poser.
  Future<void> tap(WidgetTester tester, Finder button) async {
    await tester.tap(button);
    await tester.pump();
    // L'annulation du suivi d'avant se termine hors du temps simulé.
    await tester.runAsync(() async {});
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> start(WidgetTester tester) =>
      tap(tester, find.text('Retrouver ma voiture'));

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    map.dispose();
    await tester.pump(const Duration(seconds: 3));
  }

  MapCamera camera(WidgetTester tester) =>
      tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!.camera;

  /// Hauteur d'un lieu à l'écran.
  Offset placeOf(WidgetTester tester, LatLng point) =>
      camera(tester).latLngToScreenOffset(point);

  double sheetTop(WidgetTester tester) =>
      tester.getTopLeft(find.byType(ParkMapPanelSurface)).dy;

  testWidgets('une flèche, la distance, la prochaine rue, puis la voiture', (
    tester,
  ) async {
    final phone = await open(tester);
    await start(tester);
    expect(find.byType(ParkWalkPanel), findsOneWidget);
    expect(find.byType(ParkSearchShell), findsNothing, reason: 'rien d’autre');
    expect(find.text('Niveau -2, place 214'), findsOneWidget);
    final (from, to) = asked.single;
    expect(_distance(from, phone.position), lessThan(1));
    expect(to, _car);
    expect(phone.followed.last, isTrue, reason: 'à chaque pas');

    await compass.face(tester, 0);
    expect(find.text('300\u00A0m'), findsOneWidget);
    expect(find.text('Tout droit'), findsOneWidget);
    expect(find.text('Dans 200\u00A0m\u00A0: Rue de Rivoli'), findsOneWidget);
    await compass.face(tester, 90);
    await compass.face(tester, 90);
    await compass.face(tester, 90);
    expect(find.byIcon(Icons.turn_right), findsOneWidget);
    expect(find.text('À gauche'), findsOneWidget);

    await phone.walkTo(tester, _at(-150, -100));
    await phone.walkTo(tester, _at(-8, -100));
    await phone.walkTo(tester, _at(0, -50));
    await phone.walkTo(tester, _at(0, -6));
    expect(find.text('Vous y êtes'), findsOneWidget);
    await tap(tester, find.text('Voiture retrouvée'));
    expect(find.byType(ParkWalkPanel), findsNothing);
    expect(find.text('Stationnement enregistré'), findsOneWidget);
    expect(find.byType(ParkSearchShell), findsOneWidget);
    expect(camera(tester).rotation % 360, closeTo(0, 0.5));
    expect(phone.followed.last, isFalse, reason: 'le GPS se calme');
    await close(tester);
  });

  testWidgets('la carte tourne avec le marcheur, jusqu’à ce qu’il la bouge', (
    tester,
  ) async {
    final phone = await open(tester);
    await start(tester);
    for (var turn = 0; turn < 6; turn++) {
      await compass.face(tester, 90);
    }
    // L'est en haut : tourner la carte d'un quart de tour vers la gauche.
    expect(camera(tester).rotation % 360, closeTo(270, 2));
    final me = placeOf(tester, phone.position);
    expect(me.dx, closeTo(195, 20));
    expect(me.dy, greaterThan(sheetTop(tester) * 0.6), reason: 'en bas');
    expect(me.dy, lessThan(sheetTop(tester) - 20));

    final gesture = await tester.startGesture(const Offset(180, 260));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 12));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 600));
    final chosen = camera(tester).center;
    await phone.walkTo(tester, _at(-150, -100));
    expect(camera(tester).center, chosen);

    await tap(tester, find.byTooltip('Afficher ma position'));
    expect(placeOf(tester, phone.position).dx, closeTo(195, 20));
    expect(find.byTooltip('Afficher ma position'), findsNothing);
    await close(tester);
  });

  testWidgets('sans boussole : tout le chemin, puis quelques pas suffisent', (
    tester,
  ) async {
    final phone = await open(tester, hasCompass: false);
    await start(tester);
    expect(find.text('Faites quelques pas'), findsOneWidget);
    expect(find.byType(ParkTurningArrow), findsNothing);
    expect(camera(tester).rotation, 0);
    for (final (point, reason) in [(phone.position, 'moi'), (_car, 'elle')]) {
      final place = placeOf(tester, point);
      expect(place.dx, inInclusiveRange(0, 390), reason: reason);
      expect(place.dy, inInclusiveRange(23, sheetTop(tester)), reason: reason);
    }

    await phone.walkTo(tester, _at(-180, -100));
    expect(find.text('Tout droit'), findsOneWidget);
    expect(find.byType(ParkTurningArrow), findsOneWidget);
    await close(tester);
  });

  testWidgets('à des kilomètres : la voiture se montre, sans marche', (
    tester,
  ) async {
    await open(tester, from: _at(-12000, 0));
    await start(tester);
    expect(find.byType(ParkWalkPanel), findsNothing);
    expect(asked, isEmpty);
    expect(find.text('Voiture à 12,0\u00A0km au nord.'), findsOneWidget);
    expect(find.text('En transports'), findsOneWidget);
    final car = placeOf(tester, _car);
    expect(car.dx, closeTo(195, 40));
    expect(car.dy, inInclusiveRange(80, sheetTop(tester)));
    await close(tester);
  });

  testWidgets('une position d’avant ne dit pas la voiture au loin', (
    tester,
  ) async {
    final phone = await open(
      tester,
      from: _at(-12000, 0),
      age: const Duration(seconds: 19),
    );
    await phone.walkTo(tester, _at(-12000, 10));
    expect(map.state.userPosition, _at(-12000, 10));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1200)),
    );
    phone
      ..position = _at(-200, -100)
      ..age = Duration.zero;
    await start(tester);
    expect(find.byType(ParkWalkPanel), findsOneWidget);
    await close(tester);
  });

  testWidgets('loin, mais on ne l’apprend qu’en route : pas de marche', (
    tester,
  ) async {
    final phone = await open(
      tester,
      from: _at(-12000, 0),
      age: const Duration(hours: 1),
    );
    expect(map.state.userPosition, isNull);
    phone.age = Duration.zero;
    await start(tester);
    expect(find.byType(ParkWalkPanel), findsNothing);
    expect(asked, isEmpty);
    expect(find.text('Voiture à 12,0\u00A0km au nord.'), findsOneWidget);
    await close(tester);
  });

  testWidgets('la boussole apprend où l’on est dès la première mesure', (
    tester,
  ) async {
    final phone = await open(tester, age: const Duration(hours: 1));
    expect(compass.placed, [null]);
    phone.age = Duration.zero;
    await phone.walkTo(tester, _at(-190, -100));
    expect(compass.placed, [null, _at(-190, -100)]);
    await phone.walkTo(tester, _at(-150, -100));
    expect(compass.placed, hasLength(2));
    await compass.face(tester, 90);
    await close(tester);
  });

  testWidgets('sans position, rien ne reste en suspens', (tester) async {
    await open(tester, isAllowed: false);
    await start(tester);
    expect(find.byType(ParkWalkPanel), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Stationnement enregistré'), findsOneWidget);
    expect(asked, isEmpty);
    await close(tester);
  });
}
