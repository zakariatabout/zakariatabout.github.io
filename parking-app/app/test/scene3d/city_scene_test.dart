import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/scene3d/city_scene.dart';
import 'package:parking_app/scene3d/city_scene_controller.dart';
import 'package:parking_app/scene3d/drive_camera.dart';
import 'package:parking_app/scene3d/flat_view.dart';
import 'package:parking_app/scene3d/scene_frame.dart';
import 'package:parking_app/scene3d/scene_palette.dart';
import 'package:parking_app/services/routing_service.dart';

import '../support/city.dart';

const _bastille = LatLng(48.8531, 2.3692);
const _screen = Size(390, 844);

FlatView _view([LatLng center = _bastille]) =>
    FlatView(center: center, zoom: 16.5, bearing: 0, size: _screen);

Future<void> _show(
  WidgetTester tester,
  CitySceneController scene, {
  List<ScenePin> pins = const [],
  ScenePalette? palette,
  void Function(FlatView view, {required bool byHand})? onCamera,
  void Function(LatLng point, double metersPerPixel)? onTap,
  ValueChanged<LatLng>? onLongPress,
  ValueGetter<List<Rect>>? obstacles,
  ValueGetter<EdgeInsets>? insets,
  Size screen = _screen,
}) async {
  tester.view
    ..physicalSize = screen
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        key: const Key('image'),
        child: CityScene(
          controller: scene,
          pins: pins,
          palette: palette,
          onCamera: onCamera,
          onTap: onTap,
          onLongPress: onLongPress,
          obstacles: obstacles,
          insets: insets,
        ),
      ),
    ),
  );
}

CitySceneController _scene({DateTime? at}) {
  final scene = CitySceneController(
    tiles: FakeCityServer().store(),
    clock: () => at ?? DateTime.utc(2026, 12, 22, 11),
  );
  addTearDown(scene.dispose);
  return scene;
}

/// Couleurs différentes de l'image à l'écran, et leur luminosité moyenne.
Future<({int colors, double light})> _look(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('image')),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 0.5);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint32List();
  });
  final colors = <int>{};
  var light = 0.0;
  for (final pixel in bytes!) {
    colors.add(pixel);
    light += (pixel & 0xFF) + (pixel >> 8 & 0xFF) + (pixel >> 16 & 0xFF);
  }
  return (colors: colors.length, light: light / bytes.length / 765);
}

