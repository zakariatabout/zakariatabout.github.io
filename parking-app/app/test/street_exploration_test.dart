import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/controllers/street_options.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/driving_times.dart';
import 'package:parking_app/models/osm_area.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/services/osm_curb_parser.dart';
import 'package:parking_app/services/routing_service.dart';
import 'package:parking_app/services/street_exploration.dart';

import 'support/osm.dart';
import 'support/world.dart';

const _center = LatLng(33.59, -7.61);

/// Point à [east] et [north] mètres du centre.
LatLng _at(double east, double north) =>
    LatLng(_center.latitude + north / 110900, _center.longitude + east / 92800);

/// Rue d'est en ouest, à [north] mètres du centre, avec un sommet tous les
/// 100 m.
StreetSegment _street(
  int id, {
  double north = 0,
  String type = 'residential',
  bool isForbidden = false,
  bool isBridgeOrTunnel = false,
  int describedSides = 0,
  int? parkingSides,
}) => StreetSegment(
  id: id,
  name: 'Rue $id',
  highwayType: type,
  parkingForbidden: isForbidden,
  isBridgeOrTunnel: isBridgeOrTunnel,
  describedSides: describedSides,
  parkingSides: parkingSides,
  points: [for (var x = -200.0; x <= 200; x += 100) _at(x, north)],
);

/// Rues du nord au sud, qui coupent les précédentes en leur milieu et relient
/// leurs bouts.
List<StreetSegment> _crossings(List<double> norths) => [
  for (final east in [-200.0, 0.0, 200.0])
    StreetSegment(
      id: 900 + east.round(),
      name: 'Avenue $east',
      highwayType: 'primary',
      points: [for (final north in norths) _at(east, north)],
    ),
];

void main() {
  group('rues à explorer', () {
    List<String> names(List<StreetSegment> streets, {Set<int>? settled}) => [
      for (final candidate in streetsToExplore(
        streets,
        destination: _center,
        settled: settled ?? const {},
      ))
        candidate.segment.name,
    ];

    test('écarte celles où chercher ne sert à rien', () {
      expect(
        names(
          [
            _street(1),
            _street(2, isForbidden: true),
            _street(3, isBridgeOrTunnel: true),
            _street(4, type: 'primary'),
            _street(5),
          ],
          settled: {5},
        ).toSet(),
        {'Rue 1'},
      );
    });

    test('se coupent aux carrefours, jamais au milieu de rien', () {
      final streets = [_street(1), _street(2, north: 60)];
      expect(names(streets), hasLength(2));
      final candidates = streetsToExplore([
        ...streets,
        ..._crossings([0, 60]),
      ], destination: _center);
      expect(candidates, hasLength(4));
      expect([
        for (final candidate in candidates)
          candidate.segment.lengthMeters.round(),
      ], everyElement(closeTo(200, 2)));
      expect(candidates.map((candidate) => candidate.segment.id).toSet(), {
        -1,
        -2,
        -3,
        -4,
      });
      expect(candidates.every((candidate) => !candidate.hasRules), isTrue);
    });

    test('une impasse, une avenue ou un trottoir interdit valent moins', () {
      int room(StreetSegment street, {bool isLinked = true}) => [
        for (final candidate in streetsToExplore([
          street,
          if (isLinked) ..._crossings([0]),
        ], destination: _center))
          candidate.places,
      ].reduce((a, b) => a + b);
      final open = room(_street(1));
      expect(room(_street(1), isLinked: false), closeTo(open / 2, 1));
      expect(room(_street(1, type: 'secondary')), lessThan(open));
      expect(
        room(_street(1, describedSides: 1, parkingSides: 0)),
        closeTo(open / 2, 1),
      );
    });
  });

  test('une rue privée n’est jamais chargée', () {
    OsmFeature way(int id, Map<String, String> tags) => OsmFeature(
      type: 'way',
      id: id,
      tags: {'highway': 'residential', ...tags},
      lines: [
        [_at(0, 0), _at(100, 0)],
      ],
    );
    final area = OsmArea(
      center: _center,
      features: [
        way(1, const {}),
        way(2, const {'access': 'private'}),
        way(3, const {'motor_vehicle': 'no'}),
        way(4, const {'access': 'private', 'motorcar': 'yes'}),
        way(5, const {'access': 'permissive', 'tunnel': 'yes'}),
        way(6, const {'parking:both': 'lane', 'access': 'residents'}),
      ],
    );
    final streets = OsmCurbParser.streets(area);
    expect(streets.map((street) => street.id), [1, 4, 5]);
    expect(streets.map((street) => street.isBridgeOrTunnel), [
      false,
      false,
      true,
    ]);
    expect(const OsmCurbParser().spots(area), isEmpty);
  });

  test('sans aucune règle, un tour à explorer que l’on peut suivre', () async {
    final asked = <List<LatLng>>[];
    final map = controller(
      streets: (_) async => [
        _street(1),
        _street(2, north: 60),
        _street(3, north: 120, isForbidden: true),
        ..._crossings([0, 60, 120]),
      ],
      spots: (_) async => const [],
      drivingTimes: (points) async => DrivingTimes(points, [
        for (final a in points)
          [for (final b in points) identical(a, b) ? 0.0 : 30.0],
      ]),
      route: (points, {course}) async {
        asked.add(points);
        return DrivingRoute(
          points: points,
          distanceMeters: 1200,
          durationSeconds: 240,
        );
      },
    );
    addTearDown(map.dispose);
    await map.selectDestination(at('Casablanca', _center));
    await pumpEventQueue();
    final state = map.state;
    expect(state.trust, StreetRulesTrust.none);
    expect(state.canSuggestLoop, isFalse);
    expect(state.loop!.isExploration, isTrue);
    expect(state.loop!.isEstimated, isFalse);
    expect(state.loop!.places, 0);
    expect({
      for (final stop in state.loop!.orderedSegments) stop.segment.name,
    }, everyElement(isIn(['Rue 1', 'Rue 2'])));

    final streets = loopStreets(state, (
      now: now,
      vehicle: TariffVehicle.car,
      hasDisabledPermit: false,
    ));
    expect(streets.map((street) => street.status), everyElement(isNull));
    expect(streets.map((street) => street.places), everyElement(0));

    expect(state.canStartGuidance, isTrue);
    expect(await map.startGuidance(_at(-600, -600)), isTrue);
    expect(map.state.phase, ParkingMapPhase.guiding);
    expect(asked.last.last, _center);
  });

  test('règles attendues ou en panne : rien à explorer encore', () async {
    final map = controller(
      streets: (_) async => [
        _street(1),
        ..._crossings([0]),
      ],
      spots: (_) async => throw const FormatException('panne'),
    );
    addTearDown(map.dispose);
    await map.selectDestination(at('Casablanca', _center));
    expect(map.state.legalStatus, DataLayerStatus.unavailable);
    expect(map.state.loop, isNull);
    expect(map.state.canStartGuidance, isFalse);
  });

  test('New York : les rares rues connues gardent leur règle', () async {
    final map = recordedCity(recordedArea('new_york', newYork));
    addTearDown(map.dispose);
    await map.selectDestination(at('Times Square', newYork));
    final streets = loopStreets(map.state, (
      now: now,
      vehicle: TariffVehicle.car,
      hasDisabledPermit: false,
    ));
    final known = streets.where((street) => street.status != null);
    expect(known, isNotEmpty);
    expect(known.every((street) => street.status!.access.isOpen), isTrue);
    expect(known.length, lessThan(streets.length));
  });
}
