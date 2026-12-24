import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart' show FlutterMap, TileLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/course.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/route_via.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/scene3d/city_scene.dart';
import 'package:parking_app/scene3d/city_scene_controller.dart';
import 'package:parking_app/scene3d/drive_camera.dart';
import 'package:parking_app/scene3d/scene_camera.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/location_service.dart';
import 'package:parking_app/services/parking_reminder_service.dart';
import 'package:parking_app/services/parking_session_store.dart';
import 'package:parking_app/services/parking_timer_store.dart';
import 'package:parking_app/services/routing_service.dart';
import 'package:parking_app/services/saved_places_store.dart';
import 'package:parking_app/widgets/park_compass_needle.dart';
import 'package:parking_app/widgets/park_nav_banner.dart';
import 'package:parking_app/widgets/park_route_tag.dart';
import 'package:parking_app/widgets/park_sheet_parts.dart';
import 'package:parking_app/widgets/park_speedometer.dart';
import 'package:parking_app/widgets/widgets.dart';

import 'support/city.dart';
import 'support/speech.dart';
import 'support/world.dart';

const _destination = LatLng(48.8566, 2.3522);
const _garage = LatLng(48.8580, 2.3540);
const _phone = Size(390, 844);

/// GPS piloté par le test.
class _Gps implements LocationService {
  final _samples = StreamController<LocationSample>.broadcast();
  LatLng position = _destination;
  double accuracy = 5;

  LocationSample _sample({double speed = 0, double heading = 0}) =>
      LocationSample(
        position: position,
        timestamp: DateTime.now(),
        accuracyMeters: accuracy,
        speedMetersPerSecond: speed,
        headingDegrees: heading,
      );

  void moveTo(LatLng to, {double speed = 8, double heading = 90}) {
    position = to;
    _samples.add(_sample(speed: speed, heading: heading));
  }

  @override
  Future<LocationResult> current() async => LocationResult.success(_sample());
  @override
  Future<bool> openSettings() async => true;
  @override
  Stream<LocationSample> watch() => _samples.stream;
}

class _Session implements ParkingSessionStore {
  _Session([this.position]);

  LatLng? position;

  @override
  Future<void> clear() async => position = null;
  @override
  Future<ParkedSession?> load() async => switch (position) {
    final parked? => ParkedSession(
      position: parked,
      parkedAt: now.subtract(const Duration(minutes: 5)),
    ),
    null => null,
  };
  @override
  Future<void> save(
    LatLng position,
    DateTime parkedAt, {
    bool sharedWithCommunity = false,
  }) async => this.position = position;
}

/// Vers l'est jusqu'à la longitude d'arrivée, puis droit dessus.
Future<DrivingRoute?> _route(List<LatLng> waypoints, {Course? course}) async {
  final start = waypoints.first;
  final end = waypoints.last;
  final corner = LatLng(start.latitude, end.longitude);
  const distance = Distance();
  RouteStep step(String text, String maneuver, LatLng at, double meters) =>
      RouteStep(
        instruction: text,
        maneuver: maneuver,
        location: at,
        durationSeconds: meters / 8,
        distanceMeters: meters,
        streetName: maneuver == 'arrive' ? null : '神宮通り',
      );
  final (first, second) = (distance(start, corner), distance(corner, end));
  return DrivingRoute(
    points: [start, corner, end],
    durationSeconds: (first + second) / 8,
    distanceMeters: first + second,
    steps: [
      step('Démarrez', 'depart', start, first),
      step('Tournez à gauche sur 神宮通り', 'turn:left', corner, second),
      step('Vous êtes arrivé', 'arrive', end, 0),
    ],
  );
}

class _World {
  _World({LatLng? parked, this.clock}) : session = _Session(parked);

  /// L'heure qu'il est dans la ville, où le soleil s'y trouve.
  final DateTime Function()? clock;

  final gps = _Gps();
  final speech = RecordingSpeech();
  final _Session session;
  final server = FakeCityServer();
  late final scene = CitySceneController(tiles: server.store(), clock: clock);

  /// Retient tout ce qu'on sait d'une destination.
  Completer<void>? places;

