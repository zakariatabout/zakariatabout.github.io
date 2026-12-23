import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dart_earcut/dart_earcut.dart';

import '../services/readable_name.dart';
import 'ribbon_mesh.dart';
import 'tree_planter.dart';
import 'vector_tile_decoder.dart';

/// Nature d'une surface plate.
enum GroundKind { green, water, sand, pitch, plaza }

/// Nature d'une voie, de la plus discrète à la plus large.
enum RoadKind { path, rail, service, minor, medium, major, motorway }

/// Surface plate, découpée en triangles.
class GroundPatch {
  GroundPatch(this.kind, this.xy, this.indices) : bounds = Bounds.of(xy);

  final GroundKind kind;
  final Float32List xy;
  final Uint16List indices;
  final Bounds bounds;
}

/// Voie, posée au sol.
class RoadRibbon {
  const RoadRibbon({
    required this.kind,
    required this.halfWidth,
    required this.isTunnel,
    required this.mesh,
  });

  final RoadKind kind;
  final double halfWidth;
  final bool isTunnel;
  final RibbonMesh mesh;
}

/// Volume : une emprise au sol, du plancher [base] au toit [top].
class Building {
  Building({
    required this.xy,
    required this.next,
    required this.outline,
    required this.roof,
    required this.base,
    required this.top,
    required this.tint,
  }) : bounds = Bounds.of(xy),
       normals = Float32List(xy.length),
       lengths = Float32List(next.length) {
    for (var index = 0; index < next.length; index++) {
      final to = next[index];
      if (to < 0) continue;
      final dx = xy[2 * to] - xy[2 * index];
      final dy = xy[2 * to + 1] - xy[2 * index + 1];
      final length = math.sqrt(dx * dx + dy * dy);
      if (length == 0) continue;
      lengths[index] = length;
      normals[2 * index] = dy / length;
      normals[2 * index + 1] = -dx / length;
    }
  }

  /// Sommets de l'emprise, contour puis cours intérieures.
  final Float32List xy;

  /// Sommet suivant le long du mur, ou -1 si aucun mur n'en part.
  final Int16List next;

  /// Nombre de sommets du contour ; les suivants bordent des cours.
  final int outline;

  /// Triangles du toit.
  final Uint16List roof;
  final double base;
  final double top;

  /// Nuance propre à l'immeuble, entre 0 et 1.
  final double tint;
  final Bounds bounds;

  /// Direction vers laquelle regarde le mur parti de chaque sommet.
  final Float32List normals;

  /// Longueur de ce mur, en mètres.
  final Float32List lengths;

  /// Vrai si le point est dans l'emprise, cours exclues.
  bool contains(double x, double y) {
    for (var index = 0; index < roof.length; index += 3) {
      bool isLeft(int from, int to) {
        final x0 = xy[2 * from];
        final y0 = xy[2 * from + 1];
        return (xy[2 * to] - x0) * (y - y0) - (xy[2 * to + 1] - y0) * (x - x0) >
            0;
      }

      final a = roof[index];
      final b = roof[index + 1];
      final c = roof[index + 2];
      final side = isLeft(a, b);
      if (side == isLeft(b, c) && side == isLeft(c, a)) return true;
    }
    return false;
  }
}

/// Immeubles, voies et arbres d'un même coin de ville : ce qui est loin de
/// l'écran s'écarte d'un coup.
class CityBlock {
  CityBlock({required this.buildings, required this.roads, this.grove})
    : bounds = Bounds.around([
        for (final building in buildings) building.bounds,
        for (final road in roads) road.mesh.bounds,
      ]),
      top = buildings.fold(0, (top, building) => math.max(top, building.top));

  final List<Building> buildings;
  final List<RoadRibbon> roads;
  final Grove? grove;

  /// Étendue des immeubles et des voies ; les arbres ont la leur.
  final Bounds bounds;

  /// Hauteur du plus haut immeuble.
  final double top;
}

/// Nom d'une rue, et les points où l'écrire.
class StreetName {
  const StreetName(this.text, this.kind, this.anchors, {this.written});

  final String text;
  final RoadKind kind;

  /// Nom dans l'écriture du pays, quand [text] en est la version lisible.
  final String? written;

  /// x et y alternés.
  final Float32List anchors;
}