void main() {
  testWidgets('la ville apparaît d’elle-même quand ses tuiles arrivent', (
    tester,
  ) async {
    final scene = _scene();
    await _show(tester, scene);
    scene.look(_view());
    // Personne ne touche à rien : la scène se réveille toute seule.
    await tester.pumpAndSettle();

    expect(scene.opacity, 1);
    expect(scene.camera.pitch, closeTo(48, 0.5));
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'elle se pose');
    expect((await _look(tester)).colors, greaterThan(60));
  });

  testWidgets('au repos, une fiche qui grandit chasse les noms de rues', (
    tester,
  ) async {
    const image = Duration(milliseconds: 16);
    final scene = _scene();
    var obstacles = const <Rect>[];
    await _show(tester, scene, obstacles: () => obstacles);
    scene.look(_view());
    await tester.pumpAndSettle(image);
    final named = await _look(tester);

    // Rien n'a bougé : la même image, et la scène se rendort.
    scene.refresh();
    await tester.pumpAndSettle(image);
    expect(await _look(tester), named);

    obstacles = [Offset.zero & _screen];
    scene.refresh();
    await tester.pumpAndSettle(image);
    expect(await _look(tester), isNot(named));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('téléphone couché, la ville va d’un bord à l’autre', (
    tester,
  ) async {
    const lying = Size(844, 390);
    for (final (screen, sheet, shown) in [
      // Debout, ce que la fiche cache ne se dessine pas.
      (_screen, const EdgeInsets.only(bottom: 400), _screen.width * 444),
      (lying, const EdgeInsets.only(right: 420), lying.width * lying.height),
    ]) {
      final scene = _scene();
      await _show(tester, scene, screen: screen, insets: () => sheet);
      scene.look(_view());
      await tester.pumpAndSettle();
      final Size(:width, :height) = scene.shown!.size;
      expect(width * height, shown, reason: '$screen');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('de jour, de nuit, et selon le thème', (tester) async {
    final day = _scene();
    await _show(tester, day);
    day.look(_view());
    await tester.pumpAndSettle();
    final noon = await _look(tester);
    expect(day.cover.value.isBright, isTrue);

    await _show(tester, day, palette: ScenePalette.forSun(-20));
    await tester.pumpAndSettle();
    expect((await _look(tester)).light, lessThan(0.6 * noon.light));

    final night = _scene(at: DateTime.utc(2026, 12, 22, 22));
    await _show(tester, night);
    night.look(_view());
    await tester.pumpAndSettle();
    expect(night.cover.value.isBright, isFalse);
    expect((await _look(tester)).light, lessThan(0.6 * noon.light));
  });

  testWidgets('dessine tout ce qu’on lui confie', (tester) async {
    final scene = _scene();
    await _show(tester, scene);
    scene.look(_view());
    await tester.pumpAndSettle();
    final before = await _look(tester);

    final frame = scene.frame!;
    scene.content = SceneContent(
      subject: 'test',
      ribbons: [
        SceneRibbon.tryCreate(
          Float32List.fromList([-60, 10, 60, 10]),
          color: const Color(0xFFE500D0),
          width: 11,
          curtain: 7,
          through: 0.5,
        )!,
        SceneRibbon.tryCreate(
          Float32List.fromList([-60, -20, 60, -20]),
          color: const Color(0xFFE500D0),
          width: 4,
          isDashed: true,
        )!,
      ],
      dots: const [SceneDot(20, 20, 0xFFE500D0, 3)],
      beacons: const [SceneBeacon(0, 0, 0xFFE500D0)],
      landmark: (15, 15),
    );
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 400));
    expect((await _look(tester)).colors, isNot(before.colors));

    // En conduite, avec l'itinéraire, la voiture et sa flèche.
    scene.start(
      at: _bastille,
      bearing: 90,
      route: DrivingRoute(
        points: [_bastille, frame.toLatLng(60, 0), frame.toLatLng(60, 200)],
        durationSeconds: 40,
        distanceMeters: 260,
        steps: [
          RouteStep(
            instruction: '',
            maneuver: 'turn:left',
            location: frame.toLatLng(60, 0),
            durationSeconds: 1,
            distanceMeters: 200,
          ),
        ],
      ),
    );
    for (final shot in DriveShot.values) {
      scene.shot = shot;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect((await _look(tester)).colors, greaterThan(60));
    }
  });

  group('gestes', () {
    testWidgets('un doigt déplace, deux doigts zooment et inclinent', (
      tester,
    ) async {
      final scene = _scene();
      final views = <FlatView>[];
      await _show(
        tester,
        scene,
        onCamera: (view, {required byHand}) {
          if (byHand) views.add(view);
        },
      );
      scene.look(_view());
      await tester.pumpAndSettle();

      final before = scene.camera;
      await tester.timedDrag(
        find.byType(CityScene),
        const Offset(0, 160),
        const Duration(milliseconds: 400),
      );
      await tester.pumpAndSettle();
      // On tire la ville vers soi : on voit plus au nord.
      expect(scene.camera.y, greaterThan(before.y + 40));
      expect(scene.camera.distance, closeTo(before.distance, 1e-6));
      expect(views.last.center.latitude, greaterThan(_bastille.latitude));

      final center = tester.getCenter(find.byType(CityScene));
      Future<void> twoFingers(
        Offset first,
        Offset second,
        Offset firstMove,
        Offset secondMove,
      ) async {
        final one = await tester.startGesture(center + first);
        final two = await tester.startGesture(center + second);
        for (var step = 0; step < 10; step++) {
          await one.moveBy(firstMove / 10);
          await two.moveBy(secondMove / 10);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await one.up();
        await two.up();
        await tester.pumpAndSettle();
      }

      final wide = scene.camera.distance;
      await twoFingers(
        const Offset(0, -40),
        const Offset(0, 40),
        const Offset(0, -60),
        const Offset(0, 60),
      );
      expect(scene.camera.distance, lessThan(0.7 * wide));

      final tilt = scene.camera.pitch;
      await twoFingers(
        const Offset(-60, 0),
        const Offset(60, 0),
        const Offset(0, 120),
        const Offset(0, 120),
      );
      expect(scene.camera.pitch, lessThan(tilt - 10));
    });

    testWidgets('toucher deux fois rapproche, la molette aussi', (
      tester,
    ) async {
      final scene = _scene();
      await _show(tester, scene, onTap: (_, _) {});
      scene.look(_view());
      await tester.pumpAndSettle();
      final before = scene.camera.distance;

      final center = tester.getCenter(find.byType(CityScene));
      await tester.tapAt(center);
      await tester.pump(kDoubleTapMinTime);
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      expect(scene.camera.distance, closeTo(before / 2, before * 0.02));

      final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(center);
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 320)));
      await tester.pumpAndSettle();
      expect(scene.camera.distance, greaterThan(1.5 * before / 2));
    });

    testWidgets('dit quel lieu on touche', (tester) async {
      final scene = _scene();
      LatLng? tapped;
      LatLng? held;
      double? scale;
      await _show(
        tester,
        scene,
        onTap: (point, metersPerPixel) {
          tapped = point;
          scale = metersPerPixel;
        },
        onLongPress: (point) => held = point,
      );
      scene.look(_view());
      await tester.pumpAndSettle();

      final center = tester.getCenter(find.byType(CityScene));
      await tester.tapAt(center);
      await tester.pump(kDoubleTapTimeout);
      expect(const Distance()(tapped!, _bastille), lessThan(3));
      expect(scale, inInclusiveRange(0.6, 1.4));

      await tester.longPressAt(center + const Offset(80, 0));
      final frame = scene.frame!;
      expect(frame.x(held!.longitude), greaterThan(40));
      expect(frame.y(held!.latitude), closeTo(0, 4));
    });
  });

  testWidgets('un repère reste à sa place dans la ville et se touche', (
    tester,
  ) async {
    final scene = _scene();
    var taps = 0;
    await _show(
      tester,
      scene,
      pins: [
        ScenePin(
          point: _bastille,
          size: const Size(48, 48),
          alignment: Alignment.topCenter,
          lift: 0,
          child: GestureDetector(
            onTap: () => taps++,
            child: const ColoredBox(color: Color(0xFFFF0000)),
          ),
        ),
      ],
    );
    scene.look(_view());
    await tester.pumpAndSettle();

    final box = tester.getRect(find.byType(ColoredBox));
    // Debout sur son point : juste au-dessus du centre de la vue.
    expect(box.bottomCenter.dx, closeTo(195, 1));
    expect(box.bottomCenter.dy, closeTo(422, 1));
    await tester.tapAt(box.center);
    expect(taps, 1);

    scene.look(_view(const LatLng(48.8536, 2.3692)));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(ColoredBox)).bottom, greaterThan(450));
  });

  testWidgets('un repère qui se déplace glisse, sans surgir de nouveau', (
    tester,
  ) async {
    const image = Duration(milliseconds: 16);
    final scene = _scene();
    Future<void> showAt(LatLng point) => _show(
      tester,
      scene,
      pins: [
        ScenePin(
          id: 'moi',
          point: point,
          size: const Size(48, 48),
          child: const ColoredBox(color: Color(0xFFFF0000)),
        ),
      ],
    );
    Rect box() => tester.getRect(find.byType(ColoredBox));
    await showAt(_bastille);
    scene.look(_view());
    await tester.pumpAndSettle(image);
    final start = box();

    await showAt(const Distance().offset(_bastille, 40, 90));
    for (var i = 0; i < 30; i++) {
      await tester.pump(image);
      expect(box().width, closeTo(start.width, 1));
    }
    final halfway = box().center.dx;
    await tester.pumpAndSettle(image);
    final end = box().center.dx;
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(end - start.center.dx, greaterThan(20));
    expect(
      (halfway - start.center.dx) / (end - start.center.dx),
      closeTo(0.5, 0.1),
    );
  });

  testWidgets('deux repères serrés : celui qu’on vise répond', (tester) async {
    final scene = _scene();
    final taps = <String>[];
    ScenePin pin(String name, LatLng point) => ScenePin(
      point: point,
      size: const Size(48, 48),
      child: GestureDetector(
        key: ValueKey(name),
        behavior: HitTestBehavior.opaque,
        onTap: () => taps.add(name),
      ),
    );
    final behind = const Distance().offset(_bastille, 24, 315);
    await _show(
      tester,
      scene,
      pins: [pin('devant', _bastille), pin('derrière', behind)],
    );
    scene.look(_view());
    await tester.pumpAndSettle();

    final front = tester.getRect(find.byKey(const ValueKey('devant')));
    final back = tester.getRect(find.byKey(const ValueKey('derrière')));
    expect(front.contains(back.center), isTrue, reason: 'ils se chevauchent');
    expect((front.center - back.center).distance, greaterThan(16));
    await tester.tapAt(back.center);
    await tester.tapAt(front.center);
    await tester.tapAt(front.bottomRight - const Offset(4, 4));
    expect(taps, ['derrière', 'devant', 'devant']);
  });

  testWidgets('un lecteur d’écran trouve le repère là où il se voit', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final scene = _scene();
    await _show(
      tester,
      scene,
      pins: [
        ScenePin(
          point: _bastille,
          size: const Size(48, 48),
          child: Semantics(
            button: true,
            label: 'Parking',
            child: const ColoredBox(color: Color(0xFFFF0000)),
          ),
        ),
      ],
    );
    void expectAnnouncedWhereSeen() {
      final node = tester.getSemantics(find.byType(ColoredBox));
      var announced = node.rect;
      for (SemanticsNode? part = node; part != null; part = part.parent) {
        if (part.transform case final transform?) {
          announced = MatrixUtils.transformRect(transform, announced);
        }
      }
      final seen = tester.getRect(find.byType(ColoredBox));
      final ratio = tester.view.devicePixelRatio;
      expect(announced.center.dx / ratio, closeTo(seen.center.dx, 1));
      expect(announced.center.dy / ratio, closeTo(seen.center.dy, 1));
    }

    scene.look(_view());
    await tester.pumpAndSettle();
    expectAnnouncedWhereSeen();

    scene.look(_view(const LatLng(48.8536, 2.3702)));
    await tester.pumpAndSettle();
    expectAnnouncedWhereSeen();

    // Loin derrière la caméra, il ne s'annonce plus.
    scene.look(_view(const LatLng(48.9, 2.3692)));
    await tester.pumpAndSettle();
    expect(find.semantics.byLabel('Parking'), findsNothing);
    semantics.dispose();
  });
}
