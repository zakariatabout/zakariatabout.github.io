import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/scene3d/vector_tile_decoder.dart';

import '../support/city.dart';

void main() {
  test('lit les étiquettes de tous les types et les tracés', () {
    final bytes =
        (TileDraft(meters: 4096)
              ..road(
                [(10, 20), (300, 20), (300, 5)],
                tags: {'ramp': 1, 'layer': -2, 'largeur': 7.5, 'oneway': true},
              )
              ..building((100, 200), 50, 30))
            .encode();

    final layers = decodeVectorTile(
      bytes,
      wanted: {'transportation', 'building'},
    );

    final road = layers['transportation']!.features.single;
    expect(road.geometry, TileGeometry.line);
    expect(road.parts.single, [10, 20, 300, 20, 300, 5]);
    expect(road.text('class'), 'minor');
    expect(road.number('ramp'), 1);
    expect(road.number('layer'), -2);
    expect(road.number('largeur'), 7.5);
    expect(road.tags['oneway'], isTrue);
    expect(road.number('class', 3), 3, reason: 'un texte n’est pas un nombre');
    expect(road.text('absente'), isNull);

    final building = layers['building']!.features.single;
    expect(building.geometry, TileGeometry.polygon);
    expect(building.parts.single, [100, 200, 150, 200, 150, 230, 100, 230]);
  });

  test('saute les couches qui ne servent pas', () {
    final bytes =
        (TileDraft()
              ..line('poi', [(0, 0), (10, 10)])
              ..road([(0, 0), (10, 10)]))
            .encode();

    expect(decodeVectorTile(bytes, wanted: {'transportation'}).keys, [
      'transportation',
    ]);
  });

  test('refuse une tuile coupée en route', () {
    final bytes = gridCity();
    expect(
      () => decodeVectorTile(
        Uint8List.sublistView(bytes, 0, bytes.length - 40),
        wanted: {'transportation', 'building', 'water'},
      ).values.map((layer) => layer.features.length).toList(),
      throwsA(anything),
    );
  });
}
