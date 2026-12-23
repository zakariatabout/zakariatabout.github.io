import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'city_tile.dart';
import 'ribbon_mesh.dart';
import 'scene_brush.dart';
import 'scene_camera.dart';
import 'tree_painter.dart';
import 'triangle_batch.dart';

/// Peint les immeubles, les arbres et leurs ombres, du plus lointain au plus
/// proche.
class BuildingPainter {
  BuildingPainter(this._brush) : _trees = TreePainter(_brush);

  final SceneBrush _brush;
  final TreePainter _trees;

  /// Tranches de profondeur : de la plus lointaine à la plus proche, chacune
  /// recouvre les précédentes.
  static const _slices = 2048;
  static const _roofFace = -1;
  static const _treeFace = -2;

  final Int32List _slice = Int32List(_slices);
  Int32List _faceLink = Int32List(8192);
  Int32List _faceBuilding = Int32List(8192);
  Int32List _faceStart = Int32List(8192);

  final List<Building> _seen = [];
  Float32List _depth = Float32List(1024);

  /// Hauteurs montrées du pied et du sommet de chaque immeuble vu.
  Float32List _base = Float32List(1024);
  Float32List _top = Float32List(1024);

  /// Opacité de chacun, de 0 à 255.
  Uint8List _alpha = Uint8List(1024);
  static const _riseSeconds = 1.1;
  static const _leastPixels = 1.6;

  /// Vrai tant que des immeubles sortent du sol.
  bool isRising = false;

  Building? _landmark;
  (double, double)? _landmarkAt;

  /// Choisit les immeubles de l'image et la hauteur montrée de chacun.
  void prepare() {
    final frame = _brush.frame;
    _seen.clear();
    _trees.begin();
    isRising = false;
    if (frame.rise < 0.02) return;
    _steepness = 1 - 0.72 * smoothStep(260, 800, frame.camera.distance);
    _findLandmark();
    for (final (:tile, :appearedAt) in frame.tiles) {
      final age = frame.seconds - appearedAt;
      final risen = smoothStep(0, _riseSeconds, age);
      if (risen < 1) isRising = true;
      for (final CityBlock(:bounds, :top, :buildings, :grove) in tile.blocks) {
        if (buildings.isNotEmpty && _isSeen(bounds, top)) {
          _prepareBlock(buildings, risen);
        }
        if (grove != null) _trees.add(grove, frame.rise * risen);
      }
    }
  }

  /// Juste hors de l'écran, un immeuble peut encore y jeter son ombre.
  bool _isSeen(Bounds bounds, double top) =>
      _brush.projection.canSee(bounds.x, bounds.y, bounds.radius + 12, top);

  void _prepareBlock(List<Building> buildings, double risen) {
    final p = _brush.projection;
    for (final building in buildings) {
      final bounds = building.bounds;
      final depth = p.depthAt(bounds.x, bounds.y);
      if (depth - bounds.radius < Projection.near) continue;
      if (!_isSeen(bounds, building.top)) continue;
      // Plus petit qu'un détail : il coûterait autant qu'un grand.
      if (bounds.radius * p.focal < _leastPixels * depth) continue;
      final growth = _shownPart(building) * risen;
      if (growth < 0.02) continue;
      if (_seen.length == _depth.length) {
        _depth = _grown(_depth);
        _base = _grown(_base);
        _top = _grown(_top);
        _alpha = Uint8List(_depth.length)..setAll(0, _alpha);
      }
      final index = _seen.length;
      _depth[index] = depth;
      _base[index] = _modest(building.base) * growth;
      _top[index] = _modest(building.top) * growth;
      _alpha[index] = (math.min(1, growth * 5) * 255).toInt();
      _seen.add(building);
    }
  }

