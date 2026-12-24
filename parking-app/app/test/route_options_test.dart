import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/route_via.dart';
import 'package:parking_app/navigation/route_options.dart';
import 'package:parking_app/services/polyline_codec.dart';
import 'package:parking_app/services/route_options_finder.dart';
import 'package:parking_app/services/network_client.dart';
import 'package:parking_app/services/route_options_service.dart';
import 'package:parking_app/services/route_progress_tracker.dart';
import 'package:parking_app/services/routing_service.dart';

import 'support/routes.dart';

/// Tout droit vers l'est sur quatre kilomètres.
final _straight = [at(0, 0), at(4000, 0)];

/// Le même but par une rue parallèle, [north] mètres plus haut.
List<LatLng> _detour(double north, {double from = 500, double to = 3500}) => [
  at(0, 0),
  at(from, 0),
  at(from, north),
  at(to, north),
  at(to, 0),
  at(4000, 0),
];

void main() {
  group('ce qui sépare deux tracés', () {
    test('se mesure, des deux côtés d’un pâté de maisons', () {
      final away = PathLine(_detour(200)).awayFrom(PathLine(_straight));
      expect(away, hasLength(1));
      expect(away.single.from, closeTo(540, 25));
      // 200 m de montée, 3 km, 200 m de descente, moins deux fois 40 m.
      expect(away.single.meters, closeTo(3320, 50));
    });

    test('le même chemin, à un carrefour près, n’en est pas un autre', () {
      final line = PathLine(_straight);
      expect(PathLine(_straight).awayFrom(line), isEmpty);
      expect(PathLine(_detour(25)).awayFrom(line), isEmpty);
      expect(
        PathLine(_detour(120, from: 500, to: 560)).awayFrom(line),
        isEmpty,
        reason: 'deux cent soixante mètres de détour',
      );
    });

    test('deux portions restent deux portions', () {
      final twice = [
        at(0, 0),
        at(500, 0),
        at(500, 300),
        at(1500, 300),
        at(1500, 0),
        at(2500, 0),
        at(2500, 300),
        at(3500, 300),
        at(3500, 0),
        at(4000, 0),
      ];
      expect(PathLine(twice).awayFrom(PathLine(_straight)), hasLength(2));
    });
  });

  group('endroits par où passer', () {
    List<RouteVia> viasOf(List<LatLng> points, [List<LatLng>? followed]) {
      final line = PathLine(points);
      return line.viasThrough(line.awayFrom(PathLine(followed ?? _straight)));
    }

    test('un au milieu, dans le sens où l’on roule', () {
      final via = viasOf(_detour(200)).single;
      const distance = Distance(roundResult: false);
      expect(distance(via.position, at(2000, 200)), lessThan(30));
      expect(via.headingDegrees, closeTo(90, 1));
      final back = viasOf(_detour(200).reversed.toList()).single;
      expect(back.headingDegrees, closeTo(270, 1));
    });

    test('plusieurs sur un long détour', () {
      final long = [at(0, 0), at(0, 5000), at(30000, 5000), at(30000, 0)];
      final vias = viasOf(long, [at(0, 0), at(30000, 0)]);
      expect(vias.length, inInclusiveRange(4, 6));
    });

    test('aucun dans les derniers mètres, où chacun choisit sa rue', () {
      expect(viasOf([at(0, 0), at(3500, 0), at(3500, 500)]), isEmpty);
    });
  });

  test('un tracé dit où il passe devant un endroit', () {
    final line = PathLine(_detour(200));
    expect(line.reaches(at(2000, 210)), closeTo(2200, 25));
    expect(line.reaches(at(2000, -300)), isNull);
  });

  group('recherche', () {
    late List<RoadPath> paths;
    late List<RoadPath> free;
    late DrivingRoute? Function(List<RouteVia> through) answer;
    late List<bool> asked;
    late int routed;

    setUp(() {
      paths = [RoadPath(_straight), RoadPath(_detour(200))];
      free = const [];
      answer = (_) => routeBy(_detour(200));
      asked = [];
      routed = 0;
    });

    Stream<RouteOption> options({DrivingRoute? current, double startsAt = 0}) =>
        findRouteOptions(
          current: current ?? routeBy(_straight),
          startsAt: startsAt,
          towards: at(4000, 0),
          fetchPaths: ({avoidsTolls = false}) async {
            asked.add(avoidsTolls);
            return avoidsTolls ? free : paths;
          },
          fetchRoute: (through) async {
            routed++;
            return answer(through);
          },
          pace: Duration.zero,
        );

    Future<List<RouteOption>> search({
      DrivingRoute? current,
      double startsAt = 0,
    }) => options(current: current, startsAt: startsAt).toList();

    test('rend ce qu’on suivra vraiment, et ce qu’il coûte', () async {
      final option = (await search(startsAt: 1000)).single;
      expect(option.route.points, _detour(200));
      expect(option.extraSeconds, closeTo(40, 1));
      expect(option.startsAt, 1000);
      expect(option.leavesAt, closeTo(1500, 15));
      expect(option.hasToll, isNull, reason: 'aucun péage : rien à en dire');
      const distance = Distance(roundResult: false);
      expect(distance(option.landmark, at(2000, 200)), lessThan(40));
      expect(routed, 1, reason: 'l’itinéraire suivi ne se redemande pas');
      expect(asked, [false]);
    });

    test('écarte ce que personne ne prendrait', () async {
      answer = (_) => routeBy(_straight);
      expect(await search(), isEmpty, reason: 'le même itinéraire');
      answer = (_) => routeBy(_detour(200), speed: 5);
      expect(await search(), isEmpty, reason: 'sept minutes de plus');
      answer = (_) => routeBy([
        at(0, 0),
        at(500, 0),
        at(500, 1200),
        at(3500, 1200),
        at(3500, 0),
        at(4000, 0),
      ], speed: 20);
      expect(await search(), isEmpty, reason: 'un repère dans la mauvaise rue');
      final turned = routeBy(_detour(200));
      answer = (_) => DrivingRoute(
        points: turned.points,
        durationSeconds: turned.durationSeconds,
        distanceMeters: turned.distanceMeters,
        steps: [
          turned.steps.first,
          RouteStep(
            instruction: 'Faites demi-tour',
            maneuver: 'continue:uturn',
            location: at(500, 200),
            durationSeconds: 0,
            distanceMeters: 0,
          ),
        ],
      );
      expect(await search(), isEmpty, reason: 'un demi-tour de plus');
    });

    test('sans réponse, donne ce qu’il a et dit qu’il en manque', () async {
      paths = [RoadPath(_detour(200)), RoadPath(_detour(-200))];
      answer = (through) => through.first.position.latitude > at(0, 0).latitude
          ? null
          : routeBy(_detour(-200));
      final found = <RouteOption>[];
      Object? error;
      await options().handleError((Object e) => error = e).forEach(found.add);
      expect(found, hasLength(1));
      expect(error, isNotNull);
    });

    test(
      'sur un long trajet, une bretelle ne fait pas un autre itinéraire',
      () async {
        final long = [at(0, 0), at(20000, 0)];
        final ramp = [
          at(0, 0),
          at(9000, 0),
          at(9000, 100),
          at(9400, 100),
          at(9400, 0),
          at(20000, 0),
        ];
        paths = [RoadPath(ramp)];
        answer = (_) => routeBy(ramp);
        expect(await search(current: routeBy(long)), isEmpty);
        expect(routed, 1);
      },
    );

    test('ne montre pas deux fois le même', () async {
      paths = [RoadPath(_detour(200)), RoadPath(_detour(210))];
      expect(await search(), hasLength(1));
      expect(routed, 2);
    });

    test('dit lesquels sont à péage', () async {
      paths = [
        RoadPath(_straight),
        RoadPath(_detour(200), hasToll: true),
        RoadPath(_detour(-200)),
      ];
      answer = (through) => routeBy(
        _detour(
          through.single.position.latitude > at(0, 0).latitude ? 200 : -200,
        ),
      );
      expect((await search()).map((option) => option.hasToll), [true, false]);
      expect(asked, [false], reason: 'il y en a déjà un sans péage');
    });

    test('cherche sans péage quand tous en ont', () async {
      paths = [RoadPath(_straight, hasToll: true)];
      free = [RoadPath(_detour(200))];
      // Deux fois plus long : pour éviter un péage, cela se discute.
      answer = (_) => routeBy(_detour(200), speed: 5.5);
      final option = (await search(
        current: routeBy(_straight, speed: 8),
      )).single;
      expect(option.hasToll, isFalse);
      expect(asked, [false, true]);
      // Le service n'a pas mieux : on ne prétend rien.
      free = [RoadPath(_detour(200), hasToll: true)];
      expect(await search(), isEmpty);
    });
  });

  group('choix', () {
    RouteOption option(double extra, double leavesAt) => RouteOption(
      route: routeBy(_straight),
      extraSeconds: extra,
      startsAt: 0,
      leavesAt: leavesAt,
      landmark: at(0, 0),
    );

    test('le plus court d’abord', () {
      final choices = const RouteChoices(
        firstStop: 2,
      ).plus(option(300, 800)).plus(option(60, 400));
      expect(choices.options.map((option) => option.extraSeconds), [60, 300]);
      expect(choices.isComplete, isFalse);
      expect(choices.complete.isComplete, isTrue);
      expect(choices.complete.firstStop, 2);
    });

    test('un embranchement passé ne se propose plus', () {
      final choices = const RouteChoices()
          .plus(option(60, 400))
          .plus(option(300, 800));
      expect(choices.beyond(100), same(choices));
      expect(choices.beyond(500).options.single.leavesAt, 800);
      expect(choices.beyond(900).options, isEmpty);
    });
  });

  group('ce qui reste d’un itinéraire', () {
    test('commence où l’on est, avec le même but', () {
      final route = routeBy([at(0, 0), at(1000, 0), at(1000, 500)]);
      final tracker = RouteProgressTracker()..follow(route);
      final rest = tracker.remainderFrom(400)!;
      const distance = Distance(roundResult: false);
      expect(distance(rest.points.first, at(400, 0)), lessThan(3));
      expect(rest.points, hasLength(3));
      expect(rest.distanceMeters, closeTo(1100, 3));
      expect(rest.durationSeconds, closeTo(110, 1));
      expect(rest.steps.map((step) => step.maneuver), [
        'depart',
        'turn:right',
        'arrive',
      ]);
      expect(rest.steps.first.distanceMeters, closeTo(600, 3));
      expect(rest.steps.first.durationSeconds, closeTo(60, 1));
      expect(rest.steps.first.location, rest.points.first);
    });

    test('les virages déjà pris n’y sont plus', () {
      final route = routeBy([at(0, 0), at(1000, 0), at(1000, 500)]);
      final rest = (RouteProgressTracker()..follow(route)).remainderFrom(1200)!;
      expect(rest.steps.map((step) => step.instruction), [
        'Étape 1',
        'Vous êtes arrivé',
      ]);
      expect(rest.durationSeconds, closeTo(30, 1));
      // Suivi à son tour, le prochain geste est bien le dernier.
      final next = RouteProgressTracker().update(rest, rest.points.first);
      expect(next.stepIndex, 1);
      expect(next.distanceToNextManeuverMeters, closeTo(300, 3));
    });

    test('au départ, c’est lui-même', () {
      final route = routeBy(_straight);
      final tracker = RouteProgressTracker()..follow(route);
      expect(tracker.remainderFrom(0), same(route));
    });
  });

  group('service', () {
    late http.Request sent;

    RouteOptionsService service(Object? answer, {int status = 200}) =>
        RouteOptionsService(
          endpoint: 'https://chemins.test/route',
          client: MockClient((request) async {
            sent = request;
            return http.Response(
              answer is String ? answer : jsonEncode(answer),
              status,
            );
          }),
        );

    Map<String, Object?> trip(List<LatLng> points, {bool hasToll = false}) => {
      'legs': [
        {'shape': encodePolyline(points)},
      ],
      'summary': {'has_toll': hasToll, 'time': 600, 'length': 4.2},
    };

    test('demande deux autres chemins, au mètre près', () async {
      await service({'trip': trip(_straight)}).between(
        const LatLng(48.8574999, 2.3470001),
        const LatLng(48.8600012, 2.3500049),
        headingDegrees: 361.2,
      );
      expect(sent.method, 'POST');
      expect(sent.headers['X-Client-Id'], isNotEmpty);
      expect(jsonDecode(sent.body), {
        'locations': [
          {'lat': 48.8575, 'lon': 2.347, 'heading': 1},
          {'lat': 48.86, 'lon': 2.35},
        ],
        'costing': 'auto',
        'alternates': 2,
        'directions_type': 'none',
      });
    });

    test('sait éviter les péages', () async {
      await service({
        'trip': trip(_straight),
      }).between(at(0, 0), at(4000, 0), avoidsTolls: true);
      final body = jsonDecode(sent.body) as Map;
      expect(body['costing_options'], {
        'auto': {'use_tolls': 0},
      });
      expect(body.containsKey('alternates'), isFalse);
    });

    test('lit chaque chemin et son péage', () async {
      final paths = await service({
        'trip': trip(_straight, hasToll: true),
        'alternates': [
          {'trip': trip(_detour(200))},
          {'trip': 'abîmé'},
          'abîmé',
        ],
      }).between(at(0, 0), at(4000, 0));
      expect(paths.map((path) => path.hasToll), [true, false]);
      expect(paths.last.points, hasLength(6));
    });

    test('aucun chemin n’est pas une panne', () async {
      Future<List<RoadPath>> ask(Object answer, int status) =>
          service(answer, status: status).between(at(0, 0), at(4000, 0));
      expect(await ask({'error': 'No path could be found'}, 400), isEmpty);
      expect(await ask(<String, Object?>{}, 200), isEmpty);
      for (final (answer, status) in [('en panne', 200), ('en panne', 503)]) {
        await expectLater(
          ask(answer, status),
          throwsA(isA<NetworkException>()),
          reason: '$status',
        );
      }
    });
  });
}
