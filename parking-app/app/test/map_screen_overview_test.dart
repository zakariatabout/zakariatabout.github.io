import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/route_via.dart';
import 'package:parking_app/models/saved_place.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/compass.dart';
import 'package:parking_app/services/parking_reminder_service.dart';
import 'package:parking_app/services/parking_timer_store.dart';
import 'package:parking_app/services/route_options_service.dart';
import 'package:parking_app/services/saved_places_store.dart';
import 'package:parking_app/widgets/park_nav_banner.dart';
import 'package:parking_app/widgets/park_responsive_map_panel.dart';
import 'package:parking_app/widgets/park_route_tag.dart';
import 'package:parking_app/widgets/park_speedometer.dart';

import 'support/phone.dart';
import 'support/routes.dart';
import 'support/session.dart';
import 'support/speech.dart';
import 'support/world.dart' show controller;

const _distance = Distance();

/// Un trajet, et deux autres chemins de part et d'autre.
class _Trip {
  const _Trip(this.name, this.corners, {this.isNorthbound = false});

  final String name;

  /// À tant de mètres devant soi, et de côté.
  final List<(double, double)> corners;
  final bool isNorthbound;

  LatLng place(double along, double aside) =>
      isNorthbound ? at(aside, along) : at(along, aside);

  List<LatLng> get points => [
    for (final (along, aside) in corners) place(along, aside),
  ];

  bool get hasChoices => corners.length == 3;

  /// Le même but par une rue parallèle, loin sur le côté : son étiquette est
  /// tout au bord.
  List<LatLng> around(double aside) => [
    place(0, 0),
    place(500, 0),
    place(500, aside),
    place(3900, aside),
    place(3900, 0),
    place(4000, 0),
  ];
}

const _ahead = [(0.0, 0.0), (3000.0, 0.0), (4000.0, 0.0)];
const _aside = 1500.0;

/// Tout en hauteur, et l'arrivée n'est pas en haut : aucun repère n'y fait de
/// la place.
const _loop = [
  (0.0, 0.0),
  (4000.0, 0.0),
  (4000.0, 1200.0),
  (0.0, 1200.0),
  (1000.0, 1200.0),
];