  void _findLandmark() {
    final at = _brush.frame.landmark;
    if (at == null) {
      _landmark = null;
      _landmarkAt = null;
      return;
    }
    if (_landmarkAt == at && _landmark != null) return;
    _landmarkAt = at;
    _landmark = null;
    final (x, y) = at;
    for (final (:tile, appearedAt: _) in _brush.frame.tiles) {
      for (final block in tile.blocks) {
        for (final building in block.buildings) {
          final bounds = building.bounds;
          final dx = bounds.x - x;
          final dy = bounds.y - y;
          if (dx * dx + dy * dy > bounds.radius * bounds.radius) continue;
          if (building.contains(x, y)) {
            _landmark = building;
            return;
          }
        }
      }
    }
  }

  // ── Hauteur montrée ─────────────────────────────────────────────────────

  /// Part gardée de ce qui dépasse des toits ordinaires.
  double _steepness = 1;

  /// Vue de haut, une tour cacherait trois rues derrière elle : on la rabaisse.
  /// Au volant, elle retrouve sa taille.
  double _modest(double height) {
    const ordinary = 22.0;
    return height <= ordinary
        ? height
        : ordinary + (height - ordinary) * _steepness;
  }

  /// Part montrée de la hauteur d'un immeuble, de 0 à 1 : il sort du sol en
  /// entrant dans la scène, et s'abaisse s'il cache le point visé.
  double _shownPart(Building building) {
    final frame = _brush.frame;
    final camera = frame.camera;
    final bounds = building.bounds;
    final dx = bounds.x - camera.x;
    final dy = bounds.y - camera.y;
    final distance = math.sqrt(dx * dx + dy * dy);
    final part =
        frame.rise *
        (1 - smoothStep(frame.reach * 0.72, frame.reach, distance));
    if (part < 0.02 || !frame.clearsView) return part;
    final top = _modest(building.top);
    final shown = top * part;
    // Trop bas ou trop loin pour cacher quoi que ce soit.
    if (shown < 4 || distance - bounds.radius > 170 + camera.distance) {
      return part;
    }
    return math.min(part, _tallest(building) / top);
  }

  /// Hauteur à ne pas dépasser pour laisser voir la voiture : presque rien sur
  /// la ligne qui la joint à la caméra, de plus en plus en s'en écartant.
  double _tallest(Building building) {
    final p = _brush.projection;
    final camera = _brush.frame.camera;
    const radians = math.pi / 180;
    final sine = math.sin(camera.bearing * radians);
    final cosine = math.cos(camera.bearing * radians);
    final back = camera.distance * math.sin(camera.pitch * radians);
    if (back < 5) return double.infinity;
    final xy = building.xy;
    var least = double.infinity;
    for (var from = 0; from < building.next.length; from++) {
      final to = building.next[from];
      if (to < 0) continue;
      final x0 = xy[2 * from] - camera.x;
      final y0 = xy[2 * from + 1] - camera.y;
      final x1 = xy[2 * to] - camera.x;
      final y1 = xy[2 * to + 1] - camera.y;
      // Repère de la voiture : devant elle, et sur son côté.
      final f0 = x0 * sine + y0 * cosine;
      final s0 = x0 * cosine - y0 * sine;
      final f1 = x1 * sine + y1 * cosine;
      final s1 = x1 * cosine - y1 * sine;
      for (final t in const [0.0, 0.5, 1.0]) {
        final ahead = f0 + (f1 - f0) * t;
        final aside = s0 + (s1 - s0) * t;
        final behind = (-ahead / back).clamp(0.0, 1.0);
        final past = math.max(0.0, ahead - 15);
        final beyond = math.max(0.0, -ahead - back);
        final gap = math.sqrt(aside * aside + past * past + beyond * beyond);
        final height = 3 + 0.75 * p.eyeZ * behind + (1.6 - behind) * gap;
        if (height < least) least = height;
      }
    }
    return least;
  }

  // ── Ombres ──────────────────────────────────────────────────────────────