/// Contenu d'une tuile, prêt à dessiner.
class CityTile {
  const CityTile({
    required this.grounds,
    required this.blocks,
    required this.names,
  });

  static const empty = CityTile(grounds: [], blocks: [], names: []);

  final List<GroundPatch> grounds;
  final List<CityBlock> blocks;
  final List<StreetName> names;
}

/// Tuile brute et sa place dans la scène.
class CityTileSource {
  const CityTileSource({
    required this.bytes,
    required this.west,
    required this.north,
    required this.meters,
  });

  final Uint8List bytes;

  /// Coin nord-ouest, en mètres.
  final double west;
  final double north;

  /// Côté de la tuile, en mètres.
  final double meters;
}

const _wantedLayers = {
  'landcover',
  'landuse',
  'park',
  'water',
  'transportation',
  'transportation_name',
  'building',
};

/// Construit la tuile. [rest] rend la main à l'écran toutes les quelques
/// millisecondes, là où rien ne peut se calculer en arrière-plan.
Future<CityTile> buildCityTile(
  CityTileSource source, {
  Future<void> Function()? rest,
}) {
  final layers = decodeVectorTile(source.bytes, wanted: _wantedLayers);
  return _TileBuilder(source, layers, rest).build();
}

class _TileBuilder {
  _TileBuilder(this._source, this._layers, this._rest);

  final CityTileSource _source;
  final Map<String, TileLayer> _layers;
  final Future<void> Function()? _rest;
  final Stopwatch _work = Stopwatch()..start();

  late final _planter = TreePlanter(
    west: _source.west,
    north: _source.north,
    meters: _source.meters,
  );

  Future<CityTile> build() async => CityTile(
    grounds: [...await _gather(_greens()), ...await _gather(_waters())],
    blocks: _blocks(await _gather(_buildings()), await _gather(_roads())),
    names: await _gather(_names()),
  );

  Future<List<T>> _gather<T>(Iterable<T> parts) async {
    final list = <T>[];
    for (final part in parts) {
      list.add(part);
      if (_rest == null || _work.elapsedMilliseconds < 4) continue;
      await _rest();
      _work.reset();
    }
    return list;
  }

  /// Mètres par unité de la couche [layer].
  double _unit(TileLayer layer) => _source.meters / layer.extent;

  Float32List _meters(Int32List part, double unit) {
    final xy = Float32List(part.length);
    for (var index = 0; index < part.length; index += 2) {
      xy[index] = _source.west + part[index] * unit;
      xy[index + 1] = _source.north - part[index + 1] * unit;
    }
    return xy;
  }

  // ── Sol ─────────────────────────────────────────────────────────────────

  Iterable<GroundPatch> _greens() sync* {
    for (final name in const ['landcover', 'landuse', 'park']) {
      final layer = _layers[name];
      if (layer == null) continue;
      for (final feature in layer.features) {
        final kind = switch ((name, feature.text('class'))) {
          ('landcover', 'grass' || 'wood' || 'farmland') => GroundKind.green,
          ('landcover', 'sand') => GroundKind.sand,
          ('landuse', 'pitch' || 'track') => GroundKind.pitch,
          ('landuse', 'cemetery' || 'playground') => GroundKind.green,
          _ => null,
        };
        if (kind == null) continue;
        for (final patch in _patches(feature, _unit(layer), kind)) {
          switch (feature.text('class')) {
            case 'wood':
              _planter.sowWood(patch.xy, patch.indices);
            case 'grass' || 'cemetery':
              _planter.sowLawn(patch.xy, patch.indices);
            // Un champ, un terrain de sport ou du sable : aucun arbre.
            default:
              _planter.clear(patch.xy, patch.indices);
          }
          yield patch;
        }
      }
    }
  }

  Iterable<GroundPatch> _waters() sync* {
    final layer = _layers['water'];
    if (layer == null) return;
    for (final feature in layer.features) {
      if (feature.tags['brunnel'] == 'tunnel') continue;
      for (final patch in _patches(feature, _unit(layer), GroundKind.water)) {
        _planter.clear(patch.xy, patch.indices);
        yield patch;
      }
    }
  }

