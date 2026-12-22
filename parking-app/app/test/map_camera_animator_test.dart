import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/map_camera_animator.dart';

const _paris = LatLng(48.8566, 2.3522);
const _berlin = LatLng(52.4870, 13.4250);

/// Tuiles sans réseau, reçues après 80 ms.
class _Tiles extends TileProvider {
  _Tiles(this.image);

  final ui.Image image;

  /// Zooms des tuiles demandées, dans l'ordre.
  final List<int> askedZooms = [];

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _TileImage(coordinates, image, onLoad: askedZooms.add);
}

class _TileImage extends ImageProvider<_TileImage> {
  const _TileImage(this.coordinates, this.image, {required this.onLoad});

  final TileCoordinates coordinates;
  final ui.Image image;

  /// Appelé avec le zoom de la tuile quand elle part au téléchargement.
  final ValueChanged<int> onLoad;

  @override
  Future<_TileImage> obtainKey(ImageConfiguration configuration) async => this;

  @override
  ImageStreamCompleter loadImage(_TileImage key, ImageDecoderCallback decode) {
    onLoad(coordinates.z);
    return OneFrameImageStreamCompleter(
      Future.delayed(
        const Duration(milliseconds: 80),
        () => ImageInfo(image: image.clone()),
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _TileImage && other.coordinates == coordinates;

  @override
  int get hashCode => coordinates.hashCode;
}

void main() {
  late MapController controller;
  late MapCameraAnimator animator;

  // Les tuiles d'un test ne doivent pas servir au suivant.
  setUp(() => imageCache.clear());

  Future<void> show(
    WidgetTester tester, {
    double rotation = 0,
    TileProvider? tiles,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shown = controller = MapController();
    final moving = animator = MapCameraAnimator(
      vsync: tester,
      controller: shown,
    );
    addTearDown(moving.dispose);
    await tester.pumpWidget(
      MaterialApp(
        // Une carte neuve à chaque appel.
        home: FlutterMap(
          key: UniqueKey(),
          mapController: controller,
          options: MapOptions(
            initialCenter: _paris,
            initialZoom: 16,
            initialRotation: rotation,
          ),
          children: [
            if (tiles != null)
              TileLayer(
                urlTemplate: 'sans-reseau',
                tileProvider: tiles,
                tileUpdateTransformer: animator.tileUpdates,
                tileDisplay: const TileDisplay.fadeIn(
                  duration: Duration(milliseconds: 200),
                ),
              ),
          ],
        ),
      ),
    );
  }

  testWidgets('dans le quartier, la carte glisse', (tester) async {
    await show(tester);
    const next = LatLng(48.8600, 2.3522);
    animator.animateTo(center: next, zoom: 16);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final midway = controller.camera.center.latitude;
    expect(midway, greaterThan(_paris.latitude));
    expect(midway, lessThan(next.latitude));
    await tester.pumpAndSettle();
    expect(controller.camera.center.latitude, closeTo(next.latitude, 1e-6));
  });

  testWidgets('d’une ville à l’autre, elle y va d’un coup', (tester) async {
    await show(tester);
    animator.animateTo(center: _berlin, zoom: 15);
    await tester.pump();
    expect(controller.camera.center, _berlin);
    expect(controller.camera.zoom, 15);
    await tester.pumpAndSettle();
    expect(controller.camera.center, _berlin);
  });

  testWidgets('la dernière cible demandée l’emporte', (tester) async {
    await show(tester);
    animator.animateTo(center: _berlin, zoom: 15);
    const next = LatLng(48.8600, 2.3522);
    animator.animateTo(center: next, zoom: 16);
    await tester.pumpAndSettle();
    expect(controller.camera.center.latitude, closeTo(next.latitude, 1e-6));

    animator.animateTo(center: _berlin, zoom: 15);
    animator.stop();
    await tester.pumpAndSettle();
    expect(controller.camera.center.latitude, closeTo(next.latitude, 1e-6));
  });

  testWidgets('animations réduites : elle ne glisse jamais', (tester) async {
    await show(tester);
    animator.reduceMotion = true;
    const next = LatLng(48.8570, 2.3522);
    animator.animateTo(center: next);
    await tester.pump();
    expect(controller.camera.center, next);
  });

  /// Tuiles d'une couleur unie, sans réseau.
  Future<_Tiles> tiles(WidgetTester tester) async => _Tiles(
    (await tester.runAsync(
      () => createTestImage(width: 4, height: 4, cache: false),
    ))!,
  );

  int visibleTiles(WidgetTester tester) => tester
      .widgetList<RawImage>(find.byType(RawImage))
      .where((tile) => tile.image != null && (tile.opacity?.value ?? 1) == 1)
      .length;

  Future<void> wait(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('en glissant, seules les tuiles de l’arrivée sont demandées', (
    tester,
  ) async {
    final provider = await tiles(tester);
    await show(tester, tiles: provider);
    await wait(tester);
    expect(provider.askedZooms.toSet(), {16});
    provider.askedZooms.clear();

    animator.animateTo(center: const LatLng(48.8600, 2.3522), zoom: 18);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    // Dès le départ, et sans passer par le zoom 17.
    expect(provider.askedZooms.toSet(), {18});
    final asked = provider.askedZooms.length;
    await wait(tester);
    expect(provider.askedZooms, hasLength(asked));
    expect(visibleTiles(tester), greaterThanOrEqualTo(8));

    // Un glissement interrompu ne laisse pas la carte sans tuiles.
    animator.animateTo(center: _paris, zoom: 15);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    animator.stop();
    controller.move(const LatLng(48.8590, 2.3522), 17);
    await wait(tester);
    expect(provider.askedZooms, contains(17));
    expect(visibleTiles(tester), greaterThanOrEqualTo(8));
  });

  testWidgets('changer de ville en arrière-plan : les tuiles sont là au '
      'retour', (tester) async {
    await show(tester, tiles: await tiles(tester));
    await wait(tester);
    expect(visibleTiles(tester), greaterThanOrEqualTo(8));

    // L'onglet passe derrière avant que la carte ne change de ville : plus
    // aucune image n'est dessinée, mais les minuteries courent toujours.
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    animator.animateTo(center: _berlin, zoom: 15);
    await wait(tester);
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await wait(tester);

    expect(controller.camera.center, _berlin);
    expect(visibleTiles(tester), greaterThanOrEqualTo(8));
  });

  testWidgets('cadrer depuis une carte tournée donne le même cadre', (
    tester,
  ) async {
    final fit = CameraFit.coordinates(
      coordinates: const [LatLng(48.8566, 2.3500), LatLng(48.8590, 2.3522)],
      // Une fiche couvre le bas de l'écran.
      padding: const EdgeInsets.only(
        left: 20,
        right: 20,
        top: 100,
        bottom: 400,
      ),
    );
    await show(tester);
    animator.animateFit(fit);
    await tester.pumpAndSettle();
    final expected = controller.camera;

    await show(tester, rotation: 130);
    animator.animateFit(fit);
    await tester.pumpAndSettle();
    final actual = controller.camera;
    expect(actual.rotation % 360, closeTo(0, 1e-6));
    expect(actual.zoom, closeTo(expected.zoom, 1e-6));
    expect(
      const Distance()(actual.center, expected.center),
      lessThanOrEqualTo(1),
    );
  });
}