/// Tout ce que montre la vue d'ensemble se voit et se touche, d'aussi près que
/// l'écran le permet.
void main() {
  for (final (trip, size, least) in const [
    (_Trip('vers l’est', _ahead), Size(390, 844), 270.0),
    (_Trip('vers l’est', _ahead), Size(844, 390), 100.0),
    (_Trip('vers l’est', _ahead), Size(1180, 820), 520.0),
    (_Trip('vers le nord', _ahead, isNorthbound: true), Size(390, 844), 215.0),
    (_Trip('vers le nord', _ahead, isNorthbound: true), Size(844, 390), 95.0),
    (_Trip('vers le nord', _ahead, isNorthbound: true), Size(1180, 820), 530.0),
    (_Trip('en boucle', _loop, isNorthbound: true), Size(390, 844), 200.0),
    (_Trip('en boucle', _loop, isNorthbound: true), Size(844, 390), 40.0),
    (_Trip('en boucle', _loop, isNorthbound: true), Size(1180, 820), 520.0),
  ]) {
    testWidgets('trajet ${trip.name}, écran $size : rien n’est couvert', (
      tester,
    ) async {
      final isLying = size.width > size.height;
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1
        ..padding = isLying
            ? const FakeViewPadding(left: 47, right: 47, bottom: 21)
            : const FakeViewPadding(top: 47, bottom: 34);
      addTearDown(tester.view.reset);
      final map = controller(
        streets: (_) async => [],
        spots: (_) async => [],
        route: (waypoints, {course}) async => routeBy(trip.points),
        paths: (from, to, {headingDegrees, avoidsTolls = false}) async => [
          RoadPath(trip.points),
          if (trip.hasChoices)
            for (final side in const [_aside, -_aside])
              RoadPath(trip.around(side)),
        ],
        routeThrough:
            (waypoints, {course, List<RouteVia> through = const []}) async {
              final via = through.single.position;
              final side = [_aside, -_aside].reduce(
                (a, b) =>
                    _distance(via, trip.place(2200, a)) <
                        _distance(via, trip.place(2200, b))
                    ? a
                    : b,
              );
              // Plus long, mais on y roule plus vite.
              return routeBy(trip.around(side), speed: 20);
            },
        clock: DateTime.now,
      );
      addTearDown(map.dispose);
      final phone = DrivingPhone();
      await tester.pumpWidget(
        MaterialApp(
          theme: ParkRadarTheme.light,
          home: MapScreen(
            controller: map,
            locationService: phone,
            compass: const NoCompass(),
            parkingSessionStore: InMemoryParkingSessionStore(),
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
                  position: trip.points.last,
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> settle(int seconds) async {
        await tester.pump();
        await tester.runAsync(() async {});
        for (var frame = 0; frame < 4 * seconds; frame++) {
          await tester.pump(const Duration(milliseconds: 250));
        }
      }

      await settle(1);
      await tester.tap(find.byTooltip('Partir vers le domicile'));
      await settle(1);
      phone.gps.add(phone.sample(0, speed: 0));
      await settle(1);
      if (!trip.hasChoices) {
        // En grand, le bandeau descend bien plus bas que la recherche.
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await settle(1);
      }
      await tester.tap(find.byTooltip('Voir tout l’itinéraire'));
      await settle(3);

      final camera = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!
          .camera;
      final taken = {
        'bandeau': tester.getRect(find.byType(ParkNavBanner)),
        'fiche': tester.getRect(find.byType(ParkMapPanelSurface)),
        'compteur': tester.getRect(find.byType(ParkSpeedometer)),
        'retour': tester.getRect(
          find.byTooltip('Recentrer sur ma position').hitTestable(),
        ),
      };
      final note = find.byType(ParkRouteChoicesNote);
      expect(note.evaluate(), hasLength(trip.hasChoices && isLying ? 0 : 1));
      void expectClear(Rect shape, String name, [Map<String, Rect>? covered]) {
        expect(
          (Offset.zero & size).contains(shape.topLeft) &&
              (Offset.zero & size).contains(shape.bottomRight),
          isTrue,
          reason: '$name hors de l’écran : $shape',
        );
        for (final MapEntry(key: over, value: rect)
            in (covered ?? taken).entries) {
          expect(
            shape.overlaps(rect),
            isFalse,
            reason: '$name sous $over : $shape, $rect',
          );
        }
      }

      var shown = Rect.fromCircle(
        center: camera.latLngToScreenOffset(trip.points.first),
        radius: 0,
      );
      final covered = {
        ...taken,
        if (note.evaluate().isNotEmpty) 'avis': tester.getRect(note),
      };
      for (final place in [
        ...trip.points,
        if (trip.hasChoices)
          for (final side in const [_aside, -_aside]) ...trip.around(side),
      ]) {
        final dot = Rect.fromCircle(
          center: camera.latLngToScreenOffset(place),
          radius: 4,
        );
        expectClear(dot, 'point', covered);
        shown = shown.expandToInclude(dot);
      }
      expect(shown.longestSide, greaterThan(least));
      if (!isLying) {
        expect(shown.bottom, lessThan(taken['compteur']!.top));
      }
      if (note.evaluate().isNotEmpty) expectClear(tester.getRect(note), 'avis');
      final tags = find.byType(ParkRouteTag);
      expect(tags, findsNWidgets(trip.hasChoices ? 2 : 0));
      for (final tag in tags.evaluate()) {
        expectClear(
          Rect.fromCenter(
            center: tester.getCenter(find.byWidget(tag.widget)),
            width: ParkRouteTag.pill.width,
            height: ParkRouteTag.pill.height,
          ),
          'étiquette',
        );
      }

      unawaited(phone.gps.close());
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    });
  }
}
