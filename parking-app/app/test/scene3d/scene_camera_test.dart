import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/scene3d/flat_view.dart';
import 'package:parking_app/scene3d/local_frame.dart';
import 'package:parking_app/scene3d/scene_camera.dart';

const _screen = Size(390, 844);

SceneCamera _camera({
  double pitch = 55,
  double bearing = 30,
  double anchor = 0.7,
  double anchorX = 0.5,
}) => SceneCamera(
  x: 120,
  y: -40,
  distance: 180,
  pitch: pitch,
  bearing: bearing,
  anchor: anchor,
  anchorX: anchorX,
);

void main() {
  group('projection', () {
    test('le point visé est à sa place sur l’écran', () {
      final projection = Projection(_camera(anchorX: 0.6), _screen);

      final place = projection.toScreen(120, -40)!;
      expect(place.dx, closeTo(0.6 * 390, 1e-6));
      expect(place.dy, closeTo(0.7 * 844, 1e-6));
    });

    test('du sol à l’écran et retour, on revient au même point', () {
      for (final camera in [
        _camera(),
        _camera(pitch: 0, bearing: 0),
        _camera(pitch: 66, bearing: 250, anchorX: 0.3),
      ]) {
        final projection = Projection(camera, _screen);
        for (final (x, y) in const [(120.0, -40.0), (160.0, 10.0), (90, -80)]) {
          final back = projection.toGround(
            projection.toScreen(x.toDouble(), y.toDouble())!,
          )!;
          expect(back.$1, closeTo(x, 1e-6));
          expect(back.$2, closeTo(y, 1e-6));
        }
      }
    });

    test('vue du ciel, un mètre vaut le même nombre de pixels partout', () {
      final projection = Projection(_camera(pitch: 0, bearing: 0), _screen);
      final from = projection.toScreen(100, 0)!;
      final to = projection.toScreen(150, 0)!;

      expect(to.dx - from.dx, closeTo(50 * projection.scaleAt(0, 0), 1e-6));
      expect(to.dy, closeTo(from.dy, 1e-6));
    });

    test('rien derrière la caméra ni au-dessus de l’horizon', () {
      final projection = Projection(_camera(pitch: 66), _screen);

      expect(projection.horizon, greaterThan(0));
      expect(projection.toGround(Offset(195, projection.horizon - 5)), isNull);
      expect(
        projection.toGround(Offset(195, projection.horizon + 5)),
        isNotNull,
      );
      expect(projection.toScreen(-300, -760), isNull);
    });

    test('écarte ce qui ne peut pas se voir', () {
      final projection = Projection(_camera(bearing: 0), _screen);

      expect(projection.canSee(120, -40, 5), isTrue);
      expect(projection.canSee(120, 300, 20, 30), isTrue, reason: 'devant');
      expect(projection.canSee(120, -400, 20), isFalse, reason: 'derrière');
      expect(projection.canSee(900, -40, 20), isFalse, reason: 'à côté');
      // Son pied est sous l'écran, son toit y entre.
      final foot = projection.toGround(Offset(195, _screen.height + 60))!;
      expect(projection.canSee(foot.$1, foot.$2, 1), isFalse);
      expect(projection.canSee(foot.$1, foot.$2, 1, 40), isTrue);
    });

    test('au-dessus de la fiche d’un grand écran, la ville se voit', () {
      const screen = Size(1280, 800);
      const free = Rect.fromLTRB(72, 8, 820, 792);
      final camera = _camera(pitch: 40, bearing: 0);
      final all = Projection(camera, screen);
      final (x, y) = all.toGround(const Offset(1200, 40))!;

      expect(all.canSee(x, y, 5), isTrue);
      expect(
        Projection(camera, screen, visible: free).canSee(x, y, 5),
        isFalse,
        reason: 'un téléphone ne dessine pas sous sa fiche',
      );
      expect(
        Projection(
          camera,
          screen,
          visible: free,
          shown: Offset.zero & screen,
        ).canSee(x, y, 5),
        isTrue,
      );
    });
  });

  group('caméra', () {
    test('tourne par le plus court chemin', () {
      expect(SceneCamera.turn(350, 10), 20);
      expect(SceneCamera.turn(10, 350), -20);
      final middle = SceneCamera.lerp(
        _camera(bearing: 350),
        _camera(bearing: 10),
        0.5,
      );
      expect(middle.bearing % 360, closeTo(0, 1e-9));
    });

    test('recule d’un pas régulier', () {
      final middle = SceneCamera.lerp(
        _camera().copyWith(distance: 100),
        _camera().copyWith(distance: 400),
        0.5,
      );
      expect(middle.distance, closeTo(200, 1e-9));
    });
  });

  group('carte à plat', () {
    const center = LatLng(48.8531, 2.3692);
    final frame = LocalFrame(const LatLng(48.85, 2.35));

    test('la même vue, de biais puis à plat', () {
      for (final view in const [
        FlatView(center: center, zoom: 16.4, bearing: 0, size: _screen),
        FlatView(center: center, zoom: 14.2, bearing: 130, size: _screen),
      ]) {
        final camera = view.toCamera(
          frame,
          anchor: const Offset(0.5, 0.36),
          pitch: 48,
        );
        final back = FlatView.of(camera, frame, _screen);

        expect(back.center.latitude, closeTo(center.latitude, 1e-9));
        expect(back.center.longitude, closeTo(center.longitude, 1e-9));
        expect(back.zoom, closeTo(view.zoom, 1e-9));
        expect(back.bearing, closeTo(view.bearing, 1e-9));
      }
    });

    test('sans inclinaison, chaque lieu tombe au même pixel', () {
      const view = FlatView(
        center: center,
        zoom: 16,
        bearing: 0,
        size: _screen,
      );
      final projection = Projection(
        view.toCamera(frame, anchor: const Offset(0.5, 0.3), pitch: 0),
        _screen,
      );
      // Mercator au zoom 16 : 256 × 2^16 pixels pour 360°.
      const east = LatLng(48.8531, 2.3700);
      final place = projection.toScreen(
        frame.x(east.longitude),
        frame.y(east.latitude),
      )!;
      const pixels = 0.0008 / 360 * 256 * 65536;
      expect(place.dx, closeTo(195 + pixels, 0.01));
      expect(place.dy, closeTo(422, 0.01));
    });
  });

  test('repère métrique : aller et retour, et bonne échelle', () {
    final frame = LocalFrame(const LatLng(48.85, 2.35));
    const place = LatLng(48.8606, 2.3376);
    final (x, y) = (frame.x(place.longitude), frame.y(place.latitude));

    final back = frame.toLatLng(x, y);
    expect(back.latitude, closeTo(place.latitude, 1e-9));
    expect(back.longitude, closeTo(place.longitude, 1e-9));
    final meters = Offset(x, y).distance;
    expect(
      meters,
      closeTo(const Distance()(frame.origin, place), meters * 0.005),
    );
  });
}
