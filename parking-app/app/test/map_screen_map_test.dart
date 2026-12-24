import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/map/place_layers.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/course.dart';
import 'package:parking_app/models/driving_times.dart';
import 'package:parking_app/models/saved_place.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/geocoding_service.dart';
import 'package:parking_app/services/location_service.dart';
import 'package:parking_app/services/osm_curb_parser.dart';
import 'package:parking_app/services/parking_reminder_service.dart';
import 'package:parking_app/services/parking_session_store.dart';
import 'package:parking_app/services/parking_timer_store.dart';
import 'package:parking_app/services/routing_service.dart';
import 'package:parking_app/services/saved_places_store.dart';
import 'package:parking_app/widgets/park_curb_spots.dart';
import 'package:parking_app/widgets/park_nav_banner.dart';
import 'package:parking_app/widgets/park_nav_bottom_bar.dart';
import 'package:parking_app/widgets/park_place_rows.dart';
import 'package:parking_app/widgets/widgets.dart';

import 'support/osm.dart';
import 'support/speech.dart';
import 'support/world.dart';

/// Gestes sur la carte, avec la vraie réponse enregistrée de Berlin.
const _distance = Distance();

class _NoGps implements LocationService {
  @override
  Future<LocationResult> current() async =>
      const LocationResult.failure(LocationFailure.permissionDenied);
  @override
  Future<bool> openSettings() async => true;
  @override
  Stream<LocationSample> watch() => const Stream.empty();
}

LocationSample _sampleAt(
  LatLng position, {
  double accuracy = 8,
  Duration age = Duration.zero,
}) => LocationSample(
  position: position,
  timestamp: DateTime.now().subtract(age),
  accuracyMeters: accuracy,
);

/// Position connue sans rien demander ; [delay] simule un téléphone lent, [age]
/// une mesure qu'il gardait depuis longtemps, et [first] celle qu'il rend dès
/// qu'on le suit.
class _KnownPosition extends _NoGps implements QuietLocation {
  _KnownPosition(
    this.position, {
    this.delay = Duration.zero,
    this.age = Duration.zero,
    this.first,
    this.measuresWhileFollowing = true,
  });

  final LatLng? position;
  final Duration delay;
  final Duration age;
  final LatLng? first;
  @override
  final bool measuresWhileFollowing;

  /// Nombre de suivis en cours, et ce qu'il en restait au départ d'un trajet :
  /// le téléphone n'en mène qu'un à la fois.
  int followers = 0;
  int? followersAtDeparture;
  StreamController<LocationSample>? _steps;

  @override
  Future<LocationResult> current() => followers > 0 && !measuresWhileFollowing
      ? Completer<LocationResult>().future
      : Future.value(LocationResult.success(_sampleAt(position!)));

  @override
  Stream<LocationSample> watch() {
    followersAtDeparture = followers;
    return super.watch();
  }

  void walkTo(LatLng place, {double accuracy = 8}) =>
      _steps?.add(_sampleAt(place, accuracy: accuracy));

  @override
  Future<LocationSample?> lastKnown() => Future.delayed(
    delay,
    () => switch (position) {
      final place? => _sampleAt(place, age: age),
      null => null,
    },
  );

  @override
  Stream<LocationSample> follow({bool closely = false}) {
    final steps = _steps = StreamController<LocationSample>(
      onListen: () {
        followers++;
        if (first case final place?) walkTo(place);
      },
      onCancel: () => followers--,
    );
    return steps.stream;
  }
}

/// Mémoire du téléphone qui ne répond jamais.
class _DeafPlaces extends InMemorySavedPlacesStore {
  @override
  Future<SavedPlaces> load() => Completer<SavedPlaces>().future;
}

class _Session implements ParkingSessionStore {
  const _Session([this.parked]);

  final LatLng? parked;

  @override
  Future<void> clear() async {}
  @override
  Future<ParkedSession?> load() async => switch (parked) {
    final position? => ParkedSession(
      position: position,
      parkedAt: now.subtract(const Duration(minutes: 5)),
    ),
    null => null,
  };
  @override
  Future<void> save(
    LatLng position,
    DateTime parkedAt, {
    bool sharedWithCommunity = false,
  }) async {}
}

