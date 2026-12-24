import 'dart:ui';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/scene3d/city_scene_controller.dart';
import 'package:parking_app/scene3d/drive_camera.dart';
import 'package:parking_app/scene3d/flat_view.dart';
import 'package:parking_app/scene3d/scene_camera.dart';
import 'package:parking_app/scene3d/scene_frame.dart';
import 'package:parking_app/services/routing_service.dart';

import '../support/city.dart';

const _bastille = LatLng(48.8531, 2.3692);
const _screen = Size(390, 844);

/// Mardi 22 décembre 2026, midi à Paris.
final _noon = DateTime.utc(2026, 12, 22, 11);

FlatView _view({
  LatLng center = _bastille,
  double zoom = 16,
  double bearing = 0,
}) => FlatView(center: center, zoom: zoom, bearing: bearing, size: _screen);

/// Laisse passer [seconds] à l'écran, image par image.
bool _play(CitySceneController scene, double seconds) {
  var isMoving = true;
  for (var time = 0.0; time < seconds; time += 1 / 30) {
    isMoving = scene.advance(1 / 30, _screen);
  }
  return isMoving;
}

/// Scène dont la ville est chargée autour de Bastille, et posée.
Future<CitySceneController> _ready(
  FakeCityServer server, {
  bool reduceMotion = false,
}) async {
  final scene = CitySceneController(tiles: server.store(), clock: () => _noon)
    ..reduceMotion = reduceMotion;
  addTearDown(scene.dispose);
  scene.look(_view());
  _play(scene, 0.1);
  await pumpEventQueue();
  _play(scene, 3);
  return scene;
}

/// 300 m vers l'est, puis 200 m vers le nord.
DrivingRoute _route() {
  const corner = LatLng(48.8531, 2.37329);
  const end = LatLng(48.8549, 2.37329);
  RouteStep step(String maneuver, LatLng at, double meters) => RouteStep(
    instruction: maneuver,
    maneuver: maneuver,
    location: at,
    durationSeconds: meters / 8,
    distanceMeters: meters,
  );
  return DrivingRoute(
    points: const [_bastille, corner, end],
    durationSeconds: 62,
    distanceMeters: 500,
    steps: [
      step('depart', _bastille, 300),
      step('turn:left', corner, 200),
      step('arrive', end, 0),
    ],
  );
}