  void paintShadows() {
    final frame = _brush.frame;
    final elevation = frame.sun.elevation;
    final shadow = frame.palette.shadow;
    if (elevation < 3 || shadow.a == 0 || _isEmpty) return;
    final azimuth = frame.sun.azimuth * math.pi / 180;
    final stretch = math.min(2.2, 1 / math.tan(elevation * math.pi / 180));
    final shiftX = -math.sin(azimuth) * stretch;
    final shiftY = -math.cos(azimuth) * stretch;
    const opaque = 0xFF000000;
    final canvas = _brush.canvas;
    final batch = _brush.batch;
    // Un calque : deux ombres qui se croisent ne s'additionnent pas.
    canvas.saveLayer(
      Offset.zero & _brush.projection.size,
      Paint()
        ..color = Color.from(alpha: shadow.a, red: 0, green: 0, blue: 0)
        ..colorFilter = ColorFilter.mode(
          shadow.withValues(alpha: 1),
          BlendMode.srcIn,
        ),
    );
    final farthest = frame.camera.distance + frame.reach * 0.7;
    for (var index = 0; index < _seen.length; index++) {
      final building = _seen[index];
      final height = _top[index];
      if (height < 1 || _depth[index] > farthest) continue;
      if (_depth[index] - building.bounds.radius - height * stretch <
          Projection.near) {
        continue;
      }
      final dx = shiftX * height;
      final dy = shiftY * height;
      final xy = building.xy;
      for (var from = 0; from < building.next.length; from++) {
        final to = building.next[from];
        if (to < 0) continue;
        final away =
            building.normals[2 * from] * dx +
            building.normals[2 * from + 1] * dy;
        if (away <= 0) continue;
        final x0 = xy[2 * from];
        final y0 = xy[2 * from + 1];
        final x1 = xy[2 * to];
        final y1 = xy[2 * to + 1];
        batch.reserve(canvas, 4, 6);
        _brush.quad(
          _brush.place(x0, y0, opaque),
          _brush.place(x1, y1, opaque),
          _brush.place(x1 + dx, y1 + dy, opaque),
          _brush.place(x0 + dx, y0 + dy, opaque),
        );
      }
      _roof(building, 0, opaque, dx, dy);
    }
    for (var tree = 0; tree < _trees.count; tree++) {
      _trees.paintShadow(tree, shiftX, shiftY, opaque);
    }
    _brush.flush();
    canvas.restore();
  }

  // ── Volumes ─────────────────────────────────────────────────────────────

  /// Couleurs de chaque immeuble vu, brume comprise : ses murs les partagent.
  Int32List _lit = Int32List(1024);
  Int32List _dark = Int32List(1024);
  Int32List _roofs = Int32List(1024);

  void _mixTones() {
    if (_lit.length < _seen.length) {
      _lit = Int32List(_depth.length);
      _dark = Int32List(_depth.length);
      _roofs = Int32List(_depth.length);
    }
    final palette = _brush.palette;
    final lit = palette.wallLit.toARGB32();
    final dark = palette.wallDark.toARGB32();
    final roof = palette.roof.toARGB32();
    final roofAlt = palette.roofAlt.toARGB32();
    final accent = palette.landmark.toARGB32();
    final haze = palette.haze.toARGB32();
    for (var index = 0; index < _seen.length; index++) {
      final building = _seen[index];
      final alpha = _alpha[index];
      final part = _brush.hazeAt(_depth[index]);
      final isLandmark = identical(building, _landmark);
      int shade(int tone) => withAlpha(
        mixColors(isLandmark ? mixColors(tone, accent, 190) : tone, haze, part),
        alpha,
      );
      _lit[index] = shade(lit);
      _dark[index] = shade(dark);
      _roofs[index] = shade(
        mixColors(roof, roofAlt, (building.tint * 256).toInt()),
      );
    }
  }

  bool get _isEmpty => _seen.isEmpty && _trees.count == 0;

