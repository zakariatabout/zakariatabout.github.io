import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'city_tile.dart';
import 'ribbon_mesh.dart';
import 'scene_brush.dart';
import 'scene_camera.dart';
import 'scene_frame.dart';
import 'triangle_batch.dart';

/// Peint le ciel et tout ce qui est plat : eau, parcs, voies, trottoirs.
class GroundPainter {
  GroundPainter(this._brush);

  final SceneBrush _brush;

  Float32List _screenX = Float32List(4096);
  Float32List _screenY = Float32List(4096);
  Float32List _depth = Float32List(4096);

  void paint() {
    _backdrop();
    _patches();
    _roads();
  }

  void _backdrop() {
    final palette = _brush.palette;
    final size = _brush.projection.size;
    final horizon = _brush.projection.horizon;
    final full = Offset.zero & size;
    if (horizon <= -size.height) {
      _brush.canvas.drawRect(full, Paint()..color = palette.ground);
      return;
    }
    // La brume s'étend un peu sous l'horizon, et le sol en sort peu à peu.
    final top = horizon - size.height * 0.36;
    final bottom = horizon + size.height * 0.26;
    double stop(double y) => ((y - top) / (bottom - top)).clamp(0.0, 1.0);
    _brush.canvas.drawRect(
      full,
      Paint()
        ..shader = Gradient.linear(
          Offset(0, top),
          Offset(0, bottom),
          [palette.sky, palette.haze, palette.haze, palette.ground],
          [0, stop(horizon - 4), stop(horizon + size.height * 0.02), 1],
        ),
    );
  }

  // ── Surfaces ────────────────────────────────────────────────────────────

  void _patches() {
    for (final (:tile, appearedAt: _) in _brush.frame.tiles) {
      for (final patch in tile.grounds) {
        final bounds = patch.bounds;
        if (!_brush.projection.canSee(bounds.x, bounds.y, bounds.radius)) {
          continue;
        }
        _mesh(
          patch.xy,
          patch.indices,
          _brush.palette.surface(patch.kind).toARGB32(),
        );
      }
    }
    _brush.flush();
  }

  void _mesh(Float32List xy, Uint16List indices, int color) {
    final count = xy.length ~/ 2;
    // Au-delà, le tableau commun serait trop petit : aucune tuile n'en a.
    if (count > 40000) return;
    final p = _brush.projection;
    final batch = _brush.batch;
    _room(count);
    var isBehind = false;
    for (var index = 0; index < count; index++) {
      final x = xy[2 * index];
      final y = xy[2 * index + 1];
      final depth = p.depthX * x + p.depthY * y + p.depth0;
      _depth[index] = depth;
      if (depth < Projection.near) {
        isBehind = true;
        continue;
      }
      final scale = p.focal / depth;
      _screenX[index] =
          p.centerX + scale * (p.rightX * x + p.rightY * y + p.right0);
      _screenY[index] = p.centerY - scale * (p.upX * x + p.upY * y + p.up0);
    }
    if (isBehind) {
      _clippedMesh(xy, indices, color);
      return;
    }
    batch.reserve(_brush.canvas, count, indices.length);
    var first = -1;
    for (var index = 0; index < count; index++) {
      final vertex = batch.vertex(
        _screenX[index],
        _screenY[index],
        _brush.hazed(color, _depth[index]),
      );
      if (first < 0) first = vertex;
    }
    for (var index = 0; index < indices.length; index += 3) {
      batch.triangle(
        first + indices[index],
        first + indices[index + 1],
        first + indices[index + 2],
      );
    }
  }