  Iterable<GroundPatch> _patches(
    TileFeature feature,
    double unit,
    GroundKind kind,
  ) sync* {
    if (feature.geometry != TileGeometry.polygon) return;
    for (final rings in _polygons(feature)) {
      final outline = [
        for (final ring in rings) _simplified(_meters(ring, unit), 0.6),
      ];
      final mesh = _triangulated(outline);
      if (mesh != null) yield GroundPatch(kind, mesh.xy, mesh.indices);
    }
  }

  // ── Voies ───────────────────────────────────────────────────────────────

  Iterable<RoadRibbon> _roads() sync* {
    final layer = _layers['transportation'];
    if (layer == null) return;
    final unit = _unit(layer);
    for (final feature in layer.features) {
      if (feature.geometry != TileGeometry.line) continue;
      final style = _roadStyle(feature);
      if (style == null) continue;
      final isTunnel = feature.tags['brunnel'] == 'tunnel';
      // Un train sous terre n'aide pas à se repérer.
      final isRail = style.kind == RoadKind.rail;
      if (isTunnel && isRail) continue;
      for (final part in feature.parts) {
        final line = _meters(part, unit);
        // Ni une voie qui sort à peine d'un tunnel.
        if (isRail && _lengthOf(line) < 80) continue;
        final mesh = RibbonMesh.along(line);
        if (mesh == null) continue;
        if (!isTunnel && !_planter.isBare) {
          _planter.clearRoad(mesh, style.width / 2);
        }
        yield RoadRibbon(
          kind: style.kind,
          halfWidth: style.width / 2,
          isTunnel: isTunnel,
          mesh: mesh,
        );
      }
    }
  }

  /// Largeur au sol : OpenStreetMap ne la donne presque jamais, on prend celle
  /// d'une voie courante de cette catégorie.
  static ({RoadKind kind, double width})? _roadStyle(TileFeature feature) {
    final oneWay = feature.number('oneway') != 0;
    final isRamp = feature.number('ramp') != 0;
    double lane(double both, double single) => oneWay ? single : both;
    return switch (feature.text('class')) {
      'motorway' => (kind: RoadKind.motorway, width: isRamp ? 7 : 12),
      'trunk' => (kind: RoadKind.motorway, width: isRamp ? 6.5 : lane(14, 10)),
      'primary' => (kind: RoadKind.major, width: isRamp ? 6 : lane(13, 9.5)),
      'secondary' => (kind: RoadKind.major, width: isRamp ? 6 : lane(12, 9)),
      'tertiary' => (kind: RoadKind.medium, width: lane(10, 8)),
      'minor' => (kind: RoadKind.minor, width: lane(7.5, 6.5)),
      'busway' => (kind: RoadKind.minor, width: 6),
      'service' => (kind: RoadKind.service, width: 3.6),
      'rail' => (kind: RoadKind.rail, width: 2.8),
      'path' when feature.text('subclass') == 'pedestrian' => (
        kind: RoadKind.path,
        width: 5,
      ),
      _ => null,
    };
  }

  // ── Immeubles ───────────────────────────────────────────────────────────

  Iterable<Building> _buildings() sync* {
    final layer = _layers['building'];
    if (layer == null) return;
    final unit = _unit(layer);
    for (final feature in layer.features) {
      if (feature.geometry != TileGeometry.polygon ||
          feature.tags['hide_3d'] == true) {
        continue;
      }
      final top = feature.number('render_height', 5);
      final base = feature.number('render_min_height');
      if (top - base < 1) continue;
      for (final rings in _polygons(feature)) {
        final building = _building(rings, unit, layer.extent, base, top);
        if (building == null) continue;
        if (!_planter.isBare) _planter.clear(building.xy, building.roof);
        yield building;
      }
    }
  }

  /// Coins de ville d'un huitième de tuile de côté.
  List<CityBlock> _blocks(
    List<Building> allBuildings,
    List<RoadRibbon> allRoads,
  ) {
    const across = 8;
    final buildings = <int, List<Building>>{};
    final roads = <int, List<RoadRibbon>>{};
    int cell(double meters) =>
        (meters / _source.meters * across).floor().clamp(0, across - 1);
    int cellOf(Bounds bounds) =>
        cell(_source.north - bounds.y) * across + cell(bounds.x - _source.west);
    for (final building in allBuildings) {
      (buildings[cellOf(building.bounds)] ??= []).add(building);
    }
    for (final road in allRoads) {
      (roads[cellOf(road.mesh.bounds)] ??= []).add(road);
    }
    final groves = _planter.plant(across: across);
    return [
      for (final cell in {...buildings.keys, ...roads.keys, ...groves.keys})
        CityBlock(
          buildings: buildings[cell] ?? const [],
          roads: roads[cell] ?? const [],
          grove: groves[cell],
        ),
    ];
  }

