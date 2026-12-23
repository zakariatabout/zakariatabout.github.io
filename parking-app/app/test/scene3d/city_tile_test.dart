import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/scene3d/city_tile.dart';

import '../support/city.dart';

/// Construit la tuile dont le coin nord-ouest est à l'origine.
Future<CityTile> _build(TileDraft draft, {Future<void> Function()? rest}) =>
    buildCityTile(
      CityTileSource(
        bytes: draft.encode(),
        west: 0,
        north: 0,
        meters: draft.meters,
      ),
      rest: rest,
    );

Iterable<Building> _buildings(CityTile tile) =>
    tile.blocks.expand((block) => block.buildings);

Iterable<RoadRibbon> _roads(CityTile tile) =>
    tile.blocks.expand((block) => block.roads);

/// Pied de chaque arbre.
Iterable<(double, double)> _trees(CityTile tile) sync* {
  for (final block in tile.blocks) {
    final feet = block.grove?.xy ?? const [];
    for (var index = 0; index < feet.length; index += 2) {
      yield (feet[index], feet[index + 1]);
    }
  }
}

void main() {
  group('immeubles', () {
    test('garde la hauteur, et tourne les murs vers la rue', () async {
      final tile = await _build(
        TileDraft()..building(
          (100, 200),
          40,
          20,
          height: 24,
          tags: {'render_min_height': 3},
        ),
      );

      final building = _buildings(tile).single;
      expect(building.base, 3);
      expect(building.top, 24);
      expect(building.contains(120, -210), isTrue);
      expect(building.contains(90, -210), isFalse);
      for (var wall = 0; wall < building.next.length; wall++) {
        final to = building.next[wall];
        final midX = (building.xy[2 * wall] + building.xy[2 * to]) / 2;
        final midY = (building.xy[2 * wall + 1] + building.xy[2 * to + 1]) / 2;
        final normalX = building.normals[2 * wall];
        final normalY = building.normals[2 * wall + 1];
        expect(building.contains(midX - normalX, midY - normalY), isTrue);
        expect(building.contains(midX + normalX, midY + normalY), isFalse);
      }
      expect(
        building.lengths.map((length) => (length / 10).round() * 10),
        unorderedEquals([40, 40, 20, 20]),
      );
    });

    test('laisse la cour vide', () async {
      final tile = await _build(
        TileDraft()..building((100, 100), 60, 60, hole: ((120, 120), 20, 20)),
      );

      final building = _buildings(tile).single;
      expect(building.contains(108, -130), isTrue);
      expect(building.contains(130, -130), isFalse);
      expect(building.outline, 4);
      expect(building.next, hasLength(8));
    });

    test('coupé par le bord de la tuile, n’y a pas de mur', () async {
      final tile = await _build(TileDraft()..building((0, 100), 30, 30));

      final walls = _buildings(tile).single.next.where((next) => next >= 0);
      expect(walls, hasLength(3));
    });

    test('ignore ce qui ne se dresse pas', () async {
      final tile = await _build(
        TileDraft()
          ..building((100, 100), 30, 30, tags: {'hide_3d': true})
          ..building((200, 100), 30, 30, height: 0.5)
          ..building((300, 100), 2, 2),
      );

      expect(_buildings(tile), isEmpty);
    });
  });

  group('voies', () {
    test('une grande rue est plus large qu’une petite', () async {
      final tile = await _build(
        TileDraft()
          ..road([(0, 100), (400, 100)], kind: 'primary')
          ..road([(0, 200), (400, 200)])
          ..road([(0, 300), (400, 300)], kind: 'service')
          ..road([(0, 400), (400, 400)], kind: 'path'),
      );

      final widths = {
        for (final road in _roads(tile)) road.kind: road.halfWidth,
      };
      expect(widths.keys, {RoadKind.major, RoadKind.minor, RoadKind.service});
      expect(widths[RoadKind.major], greaterThan(widths[RoadKind.minor]!));
      expect(widths[RoadKind.minor], greaterThan(widths[RoadKind.service]!));
    });

    test('garde un tunnel routier, pas un train sous terre', () async {
      const tunnel = {'brunnel': 'tunnel'};
      final tile = await _build(
        TileDraft()
          ..road([(0, 100), (400, 100)], tags: tunnel)
          ..road([(0, 200), (400, 200)], kind: 'rail', tags: tunnel)
          // Il sort à peine à l'air libre entre deux tunnels.
          ..road([(100, 300), (150, 300)], kind: 'rail')
          ..road([(0, 400), (400, 400)], kind: 'rail'),
      );

      expect(_roads(tile).map((road) => (road.kind, road.isTunnel)), [
        (RoadKind.minor, true),
        (RoadKind.rail, false),
      ]);
      final rail = _roads(tile).last;
      expect(rail.mesh.bounds.radius, closeTo(200, 1));
    });
  });

  group('noms de rues', () {
    Future<StreetName> named(Map<String, Object> tags) async {
      final tile = await _build(
        TileDraft()..name([(0, 100), (400, 100)], tags),
      );
      return tile.names.first;
    }

    test('se lisent dans notre alphabet quand la carte le permet', () async {
      final english = await named({
        'name': '道玄坂',
        'name:en': 'Dogen-zaka Street',
        'name:latin': 'Dōgenzaka',
      });
      expect(english.text, 'Dogen-zaka Street');
      expect(english.written, '道玄坂');

      final latin = await named({'name': '神宮通り', 'name:latin': 'Jingu-dori'});
      expect(latin.text, 'Jingu-dori');
      expect(latin.written, '神宮通り');

      final unknown = await named({'name': '井ノ頭通り'});
      expect(unknown.text, '井ノ頭通り');
      expect(unknown.written, isNull);
    });

    test('se répètent le long d’une longue rue', () async {
      final short = await named({'name': 'Rue de Lyon'});
      expect(short.anchors, hasLength(10));
      expect(short.anchors.first, closeTo(40, 0.5));
      expect(short.written, isNull);
    });
  });

  group('arbres', () {
    test('un bois est plus dense qu’une pelouse', () async {
      Future<int> count(String kind) async {
        final tile = await _build(
          TileDraft()
            ..area('landcover', (400, 400), 800, 800, tags: {'class': kind}),
        );
        return _trees(tile).length;
      }

      final wood = await count('wood');
      final lawn = await count('grass');
      expect(lawn, greaterThan(200));
      expect(wood, greaterThan(1.5 * lawn));
      expect(await count('farmland'), 0);
    });

    test('jamais sur une voie, de l’eau ou un immeuble', () async {
      final tile = await _build(
        TileDraft()
          ..area('landcover', (0, 0), 1600, 1600, tags: {'class': 'wood'})
          ..area('landuse', (100, 1000), 200, 200, tags: {'class': 'pitch'})
          ..area('water', (900, 900), 300, 300)
          ..building((200, 200), 200, 100)
          ..road([(0, 600), (1600, 600)], kind: 'primary'),
      );

      final trees = _trees(tile).toList();
      expect(trees.length, greaterThan(3000));
      for (final (x, y) in trees) {
        final south = -y;
        bool isWithin(double west, double north, double width, double depth) =>
            x > west + 4 &&
            x < west + width - 4 &&
            south > north + 4 &&
            south < north + depth - 4;
        expect((south - 600).abs(), greaterThan(8), reason: 'sur la rue');
        expect(isWithin(900, 900, 300, 300), isFalse, reason: 'dans l’eau');
        expect(isWithin(200, 200, 200, 100), isFalse, reason: 'dans le mur');
        expect(isWithin(100, 1000, 200, 200), isFalse, reason: 'au stade');
      }
    });
  });

  test('construite par petits bouts, la ville est la même', () async {
    var rests = 0;
    CityTileSource source() =>
        CityTileSource(bytes: gridCity(), west: 0, north: 0, meters: 1600);
    final once = await buildCityTile(source());
    final slowly = await buildCityTile(source(), rest: () async => rests++);

    expect(_buildings(slowly), hasLength(_buildings(once).length));
    expect(_roads(slowly), hasLength(_roads(once).length));
    expect(_trees(slowly), _trees(once));
    expect(slowly.names, hasLength(once.names.length));
    expect(_buildings(once).length, greaterThan(200));
  });
}
