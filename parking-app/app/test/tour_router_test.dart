import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/navigation/maneuver.dart';
import 'package:parking_app/services/routing_service.dart';
import 'package:parking_app/services/tour_router.dart';

/// Rue d'ouest en est, de 220 m, et une parallèle 220 m plus au nord.
const _west = LatLng(48.8500, 2.3500);
const _east = LatLng(48.8500, 2.3530);
const _north = LatLng(48.8520, 2.3500);
const _northEast = LatLng(48.8520, 2.3530);
const _origin = LatLng(48.8500, 2.3480);
const _destination = LatLng(48.8530, 2.3500);

/// Cour où le calculateur fait demi-tour, juste après le milieu de la rue.
const _yard = LatLng(48.8499, 2.3517);
const _gate = LatLng(48.8500, 2.3517);

StreetSegment _street(int id, LatLng from, LatLng to) => StreetSegment(
  id: id,
  name: 'Rue $id',
  highwayType: 'residential',
  points: [from, to],
);

RouteStep _step(String maneuver, LatLng at, {String? street = 'Rue'}) =>
    RouteStep(
      instruction: maneuver,
      maneuver: maneuver,
      location: at,
      durationSeconds: 10,
      distanceMeters: 10,
      streetName: street,
    );

final _throughYard = DrivingRoute(
  points: const [_origin, _gate, _yard, _gate, _west, _north, _destination],
  durationSeconds: 300,
  distanceMeters: 900,
  steps: [
    _step('depart', _origin),
    _step('turn:right', _gate),
    _step('continue:uturn', _yard),
    _step('turn:left', _gate),
    _step('turn:right', _west),
    _step('arrive', _destination),
  ],
);

DrivingRoute _aroundBlock({double seconds = 360}) => DrivingRoute(
  points: const [_origin, _east, _northEast, _north, _destination],
  durationSeconds: seconds,
  distanceMeters: 1200,
  steps: [
    _step('depart', _origin),
    _step('turn:left', _east),
    _step('turn:left', _northEast),
    _step('arrive', _destination),
  ],
);

void main() {
  final streets = [_street(1, _west, _east), _street(2, _north, _northEast)];

  Future<DrivingRoute?> tour(
    List<List<LatLng>> asked,
    List<Object?> replies, {
    List<StreetSegment>? through,
  }) => routeThroughTour(
    (waypoints) async {
      asked.add(waypoints);
      final reply = replies[asked.length - 1];
      if (reply is Exception) throw reply;
      return reply as DrivingRoute?;
    },
    origin: _origin,
    streets: through ?? streets,
    destination: _destination,
  );

  test('sans demi-tour, un seul trajet, par le milieu des rues', () async {
    final asked = <List<LatLng>>[];
    final route = _aroundBlock();
    expect(await tour(asked, [route]), same(route));
    expect(asked.single, [
      _origin,
      streets[0].midpoint,
      streets[1].midpoint,
      _destination,
    ]);
  });

  test('demi-tour dans une cour : on va plutôt au bout de la rue', () async {
    final asked = <List<LatLng>>[];
    final around = _aroundBlock();
    expect(await tour(asked, [_throughYard, around]), same(around));
    expect(asked, hasLength(2));
    // Le milieu, puis presque le bout, dans le sens où l'on roule.
    expect(asked.last, hasLength(5));
    expect(asked.last[1], streets[0].midpoint);
    expect(asked.last[2].longitude, closeTo(2.3527, 0.0001));
    expect(asked.last[3], streets[1].midpoint);
  });

  test('rue relevée à l’envers : le bout reste celui où l’on va', () async {
    final asked = <List<LatLng>>[];
    await tour(
      asked,
      [_throughYard, _aroundBlock()],
      through: [_street(1, _east, _west), streets[1]],
    );
    expect(asked.last[2].longitude, closeTo(2.3527, 0.0001));
  });

  test(
    'impasse, détour trop long ou panne : le premier trajet reste',
    () async {
      for (final second in <Object?>[
        _throughYard,
        _aroundBlock(seconds: 900),
        null,
        Exception('réseau'),
      ]) {
        final asked = <List<LatLng>>[];
        expect(await tour(asked, [_throughYard, second]), same(_throughYard));
        expect(asked, hasLength(2));
      }
    },
  );

  test('le tour finit dans la rue, pas dans la cour de l’adresse', () async {
    const door = LatLng(48.8521, 2.3515);
    const porch = LatLng(48.8520, 2.3515);
    final route = await tour([], [
      DrivingRoute(
        points: const [_origin, _east, _northEast, porch, door],
        durationSeconds: 100,
        distanceMeters: 700,
        steps: [
          _step('depart', _origin),
          _step('turn:left', _east),
          _step('turn:left', _northEast),
          _step('turn:slight right', porch, street: null),
          _step('arrive:left', door, street: null),
        ],
      ),
    ]);
    expect(route!.points.last, porch);
    expect(route.distanceMeters, 690);
    expect(route.durationSeconds, 90);
    expect(route.steps, hasLength(4));
    // L'adresse est du côté où l'on aurait tourné.
    expect(route.steps.last.kind, ManeuverKind.arriveRight);
    expect(route.steps.last.location, porch);
  });

  test('aucun trajet : rien de plus n’est demandé', () async {
    final asked = <List<LatLng>>[];
    expect(await tour(asked, [null]), isNull);
    expect(asked, hasLength(1));
  });
}