  /// Triangles dont une partie passe derrière la caméra : on ne garde que ce
  /// qui est devant.
  void _clippedMesh(Float32List xy, Uint16List indices, int color) {
    const near = Projection.near;
    for (var index = 0; index < indices.length; index += 3) {
      final corners = [indices[index], indices[index + 1], indices[index + 2]];
      if (corners.every((corner) => _depth[corner] < near)) continue;
      _brush.batch.reserve(_brush.canvas, 4, 6);
      final kept = <int>[];
      void add(double x, double y) {
        final depth = math.max(near, _brush.projection.depthAt(x, y));
        kept.add(_brush.place(x, y, _brush.hazed(color, depth)));
      }

      for (var side = 0; side < 3; side++) {
        final a = corners[side];
        final b = corners[(side + 1) % 3];
        final ax = xy[2 * a];
        final ay = xy[2 * a + 1];
        if (_depth[a] >= near) add(ax, ay);
        if (_depth[a] >= near != _depth[b] >= near) {
          final t = (near - _depth[a]) / (_depth[b] - _depth[a]);
          add(ax + (xy[2 * b] - ax) * t, ay + (xy[2 * b + 1] - ay) * t);
        }
      }
      for (var corner = 2; corner < kept.length; corner++) {
        _brush.batch.triangle(kept[0], kept[corner - 1], kept[corner]);
      }
    }
  }

  // ── Voies ───────────────────────────────────────────────────────────────

  static const _edge = 1.1;

  void _roads() {
    final palette = _brush.palette;
    final edge = palette.roadEdge.toARGB32();
    final p = _brush.projection;
    final camera = _brush.frame.camera;
    // Plus loin, la brume a tout pris.
    final farthest = camera.distance + _brush.frame.reach * 1.9;
    final visible = [for (final _ in RoadKind.values) <RoadRibbon>[]];
    final tunnels = <RoadRibbon>[];
    // D'abord tous les bords, puis toutes les chaussées, de la plus discrète à
    // la plus large : aux carrefours, les rues s'ouvrent les unes sur les
    // autres.
    for (final (:tile, appearedAt: _) in _brush.frame.tiles) {
      for (final CityBlock(:roads, bounds: around) in tile.blocks) {
        if (!p.canSee(around.x, around.y, around.radius + 8)) continue;
        for (final road in roads) {
          final bounds = road.mesh.bounds;
          final nearest = p.depthAt(bounds.x, bounds.y) - bounds.radius;
          if (nearest > farthest || !_sees(road.mesh, road.halfWidth)) continue;
          if (road.isTunnel) {
            tunnels.add(road);
            continue;
          }
          visible[road.kind.index].add(road);
          final hasEdge =
              road.kind != RoadKind.path && road.kind != RoadKind.rail;
          // De loin, un bord ne ferait pas un pixel.
          if (!hasEdge || _edge * p.focal < 0.6 * nearest) continue;
          ribbon(road.mesh, road.halfWidth + _edge, edge, leastPixels: 0.7);
        }
      }
    }
    for (final road in tunnels) {
      final color = withAlpha(palette.road(road.kind).toARGB32(), 70);
      ribbon(road.mesh, road.halfWidth, color, leastPixels: 0.5);
    }
    for (final kind in RoadKind.values) {
      final color = palette.road(kind).toARGB32();
      for (final road in visible[kind.index]) {
        ribbon(road.mesh, road.halfWidth, color, leastPixels: 0.5);
      }
    }
    _brush.flush();
  }

  bool _sees(RibbonMesh mesh, double halfWidth) => _brush.projection.canSee(
    mesh.bounds.x,
    mesh.bounds.y,
    mesh.bounds.radius + halfWidth,
  );

  /// Lignes posées sur la chaussée : trottoirs, rues du tour, places suivies.
  void paintMarkings() {
    final drawn = _brush.frame.drawn;
    if (drawn == 0) return;
    for (final marking in _brush.frame.ribbons) {
      if (!_sees(marking.mesh, marking.width)) continue;
      ribbon(
        marking.mesh,
        marking.width / 2 * drawn,
        marking.color,
        leastPixels: marking.least / 2 * drawn,
      );
    }
    for (final dot in _brush.frame.dots) {
      if (!_brush.projection.canSee(dot.x, dot.y, dot.radius)) continue;
      final scale = _brush.projection.scaleAt(dot.x, dot.y);
      final radius = math.max(dot.radius, 3 / scale) * drawn;
      _brush
        ..disc(dot.x, dot.y, radius * 1.35, 0xFFFFFFFF, 0xFFFFFFFF, sides: 12)
        ..disc(dot.x, dot.y, radius, dot.color, dot.color, sides: 12);
    }
    _brush.flush();
  }