  late final ParkingMapController map = controller(
    streets: (center) async {
      await places?.future;
      return [
        StreetSegment(
          id: 7,
          name: 'RUE DE TEST',
          highwayType: 'residential',
          knownCapacity: 5,
          points: [center, LatLng(center.latitude, center.longitude + 0.0008)],
        ),
      ];
    },
    spots: (center) async {
      await places?.future;
      return [
        ParkingSpot(
          regime: ParkingRegime.payant,
          points: [
            LatLng(center.latitude - 0.0008, center.longitude - 0.0010),
            LatLng(center.latitude - 0.0008, center.longitude + 0.0010),
          ],
          streetName: 'RUE DU TROTTOIR',
        ),
      ];
    },
    route: _route,
    paths: (from, to, {headingDegrees, avoidsTolls = false}) async => [],
    routeThrough:
        (waypoints, {course, List<RouteVia> through = const []}) async => null,
    insights: (_) async {
      await places?.future;
      return const CityInsights(
        garages: [
          ParkingGarage(
            id: 'g',
            name: 'Parking Bastille',
            position: _garage,
            isPublic: true,
          ),
        ],
      );
    },
  );

  Future<void> show(
    WidgetTester tester, {
    Size size = _phone,
    bool hasDestination = true,
    AppSettings settings = const AppSettings(onboardingSeen: true),
    bool settles = true,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    if (hasDestination) {
      await map.selectDestination(at('Rue de Test, Paris', _destination));
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: ParkRadarTheme.light,
        home: MapScreen(
          controller: map,
          scene: scene,
          locationService: gps,
          parkingSessionStore: session,
          speechEngine: speech,
          timerStore: InMemoryParkingTimerStore(),
          reminderScheduler: const NoopParkingReminderScheduler(),
          settingsStore: InMemoryAppSettingsStore(settings),
          savedPlacesStore: InMemorySavedPlacesStore(),
        ),
      ),
    );
    if (settles) await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    map.dispose();
    scene.dispose();
    await tester.pump(const Duration(seconds: 3));
  }

  /// Place d'un lieu dans la ville en relief.
  Offset placeOf(WidgetTester tester, LatLng point) {
    final frame = scene.frame!;
    final size = tester.getSize(find.byType(CityScene));
    return Projection(
      scene.camera,
      size,
    ).toScreen(frame.x(point.longitude), frame.y(point.latitude))!;
  }
}

double _sheetTop(WidgetTester tester) =>
    tester.getTopLeft(find.byType(ParkMapPanelSurface)).dy;

/// Vrai si la carte à plat se dessine.
bool _isFlatMapDrawn(WidgetTester tester) => !tester
    .widget<Offstage>(
      find
          .ancestor(
            of: find.byType(FlutterMap, skipOffstage: false),
            matching: find.byType(Offstage, skipOffstage: false),
          )
          .first,
    )
    .offstage;