  Building? _building(
    List<Int32List> rings,
    double unit,
    int extent,
    double base,
    double top,
  ) {
    final outline = <Float32List>[];
    for (final ring in rings) {
      final simplified = _simplified(_meters(ring, unit), 0.35);
      if (simplified.length >= 6) outline.add(simplified);
    }
    if (outline.isEmpty || _area(outline.first).abs() < 12) return null;
    // Contour dans le sens direct, cours dans l'autre : la rue est alors
    // toujours à droite du mur.
    for (var index = 0; index < outline.length; index++) {
      if (_area(outline[index]) > 0 != (index == 0)) {
        outline[index] = _reversed(outline[index]);
      }
    }
    final mesh = _triangulated(outline);
    if (mesh == null || mesh.xy.length > 60000) return null;
    final count = mesh.xy.length ~/ 2;
    final next = Int16List(count);
    var start = 0;
    for (final ring in outline) {
      final length = ring.length ~/ 2;
      for (var index = 0; index < length; index++) {
        final from = start + index;
        final to = start + (index + 1) % length;
        // Un immeuble à cheval sur deux tuiles est coupé au bord de chacune :
        // cette coupe n'est pas un mur.
        next[from] = _isCut(mesh.xy, from, to) ? -1 : to;
      }
      start += length;
    }
    final seed = (mesh.xy[0] * 7.13 + mesh.xy[1] * 3.71).abs();
    return Building(
      xy: mesh.xy,
      next: next,
      outline: outline.first.length ~/ 2,
      roof: mesh.indices,
      base: base,
      top: top,
      tint: seed - seed.floorToDouble(),
    );
  }

  bool _isCut(Float32List xy, int from, int to) {
    const tolerance = 0.05;
    final west = _source.west + tolerance;
    final north = _source.north - tolerance;
    final east = _source.west + _source.meters - tolerance;
    final south = _source.north - _source.meters + tolerance;
    final x0 = xy[2 * from];
    final y0 = xy[2 * from + 1];
    final x1 = xy[2 * to];
    final y1 = xy[2 * to + 1];
    return x0 <= west && x1 <= west ||
        x0 >= east && x1 >= east ||
        y0 >= north && y1 >= north ||
        y0 <= south && y1 <= south;
  }

  // ── Noms de rues ────────────────────────────────────────────────────────

  Iterable<StreetName> _names() sync* {
    final layer = _layers['transportation_name'];
    if (layer == null) return;
    final unit = _unit(layer);
    for (final feature in layer.features) {
      if (feature.geometry != TileGeometry.line) continue;
      final kind = switch (feature.text('class')) {
        'motorway' || 'trunk' => RoadKind.motorway,
        'primary' || 'secondary' => RoadKind.major,
        'tertiary' => RoadKind.medium,
        'minor' => RoadKind.minor,
        'path' when feature.text('subclass') == 'pedestrian' => RoadKind.path,
        _ => null,
      };
      if (kind == null) continue;
      final text = _readable(feature);
      if (text == null) continue;
      final written = feature.text('name');
      for (final part in feature.parts) {
        yield StreetName(
          text,
          kind,
          _spread(_meters(part, unit), 80),
          written: written == text ? null : written,
        );
      }
    }
  }

  static String? _readable(TileFeature feature) {
    final tags = {
      for (final MapEntry(:key, :value) in feature.tags.entries)
        if (value is String) key: value,
    };
    final english = tags['name:en'] ?? tags['name_en'];
    if (english != null) tags['name:en'] = english;
    final name = readableTag(tags);
    if (name == null || !hasForeignScript(name)) return name;
    // Romanisation faite par le fournisseur des tuiles.
    return latinPart(tags['name:latin']) ?? name;
  }

  static double _lengthOf(Float32List line) {
    var total = 0.0;
    for (var index = 2; index < line.length; index += 2) {
      total += _length(
        line[index] - line[index - 2],
        line[index + 1] - line[index - 1],
      );
    }
    return total;
  }

