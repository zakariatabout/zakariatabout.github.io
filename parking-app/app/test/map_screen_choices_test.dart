import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/course.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/route_via.dart';
import 'package:parking_app/models/saved_place.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/navigation/route_options.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/compass.dart';
import 'package:parking_app/services/location_service.dart';
import 'package:parking_app/services/parking_reminder_service.dart';
import 'package:parking_app/services/parking_session_store.dart';
import 'package:parking_app/services/parking_timer_store.dart';
import 'package:parking_app/services/route_options_service.dart';
import 'package:parking_app/services/saved_places_store.dart';
import 'package:parking_app/widgets/park_route_tag.dart';
import 'package:parking_app/widgets/park_nav_banner.dart';
import 'package:parking_app/widgets/park_nav_bottom_bar.dart';
import 'package:parking_app/widgets/park_place_rows.dart';

import 'support/routes.dart';
import 'support/speech.dart';
import 'support/world.dart' as support;

/// Quatre kilomètres tout droit vers l'est, un virage à trois.
final _main = [at(0, 0), at(3000, 0), at(4000, 0)];

/// Le même but par une rue parallèle, au nord ou au sud, qu'on rejoint à
/// [from] mètres d'ici.
List<LatLng> _around(double north, {double from = 1000}) => [
  at(0, 0),
  at(from, 0),
  at(from, north),
  at(3500, north),
  at(3500, 0),
  at(4000, 0),
];

class _Phone implements LocationService {
  _Phone(this.start);

  final double start;
  final gps = StreamController<LocationSample>.broadcast();

  LocationSample sample(double along, {double speed = 10}) => LocationSample(
    position: at(along, 0),
    timestamp: DateTime.now(),
    accuracyMeters: 5,
    speedMetersPerSecond: speed,
    headingDegrees: 90,
  );

  @override
  Future<LocationResult> current() async =>
      LocationResult.success(sample(start, speed: 0));
  @override
  Future<bool> openSettings() async => true;
  @override
  Stream<LocationSample> watch() => gps.stream;
}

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

class _NoSession implements ParkingSessionStore {
  @override
  Future<void> clear() async {}
  @override
  Future<ParkedSession?> load() async => null;
  @override
  Future<void> save(
    LatLng position,
    DateTime parkedAt, {
    bool sharedWithCommunity = false,
  }) async {}
}

