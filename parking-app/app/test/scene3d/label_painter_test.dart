import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/scene3d/city_tile.dart';
import 'package:parking_app/scene3d/route_path.dart';
import 'package:parking_app/scene3d/scene_camera.dart';
import 'package:parking_app/scene3d/scene_frame.dart';
import 'package:parking_app/scene3d/scene_palette.dart';
import 'package:parking_app/scene3d/scene_renderer.dart';
import 'package:parking_app/scene3d/sun.dart';

import '../support/city.dart';

const _size = Size(390, 844);
const _visible = Rect.fromLTRB(0, 96, 390, 610);

/// Au carrefour le plus proche du milieu de la tuile.
const _camera = SceneCamera(
  x: 750,
  y: -750,
  distance: 260,
  pitch: 55,
  bearing: 0,
);

/// Dessine [frame] et rend l'emplacement de chaque nom écrit.
List<Rect> _labelsOf(SceneRenderer renderer, SceneFrame frame) => [
  for (final (box, _) in _textsOf(renderer, frame)) box,
];

/// Dessine [frame] et rend chaque nom écrit, avec son emplacement.
List<(Rect, ui.Paragraph)> _textsOf(SceneRenderer renderer, SceneFrame frame) {
  final canvas = TestRecordingCanvas();
  renderer.paint(canvas, _size, frame);
  final boxes = <(Rect, ui.Paragraph)>[];
  final saved = <(Offset, double)>[];
  var origin = Offset.zero;
  var scale = 1.0;
  for (final RecordedInvocation(:invocation) in canvas.invocations) {
    final arguments = invocation.positionalArguments;
    switch (invocation.memberName) {
      case #save || #saveLayer:
        saved.add((origin, scale));
      case #restore:
        (origin, scale) = saved.removeLast();
      case #translate:
        origin += Offset(arguments[0] as double, arguments[1] as double);
      case #scale:
        scale *= arguments[0] as double;
      case #drawParagraph:
        final text = arguments[0] as ui.Paragraph;
        final corner = origin + (arguments[1] as Offset) * scale;
        // Centré, le texte commence en retrait dans son paragraphe.
        final inset = (text.width - text.longestLine) / 2;
        boxes.add((
          (corner + Offset(inset, 0) * scale) &
              Size(text.longestLine, text.height) * scale,
          text,
        ));
      default:
    }
  }
  // Chaque nom est écrit deux fois : son halo, puis lui.
  return [for (var index = 1; index < boxes.length; index += 2) boxes[index]];
}

void main() {
  late CityTile city;
  late SceneRenderer renderer;

  setUp(() async {
    city = await buildCityTile(
      CityTileSource(bytes: gridCity(), west: 0, north: 0, meters: 1600),
    );
    renderer = SceneRenderer();
  });

  tearDown(() => renderer.dispose());

  SceneFrame frame(
    double seconds, {
    SceneCamera camera = _camera,
    List<Rect> obstacles = const [],
    SceneRoute? route,
    List<CityTile>? tiles,
  }) => SceneFrame(
    camera: camera,
    palette: ScenePalette.day,
    sun: const SunPosition(40, 200),
    tiles: [
      for (final tile in tiles ?? [city]) (tile: tile, appearedAt: -10),
    ],
    seconds: seconds,
    visible: _visible,
    obstacles: obstacles,
    route: route,
  );

  test('les noms se lisent : visibles, et jamais l’un sur l’autre', () {
    final labels = _labelsOf(renderer, frame(1));
    expect(labels.length, inInclusiveRange(3, 8));
    for (final (index, label) in labels.indexed) {
      expect(_visible.contains(label.center), isTrue);
      expect(label.left, greaterThan(0));
      expect(label.right, lessThan(_size.width));
      for (final other in labels.skip(index + 1)) {
        expect(label.overlaps(other), isFalse);
      }
    }
  });

  test('un nom long tient sur deux lignes, entier et centré', () async {
    final city = await buildCityTile(
      CityTileSource(
        bytes: gridCity(street: 'Bd Al Massira'),
        west: 0,
        north: 0,
        meters: 1600,
      ),
    );
    final labels = _textsOf(renderer, frame(1, tiles: [city]));
    final long = [
      for (final (box, text) in labels)
        if (text.numberOfLines > 1) (box, text),
    ];
    expect(long, isNotEmpty);
    for (final (_, text) in long) {
      expect(text.numberOfLines, 2);
      expect(text.didExceedMaxLines, isFalse);
      // Deux lignes de longueurs voisines, plus étroites que le nom d'un trait.
      expect(text.longestLine, lessThan(130));
    }
    for (final (index, (box, _)) in labels.indexed) {
      for (final (other, _) in labels.skip(index + 1)) {
        expect(box.overlaps(other), isFalse);
      }
    }
  });

  test('aucun ne passe sous un bouton ou un repère', () {
    final free = _labelsOf(renderer, frame(1));
    final button = free.first.inflate(10);
    final other = SceneRenderer();
    addTearDown(other.dispose);
    final labels = _labelsOf(other, frame(1, obstacles: [button]));
    expect(labels, isNotEmpty);
    for (final label in labels) {
      expect(label.overlaps(button), isFalse);
    }
  });

  test('aucun ne cache la flèche du virage', () {
    // Tout droit par la rue du milieu, puis à droite au carrefour.
    final path = RoutePath(const [(750, -850), (750, -750), (950, -750)]);
    final projection = Projection(_camera, _size, visible: _visible);
    final arrow = [
      for (var along = 80.0; along <= 122; along += 3)
        projection.toScreen(path.at(along).$1, path.at(along).$2)!,
    ];
    bool isHidden(List<Rect> labels) =>
        labels.any((label) => arrow.any(label.contains));

    SceneRoute route({SceneTurn? turn}) =>
        SceneRoute(path: path, from: 0, flow: 0, reveal: 1, turn: turn);
    final other = SceneRenderer();
    addTearDown(other.dispose);
    expect(
      isHidden(_labelsOf(other, frame(1, route: route()))),
      isTrue,
      reason: 'sinon ce test ne prouve rien',
    );
    final labels = _labelsOf(
      renderer,
      frame(
        1,
        route: route(turn: const SceneTurn(from: 80, to: 122, opacity: 1)),
      ),
    );
    expect(labels, isNotEmpty);
    expect(isHidden(labels), isFalse);
  });

  test('en roulant, un nom reste accroché à sa rue', () {
    final before = _labelsOf(renderer, frame(1));
    final after = _labelsOf(
      renderer,
      frame(1.3, camera: _camera.copyWith(y: _camera.y + 3)),
    );
    // Trois mètres plus loin, ils n'ont fait que descendre un peu.
    for (final label in before) {
      expect(
        after.any(
          (other) =>
              (other.center.dx - label.center.dx).abs() < 12 &&
              (other.center.dy - label.center.dy) < 24 &&
              other.center.dy >= label.center.dy - 1,
        ),
        isTrue,
        reason: '$label',
      );
    }
  });
}