  /// Rues du tour à travers les immeubles, et rideaux de lumière au-dessus des
  /// trottoirs : l'information passe avant le décor.
  void paintCurtains() {
    final drawn = _brush.frame.drawn;
    for (final marking in _brush.frame.ribbons) {
      final alpha = (marking.color >> 24) & 0xFF;
      if (marking.through == 0 || !_sees(marking.mesh, marking.width)) continue;
      ribbon(
        marking.mesh,
        marking.width / 2 * drawn,
        withAlpha(marking.color, (alpha * marking.through).toInt()),
        leastPixels: marking.least / 2 * drawn,
      );
    }
    for (final SceneRibbon(curtain: height, :line, :mesh, :color)
        in _brush.frame.ribbons) {
      final curtain = height * drawn;
      if (curtain == 0 || !_sees(mesh, curtain)) continue;
      final low = withAlpha(color, ((color >> 24) & 0xFF) * 120 ~/ 255);
      final high = withAlpha(color, 0);
      for (var index = 0; index + 3 < line.length; index += 2) {
        final x0 = line[index];
        final y0 = line[index + 1];
        final x1 = line[index + 2];
        final y1 = line[index + 3];
        final p = _brush.projection;
        if (p.depthAt(x0, y0) < Projection.near ||
            p.depthAt(x1, y1) < Projection.near) {
          continue;
        }
        _brush.batch.reserve(_brush.canvas, 4, 6);
        _brush.quad(
          _brush.place(x0, y0, low),
          _brush.place(x1, y1, low),
          _brush.place(x1, y1, high, curtain),
          _brush.place(x0, y0, high, curtain),
        );
      }
    }
    _brush.flush();
  }

  void ribbon(
    RibbonMesh mesh,
    double halfWidth,
    int color, {
    required double leastPixels,
  }) {
    final p = _brush.projection;
    final batch = _brush.batch;
    final axis = mesh.axis;
    final offsets = mesh.offsets;
    final count = axis.length ~/ 2;
    final indices = mesh.indices;
    batch.reserve(_brush.canvas, count, indices.length);
    _room(count);
    // Une voie courte est partout dans la même brume.
    final bounds = mesh.bounds;
    final isShort = bounds.radius < 90;
    final even = isShort
        ? _brush.hazed(color, p.depthAt(bounds.x, bounds.y))
        : color;
    var first = -1;
    for (var index = 0; index < count; index++) {
      final x = axis[2 * index];
      final y = axis[2 * index + 1];
      final depth = p.depthX * x + p.depthY * y + p.depth0;
      _depth[index] = depth;
      final safe = depth < Projection.near ? Projection.near : depth;
      final reach = math.max(halfWidth, leastPixels * safe / p.focal);
      final wideX = x + offsets[2 * index] * reach;
      final wideY = y + offsets[2 * index + 1] * reach;
      final wideDepth = p.depthX * wideX + p.depthY * wideY + p.depth0;
      final scale =
          p.focal / (wideDepth < Projection.near ? Projection.near : wideDepth);
      final vertex = batch.vertex(
        p.centerX + scale * (p.rightX * wideX + p.rightY * wideY + p.right0),
        p.centerY - scale * (p.upX * wideX + p.upY * wideY + p.up0),
        isShort ? even : _brush.hazed(color, safe),
      );
      if (first < 0) first = vertex;
    }
    for (var index = 0; index < indices.length; index += 3) {
      final a = indices[index];
      final b = indices[index + 1];
      final c = indices[index + 2];
      // Aucun tronçon ne dépasse 50 m : ce qui touche la caméra est déjà sous
      // le bas de l'écran.
      if (_depth[a] < Projection.near ||
          _depth[b] < Projection.near ||
          _depth[c] < Projection.near) {
        continue;
      }
      batch.triangle(first + a, first + b, first + c);
    }
  }

  void _room(int count) {
    if (_depth.length >= count) return;
    final length = math.max(count, _depth.length * 2);
    _screenX = Float32List(length);
    _screenY = Float32List(length);
    _depth = Float32List(length);
  }
}