  /// Points répartis tous les [step] mètres, le premier à mi-pas du départ.
  static Float32List _spread(Float32List line, double step) {
    final points = <double>[];
    final total = _lengthOf(line);
    final count = math.max(1, (total / step).floor());
    final spacing = total / count;
    var target = spacing / 2;
    var along = 0.0;
    for (var index = 2; index < line.length; index += 2) {
      final dx = line[index] - line[index - 2];
      final dy = line[index + 1] - line[index - 1];
      final length = _length(dx, dy);
      while (length > 0 && target <= along + length) {
        final fraction = (target - along) / length;
        points
          ..add(line[index - 2] + dx * fraction)
          ..add(line[index - 1] + dy * fraction);
        target += spacing;
      }
      along += length;
    }
    return Float32List.fromList(points);
  }
}

// ── Géométrie ─────────────────────────────────────────────────────────────

double _length(double dx, double dy) => math.sqrt(dx * dx + dy * dy);

/// Un objet peut réunir des centaines de polygones : chacun commence par un
/// contour, suivi de ses trous, qui tournent dans l'autre sens.
Iterable<List<Int32List>> _polygons(TileFeature feature) sync* {
  List<Int32List>? current;
  for (final ring in feature.parts) {
    if (ring.length < 6) continue;
    var twice = 0.0;
    for (var index = 0; index < ring.length; index += 2) {
      final next = (index + 2) % ring.length;
      twice += ring[index] * ring[next + 1] - ring[next] * ring[index + 1];
    }
    if (twice == 0) continue;
    if (twice > 0) {
      if (current != null) yield current;
      current = [ring];
    } else {
      current?.add(ring);
    }
  }
  if (current != null) yield current;
}

double _area(Float32List ring) {
  var twice = 0.0;
  for (var index = 0; index < ring.length; index += 2) {
    final next = (index + 2) % ring.length;
    twice += ring[index] * ring[next + 1] - ring[next] * ring[index + 1];
  }
  return twice / 2;
}

Float32List _reversed(Float32List ring) {
  final reversed = Float32List(ring.length);
  for (var index = 0; index < ring.length; index += 2) {
    reversed[index] = ring[ring.length - 2 - index];
    reversed[index + 1] = ring[ring.length - 1 - index];
  }
  return reversed;
}

/// Retire les sommets qui ne s'écartent pas de [tolerance] mètres de la ligne
/// entre leurs voisins.
Float32List _simplified(Float32List ring, double tolerance) {
  final kept = <double>[];
  final count = ring.length ~/ 2;
  for (var index = 0; index < count; index++) {
    final x = ring[2 * index];
    final y = ring[2 * index + 1];
    final previous = kept.isEmpty ? 2 * (count - 1) : -1;
    final x0 = previous < 0 ? kept[kept.length - 2] : ring[previous];
    final y0 = previous < 0 ? kept.last : ring[previous + 1];
    final next = 2 * ((index + 1) % count);
    final dx = ring[next] - x0;
    final dy = ring[next + 1] - y0;
    final base = _length(dx, dy);
    final distance = base < 1e-6
        ? _length(x - x0, y - y0)
        : ((x - x0) * dy - (y - y0) * dx).abs() / base;
    if (distance < tolerance) continue;
    kept
      ..add(x)
      ..add(y);
  }
  return Float32List.fromList(kept);
}

({Float32List xy, Uint16List indices})? _triangulated(List<Float32List> rings) {
  if (rings.isEmpty || rings.first.length < 6) return null;
  final solid = [
    rings.first,
    for (final ring in rings.skip(1))
      if (ring.length >= 6) ring,
  ];
  final total = solid.fold(0, (sum, ring) => sum + ring.length);
  if (total ~/ 2 > 0xFFFF) return null;
  final xy = Float32List(total);
  final holes = <int>[];
  var offset = 0;
  for (final ring in solid) {
    if (offset > 0) holes.add(offset ~/ 2);
    xy.setAll(offset, ring);
    offset += ring.length;
  }
  final indices = Earcut.triangulateRaw(
    xy,
    holeIndices: holes.isEmpty ? null : holes,
  );
  if (indices.isEmpty) return null;
  return (xy: xy, indices: Uint16List.fromList(indices));
}