void main() {
  late List<({LatLng from, LatLng to, double? heading, bool avoidsTolls})>
  asked;
  late List<List<LatLng>> routed;
  late List<RoadPath> paths;
  late Completer<void>? pending;
  late double fork;

  ParkingMapController world({
    bool hasService = true,
    List<StreetSegment> streets = const [],
  }) {
    asked = [];
    routed = [];
    paths = [RoadPath(_main), RoadPath(_around(400)), RoadPath(_around(-400))];
    pending = null;
    fork = 1000;
    return support.controller(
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
        if (streets.isEmpty) at(3000, 0),
        ...waypoints.skip(1),
      ]),
      paths: !hasService
          ? null
          : (from, to, {headingDegrees, avoidsTolls = false}) async {
              asked.add((
                from: from,
                to: to,
                heading: headingDegrees,
                avoidsTolls: avoidsTolls,
              ));
              await pending?.future;
              return paths;
            },
      routeThrough:
          (
            waypoints, {
            Course? course,
            List<RouteVia> through = const [],
          }) async {
            routed.add(waypoints);
            final isNorth =
                through.single.position.latitude > at(0, 0).latitude;
            final around = _around(isNorth ? 400 : -400, from: fork);
            return routeBy([
              waypoints.first,
              ...around.sublist(1, 5),
              ...waypoints.skip(1),
            ], speed: isNorth ? 10 : 11);
          },
      clock: DateTime.now,
    );
  }

  group('contrôleur', () {
    late ParkingMapController map;
    late double driven;

    /// Roule jusque-là, une mesure tous les cinquante mètres.
    Future<void> drive(double along) async {
      while (driven < along) {
        driven = math.min(along, driven + 50);
        map.updateUserPosition(
          at(driven, 0),
          accuracyMeters: 5,
          course: const Course(headingDegrees: 90, speedMetersPerSecond: 10),
        );
        await Future<void>.delayed(Duration.zero);
      }
    }

    Future<void> found() async {
      while (!map.state.choices!.isComplete) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    Future<void> leave() async {
      await map.startDirectGuidance(at(0, 0), at(4000, 0), label: 'P');
      await drive(200);
    }

    setUp(() {
      map = world();
      driven = 0;
      addTearDown(() => map.dispose());
    });

    test('ne cherche rien tant qu’on ne le demande pas', () async {
      map.searchChoices();
      expect(map.state.choices, isNull);
      await leave();
      expect(map.state.choices, isNull);
      expect(asked, isEmpty);
    });

    test('cherche d’où l’on est, une fois, et trie', () async {
      await leave();
      map.searchChoices();
      expect(map.state.choices!.isComplete, isFalse);
      map.searchChoices();
      await found();
      map.searchChoices();
      final request = asked.single;
      expect(const Distance()(request.from, at(200, 0)), lessThan(3));
      expect(request.to, at(4000, 0));
      expect(request.heading, 90);
      final options = map.state.choices!.options;
      expect(options, hasLength(2));
      // Au sud, on roule plus vite.
      expect(options.first.extraSeconds, lessThan(options.last.extraSeconds));
      expect(options.first.leavesAt, closeTo(1000, 15));
      expect(options.first.startsAt, closeTo(200, 5));
    });

    test('en choisir un le suit d’où l’on en est', () async {
      await leave();
      map.searchChoices();
      await found();
      await drive(600);
      final option = map.state.choices!.options.last;
      map.choose(option);
      final route = map.state.route!;
      expect(map.state.phase, ParkingMapPhase.guiding);
      expect(map.state.directTargetLabel, 'P');
      expect(map.state.choices, isNull);
      expect(const Distance()(route.points.first, at(600, 0)), lessThan(5));
      expect(route.points.last, at(4000, 0));
      expect(route.distanceMeters, closeTo(4200, 15));
      // On roule dessus : rien à recalculer.
      final before = routed.length;
      await drive(700);
      await drive(800);
      expect(map.isLeavingRoute, isFalse);
      expect(map.state.route, same(route));
      expect(routed, hasLength(before));
      // Un ancien choix ne se prend plus.
      map.choose(option);
      expect(map.state.route, same(route));
    });

    test('un embranchement dépassé disparaît, puis on peut chercher '
        'plus loin', () async {
      await leave();
      map.searchChoices();
      await found();
      expect(map.state.choices!.options, hasLength(2));
      await drive(900);
      // À dix mètres par seconde, il reste dix secondes.
      expect(map.state.choices!.options, hasLength(2));
      final passed = map.state.choices!.options.first;
      await drive(950);
      expect(map.state.choices!.options, isEmpty);
      // Touché au dernier moment, il enverrait faire demi-tour.
      final followed = map.state.route;
      map.choose(passed);
      expect(map.state.route, same(followed));
      map.searchChoices();
      await drive(1210);
      expect(asked, hasLength(1), reason: 'trop tôt pour redemander');
      map.searchChoices();
      await found();
      expect(asked, hasLength(2));
    });

    test('tant qu’il en reste à prendre, on ne redemande pas', () async {
      fork = 3000;
      paths = [RoadPath(_main), RoadPath(_around(400, from: fork))];
      await leave();
      map.searchChoices();
      await found();
      await drive(1400);
      map.searchChoices();
      expect(map.state.choices!.isComplete, isTrue);
      expect(map.state.choices!.options, hasLength(1));
      expect(asked, hasLength(1));
    });

    test('rien à moins d’un kilomètre', () async {
      await map.startDirectGuidance(at(3100, 0), at(4000, 0), label: 'P');
      map.searchChoices();
      expect(map.state.choices!.isComplete, isTrue);
      expect(map.state.choices!.options, isEmpty);
      expect(asked, isEmpty);
    });

    test('la recherche s’arrête avec l’itinéraire', () async {
      await leave();
      pending = Completer();
      map.searchChoices();
      await Future<void>.delayed(Duration.zero);
      expect(asked, hasLength(1));
      map.stopGuidance();
      expect(map.state.choices, isNull);
      pending!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(map.state.choices, isNull);
      expect(routed, isEmpty, reason: 'plus personne n’attend la réponse');
    });

    test('un tour garde toutes ses rues, par un autre chemin', () async {
      map.dispose();
      map = world(streets: _streets);
      await map.selectDestination(support.at('Arrivée', at(4000, 100)));
      final stops = map.state.loop!.orderedSegments;
      expect(stops, isNotEmpty);
      expect(await map.startGuidance(at(0, 0)), isTrue);
      await drive(200);
      map.searchChoices();
      await found();
      // On cherche jusqu'à la première rue, pas jusqu'à la destination.
      expect(asked.single.to, stops.first.segment.midpoint);
      expect(routed.first.skip(1), [
        for (final stop in stops) stop.segment.midpoint,
        at(4000, 100),
      ]);
      map.choose(map.state.choices!.options.first);
      expect(map.state.isDirectGuidance, isFalse);
      expect(map.state.routeFirstStop, 0);
    });
  });

  group('écran', () {
    late ParkingMapController map;
    late _Phone phone;

    Future<void> settle(WidgetTester tester, {int seconds = 1}) async {
      await tester.pump();
      await tester.runAsync(() async {});
      for (var frame = 0; frame < 4 * seconds; frame++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    Future<void> leave(
      WidgetTester tester, {
      bool hasService = true,
      double from = 0,
      List<StreetSegment> streets = const [],
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      map = world(hasService: hasService, streets: streets);
      phone = _Phone(from);
      await tester.pumpWidget(
        MaterialApp(
          theme: ParkRadarTheme.light,
          home: MapScreen(
            controller: map,
            locationService: phone,
            compass: const NoCompass(),
            parkingSessionStore: _NoSession(),
            speechEngine: RecordingSpeech(),
            timerStore: InMemoryParkingTimerStore(),
            reminderScheduler: const NoopParkingReminderScheduler(),
            settingsStore: InMemoryAppSettingsStore(
              const AppSettings(onboardingSeen: true),
            ),
            savedPlacesStore: InMemorySavedPlacesStore(
              SavedPlaces.empty.withHome(
                SavedPlace.fromAddress(
                  displayName: '12 Rue Oberkampf 75011 Paris',
                  position: at(4000, 0),
                ),
              ),
            ),
          ),
        ),
      );
      addTearDown(map.dispose);
      await settle(tester);
      await tester.tap(find.byTooltip('Partir vers le domicile'));
      await settle(tester);
      expect(map.state.phase, ParkingMapPhase.guiding);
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

    final overview = find.byTooltip('Voir tout l’itinéraire');
    final recentre = find.byTooltip('Recentrer sur ma position');
    final tags = find.byType(ParkRouteTag);

    Iterable<Polyline<RouteOption>> lines(WidgetTester tester) => tester
        .widgetList<PolylineLayer<RouteOption>>(
          find.byType(PolylineLayer<RouteOption>),
        )
        .expand((layer) => layer.polylines);

    testWidgets('la vue d’ensemble montre les autres, un toucher suffit', (
      tester,
    ) async {
      await leave(tester);
      await drive(tester, 100);
      expect(asked, isEmpty);
      expect(tags, findsNothing);

      pending = Completer();
      await tester.tap(overview);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Autres itinéraires…'), findsOneWidget);
      pending!.complete();
      await settle(tester, seconds: 3);
      expect(tags, findsNWidgets(2));
      expect(lines(tester), hasLength(2));
      expect(find.text('Touchez un trait gris pour changer'), findsOneWidget);
      // Tout tient dans la partie libre de l'écran.
      for (final tag in tags.evaluate()) {
        final place = tester.getRect(find.byWidget(tag.widget));
        expect(place.top, greaterThan(100));
        expect(place.bottom, lessThan(760));
      }

      final option = map.state.choices!.options.first;
      await tester.tap(
        find.byWidgetPredicate(
          (widget) => widget is ParkRouteTag && widget.option == option,
        ),
      );
      await settle(tester);
      expect(map.state.route!.points, contains(option.route.points[2]));
      expect(find.text('Nouvel itinéraire'), findsOneWidget);
      expect(tags, findsNothing);
      expect(lines(tester), isEmpty);
      expect(overview, findsOneWidget, reason: 'la carte suit la voiture');
      await close(tester);
    });

    testWidgets('on peut déplacer la carte avant de choisir', (tester) async {
      await leave(tester);
      await drive(tester, 100, speed: 0);
      await tester.tap(overview);
      await settle(tester, seconds: 3);
      expect(tags, findsNWidgets(2));
      await tester.dragFrom(const Offset(195, 420), const Offset(20, 30));
      await settle(tester);
      expect(tags, findsNWidgets(2));
      await tester.tap(recentre);
      await settle(tester);
      expect(tags, findsNothing);
      expect(map.state.choices!.options, hasLength(2));
      // Rouverte, la vue d'ensemble les a déjà.
      await tester.tap(overview);
      await settle(tester);
      expect(tags, findsNWidgets(2));
      expect(asked, hasLength(1));
      await close(tester);
    });

    testWidgets('toucher le trait revient à toucher l’étiquette', (
      tester,
    ) async {
      await leave(tester);
      await drive(tester, 100, speed: 0);
      await tester.tap(overview);
      await settle(tester, seconds: 3);
      final camera = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!
          .camera;
      final before = map.state.route;
      // À côté de tout : rien ne se passe.
      await tester.tapAt(camera.latLngToScreenOffset(at(2200, 1200)));
      await settle(tester);
      expect(map.state.route, same(before));
      await tester.tapAt(camera.latLngToScreenOffset(at(3300, 400)));
      await settle(tester);
      expect(map.state.route, isNot(same(before)));
      expect(
        map.state.route!.points.any((point) => point == at(3500, 400)),
        isTrue,
      );
      await close(tester);
    });

    testWidgets('téléphone tourné : la vue d’ensemble se recadre', (
      tester,
    ) async {
      await leave(tester);
      await drive(tester, 0, speed: 0);
      await tester.tap(overview);
      await settle(tester, seconds: 3);
      for (final size in const [Size(844, 390), Size(390, 844)]) {
        tester.view.physicalSize = size;
        await settle(tester, seconds: 2);
        final camera = tester
            .widget<FlutterMap>(find.byType(FlutterMap))
            .mapController!
            .camera;
        final sheet = tester.getRect(find.byType(ParkNavBottomBar));
        final banner = tester.getRect(find.byType(ParkNavBanner));
        expect(sheet.bottom, greaterThan(size.height - 60), reason: '$size');
        for (final east in const [0.0, 2000.0, 4000.0]) {
          final place = camera.latLngToScreenOffset(at(east, 0));
          final reason = '$east m, $size : $place';
          expect((Offset.zero & size).contains(place), isTrue, reason: reason);
          expect(sheet.contains(place), isFalse, reason: reason);
          expect(banner.contains(place), isFalse, reason: reason);
        }
        // Aucune étiquette sous un doigt déjà pris, et de quoi revenir.
        expect(tags, findsNWidgets(2), reason: '$size');
        expect(recentre.hitTestable(), findsOneWidget, reason: '$size');
        final taken = [sheet, banner, tester.getRect(recentre)];
        for (final tag in tags.evaluate()) {
          final pill =
              ParkRouteTag.pill.center(Offset.zero) & ParkRouteTag.pill;
          final place = pill.shift(
            tester.getCenter(find.byWidget(tag.widget)) -
                ParkRouteTag.pill.bottomRight(Offset.zero),
          );
          for (final rect in taken) {
            expect(place.overlaps(rect), isFalse, reason: '$size $place $rect');
          }
        }
      }
      await close(tester);
    });

    testWidgets('de loin, les numéros du tour ne s’entassent pas', (
      tester,
    ) async {
      final numbers = find.descendant(
        of: find.byType(FlutterMap),
        matching: find.byType(ParkStepBadge),
      );
      for (final (from, matcher) in [
        (0.0, findsNothing),
        (3300.0, findsWidgets),
      ]) {
        await leave(tester, from: from, streets: _streets);
        expect(map.state.isDirectGuidance, isFalse);
        await drive(tester, from, speed: 0);
        await tester.tap(overview);
        await settle(tester, seconds: 2);
        expect(numbers, matcher, reason: 'à ${4000 - from} m');
        await close(tester);
      }
    });

    testWidgets('l’heure d’arrivée est celle de la prochaine rue du tour', (
      tester,
    ) async {
      ParkNavBottomBar bar() => tester.widget(find.byType(ParkNavBottomBar));
      await leave(tester, from: 3300, streets: _streets);
      // Deux rues en 1,1 km, puis la destination : la première est à 500 m.
      expect(map.state.route!.distanceMeters, greaterThan(1100));
      expect(bar().remainingLabel, matches(r'^1 min · [45]\d0 m$'));
      await drive(tester, 3500);
      expect(bar().remainingLabel, matches(r'^1 min · (2[5-9]|30)0? m$'));
      await drive(tester, 3850);
      expect(bar().remainingLabel, matches(r'^Rue suivante · 1 min · \d+ m$'));
      await close(tester);
    });

    testWidgets('dit quand il n’y a rien d’autre, ou se tait', (tester) async {
      await leave(tester);
      paths = [RoadPath(_main)];
      await drive(tester, 100, speed: 0);
      await tester.tap(overview);
      await settle(tester, seconds: 2);
      expect(find.text('Pas d’autre itinéraire utile'), findsOneWidget);
      await close(tester);

      await leave(tester, hasService: false);
      await drive(tester, 100, speed: 0);
      await tester.tap(overview);
      await settle(tester, seconds: 2);
      expect(find.byType(ParkRouteChoicesNote), findsNothing);
      await close(tester);
    });

    testWidgets('en roulant, la carte revient seule sur la voiture', (
      tester,
    ) async {
      await leave(tester);
      await drive(tester, 100);
      await tester.tap(overview);
      await settle(tester, seconds: 12);
      await drive(tester, 200);
      expect(recentre, findsOneWidget);
      await settle(tester, seconds: 3);
      // À l'arrêt, on a tout son temps.
      await drive(tester, 200, speed: 0);
      expect(recentre, findsOneWidget);
      await drive(tester, 260);
      expect(overview, findsOneWidget);
      expect(tags, findsNothing);

      // Près d'un virage, elle n'attend pas autant.
      await drive(tester, 2700);
      await drive(tester, 2760);
      await drive(tester, 2820);
      await drive(tester, 2830);
      await tester.dragFrom(const Offset(195, 420), const Offset(60, 60));
      await settle(tester, seconds: 4);
      await drive(tester, 2840);
      expect(recentre, findsOneWidget);
      await settle(tester, seconds: 2);
      await drive(tester, 2850);
      expect(overview, findsOneWidget);
      await close(tester);
    });
  });
}