void main() {
  group('la ville', () {
    test('ne se montre qu’une fois chargée', () async {
      final server = FakeCityServer();
      final scene = CitySceneController(
        tiles: server.store(),
        clock: () => _noon,
      );
      addTearDown(scene.dispose);
      scene.look(_view());
      _play(scene, 1);
      expect(scene.cover.value.isShown, isFalse);
      expect(scene.cover.value.needsMap, isTrue);

      await pumpEventQueue();
      _play(scene, 3);
      expect(scene.cover.value.isShown, isTrue);
      expect(scene.cover.value.needsMap, isFalse);
      expect(scene.camera.pitch, closeTo(48, 0.5));
      expect(scene.opacity, 1);
    });

    test('rend la place à la carte à plat si elle manque', () async {
      final server = FakeCityServer();
      final scene = await _ready(server);

      server.status = 503;
      scene.look(_view(center: const LatLng(48.90, 2.30)));
      _play(scene, 3);
      expect(scene.cover.value.isShown, isTrue, reason: 'elle peut arriver');
      _play(scene, 6);
      expect(scene.cover.value.isShown, isFalse);
      expect(scene.cover.value.needsMap, isTrue);
    });

    test('de loin, se redresse et s’efface devant la carte', () async {
      final scene = await _ready(FakeCityServer());

      scene.look(_view(zoom: 12));
      _play(scene, 3);
      expect(scene.camera.pitch, 0);
      expect(scene.opacity, 0);
      expect(scene.cover.value.needsMap, isTrue);

      scene.look(_view());
      _play(scene, 3);
      expect(scene.opacity, 1);
    });

    test('de loin, ne charge que la ville où l’on va', () async {
      final server = FakeCityServer();
      final scene = CitySceneController(
        tiles: server.store(),
        clock: () => _noon,
      );
      addTearDown(scene.dispose);
      scene.look(_view(zoom: 13));
      _play(scene, 1);
      await pumpEventQueue();
      expect(server.requests, isEmpty);

      scene.warmUp(_bastille);
      _play(scene, 0.1);
      await pumpEventQueue();
      _play(scene, 1);
      expect(server.tileRequests, isNotEmpty);
      // Elle est prête, et attend qu'on s'en approche.
      expect(scene.cover.value.isReady, isTrue);
      expect(scene.cover.value.isShown, isFalse);
      scene.look(_view());
      _play(scene, 2);
      expect(scene.opacity, 1);
    });

    group('avant d’aller dans un autre quartier', () {
      const republique = LatLng(48.8674, 2.3636);
      const montmartre = LatLng(48.8867, 2.3431);

      test('attend que la ville y soit', () async {
        final server = FakeCityServer();
        final scene = await _ready(server);
        final before = server.tileRequests.length;
        var landed = 0;
        expect(scene.landAt(montmartre, () => landed++), isTrue);
        expect(landed, 0);
        _play(scene, 0.1);
        await pumpEventQueue();
        expect(server.tileRequests.length, greaterThan(before));
        expect(landed, 1);
        // Elle y est : plus rien à attendre.
        expect(scene.landAt(montmartre, () => landed++), isFalse);
        expect(landed, 1);
      });

      test('n’attend pas plus d’une seconde', () async {
        final server = FakeCityServer();
        final scene = await _ready(server);
        server.status = 503;
        fakeAsync((async) {
          var landed = 0;
          expect(scene.landAt(montmartre, () => landed++), isTrue);
          _play(scene, 0.1);
          async.elapse(const Duration(milliseconds: 800));
          expect(landed, 0);
          async.elapse(const Duration(milliseconds: 200));
          expect(landed, 1);
        });
      });

      test('une autre destination annule la première', () async {
        final server = FakeCityServer();
        final scene = await _ready(server);
        final landed = <String>[];
        scene
          ..landAt(montmartre, () => landed.add('Montmartre'))
          ..landAt(republique, () => landed.add('République'));
        _play(scene, 0.1);
        await pumpEventQueue();
        expect(landed, isNot(contains('Montmartre')));
      });

      test('une autre région ne s’attend pas : il faut tout changer', () async {
        final scene = await _ready(FakeCityServer());
        expect(
          scene.landAt(const LatLng(33.5903, -7.5910), () => fail('trop tard')),
          isFalse,
        );
      });

      test('sait s’il y a du vide à survoler', () async {
        final scene = await _ready(FakeCityServer());
        const near = LatLng(48.8545, 2.3701);
        expect(scene.isReadyBetween(_bastille, near), isTrue);
        expect(scene.isReadyBetween(_bastille, montmartre), isFalse);
      });
    });

    test('sur un grand écran, se charge jusqu’au bord, fiche ou pas', () async {
      const screen = Size(1280, 800);
      Future<int> asked({Rect? shown}) async {
        final server = FakeCityServer();
        final scene =
            CitySceneController(tiles: server.store(), clock: () => _noon)
              ..visible = const Rect.fromLTRB(500, 8, 820, 792)
              ..shown = shown;
        addTearDown(scene.dispose);
        scene.look(
          FlatView(center: _bastille, zoom: 16.8, bearing: 0, size: screen),
        );
        for (var frame = 0; frame < 90; frame++) {
          scene.advance(1 / 30, screen);
        }
        await pumpEventQueue();
        return server.tileRequests.length;
      }

      final besideTheSheet = await asked();
      expect(
        await asked(shown: Offset.zero & screen),
        greaterThan(besideTheSheet),
      );
    });

    test('se pose, puis ne consomme plus rien', () async {
      final scene = await _ready(FakeCityServer());
      expect(_play(scene, 10), isFalse);

      scene.arrive();
      expect(_play(scene, 0.5), isTrue);
      expect(_play(scene, 3), isFalse);
    });

    test('sans animations, tout est en place d’un coup', () async {
      final server = FakeCityServer();
      final scene = CitySceneController(
        tiles: server.store(),
        clock: () => _noon,
      )..reduceMotion = true;
      addTearDown(scene.dispose);
      scene.look(_view());
      _play(scene, 0.1);
      await pumpEventQueue();
      _play(scene, 0.1);
      expect(scene.opacity, 1);
      expect(scene.camera.pitch, closeTo(48, 0.5));
      expect(_play(scene, 0.1), isFalse);
    });

    test('traduit le nom des rues qu’elle connaît', () async {
      final scene = await _ready(FakeCityServer());
      expect(scene.readableNameOf('神宮通り'), 'Jingu-dori');
    });
  });

  group('cadrage', () {
    const within = Rect.fromLTRB(20, 120, 370, 420);
    const free = Rect.fromLTRB(0, 80, 390, 440);

    LatLng near(double north, double east) =>
        LatLng(_bastille.latitude + north, _bastille.longitude + east);

    /// Place de [point] à l'écran quand la carte à plat montre [view].
    Offset placeOf(CitySceneController scene, FlatView view, LatLng point) {
      final frame = scene.frame!;
      final camera = view.toCamera(
        frame,
        anchor: Offset(
          free.center.dx / _screen.width,
          free.center.dy / _screen.height,
        ),
        pitch: 48,
      );
      return Projection(
        camera,
        _screen,
      ).toScreen(frame.x(point.longitude), frame.y(point.latitude))!;
    }

    test('montre tout ce qui compte, au plus près', () async {
      final scene = await _ready(FakeCityServer());
      final places = [_bastille, near(0.0008, 0.0010), near(-0.0006, -0.0008)];

      final view = scene.fit(
        [
          FitGroup([places.first]),
          FitGroup(places.sublist(1)),
        ],
        within: within,
        free: free,
        size: _screen,
        maxZoom: 19,
      )!;

      final spots = [for (final place in places) placeOf(scene, view, place)];
      for (final spot in spots) {
        expect(within.inflate(1).contains(spot), isTrue, reason: '$spot');
      }
      // Rien à gagner à s'approcher : l'un des bords est atteint.
      final box = Rect.fromLTRB(
        spots.map((spot) => spot.dx).reduce((a, b) => a < b ? a : b),
        spots.map((spot) => spot.dy).reduce((a, b) => a < b ? a : b),
        spots.map((spot) => spot.dx).reduce((a, b) => a > b ? a : b),
        spots.map((spot) => spot.dy).reduce((a, b) => a > b ? a : b),
      ).inflate(14);
      final used = [
        box.width / within.width,
        box.height / within.height,
      ].reduce((a, b) => a > b ? a : b);
      expect(used, greaterThan(0.9));
    });

    test('laisse de côté un lieu trop loin, sauf les deux premiers', () async {
      final scene = await _ready(FakeCityServer());
      FlatView? fit(List<LatLng> points) => scene.fit(
        [
          for (final point in points) FitGroup([point]),
        ],
        within: within,
        free: free,
        size: _screen,
        maxZoom: 18,
      );

      final close = fit([_bastille, near(0.0005, 0), near(0, 0.001)])!;
      final withFar = fit([
        _bastille,
        near(0.0005, 0),
        near(0.03, 0),
        near(0, 0.001),
      ])!;
      expect(withFar.zoom, closeTo(close.zoom, 1e-9));
      // Une rue à cinq cents mètres se montre encore en relief.
      expect(fit([_bastille, near(-0.0045, 0)]), isNotNull);
      // Les deux premiers ne tiennent pas ensemble en relief : à la carte à
      // plat de les montrer.
      expect(fit([_bastille, near(0.08, 0)]), isNull);
    });

    test('un lieu de plus ne cache pas le conseil', () async {
      final scene = await _ready(FakeCityServer());
      const label = Rect.fromLTRB(-60, -40, 60, 0);
      final advice = near(0.0004, 0.0002);

      final view = scene.fit(
        [
          const FitGroup([_bastille], label: label),
          FitGroup([advice], label: label, isAdvice: true),
          FitGroup([near(-0.004, 0.003)]),
        ],
        within: within,
        free: free,
        size: _screen,
        maxZoom: 19,
      )!;

      final destination = label.shift(placeOf(scene, view, _bastille));
      final shown = label.shift(placeOf(scene, view, advice));
      expect(shown.overlaps(destination), isFalse);
    });

    test('rien à cadrer, ou pas la place', () async {
      final scene = await _ready(FakeCityServer());
      FlatView? fit(List<FitGroup> groups, Rect within) => scene.fit(
        groups,
        within: within,
        free: free,
        size: _screen,
        maxZoom: 18,
      );
      expect(fit(const [], within), isNull);
      expect(
        fit(const [
          FitGroup([_bastille]),
        ], const Rect.fromLTWH(0, 0, 20, 300)),
        isNull,
      );
    });
  });

  group('à la main', () {
    test('la vue choisie du doigt fait foi, puis la carte reprend', () async {
      final scene = await _ready(FakeCityServer());
      scene.moveTo(scene.camera.copyWith(bearing: 90), tilt: 90);
      expect(scene.leads, isTrue);
      expect(scene.camera.pitch, 66, reason: 'jamais à l’horizontale');
      expect(scene.flatView!.bearing, closeTo(90, 1e-9));

      scene.moveTo(scene.camera.copyWith(distance: 1));
      expect(scene.camera.distance, 60, reason: 'pas dans le sol');

      scene.look(_view());
      expect(scene.leads, isFalse);
      _play(scene, 0.4);
      expect(scene.camera.bearing, inExclusiveRange(1, 89));
      _play(scene, 1);
      expect(scene.camera.bearing, closeTo(0, 1e-6));

      scene.resetTilt();
      _play(scene, 1);
      expect(scene.camera.pitch, closeTo(48, 0.5));
    });
  });

  group('conduite', () {
    test('suit la voiture, plonge sur le virage et clignote', () async {
      final scene = await _ready(FakeCityServer());
      final route = _route();
      scene.start(at: _bastille, bearing: 90, route: route);
      expect(scene.isDriving, isTrue);
      expect(scene.isFollowing, isTrue);

      final frame = scene.frame!;
      const speed = 10.0;
      for (var second = 1; second <= 26; second++) {
        final meters = second * speed;
        scene.addFix(
          frame.toLatLng(meters, 0),
          speed: speed,
          bearing: 90,
          routeMeters: meters,
        );
        _play(scene, 1);
      }
      final shown = scene.frameFor(reach: 620);
      final car = shown.car!;
      // La voiture n'a ni retard ni avance de plus de quelques mètres.
      expect(car.x, closeTo(270, 8));
      expect(car.y, closeTo(0, 1));
      expect(car.bearing, closeTo(90, 2));
      expect(car.blinker, Blinker.left);
      expect(shown.route!.turn, isNotNull);
      expect(shown.route!.from, closeTo(270, 8));
      expect(shown.clearsView, isTrue);
      expect(scene.camera.distance, lessThan(125));
      // La caméra tourne la tête avant le volant.
      expect(scene.camera.bearing, lessThan(car.bearing));
    });

    test(
      'au sortir d’un tunnel, reprend sa vraie place sans attendre',
      () async {
        final scene = await _ready(FakeCityServer());
        scene.start(at: _bastille, bearing: 90, route: _route());
        final frame = scene.frame!;
        double shownAt(double meters) {
          scene.addFix(
            frame.toLatLng(meters, 0),
            speed: 10,
            bearing: 90,
            routeMeters: meters,
          );
          _play(scene, 1);
          return scene.frameFor(reach: 620).car!.x;
        }

        for (var meters = 100.0; meters < 170; meters += 10) {
          shownAt(meters);
        }
        expect(shownAt(170), closeTo(180, 6));
        // On se croyait 80 m trop loin, puis 60 m trop près.
        expect(shownAt(90), closeTo(100, 20));
        expect(shownAt(100), closeTo(110, 6));
        expect(shownAt(170), closeTo(180, 20));
      },
    );

    test('sait quand l’itinéraire passe sous un tunnel', () async {
      final city = TileDraft()
        ..road([(0, 800), (1600, 800)], tags: {'brunnel': 'tunnel'})
        ..road([(800, 0), (800, 1600)])
        ..road([(0, 850), (1600, 850)]);
      final scene = await _ready(FakeCityServer(city.encode()));
      final frame = scene.frame!;
      final (west, north) = frame.tileCorner(14, 0, 0);
      final side = frame.tileMeters(14);
      // Coin de la tuile où l'on est.
      final left = west + ((0 - west) / side).floor() * side;
      final top = north - ((north - 0) / side).floor() * side;
      LatLng at(double east, double south) =>
          frame.toLatLng(left + east * side / 1600, top - south * side / 1600);

      expect(scene.isCovered(at(700, 800), 90), isTrue);
      expect(scene.isCovered(at(700, 804), 268), isTrue, reason: 'à rebours');
      expect(scene.isCovered(at(800, 800), 0), isFalse, reason: 'au-dessus');
      expect(scene.isCovered(at(700, 850), 90), isFalse, reason: 'à côté');
    });

    test('arrivée, se tourne vers le parking et se pose', () async {
      final scene = await _ready(FakeCityServer());
      final route = _route();
      final end = route.points.last;
      final frame = scene.frame!;
      // Le parking est au bord de la rue, à droite.
      final garage = LatLng(end.latitude, end.longitude + 0.0004);
      scene.start(at: _bastille, bearing: 90, route: route, target: garage);
      scene.shot = DriveShot.arrived;
      scene.addFix(end, speed: 0, bearing: 0, routeMeters: 500);
      expect(_play(scene, 12), isFalse, reason: 'plus rien ne bouge');

      final car = scene.frameFor(reach: 620).car!;
      expect(car.x, closeTo(frame.x(end.longitude), 1));
      expect(car.isBraking, isTrue);
      expect(scene.camera.bearing, inInclusiveRange(25, 36));
    });

    test('le doigt lâche la voiture, un bouton la retrouve', () async {
      final scene = await _ready(FakeCityServer());
      scene.start(at: _bastille, bearing: 90, route: _route());
      _play(scene, 3);
      scene.moveTo(scene.camera.copyWith(x: scene.camera.x + 200));
      expect(scene.isFollowing, isFalse);
      expect(scene.isDriving, isTrue);
      _play(scene, 1);
      expect(scene.camera.x, greaterThan(150));

      scene.follow();
      _play(scene, 5);
      expect(scene.camera.x, closeTo(0, 5));

      scene.stop();
      expect(scene.isDriving, isFalse);
      expect(scene.frameFor(reach: 620).car, isNull);
    });

    test('un nouvel itinéraire ne fait pas sauter la voiture', () async {
      final scene = await _ready(FakeCityServer());
      scene.start(at: _bastille, bearing: 90, route: _route());
      final frame = scene.frame!;
      scene.addFix(
        frame.toLatLng(30, 0),
        speed: 8,
        bearing: 90,
        routeMeters: 30,
      );
      _play(scene, 1);
      final before = scene.frameFor(reach: 620).car!;

      final other = DrivingRoute(
        points: [frame.toLatLng(38, 0), frame.toLatLng(38, 200)],
        durationSeconds: 25,
        distanceMeters: 200,
      );
      scene.setRoute(other);
      scene.advance(1 / 60, _screen);
      final after = scene.frameFor(reach: 620);
      expect(after.car!.x, closeTo(before.x, 1));
      expect(after.car!.y, closeTo(before.y, 1));
      expect(after.route!.path.length, closeTo(200, 1));

      scene.setRoute(null);
      expect(scene.frameFor(reach: 620).route, isNull);
    });
  });

  test('ailleurs dans le monde, rien de l’ancienne ville ne reste', () async {
    final scene = await _ready(FakeCityServer());
    scene.content = const SceneContent(
      subject: 'Bastille',
      dots: [SceneDot(0, 0, 0xFFFFFFFF, 1)],
    );
    final before = scene.frame;

    scene.look(_view(center: const LatLng(35.6595, 139.7005)));
    expect(scene.frame, isNot(same(before)));
    expect(scene.content.dots, isEmpty);
    _play(scene, 0.1);
    expect(scene.cover.value.isShown, isFalse);
    await pumpEventQueue();
    _play(scene, 3);
    expect(scene.cover.value.isShown, isTrue);
  });
}