void main() {
  testWidgets('la ville en relief remplace la carte à plat', (tester) async {
    final world = _World();
    await world.show(tester);

    expect(world.scene.opacity, 1);
    expect(_isFlatMapDrawn(tester), isFalse);
    // La destination et le lieu conseillé se voient, au-dessus de la fiche.
    final place = world.placeOf(tester, _destination);
    expect(place.dy, inExclusiveRange(90, _sheetTop(tester)));
    expect(place.dx, inExclusiveRange(20, 370));
    expect(world.scene.content.beacons, hasLength(1));
    expect(world.scene.content.ribbons, isNotEmpty);
    await world.close(tester);
  });

  testWidgets('d’un quartier à l’autre, la vue ne survole pas du vide', (
    tester,
  ) async {
    // Assez près pour que la carte y glisse, trop loin pour que la ville soit
    // chargée en chemin.
    const villette = LatLng(48.8938, 2.3902);
    final world = _World();
    await world.show(tester, hasDestination: false);
    await tester.tap(find.byTooltip('Afficher ma position'));
    await tester.pumpAndSettle();
    final answers = world.server.hold();
    final places = world.places = Completer<void>();

    unawaited(world.map.selectDestination(at('La Villette', villette)));
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // La fiche a changé, la carte attend la ville où elle va.
    expect(world.map.state.destination, villette);
    double gap() => const Distance()(
      world.scene.frame!.toLatLng(world.scene.camera.x, world.scene.camera.y),
      villette,
    );
    expect(gap(), greaterThan(4000));
    expect(world.scene.opacity, 1);

    answers.complete();
    final gaps = <double>[];
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
      gaps.add(gap());
    }
    // Ici ou là-bas, jamais entre les deux.
    expect(gaps.where((meters) => meters > 700 && meters < 4000), isEmpty);
    expect(gaps.last, lessThan(700));
    expect(world.scene.opacity, 1);
    places.complete();
    await tester.pumpAndSettle();
    await world.close(tester);
  });

  group('en attendant la ville', () {
    final flatTiles = find.byType(TileLayer, skipOffstage: false);

    testWidgets('la carte à plat ne télécharge rien', (tester) async {
      final world = _World();
      final release = world.server.hold();
      await world.show(tester, settles: false);
      for (var frame = 0; frame < 15; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(world.scene.opacity, 0);
      expect(flatTiles, findsNothing);

      release.complete();
      // La ville se fond : toujours rien à demander derrière elle.
      for (var frame = 0; frame < 40; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (world.scene.opacity == 1) break;
        expect(flatTiles, findsNothing);
      }
      expect(world.scene.opacity, 1);
      await world.close(tester);
    });

    testWidgets('deux secondes, pas plus', (tester) async {
      final world = _World();
      final release = world.server.hold();
      await world.show(tester, settles: false);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 2100));
      expect(flatTiles, findsOneWidget);
      expect(_isFlatMapDrawn(tester), isTrue);
      release.complete();
      await world.close(tester);
    });

    testWidgets('« Ville en 3D » coupée : elle s’affiche tout de suite', (
      tester,
    ) async {
      final world = _World();
      await world.show(
        tester,
        settings: const AppSettings(onboardingSeen: true, prefersFlatMap: true),
      );
      expect(flatTiles, findsOneWidget);
      await world.close(tester);
    });
  });

  testWidgets('sans tuiles, la carte à plat reste là', (tester) async {
    final world = _World();
    world.server.status = 503;
    await world.show(tester);

    expect(world.scene.opacity, 0);
    expect(_isFlatMapDrawn(tester), isTrue);
    await world.close(tester);
  });

  testWidgets('après une coupure, la ville revient d’elle-même', (
    tester,
  ) async {
    final world = _World();
    world.server.status = 503;
    await world.show(tester);
    expect(_isFlatMapDrawn(tester), isTrue);

    world.server.status = 200;
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(world.scene.opacity, 1);
    expect(_isFlatMapDrawn(tester), isFalse);
    await world.close(tester);
  });

  testWidgets('« Ville en 3D » se coupe dans les réglages', (tester) async {
    final world = _World();
    await world.show(
      tester,
      settings: const AppSettings(onboardingSeen: true, prefersFlatMap: true),
    );

    expect(find.byType(CityScene), findsNothing);
    expect(_isFlatMapDrawn(tester), isTrue);
    await world.close(tester);
  });

  testWidgets('la ville coupée ne demande plus rien', (tester) async {
    final world = _World();
    world.server.status = 503;
    await world.show(tester);
    await tester.tap(find.byTooltip('Réglages'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ville en 3D'));
    await tester.tap(find.text('Ville en 3D'));
    await tester.pumpAndSettle();
    expect(find.byType(CityScene), findsNothing);

    final asked = world.server.tileRequests.length;
    expect(asked, isPositive);
    await tester.pump(const Duration(minutes: 1));
    expect(world.server.tileRequests, hasLength(asked));
    await world.close(tester);
  });

  testWidgets('les repères et les trottoirs se touchent dans la ville', (
    tester,
  ) async {
    final world = _World();
    await world.show(tester);

    // Le trottoir payant, au sud de la destination.
    final curb = LatLng(
      _destination.latitude - 0.0008,
      _destination.longitude - 0.0004,
    );
    await tester.tapAt(world.placeOf(tester, curb));
    // Le temps de savoir que ce n'est pas un double toucher.
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Rue du Trottoir'),
      ),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(195, 20));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('lens-garages')));
    await tester.pumpAndSettle();
    final garage = world.placeOf(tester, _garage);
    expect(garage.dy, inExclusiveRange(90, _sheetTop(tester)));
    await tester.tapAt(garage - const Offset(0, 14));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('garage-sheet')), findsOneWidget);
    await world.close(tester);
  });

  testWidgets('aperçu : la fiche se baisse et tout le trajet se voit', (
    tester,
  ) async {
    final world = _World();
    world.gps.position = LatLng(
      _destination.latitude - 0.004,
      _destination.longitude - 0.005,
    );
    await world.show(tester);
    world.map.updateUserPosition(world.gps.position);
    await tester.pumpAndSettle();
    final before = _sheetTop(tester);

    await tester.tap(find.byTooltip('Prévisualiser la boucle'));
    await tester.pumpAndSettle();
    expect(world.map.state.phase, ParkingMapPhase.preview);
    expect(_sheetTop(tester), greaterThan(before + 60));
    for (final point in world.map.state.route!.points) {
      final place = world.placeOf(tester, point);
      expect(place.dx, inInclusiveRange(0, _phone.width));
      expect(place.dy, inInclusiveRange(60, _sheetTop(tester)));
    }
    expect(world.scene.frameFor(reach: 620).route, isNotNull);
    await world.close(tester);
  });

  group('conduite', () {
    LatLng onRoute(double part) => LatLng(
      _destination.latitude,
      _destination.longitude +
          (_garage.longitude - _destination.longitude) * part,
    );

    /// Part vers le parking, depuis la destination.
    Future<void> start(WidgetTester tester, _World world) async {
      for (final button in [
        find.byKey(const Key('lens-garages')),
        find.text('Aller au parking Bastille'),
      ]) {
        await tester.ensureVisible(button);
        await tester.pump();
        await tester.tap(button);
        await tester.pumpAndSettle();
      }
    }

    testWidgets('la caméra suit la voiture jusqu’au parking', (tester) async {
      final world = _World();
      await world.show(tester);
      await start(tester, world);
      expect(world.map.state.phase, ParkingMapPhase.guiding);
      expect(world.scene.isFollowing, isTrue);
      expect(world.scene.camera.pitch, greaterThan(45));

      // Une mesure par seconde à 30 km/h, puis un feu rouge.
      for (var part = 0.06; part < 0.6; part += 0.06) {
        world.gps.moveTo(onRoute(part));
        await tester.pump();
        for (var image = 0; image < 10; image++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
      world.gps.moveTo(onRoute(0.6), speed: 0);
      await tester.pumpAndSettle();
      final car = world.scene.frameFor(reach: 620).car!;
      final frame = world.scene.frame!;
      expect(car.x, closeTo(frame.x(onRoute(0.6).longitude), 3));
      expect(car.bearing, closeTo(90, 3));
      // Elle roule au-dessus de la barre du bas, au milieu.
      final place = Projection(
        world.scene.camera,
        _phone,
      ).toScreen(car.x, car.y)!;
      expect(place.dx, closeTo(195, 12));
      expect(place.dy, lessThan(_sheetTop(tester)));

      // Le nom que la carte connaît, à l'écran comme à la voix.
      expect(
        find.descendant(
          of: find.byType(ParkNavBanner),
          matching: find.text('Jingu-dori'),
        ),
        findsOneWidget,
      );
      expect(world.speech.spoken.join(' '), contains('sur Jingu-dori'));

      // On regarde ailleurs, puis on revient à la voiture.
      await tester.timedDragFrom(
        const Offset(195, 400),
        const Offset(120, 60),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
      expect(world.scene.isFollowing, isFalse);
      await tester.tap(find.byTooltip('Recentrer sur ma position'));
      await tester.pumpAndSettle();
      expect(world.scene.isFollowing, isTrue);

      // Tout l'itinéraire d'un coup d'œil, sans quitter la ville.
      await tester.tap(find.byTooltip('Voir tout l’itinéraire'));
      await tester.pumpAndSettle();
      expect(world.scene.isFollowing, isFalse);
      expect(world.scene.isDriving, isTrue);
      final end = world.placeOf(tester, _garage);
      expect(end.dy, inInclusiveRange(60, _sheetTop(tester)));
      await tester.tap(find.byTooltip('Recentrer sur ma position'));
      await tester.pumpAndSettle();

      world.gps.moveTo(_garage, speed: 0, heading: 0);
      await tester.pumpAndSettle();
      expect(world.scene.shot, DriveShot.arrived);
      expect(find.text('Vous êtes arrivé'), findsOneWidget);
      await world.close(tester);
    });

    for (final (name, hour, isDark) in const [
      ('de jour', 11, false),
      ('de nuit', 23, true),
    ]) {
      testWidgets('$name, la vue d’ensemble garde la lumière de la ville', (
        tester,
      ) async {
        final world = _World(clock: () => DateTime.utc(2026, 6, 21, hour));
        // Assez loin pour que la vue d'ensemble se fasse sur la carte à plat.
        world.gps.position = LatLng(
          _destination.latitude + 0.05,
          _destination.longitude,
        );
        await world.show(tester);
        await start(tester, world);
        void expectLight(String reason) {
          final bars = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.byWidgetPredicate(
              (widget) => widget is AnnotatedRegion<SystemUiOverlayStyle>,
            ),
          );
          expect(
            bars.value,
            isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
            reason: reason,
          );
          final map = tester.widget<FlutterMap>(
            find.byType(FlutterMap, skipOffstage: false),
          );
          expect(
            map.options.backgroundColor.computeLuminance(),
            isDark ? lessThan(0.1) : greaterThan(0.7),
            reason: reason,
          );
        }

        expect(_isFlatMapDrawn(tester), isFalse);
        expectLight('derrière la voiture');
        await tester.tap(find.byTooltip('Voir tout l’itinéraire'));
        await tester.pumpAndSettle();
        expect(_isFlatMapDrawn(tester), isTrue);
        expectLight('vue d’ensemble');
        await world.close(tester);
      });
    }

    testWidgets('sur tablette, la voiture reste hors de la fiche', (
      tester,
    ) async {
      final world = _World();
      const tablet = Size(1180, 820);
      await world.show(tester, size: tablet);
      await start(tester, world);
      world.gps.moveTo(onRoute(0.3));
      await tester.pumpAndSettle();

      final car = world.scene.frameFor(reach: 620).car!;
      final place = Projection(
        world.scene.camera,
        tablet,
      ).toScreen(car.x, car.y)!;
      final sheet = tester.getRect(find.byType(ParkMapPanelSurface));
      expect(place.dx, lessThan(sheet.left - 60));
      await world.close(tester);
    });

    testWidgets('téléphone couché puis redressé : la voiture reste en vue', (
      tester,
    ) async {
      final world = _World();
      await world.show(tester);
      await start(tester, world);
      world.gps.moveTo(onRoute(0.3));
      await tester.pumpAndSettle();

      for (final size in const [Size(844, 390), _phone]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        world.gps.moveTo(onRoute(size == _phone ? 0.4 : 0.35));
        await tester.pumpAndSettle();
        expect(world.scene.isFollowing, isTrue, reason: '$size');
        final car = world.scene.frameFor(reach: 620).car!;
        final place = Projection(
          world.scene.camera,
          size,
        ).toScreen(car.x, car.y)!;
        final sheet = tester.getRect(find.byType(ParkMapPanelSurface));
        final banner = tester.getRect(find.byType(ParkNavBanner));
        expect(place.dy, greaterThan(banner.bottom), reason: '$size');
        if (size == _phone) {
          expect(place.dy, lessThan(sheet.top));
        } else {
          expect(place.dx, lessThan(sheet.left - 40));
        }
        // Aucun nom de rue ne s'écrit sous le bouton de vue d'ensemble.
        final button = tester.getCenter(
          find.byTooltip('Voir tout l’itinéraire'),
        );
        final obstacles = tester
            .widget<CityScene>(find.byType(CityScene))
            .obstacles!();
        expect(
          obstacles.any((taken) => taken.contains(button)),
          isTrue,
          reason: '$size',
        );
      }
      await world.close(tester);
    });

    testWidgets('téléphone couché : la vue d’ensemble tient tout entière', (
      tester,
    ) async {
      const size = Size(844, 390);
      final world = _World();
      await world.show(tester, size: size);
      await start(tester, world);
      world.gps.moveTo(onRoute(0.1), speed: 0);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Voir tout l’itinéraire'));
      await tester.pumpAndSettle();

      expect(world.scene.isFollowing, isFalse);
      final taken = [
        for (final widget in [
          ParkNavBanner,
          ParkMapPanelSurface,
          ParkSpeedometer,
          // Il arrive après coup, au bout de la rangée.
          ParkRouteChoicesNote,
        ])
          tester.getRect(find.byType(widget)),
        tester.getRect(find.byTooltip('Recentrer sur ma position')),
      ];
      for (final point in [onRoute(0.1), onRoute(0.5), onRoute(1), _garage]) {
        final place = world.placeOf(tester, point);
        expect(
          (Offset.zero & size).deflate(12).contains(place),
          isTrue,
          reason: '$point : $place',
        );
        for (final rect in taken) {
          expect(
            rect.contains(place),
            isFalse,
            reason: '$point : $place, $rect',
          );
        }
      }
      await world.close(tester);
    });

    testWidgets('petit téléphone couché : la rue se lit, la voiture aussi', (
      tester,
    ) async {
      const small = Size(667, 375);
      final world = _World();
      await world.show(tester, size: small);
      await start(tester, world);
      world.gps.moveTo(onRoute(0.3));
      await tester.pumpAndSettle();

      final car = world.scene.frameFor(reach: 620).car!;
      final place = Projection(
        world.scene.camera,
        small,
      ).toScreen(car.x, car.y)!;
      final sheet = tester.getRect(find.byType(ParkMapPanelSurface));
      final button = tester.getRect(find.byTooltip('Voir tout l’itinéraire'));
      expect(place.dx - button.right, greaterThan(40));
      expect(sheet.left - place.dx, greaterThan(40));
      expect(
        tester.getSize(find.byType(ParkNavBanner)).width,
        greaterThan(270),
      );
      await world.close(tester);
    });

    testWidgets('téléphone couché : l’avis du GPS ne couvre aucun bouton', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final world = _World()..gps.accuracy = 90;
      await world.show(tester, size: const Size(844, 390));
      await start(tester, world);

      final notice = tester.getRect(find.textContaining('GPS imprécis'));
      for (final finder in [
        find.byTooltip('Voir tout l’itinéraire'),
        find.byType(ParkSpeedometer),
      ]) {
        final button = tester.getRect(finder);
        expect(button.top, greaterThan(notice.bottom + 6), reason: '$finder');
      }
      await world.close(tester);
    });

    testWidgets('l’arrêter rend la vue de la ville', (tester) async {
      final world = _World();
      await world.show(tester);
      await start(tester, world);
      await tester.tap(find.byTooltip('Arrêter le guidage'));
      await tester.pumpAndSettle();

      expect(world.scene.isDriving, isFalse);
      expect(world.scene.leads, isFalse);
      expect(world.scene.camera.bearing, closeTo(0, 0.01));
      expect(world.scene.frameFor(reach: 620).car, isNull);
      await world.close(tester);
    });
  });

  testWidgets('voiture garée : la ville s’ouvre sur elle', (tester) async {
    const parked = LatLng(48.8600, 2.3600);
    final world = _World(parked: parked);
    await world.show(tester, hasDestination: false);

    expect(find.text('Stationnement enregistré'), findsOneWidget);
    final place = world.placeOf(tester, parked);
    expect(place.dx, closeTo(195, 60));
    expect(place.dy, inExclusiveRange(80, _sheetTop(tester)));

    await tester.timedDragFrom(
      const Offset(195, 300),
      const Offset(-300, 0),
      const Duration(milliseconds: 200),
    );
    await tester.pumpAndSettle();
    expect(world.placeOf(tester, parked).dx, lessThan(0));
    await tester.tap(find.byTooltip('Voir ma voiture'));
    await tester.pumpAndSettle();
    expect(world.placeOf(tester, parked).dx, closeTo(195, 60));
    await world.close(tester);
  });

  testWidgets('clavier ouvert puis fermé : la ville se retrouve en place', (
    tester,
  ) async {
    const parked = LatLng(48.8540, 2.3560);
    final world = _World(parked: parked);
    await world.show(tester);

    Future<void> note(Finder button, String text) async {
      Future<void> keyboard(List<double> heights) async {
        for (final height in heights) {
          tester.view.viewInsets = FakeViewPadding(bottom: height);
          await tester.pump(const Duration(milliseconds: 60));
        }
      }

      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump(const Duration(milliseconds: 100));
      await keyboard(const [90, 220, 310, 336]);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, text);
      await tester.tap(find.text('Enregistrer'));
      await tester.pump(const Duration(milliseconds: 60));
      await keyboard(const [250, 120, 30, 0]);
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
    }

    await note(find.text('Ajouter un repère'), 'Niveau 2');
    final car = world.placeOf(tester, parked);
    final destination = world.placeOf(tester, _destination);
    expect(car.dy, lessThan(_sheetTop(tester) - 20));
    // Le même cadrage qu'avant : la carte à plat n'a pas bougé.
    await note(find.byTooltip('Modifier le repère'), 'Niveau 3');
    expect(
      (world.placeOf(tester, parked) - car).distance,
      lessThan(2),
      reason: 'la voiture',
    );
    expect(
      (world.placeOf(tester, _destination) - destination).distance,
      lessThan(2),
      reason: 'la destination',
    );
    await world.close(tester);
  });

  testWidgets('téléphone tourné : ce qu’on regardait reste en vue', (
    tester,
  ) async {
    const parked = LatLng(48.8540, 2.3560);
    final world = _World(parked: parked);
    await world.show(tester);

    Future<void> turn(Size size, FakeViewPadding notch) async {
      tester.view
        ..physicalSize = size
        ..padding = notch;
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
    }

    /// Ni sous un bouton, ni sous la recherche, ni sous la fiche.
    void expectInView(LatLng point, String reason) {
      final place = world.placeOf(tester, point);
      final free = Offset.zero & tester.getSize(find.byType(CityScene));
      expect(free.contains(place), isTrue, reason: '$reason : $place');
      for (final hidden in [
        find.byType(ParkMapPanelSurface),
        find.byType(ParkSearchShell),
        find.byType(ParkMapFab),
      ]) {
        for (var i = 0; i < hidden.evaluate().length; i++) {
          final rect = tester.getRect(hidden.at(i));
          expect(rect.contains(place), isFalse, reason: '$reason : $place');
        }
      }
    }

    void expectBothInView(String moment) {
      expectInView(parked, '$moment, la voiture');
      expectInView(_destination, '$moment, la destination');
    }

    expectBothInView('debout');
    const lying = Size(844, 390);
    const sideNotch = FakeViewPadding(left: 47, right: 47, bottom: 21);
    await turn(lying, sideNotch);
    expect(find.byKey(const ValueKey('park-map-panel-side')), findsOneWidget);
    expectBothInView('couché');
    await tester.tap(find.byTooltip('Voir ma voiture'));
    await tester.pumpAndSettle();
    expectInView(parked, 'couché, « Voir ma voiture »');
    await turn(_phone, const FakeViewPadding(top: 47, bottom: 34));
    expectBothInView('redressé');

    // La carte où l'on veut : elle y reste.
    await tester.timedDragFrom(
      const Offset(195, 250),
      const Offset(-120, 0),
      const Duration(milliseconds: 200),
    );
    await tester.pumpAndSettle();
    LatLng looked() {
      final (x, y) = Projection(
        world.scene.camera,
        tester.getSize(find.byType(CityScene)),
      ).toGround(world.scene.visible!.center)!;
      return world.scene.frame!.toLatLng(x, y);
    }

    final chosen = looked();
    await turn(lying, sideNotch);
    expect(const Distance()(looked(), chosen), lessThan(60));
    final again = looked();
    await turn(_phone, const FakeViewPadding(top: 47, bottom: 34));
    expect(const Distance()(looked(), again), lessThan(60));
    await world.close(tester);
  });

  testWidgets('téléphone couché : le message tient entre boutons et fiche', (
    tester,
  ) async {
    final world = _World(parked: const LatLng(48.8540, 2.3560));
    tester.view.padding = const FakeViewPadding(left: 47, right: 47);
    await world.show(tester, size: const Size(844, 390), hasDestination: false);
    await tester.ensureVisible(find.text('Je libère ma place'));
    await tester.pump();
    await tester.tap(find.text('Je libère ma place'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
    final text = tester.getRect(find.text('Place libérée.'));
    final undo = tester.getRect(find.text('Annuler'));
    final buttons = tester.getRect(find.byTooltip('Réglages'));
    final panel = tester.getRect(find.byType(ParkMapPanelSurface));
    expect(text.left, greaterThan(buttons.right));
    expect(undo.right, lessThan(panel.left));
    expect(undo.right - text.left, greaterThan(180), reason: 'assez large');
    await world.close(tester);
  });

  testWidgets('petit téléphone couché : l’action du moment reste à portée', (
    tester,
  ) async {
    final world = _World(parked: const LatLng(48.8540, 2.3560));
    await world.show(tester, size: const Size(667, 375));
    expect(find.byType(ParkMainAction).hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text('Je libère ma place'));
    await tester.pump();
    expect(find.text('Je libère ma place').hitTestable(), findsOneWidget);
    await world.close(tester);
  });

  testWidgets('téléphone couché : aucun nom de rue sous la recherche', (
    tester,
  ) async {
    final world = _World(parked: const LatLng(48.8540, 2.3560));
    await world.show(tester, size: const Size(844, 390), hasDestination: false);
    final obstacles = tester
        .widget<CityScene>(find.byType(CityScene))
        .obstacles!();
    for (final finder in [
      find.byType(ParkSearchShell),
      find.textContaining('OpenStreetMap'),
      find.byTooltip('Réglages'),
    ]) {
      final place = tester.getRect(finder);
      expect(
        obstacles.any((taken) => taken.inflate(1).contains(place.center)),
        isTrue,
        reason: '$finder',
      );
    }
    await world.close(tester);
  });

  testWidgets('la carte s’ouvre sur la voiture, au milieu de ce qui se voit', (
    tester,
  ) async {
    const parked = LatLng(48.8540, 2.3560);
    for (final size in const [_phone, Size(844, 390), Size(1024, 768)]) {
      final world = _World(parked: parked);
      await world.show(tester, size: size, hasDestination: false);
      final panel = tester.getRect(find.byType(ParkMapPanelSurface));
      final isSide = size != _phone;
      final search = tester.getRect(find.byType(ParkSearchShell)).bottom;
      final middle = isSide
          ? Offset((64 + panel.left - 24) / 2, size.height / 2)
          : Offset(size.width / 2, (search + panel.top) / 2);
      final place = world.placeOf(tester, parked);
      expect(place.dx, closeTo(middle.dx, 20), reason: '$size');
      expect(place.dy, closeTo(middle.dy, 40), reason: '$size');
      await world.close(tester);
    }
  });

  testWidgets('« Afficher ma position » la montre au-dessus de la fiche', (
    tester,
  ) async {
    final world = _World();
    await world.show(tester, hasDestination: false);
    const here = LatLng(48.8590, 2.3570);
    world.gps.position = here;
    await tester.tap(find.byTooltip('Afficher ma position'));
    await tester.pumpAndSettle();
    final place = world.placeOf(tester, here);
    final top = tester.getRect(find.byType(ParkSearchShell)).bottom;
    expect(place.dx, closeTo(195, 20));
    expect(place.dy, closeTo((top + _sheetTop(tester)) / 2, 40));
    await world.close(tester);
  });

  testWidgets('la boussole remet le nord en haut', (tester) async {
    final world = _World();
    await world.show(tester);
    expect(find.byType(ParkCompassNeedle), findsNothing);

    world.scene.moveTo(world.scene.camera.copyWith(bearing: 70));
    // Le geste rend la vue à la carte à plat ; ici, on le rend à sa place.
    final view = world.scene.flatView!;
    tester.widget<CityScene>(find.byType(CityScene)).onCamera!(
      view,
      byHand: true,
    );
    await tester.pumpAndSettle();
    expect(find.byType(ParkCompassNeedle), findsOneWidget);

    await tester.tap(find.byTooltip('Remettre le nord en haut'));
    await tester.pumpAndSettle();
    expect(world.scene.camera.bearing % 360, closeTo(0, 0.01));
    expect(find.byType(ParkCompassNeedle), findsNothing);
    await world.close(tester);
  });
}