  void paint() {
    if (_isEmpty) return;
    _sortFaces();
    _mixTones();
    final azimuth = _brush.frame.sun.azimuth * math.pi / 180;
    final sunX = math.sin(azimuth) * 128;
    final sunY = math.cos(azimuth) * 128;
    final hasWindows = _brush.palette.window.a > 0.02;
    final hasGlass = _brush.palette.glass.a > 0.02;
    for (var slice = _slices - 1; slice >= 0; slice--) {
      for (var face = _slice[slice]; face >= 0; face = _faceLink[face]) {
        final index = _faceBuilding[face];
        if (_faceStart[face] == _treeFace) {
          _trees.paint(index);
          continue;
        }
        final building = _seen[index];
        final top = _top[index];
        final from = _faceStart[face];
        if (from == _roofFace) {
          _roof(building, top, _roofs[index], 0, 0);
          continue;
        }
        final to = building.next[from];
        final light =
            building.normals[2 * from] * sunX +
            building.normals[2 * from + 1] * sunY +
            128;
        final dark = _dark[index];
        final high = mixColors(dark, _lit[index], light.toInt());
        // Le pied des murs est plus sombre : l'immeuble paraît posé.
        final low = mixColors(high, dark, 130);
        final base = _base[index];
        final x0 = building.xy[2 * from];
        final y0 = building.xy[2 * from + 1];
        final x1 = building.xy[2 * to];
        final y1 = building.xy[2 * to + 1];
        _brush.wall(x0, y0, x1, y1, base, top, low, high);
        if (hasGlass && _depth[index] < _windowReach) {
          final length = building.lengths[from];
          _glazing(x0, y0, x1, y1, length, base, top, _depth[index]);
        }
        if (hasWindows && _depth[index] < _windowReach) {
          _windows(building, from, x0, y0, x1, y1, base, top, _depth[index]);
        }
      }
    }
    _brush.flush();
  }

  void _sortFaces() {
    final p = _brush.projection;
    var nearest = double.infinity;
    var farthest = 0.0;
    for (var index = 0; index < _seen.length; index++) {
      final radius = _seen[index].bounds.radius;
      nearest = math.min(nearest, _depth[index] - radius);
      farthest = math.max(farthest, _depth[index] + radius);
    }
    for (var tree = 0; tree < _trees.count; tree++) {
      nearest = math.min(nearest, _trees.depthOf(tree));
      farthest = math.max(farthest, _trees.depthOf(tree));
    }
    final scale = (_slices - 1) / math.max(1, farthest - nearest);
    _slice.fillRange(0, _slices, -1);
    var faces = 0;
    void add(int building, int start, double depth) {
      if (faces == _faceLink.length) {
        _faceLink = _grownInts(_faceLink);
        _faceBuilding = _grownInts(_faceBuilding);
        _faceStart = _grownInts(_faceStart);
      }
      final slice = ((depth - nearest) * scale).toInt().clamp(0, _slices - 1);
      _faceBuilding[faces] = building;
      _faceStart[faces] = start;
      _faceLink[faces] = _slice[slice];
      _slice[slice] = faces++;
    }

    for (var index = 0; index < _seen.length; index++) {
      final building = _seen[index];
      final xy = building.xy;
      final next = building.next;
      final normals = building.normals;
      final lengths = building.lengths;
      // Plus court qu'un pixel : le toit et les murs voisins suffisent.
      final least = _depth[index] / p.focal;
      for (var from = 0; from < next.length; from++) {
        final to = next[from];
        if (to < 0 || lengths[from] < least) continue;
        final x = xy[2 * from];
        final y = xy[2 * from + 1];
        final facing =
            normals[2 * from] * (p.eyeX - x) +
            normals[2 * from + 1] * (p.eyeY - y);
        if (facing <= 0) continue;
        final middle = p.depthAt(
          (x + xy[2 * to]) / 2,
          (y + xy[2 * to + 1]) / 2,
        );
        // Un mur de cour se voit par-dessus le toit d'en face : il passe avant.
        final isInner = from >= building.outline;
        add(
          index,
          from,
          isInner ? math.max(middle, _depth[index] + 0.5) : middle,
        );
      }
      add(index, _roofFace, _depth[index]);
    }
    for (var tree = 0; tree < _trees.count; tree++) {
      add(tree, _treeFace, _trees.depthOf(tree));
    }
  }