/// Trajet qui passe par chaque point, à l'est de la destination.
Future<DrivingRoute?> _route(List<LatLng> waypoints, {Course? course}) async =>
    DrivingRoute(
      points: waypoints,
      durationSeconds: 60,
      distanceMeters: 500,
      steps: [
        RouteStep(
          instruction: 'Démarrez',
          maneuver: 'depart',
          location: waypoints.first,
          durationSeconds: 60,
          distanceMeters: 500,
          streetName: 'Weserstraße',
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

/// Berlin, tel qu'enregistré ; un autre quartier, lui, n'a aucune règle.
Future<ParkingMapController> _berlin(
  WidgetTester tester, {
  bool isSelected = true,
  bool onlyStreetsSouth = false,
  Future<DrivingTimes?> Function(List<LatLng>)? drivingTimes,
}) async {
  final area = recordedArea('berlin', berlin);
  bool isHere(LatLng center) => _distance(center, berlin) < 300;
  bool isJustSouth(LatLng point) =>
      point.latitude < berlin.latitude &&
      (point.longitude - berlin.longitude).abs() < 0.0022;
  final map = controller(
    streets: (center) async => [
      if (isHere(center))
        for (final street in OsmCurbParser.streets(area))
          if (!onlyStreetsSouth || street.points.every(isJustSouth)) street,
    ],
    spots: (center) async => [
      if (isHere(center))
        for (final spot in const OsmCurbParser(
          timeZoneId: 'Europe/Berlin',
        ).spots(area))
          if (!onlyStreetsSouth || spot.points.every(isJustSouth)) spot,
    ],
    route: _route,
    drivingTimes: drivingTimes,
    insights: (center) async => CityInsights(
      garages: [
        ParkingGarage(
          id: 'g',
          name: 'Parkhaus Neukölln',
          position: LatLng(center.latitude + 0.002, center.longitude),
          isPublic: true,
          source: GarageSource.openStreetMap,
        ),
      ],
    ),
  );
  if (isSelected) {
    await tester.runAsync(
      () => map.selectDestination(at('Weserstraße, Berlin', berlin)),
    );
  }
  return map;
}

Future<void> _pump(
  WidgetTester tester,
  ParkingMapController map, {
  Size size = const Size(390, 844),
  LocationService? location,
  LatLng? parked,
  List<SavedPlace> recents = const [],
  SavedPlacesStore? places,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ParkRadarTheme.light,
      home: MapScreen(
        controller: map,
        locationService: location ?? _NoGps(),
        parkingSessionStore: _Session(parked),
        speechEngine: RecordingSpeech(),
        timerStore: InMemoryParkingTimerStore(),
        reminderScheduler: const NoopParkingReminderScheduler(),
        settingsStore: InMemoryAppSettingsStore(
          const AppSettings(onboardingSeen: true),
        ),
        savedPlacesStore:
            places ?? InMemorySavedPlacesStore(SavedPlaces(recents: recents)),
      ),
    ),
  );
  await tester.pump();
  // Laisse la caméra finir de cadrer le quartier.
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _dispose(WidgetTester tester, ParkingMapController map) async {
  await tester.pumpWidget(const SizedBox.shrink());
  map.dispose();
  await tester.pump(const Duration(seconds: 3));
}

MapCamera _camera(WidgetTester tester) =>
    tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!.camera;

/// Fait glisser la carte d'un doigt, sans élan.
Future<void> _dragMap(WidgetTester tester, Offset by) async {
  final gesture = await tester.startGesture(const Offset(180, 260));
  for (var i = 0; i < 10; i++) {
    await gesture.moveBy(by / 10);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pump(const Duration(milliseconds: 200));
  await gesture.up();
  await tester.pump(const Duration(milliseconds: 600));
}

double _sheetTop(WidgetTester tester) =>
    tester.getTopLeft(find.byType(ParkMapPanelSurface)).dy;

/// Point au milieu de la carte que la fiche ne recouvre pas.
bool _isShown(WidgetTester tester, LatLng point) {
  final offset = _camera(tester).latLngToScreenOffset(point);
  return offset.dx > 0 &&
      offset.dx < 390 &&
      offset.dy > 90 &&
      offset.dy < _sheetTop(tester);
}

SavedPlace _recent(String name, LatLng position) => SavedPlace.fromAddress(
  displayName: name,
  position: position,
  kind: SavedPlaceKind.recent,
);

void main() {
  group('première image', () {
    final recents = [_recent('Shibuya, Japon', tokyo)];

    /// Où la carte est née : c'est là que ses premières tuiles se chargent.
    LatLng birthplace(WidgetTester tester) => tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .options
        .initialCenter;

    testWidgets('sur le dernier lieu cherché, sans passer par Paris', (
      tester,
    ) async {
      final map = await _berlin(tester, isSelected: false);
      await _pump(tester, map, recents: recents);
      expect(birthplace(tester), tokyo);
      expect(_isShown(tester, tokyo), isTrue);
      await _dispose(tester, map);
    });

    testWidgets('là où l’on est, si l’app y est déjà autorisée', (
      tester,
    ) async {
      final map = await _berlin(tester, isSelected: false);
      await _pump(
        tester,
        map,
        recents: recents,
        location: _KnownPosition(berlin),
      );
      expect(birthplace(tester), berlin);
      expect(_isShown(tester, berlin), isTrue);
      expect(find.bySemanticsLabel('Votre position'), findsOneWidget);
      await _dispose(tester, map);
    });

    testWidgets('une position tardive ne retient pas l’ouverture', (
      tester,
    ) async {
      final map = await _berlin(tester, isSelected: false);
      await _pump(
        tester,
        map,
        recents: recents,
        location: _KnownPosition(berlin, delay: const Duration(seconds: 4)),
      );
      expect(birthplace(tester), tokyo);
      expect(_isShown(tester, tokyo), isTrue);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 1));
      expect(_isShown(tester, berlin), isTrue);
      await _dispose(tester, map);
    });

    testWidgets('sur la voiture garée, avant tout le reste', (tester) async {
      final map = await _berlin(tester, isSelected: false);
      await _pump(
        tester,
        map,
        parked: newYork,
        recents: recents,
        location: _KnownPosition(berlin),
      );
      expect(birthplace(tester), newYork);
      expect(_camera(tester).zoom, 17);
      expect(_isShown(tester, newYork), isTrue);
      expect(find.text('Stationnement enregistré'), findsOneWidget);
      await _dispose(tester, map);
    });

    testWidgets('même si la mémoire du téléphone ne répond pas', (
      tester,
    ) async {
      final map = await _berlin(tester, isSelected: false);
      await _pump(tester, map, places: _DeafPlaces());
      expect(find.byType(FlutterMap), findsOneWidget);
      await _dispose(tester, map);
    });

    testWidgets('sans rien savoir, une grande ville entière', (tester) async {
      final map = await _berlin(tester, isSelected: false);
      await _pump(tester, map);
      expect(_camera(tester).zoom, 13);
      expect(find.text('Où voulez-vous vous garer\u00A0?'), findsOneWidget);
      await _dispose(tester, map);
    });
  });

  group('point bleu', () {
    LatLng north(double meters) => _distance.offset(berlin, meters, 0);

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      // L'annulation d'un suivi se termine hors du temps simulé.
      await tester.runAsync(() async {});
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('il suit les pas, et la carte le suit jusqu’au premier geste', (
      tester,
    ) async {
      final map = await _berlin(tester, isSelected: false);
      final phone = _KnownPosition(berlin);
      await _pump(tester, map, location: phone);
      expect(phone.followers, 1);
      final opening = _camera(tester).center;

      phone.walkTo(north(40));
      await settle(tester);
      expect(map.state.userPosition, north(40));
      expect(_camera(tester).center, opening, reason: 'elle ne tremble pas');

      phone.walkTo(north(900));
      await settle(tester);
      expect(_isShown(tester, north(900)), isTrue);
      expect(_distance(_camera(tester).center, opening), greaterThan(600));

      await _dragMap(tester, const Offset(0, 120));
      final chosen = _camera(tester).center;
      phone.walkTo(north(1800));
      await settle(tester);
      expect(map.state.userPosition, north(1800));
      expect(_camera(tester).center, chosen);
      await _dispose(tester, map);
      expect(phone.followers, 0);
    });

    testWidgets('immobile, il ne saute pas d’une mesure à l’autre', (
      tester,
    ) async {
      final map = await _berlin(tester, isSelected: false);
      final phone = _KnownPosition(berlin, first: berlin);
      await _pump(tester, map, location: phone);
      for (final (meters, accuracy, reason) in const [
        (3.0, 8.0, 'trop près'),
        (60.0, 90.0, 'plus vague, et compatible'),
        (400.0, 200.0, 'trop vague'),
      ]) {
        phone.walkTo(north(meters), accuracy: accuracy);
        await settle(tester);
        expect(map.state.userPosition, berlin, reason: reason);
      }
      phone.walkTo(north(60));
      await settle(tester);
      expect(map.state.userPosition, north(60));
      await _dispose(tester, map);
    });

    testWidgets('ancienne, la position ouvre la carte sans point bleu', (
      tester,
    ) async {
      final map = await _berlin(tester, isSelected: false);
      final phone = _KnownPosition(berlin, age: const Duration(hours: 3));
      await _pump(tester, map, location: phone);
      expect(_isShown(tester, berlin), isTrue);
      expect(find.bySemanticsLabel('Votre position'), findsNothing);

      phone.walkTo(tokyo);
      await settle(tester);
      expect(_isShown(tester, tokyo), isTrue);
      expect(find.bySemanticsLabel('Votre position'), findsOneWidget);
      await _dispose(tester, map);
    });

    testWidgets('apprise pendant que la carte se construit, elle y mène', (
      tester,
    ) async {
      final map = await _berlin(tester, isSelected: false);
      await _pump(
        tester,
        map,
        recents: [_recent('Shibuya, Japon', tokyo)],
        location: _KnownPosition(null, first: berlin),
      );
      expect(_isShown(tester, berlin), isTrue);
      await _dispose(tester, map);
    });

    testWidgets('l’app hors de l’écran ne lit plus la position', (
      tester,
    ) async {
      final map = await _berlin(tester, isSelected: false);
      final phone = _KnownPosition(berlin);
      await _pump(tester, map, location: phone);
      for (final state in const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(phone.followers, 0);
      for (final state in const [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(phone.followers, 1);
      await _dispose(tester, map);
    });

    testWidgets('le trajet prend le relais, puis le lui rend', (tester) async {
      final map = await _berlin(tester);
      final phone = _KnownPosition(north(900));
      await _pump(tester, map, location: phone);
      expect(phone.followers, 1);
      await tester.tap(find.text('Y aller').hitTestable());
      await settle(tester);
      expect(map.state.phase, ParkingMapPhase.guiding);
      expect(phone.followersAtDeparture, 0);
      expect(phone.followers, 0);

      await tester.tap(find.byTooltip('Arrêter le guidage'));
      await settle(tester);
      expect(map.state.phase, ParkingMapPhase.ready);
      expect(phone.followers, 1);
      await _dispose(tester, map);
    });

    testWidgets(
      'un navigateur suivi ne répond plus : le suivi se tait le temps '
      'd’une mesure',
      (tester) async {
        final map = await _berlin(tester);
        final browser = _KnownPosition(
          north(900),
          measuresWhileFollowing: false,
        );
        await _pump(tester, map, location: browser);
        expect(browser.followers, 1);

        await tester.tap(find.byTooltip('Afficher ma position'));
        await settle(tester);
        expect(_isShown(tester, north(900)), isTrue);
        expect(browser.followers, 1);

        await tester.tap(find.text('Y aller').hitTestable());
        await settle(tester);
        expect(map.state.phase, ParkingMapPhase.guiding);
        expect(browser.followers, 0);

        await tester.tap(find.byTooltip('Arrêter le guidage'));
        await settle(tester);
        expect(browser.followers, 1);
        await _dispose(tester, map);
      },
    );

    for (final (name, phone) in [
      ('connue', _KnownPosition(north(900))),
      ('inconnue', _NoGps()),
    ]) {
      testWidgets('après une démonstration, position $name : rien n’en reste', (
        tester,
      ) async {
        final map = await _berlin(tester);
        await _pump(tester, map, location: phone);
        final before = map.state.userPosition;
        await tester.tap(find.byTooltip('Voir une démo du guidage'));
        await settle(tester);
        await tester.pump(const Duration(seconds: 4));
        expect(map.state.phase, ParkingMapPhase.guiding);
        expect(map.state.userPosition, isNot(before));

        await tester.tap(find.byTooltip('Arrêter le guidage'));
        await settle(tester);
        expect(map.state.userPosition, before);
        await _dispose(tester, map);
      });
    }

    testWidgets('la fiche de la voiture garée compte les pas', (tester) async {
      final map = await _berlin(tester, isSelected: false);
      final phone = _KnownPosition(north(80));
      await _pump(tester, map, location: phone, parked: berlin);
      expect(find.textContaining('80\u00A0m'), findsWidgets);
      phone.walkTo(north(240));
      await settle(tester);
      expect(find.textContaining('240\u00A0m'), findsWidgets);
      await _dispose(tester, map);
    });
  });

  testWidgets('le guidage garde la même carte, sans la recharger', (
    tester,
  ) async {
    final map = await _berlin(tester);
    await _pump(tester, map);
    State carte() => tester.state(find.byType(FlutterMap));
    final before = carte();
    await tester.tap(find.byTooltip('Voir une démo du guidage'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(map.state.phase, ParkingMapPhase.guiding);
    expect(carte(), same(before));
    await tester.tap(find.byTooltip('Arrêter le guidage'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(map.state.phase, ParkingMapPhase.ready);
    expect(carte(), same(before));
    await _dispose(tester, map);
  });

  testWidgets('à l’ouverture, le tour tient entre la recherche et la fiche', (
    tester,
  ) async {
    final map = await _berlin(tester);
    await _pump(tester, map);
    final steps = map.state.loop!.orderedSegments;
    expect(steps, isNotEmpty);
    for (final step in steps) {
      expect(
        _isShown(tester, step.segment.midpoint),
        isTrue,
        reason: step.segment.name,
      );
    }
    expect(_isShown(tester, berlin), isTrue, reason: 'la destination');
    // Un numéro par étape, le même que dans la liste.
    for (var step = 1; step <= steps.length; step++) {
      expect(
        find.descendant(
          of: find.byType(FlutterMap),
          matching: find.bySemanticsLabel(RegExp('^Étape $step, ')),
        ),
        findsOneWidget,
      );
    }
    await _dispose(tester, map);
  });

  testWidgets('lieu choisi clavier ouvert : même cadrage que sans clavier', (
    tester,
  ) async {
    Future<MapCamera> choose({required bool isTyping}) async {
      final map = await _berlin(tester, isSelected: false);
      await _pump(
        tester,
        map,
        recents: [_recent('Weserstraße, Berlin', berlin)],
      );
      void keyboard(double height) =>
          tester.view.viewInsets = FakeViewPadding(bottom: height);
      if (isTyping) {
        await tester.tap(find.byType(TextField));
        keyboard(336);
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.tap(find.text('Weserstraße').hitTestable());
      await tester.pump(const Duration(milliseconds: 100));
      if (isTyping) {
        // Le clavier descend peu à peu, comme sur un téléphone.
        for (final height in const [250.0, 120.0, 30.0, 0.0]) {
          keyboard(height);
          await tester.pump(const Duration(milliseconds: 60));
        }
      }
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(map.state.loop!.orderedSegments, isNotEmpty);
      expect(_isShown(tester, berlin), isTrue, reason: 'la destination');
      final camera = _camera(tester);
      await _dispose(tester, map);
      return camera;
    }

    final reference = await choose(isTyping: false);
    final afterTyping = await choose(isTyping: true);
    expect(afterTyping.zoom, closeTo(reference.zoom, 0.05));
    expect(_distance(afterTyping.center, reference.center), lessThan(15));
  });

  testWidgets('le repère de destination ne passe jamais sous la légende', (
    tester,
  ) async {
    // Toutes les rues sont au sud : le repère est en haut du cadre.
    final map = await _berlin(tester, onlyStreetsSouth: true);
    await _pump(tester, map);
    expect(
      tester.getRect(find.byType(ParkDestinationPin)).top,
      greaterThanOrEqualTo(116),
    );
    for (final step in map.state.loop!.orderedSegments) {
      expect(_isShown(tester, step.segment.midpoint), isTrue);
    }
    await _dispose(tester, map);
  });

  testWidgets('la fiche grandit : la voiture garée ne passe pas dessous', (
    tester,
  ) async {
    final map = await _berlin(tester, isSelected: false);
    await _pump(tester, map, parked: berlin, size: const Size(390, 1200));
    // 0 sous la recherche, 1 au ras de la fiche.
    double carHeight() {
      final top = tester.getRect(find.byType(TextField)).bottom;
      final car = tester.getCenter(
        find.bySemanticsLabel('Votre voiture est garée ici'),
      );
      return (car.dy - top) / (_sheetTop(tester) - top);
    }

    final before = _sheetTop(tester);
    final height = carHeight();
    expect(height, inInclusiveRange(0.3, 0.7));

    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    await tester.pumpAndSettle();
    expect(_sheetTop(tester), lessThan(before - 12), reason: 'elle a grandi');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(carHeight(), closeTo(height, 0.05));
    await _dispose(tester, map);
  });

  testWidgets('fiche déployée : la destination reste dans la bande de carte', (
    tester,
  ) async {
    final map = await _berlin(tester);
    await _pump(tester, map);
    final half = _sheetTop(tester);
    await tester.drag(
      find.textContaining('où se garer'),
      const Offset(0, -260),
    );
    await tester.pumpAndSettle();
    expect(_sheetTop(tester), lessThan(half - 60), reason: 'déployée');

    final pin = tester.getRect(find.byType(ParkDestinationPin));
    final mention = tester.getRect(
      find.bySemanticsLabel(RegExp('^Informations et licences')),
    );
    expect(
      pin.top,
      greaterThanOrEqualTo(tester.getRect(find.byType(TextField)).bottom),
    );
    expect(pin.bottom, lessThanOrEqualTo(mention.top + 1));
    // La légende laisse cette bande à la carte.
    expect(find.text('Gratuit').hitTestable(), findsNothing);
    await _dispose(tester, map);
  });

  testWidgets('garé : les boutons tiennent entre la recherche et la fiche', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final (size, scale) in const [
      (Size(390, 844), 1.0),
      (Size(390, 844), 1.8),
      (Size(375, 667), 1.0),
      (Size(360, 640), 1.8),
    ]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      final map = await _berlin(tester, isSelected: false);
      await _pump(tester, map, size: size, parked: berlin);
      void check(String reason, {required int count}) {
        final search = tester.getRect(find.byType(ParkSearchShell));
        final buttons = find.byType(ParkMapFab);
        expect(buttons, findsNWidgets(count), reason: reason);
        for (var index = 0; index < count; index++) {
          final button = tester.getRect(buttons.at(index));
          expect(button.top, greaterThan(search.bottom), reason: reason);
          expect(button.bottom, lessThan(_sheetTop(tester)), reason: reason);
          expect(button.width, greaterThanOrEqualTo(38), reason: reason);
        }
      }

      // On ne cherche plus de place : ma position, ma voiture, réglages.
      check('$size, texte ×$scale, garé', count: 3);
      // Le trajet suivant se prépare : « Places » revient.
      await tester.runAsync(
        () => map.selectDestination(at('Weserstraße, Berlin', berlin)),
      );
      await tester.pumpAndSettle();
      check('$size, texte ×$scale, trajet suivant', count: 4);
      await _dispose(tester, map);
    }
  });

  testWidgets('la mention des sources ne passe pas sous les boutons', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final scale in const [1.0, 2.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      final map = await _berlin(tester);
      await _pump(tester, map);
      final mention = tester.getRect(
        find.bySemanticsLabel(RegExp('^Informations et licences')),
      );
      final button = tester.getRect(find.byTooltip('Réglages'));
      expect(
        mention.overlaps(button),
        isFalse,
        reason: 'texte ×$scale : $mention et $button',
      );
      await _dispose(tester, map);
    }
  });

  testWidgets('glisser la carte baisse la fiche ; la poignée la relève', (
    tester,
  ) async {
    final map = await _berlin(tester);
    await _pump(tester, map);
    final open = _sheetTop(tester);
    await _dragMap(tester, const Offset(0, -60));
    final lowered = _sheetTop(tester);
    expect(lowered, greaterThan(open + 60));
    // Baissée, elle garde son titre et son action.
    expect(find.textContaining('où se garer').hitTestable(), findsOneWidget);
    expect(find.text('Y aller').hitTestable(), findsOneWidget);
    // Tout près de la destination, rien d'autre à proposer.
    expect(find.byKey(const Key('search-here')), findsNothing);

    await tester.tap(find.byKey(const Key('sheet-handle')));
    await tester.pumpAndSettle();
    expect(_sheetTop(tester), closeTo(open, 1));
    await _dispose(tester, map);
  });

  testWidgets('« Chercher ici » prend le quartier que l’on regarde', (
    tester,
  ) async {
    final map = await _berlin(tester);
    await _pump(tester, map);
    for (var i = 0; i < 4; i++) {
      await _dragMap(tester, const Offset(-120, -180));
    }
    final button = find.byKey(const Key('search-here'));
    expect(button, findsOneWidget);
    // La légende laisse la place : ce quartier n'est pas chargé.
    expect(find.text('Prix inconnu'), findsNothing);

    await tester.tap(button);
    await tester.pump();
    await tester.pump();
    final destination = map.state.destination!;
    expect(_distance(destination, berlin), greaterThan(700));
    // Au milieu de la carte visible, pas caché sous la fiche.
    expect(map.state.destinationLabel, contains('Berlin'));
    expect(find.byKey(const Key('search-here')), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(_isShown(tester, destination), isTrue);
    await _dispose(tester, map);
  });

  testWidgets('un appui long choisit le point touché', (tester) async {
    final map = await _berlin(tester, isSelected: false);
    await _pump(tester, map);
    map.updateUserPosition(berlin);
    tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .move(berlin, 16);
    await tester.pump();
    const touched = Offset(150, 300);
    final expected = _camera(tester).screenOffsetToLatLng(touched);
    await tester.longPressAt(touched);
    await tester.pump();
    await tester.pump();
    expect(_distance(map.state.destination!, expected), lessThan(3));
    expect(map.state.destinationKind, GeocodingKind.mapPoint);
    await _dispose(tester, map);
  });

  testWidgets('sans réponse sur les temps de conduite, le tour s’affiche', (
    tester,
  ) async {
    final map = await _berlin(
      tester,
      isSelected: false,
      drivingTimes: (_) => Completer<DrivingTimes?>().future,
    );
    await _pump(tester, map);
    unawaited(map.selectDestination(at('Weserstraße, Berlin', berlin)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Recherche des places…'), findsOneWidget);
    expect(find.byType(ParkStepBadge), findsNothing);

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Recherche des places…'), findsNothing);
    expect(find.byType(ParkStepBadge), findsWidgets);
    await _dispose(tester, map);
  });

  testWidgets('chaque onglet montre ses lieux, et seulement eux', (
    tester,
  ) async {
    final map = await _berlin(tester);
    await _pump(tester, map);
    expect(find.byType(ParkStepBadge), findsWidgets);
    expect(find.byType(MapPlacePill), findsNothing);
    expect(find.text('Réservé'), findsOneWidget, reason: 'la légende');

    await tester.tap(find.byKey(const Key('lens-garages')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ParkStepBadge), findsNothing);
    expect(find.byType(MapPlacePill), findsOneWidget);
    expect(find.text('Prix inconnu'), findsNothing);
    expect(
      _isShown(tester, map.state.insights!.garages.single.position),
      isTrue,
    );
    await _dispose(tester, map);
  });

  testWidgets('le parking conseillé ne cache pas la destination', (
    tester,
  ) async {
    ParkingGarage garage(String id, double north, double east) => ParkingGarage(
      id: id,
      name: id,
      position: LatLng(
        berlin.latitude + north / 111320,
        berlin.longitude + east / 67700,
      ),
      isPublic: true,
      hasFee: true,
      source: GarageSource.openStreetMap,
    );
    final map = controller(
      streets: (_) async => const [],
      spots: (_) async => const [],
      insights: (_) async => CityInsights(
        garages: [
          // Le plus proche à 90 m ; les suivants forceraient à s'éloigner.
          garage('A', 40, 80),
          garage('B', -500, 0),
          garage('C', 0, 540),
          garage('D', 560, -100),
        ],
      ),
    );
    await tester.runAsync(
      () => map.selectDestination(at('Weserstraße, Berlin', berlin)),
    );
    await _pump(tester, map);
    final best = tester.getRect(find.byType(MapPlacePill).last);
    final pin = tester.getRect(find.byType(ParkDestinationPin));
    expect(find.text('Payant'), findsWidgets);
    expect(best.overlaps(pin), isFalse, reason: '$best et $pin');
    // Ni sous les boutons, à droite.
    expect(
      best.right,
      lessThan(tester.getRect(find.byTooltip('Réglages')).left),
    );
    await _dispose(tester, map);
  });

  testWidgets('encoche, grands caractères : le parking conseillé se voit', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final scale in const [1.0, 2.7]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      final map = controller(
        streets: (_) async => const [],
        spots: (_) async => const [],
        insights: (_) async => CityInsights(
          garages: [
            ParkingGarage(
              id: 'nord',
              name: 'Nord',
              position: LatLng(berlin.latitude + 0.003, berlin.longitude),
              isPublic: true,
              hasFee: true,
              source: GarageSource.openStreetMap,
            ),
          ],
        ),
      );
      await tester.runAsync(
        () => map.selectDestination(at('Weserstraße, Berlin', berlin)),
      );
      await _pump(tester, map);
      final field = tester.getRect(find.byType(TextField));
      final best = tester.getRect(find.byType(MapPlacePill));
      expect(best.top, greaterThan(field.bottom), reason: 'texte ×$scale');
      await _dispose(tester, map);
    }
  });

  testWidgets('ni bouton ni étape sous la légende ou sous le bandeau', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final (size, scale) in const [
      (Size(390, 844), 1.0),
      (Size(390, 844), 1.8),
      (Size(360, 640), 1.0),
      (Size(360, 640), 1.8),
    ]) {
      final reason = '$size, texte ×$scale';
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      final map = await _berlin(tester);
      await _pump(tester, map, size: size);
      final legend = tester.getRect(
        find
            .ancestor(
              // Le soir, ces rues deviennent gratuites.
              of: find.byWidgetPredicate(
                (widget) =>
                    widget is Text &&
                    const {'Payant', 'Gratuit'}.contains(widget.data),
              ),
              matching: find.byType(ParkGlass),
            )
            .first,
      );
      final locate = tester.getRect(find.byTooltip('Afficher ma position'));
      expect(legend.overlaps(locate), isFalse, reason: reason);
      final steps = find.descendant(
        of: find.byType(FlutterMap),
        matching: find.byType(ParkStepBadge),
      );
      expect(steps, findsWidgets, reason: reason);
      for (var index = 0; index < steps.evaluate().length; index++) {
        final step = tester.getRect(steps.at(index));
        expect(legend.overlaps(step), isFalse, reason: '$reason : $step');
      }

      await tester.tap(find.byTooltip('Voir une démo du guidage'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final banner = tester.getRect(find.byType(ParkNavBanner));
      final overview = tester.getRect(find.byTooltip('Voir tout l’itinéraire'));
      final bar = tester.getRect(find.byType(ParkNavBottomBar));
      expect(overview.top, greaterThanOrEqualTo(banner.bottom), reason: reason);
      expect(overview.bottom, lessThanOrEqualTo(bar.top), reason: reason);
      expect(tester.takeException(), isNull, reason: reason);
      await _dispose(tester, map);
    }
  });

  testWidgets('fin de la démonstration : la carte revient sur le tour', (
    tester,
  ) async {
    final map = await _berlin(tester);
    await _pump(tester, map);
    final before = _camera(tester);
    await tester.tap(find.byTooltip('Voir une démo du guidage'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(map.state.phase, ParkingMapPhase.guiding);
    // La carte suit le véhicule, loin du cadrage d'origine.
    await tester.pump(const Duration(seconds: 4));
    expect(_camera(tester).zoom, greaterThan(before.zoom));

    await tester.tap(find.byTooltip('Arrêter le guidage'));
    await tester.pump();
    expect(map.state.phase, ParkingMapPhase.ready);
    // D'un seul élan : un second cadrage la ferait hésiter en chemin.
    var left = double.infinity;
    for (var frame = 0; frame < 20 && left > 1; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
      final meters = _distance(_camera(tester).center, before.center);
      expect(meters, lessThan(left));
      left = meters;
    }
    await tester.pump(const Duration(seconds: 1));
    final after = _camera(tester);
    expect(_distance(after.center, before.center), lessThan(40));
    expect(after.zoom, closeTo(before.zoom, 0.3));
    expect(after.rotation % 360, closeTo(0, 0.01));
    for (final step in map.state.loop!.orderedSegments) {
      expect(_isShown(tester, step.segment.midpoint), isTrue);
    }
    await _dispose(tester, map);
  });

  testWidgets('choisir une heure d’arrivée relit toute la carte', (
    tester,
  ) async {
    final map = await _berlin(tester);
    await _pump(tester, map);
    await tester.tap(find.byTooltip('Changer l’heure d’arrivée'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('arrival-3')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('arrival-sheet')), findsNothing);
    expect(map.state.plannedArrival!.hour, 3);
    expect(find.text('Maintenant'), findsNothing);
    expect(find.textContaining('3\u00A0h'), findsWidgets);

    await tester.tap(find.byTooltip('Changer l’heure d’arrivée'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('arrival-now')));
    await tester.pumpAndSettle();
    expect(map.state.isNow, isTrue);
    expect(find.text('Maintenant'), findsOneWidget);
    await _dispose(tester, map);
  });

  testWidgets('toucher une rue de la liste ouvre sa règle', (tester) async {
    final map = await _berlin(tester);
    await _pump(tester, map);
    final row = find.byType(ParkStreetRow).first;
    final option = tester.widget<ParkStreetRow>(row).option;
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    final sheet = find.byKey(const Key('curb-spot-sheet'));
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.textContaining(option.name)),
      findsWidgets,
    );
    // Le même nombre de places que sur la ligne touchée.
    expect(
      find.descendant(
        of: sheet,
        matching: find.textContaining('${option.places}'),
      ),
      findsWidgets,
    );
    await _dispose(tester, map);
  });

  testWidgets('grand écran : la fiche sur le côté, sous la recherche', (
    tester,
  ) async {
    final map = await _berlin(tester);
    await _pump(tester, map, size: const Size(1280, 800));
    final panel = tester.getRect(find.byType(ParkMapPanelSurface));
    expect(panel.width, lessThanOrEqualTo(420));
    expect(panel.top, greaterThanOrEqualTo(8));
    expect(panel.bottom, lessThanOrEqualTo(800));
    // Rien n'est caché sous elle.
    for (final step in map.state.loop!.orderedSegments) {
      final offset = _camera(
        tester,
      ).latLngToScreenOffset(step.segment.midpoint);
      expect(panel.contains(offset), isFalse, reason: step.segment.name);
    }
    // Sur un grand écran, faire glisser la carte ne cache pas la fiche.
    final gesture = await tester.startGesture(
      const Offset(700, 300),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(-40, 0));
    await gesture.moveBy(const Offset(-40, 0));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(ParkStreetRow).hitTestable(), findsWidgets);
    await _dispose(tester, map);
  });

  testWidgets('carte « Places » ailleurs qu’à Paris : trottoirs et légende', (
    tester,
  ) async {
    final map = await _berlin(tester);
    map.toggleLegalLayer();
    await _pump(tester, map);
    expect(find.byKey(const Key('spots-panel')), findsOneWidget);
    expect(find.byType(ParkSpotFilterBar), findsOneWidget);
    expect(find.text('Touchez un trottoir pour lire sa règle'), findsOneWidget);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('spots-panel')), findsNothing);
    expect(find.textContaining('où se garer'), findsOneWidget);
    await _dispose(tester, map);
  });
}