  void _roof(Building building, double z, int color, double dx, double dy) {
    final roof = building.roof;
    final batch = _brush.batch;
    batch.reserve(_brush.canvas, building.xy.length ~/ 2, roof.length);
    final first = _brush.placeAll(building.xy, dx, dy, z, color);
    for (var index = 0; index < roof.length; index += 3) {
      batch.triangle(
        first + roof[index],
        first + roof[index + 1],
        first + roof[index + 2],
      );
    }
  }

  // ── Fenêtres ────────────────────────────────────────────────────────────

  static const _windowReach = 330.0;
  static const _floor = 3.2;
  static const _spacing = 3.4;

  /// Une ligne de vitrages par étage : elle donne l'échelle des immeubles.
  void _glazing(
    double x0,
    double y0,
    double x1,
    double y1,
    double length,
    double base,
    double top,
    double depth,
  ) {
    if (length < 5) return;
    final near = 1 - smoothStep(_windowReach * 0.45, _windowReach, depth);
    final glass = _brush.palette.glass;
    final alpha = (glass.a * near * 255).toInt();
    if (alpha < 6) return;
    final tone = withAlpha(glass.toARGB32(), alpha);
    final inset = 1.2 / length;
    final dx = x1 - x0;
    final dy = y1 - y0;
    final fromX = x0 + dx * inset;
    final fromY = y0 + dy * inset;
    final toX = x1 - dx * inset;
    final toY = y1 - dy * inset;
    final floors = math.min(40, (top / _floor).floor());
    for (var floor = 0; floor < floors; floor++) {
      final z = floor * _floor + 0.9;
      if (z < base || z + 1.5 > top) continue;
      _brush.wall(fromX, fromY, toX, toY, z, z + 1.5, tone, tone);
    }
  }

  /// Quelques fenêtres allumées, toujours les mêmes d'une image à l'autre.
  void _windows(
    Building building,
    int wall,
    double x0,
    double y0,
    double x1,
    double y1,
    double base,
    double top,
    double depth,
  ) {
    final dx = x1 - x0;
    final dy = y1 - y0;
    final length = math.sqrt(dx * dx + dy * dy);
    final columns = (length / _spacing).floor();
    final floors = (top / _floor).floor();
    if (columns < 1 || floors < 2) return;
    final near = 1 - smoothStep(_windowReach * 0.55, _windowReach, depth);
    final glow = _brush.palette.window;
    final alpha = (glow.a * near * 255).toInt();
    if (alpha < 8) return;
    final color = glow.toARGB32();
    final margin = (length - columns * _spacing) / 2;
    final seed = (building.tint * 65536).toInt() + wall * 7919;
    for (var floor = 1; floor < math.min(floors, 40); floor++) {
      final z = floor * _floor + 0.7;
      if (z < base || z + 1.5 > top) continue;
      for (var column = 0; column < math.min(columns, 40); column++) {
        final draw = _shuffled(seed + floor * 131 + column * 31);
        if (draw % 100 >= 24) continue;
        final from = (margin + column * _spacing + 1) / length;
        final to = from + 1.4 / length;
        final tone = withAlpha(color, alpha * (150 + draw % 106) ~/ 255);
        _brush.batch.reserve(_brush.canvas, 4, 6);
        _brush.quad(
          _brush.place(x0 + dx * from, y0 + dy * from, tone, z),
          _brush.place(x0 + dx * to, y0 + dy * to, tone, z),
          _brush.place(x0 + dx * to, y0 + dy * to, tone, z + 1.5),
          _brush.place(x0 + dx * from, y0 + dy * from, tone, z + 1.5),
        );
      }
    }
  }

  /// Nombre sans suite apparente, le même sur téléphone et sur le web.
  static int _shuffled(int value) {
    var hash = value & 0xFFFF;
    hash = (hash * 40503 + 12345) & 0xFFFFFF;
    hash ^= hash >> 9;
    return (hash * 2654 + 977) & 0xFFFF;
  }

  static Float32List _grown(Float32List list) =>
      Float32List(list.length * 2)..setAll(0, list);

  static Int32List _grownInts(Int32List list) =>
      Int32List(list.length * 2)..setAll(0, list);
}
