import 'dart:math' as math;

import 'route_path.dart';
import 'scene_brush.dart';
import 'scene_camera.dart';
import 'scene_frame.dart';
import 'triangle_batch.dart';

/// Peint l'itinéraire, sa flèche de virage et les ondes au sol.
class RoutePainter {
  RoutePainter(this._brush);

  final SceneBrush _brush;

  static const _core = 0xFF2F80FF;
  static const _bright = 0xFF62A8FF;
  static const _edge = 0xFFFFFFFF;
  static const _navy = 0xFF0A2A6E;

  /// Tracé posé sur la chaussée.
  void paint() {
    final route = _brush.frame.route;
    if (route == null) return;
    _strip(route, 5.3, 6.5, _edge, _edge);
    _strip(route, 4.1, 5, _bright, _core);
    _chevrons(route);
    _brush.flush();
  }

  /// Même tracé, en transparence, là où des immeubles le cachent.
  void paintGhost() {
    final route = _brush.frame.route;
    if (route == null) return;
    _strip(route, 4.1, 4.5, withAlpha(_core, 96), withAlpha(_core, 96));
    _brush.flush();
  }

  /// Ruban de [halfWidth] mètres de part et d'autre de la courbe, et jamais
  /// moins de [leastPixels] à l'écran.
  void _strip(
    SceneRoute route,
    double halfWidth,
    double leastPixels,
    int nearColor,
    int farColor,
  ) {
    final path = route.path;
    final samples = path.samples;
    final end = path.length * route.reveal;
    if (end - route.from < 1) return;
    final p = _brush.projection;
    final farthest = _brush.frame.camera.distance + _brush.frame.reach * 3;
    var previous = -1;
    final most = samples.length - samples.firstAfter(route.from) + 2;
    _brush.batch.reserve(_brush.canvas, 2 * most, 6 * most);
    void add(double x, double y, double normalX, double normalY, double along) {
      final depth = p.depthAt(x, y);
      if (depth < Projection.near) {
        previous = -1;
        return;
      }
      final reach = math.max(
        halfWidth * path.breadthAt(along),
        leastPixels * depth / p.focal,
      );
      final ahead = along - route.from;
      var color = mixColors(
        nearColor,
        farColor,
        (smoothStep(0, 160, ahead) * 256).toInt(),
      );
      // Le tracé s'estompe au loin plutôt que de rayer l'horizon.
      final haze = _brush.hazeAt(depth);
      final alpha = (color >> 24) & 0xFF;
      color = withAlpha(
        _brush.hazed(color, depth),
        alpha * (256 - haze) ~/ 256,
      );
      final left = _brush.place(
        x + normalX * reach,
        y + normalY * reach,
        color,
      );
      _brush.place(x - normalX * reach, y - normalY * reach, color);
      if (previous >= 0) {
        _brush.batch
          ..triangle(previous, previous + 1, left)
          ..triangle(left, previous + 1, left + 1);
      }
      previous = left;
    }

    void addAt(double along) {
      final (x, y) = path.at(along);
      final (dirX, dirY) = path.directionAt(along);
      add(x, y, -dirY, dirX, along);
    }

    addAt(route.from);
    var skipped = 0.0;
    for (
      var index = samples.firstAfter(route.from + 0.5);
      index < samples.length && samples.along[index] < end;
      index++
    ) {
      final x = samples.xy[2 * index];
      final y = samples.xy[2 * index + 1];
      final depth = p.depthAt(x, y);
      if (depth > farthest) {
        previous = -1;
        continue;
      }
      // Loin, un point tous les quinze mètres suffit.
      final gap = samples.along[index] - skipped;
      if (depth > 500 && gap < 15 && previous >= 0) continue;
      skipped = samples.along[index];
      add(
        x,
        y,
        samples.normals[2 * index],
        samples.normals[2 * index + 1],
        samples.along[index],
      );
    }
    addAt(end);
  }

  /// Chevrons qui filent vers l'avant : le sens de la marche se lit d'un coup
  /// d'œil.
  void _chevrons(SceneRoute route) {
    const spacing = 24.0;
    final path = route.path;
    var end = math.min(path.length * route.reveal, route.from + 520);
    // Le retour d'un demi-tour croiserait ceux de l'aller.
    for (final turn in path.uTurns) {
      if (turn.center > route.from) end = math.min(end, turn.center);
    }
    var along =
        route.from - route.from % spacing + route.flow % spacing - spacing;
    while (along < route.from + 6) {
      along += spacing;
    }
    for (; along < end - 4; along += spacing) {
      final ahead = along - route.from;
      final (x, y) = path.at(along);
      final depth = _brush.projection.depthAt(x, y);
      if (depth < 4 * Projection.near) continue;
      final opacity =
          smoothStep(6, 26, ahead) *
          (1 - smoothStep(300, 520, ahead)) *
          (1 - _brush.hazeAt(depth) / 256);
      if (opacity < 0.03) continue;
      final (ux, uy) = path.directionAt(along);
      final color = withAlpha(0xFFFFFF, (opacity * 225).toInt());
      _brush.batch.reserve(_brush.canvas, 6, 12);
      final size = path.breadthAt(along);
      int at(double forward, double side) => _brush.place(
        x + size * (ux * forward - uy * side),
        y + size * (uy * forward + ux * side),
        color,
      );
      final tip = at(2.4, 0);
      final left = at(-0.6, 2.4);
      final leftTail = at(-2.3, 2.4);
      final notch = at(0.7, 0);
      final right = at(-0.6, -2.4);
      final rightTail = at(-2.3, -2.4);
      _brush
        ..quad(tip, left, leftTail, notch)
        ..quad(tip, notch, rightTail, right);
    }
  }

  // ── Flèche de virage ────────────────────────────────────────────────────

  /// Grande flèche blanche qui suit le virage, un peu au-dessus de la chaussée.
  void paintTurn() {
    final route = _brush.frame.route;
    final turn = route?.turn;
    if (route == null || turn == null || turn.opacity < 0.02) return;
    final alpha = (turn.opacity * 255).toInt();
    final from = math.max(turn.from, route.from + 4);
    if (turn.to - from < 6) return;
    // Son ombre d'abord, à même le sol.
    final shadow = withAlpha(0, alpha * 60 ~/ 255);
    _arrow(route.path, from, turn.to, 2.5, 1.4, shadow, 0);
    _arrow(route.path, from, turn.to, 2.5, 1.2, withAlpha(_navy, alpha), 1.3);
    _arrow(route.path, from, turn.to, 2.5, 0, withAlpha(_edge, alpha), 1.4);
    _brush.flush();
  }

  /// Flèche dont la tige fait deux fois [half] mètres de large, plus un liseré
  /// de [rim] mètres.
  void _arrow(
    RoutePath path,
    double from,
    double to,
    double half,
    double rim,
    int color,
    double z,
  ) {
    // Fine dans un demi-tour : la tige et la tête s'y côtoient.
    final size = path.breadthAt((from + to) / 2);
    final halfWidth = half * size + rim;
    final neck = to - 9 * size;
    final start = math.min(from, neck - 1) - rim;
    final pieces = math.max(2, ((neck - start) / 1.6).ceil());
    _brush.batch.reserve(_brush.canvas, 2 * pieces + 8, 6 * pieces + 12);
    var previous = -1;
    for (var piece = 0; piece <= pieces; piece++) {
      final along = start + (neck - start) * piece / pieces;
      final (x, y) = path.at(along);
      if (_brush.projection.depthAt(x, y) < Projection.near) {
        previous = -1;
        continue;
      }
      final (dirX, dirY) = path.directionAt(along);
      final left = _brush.place(
        x - dirY * halfWidth,
        y + dirX * halfWidth,
        color,
        z,
      );
      _brush.place(x + dirY * halfWidth, y - dirX * halfWidth, color, z);
      if (previous >= 0) {
        _brush.batch
          ..triangle(previous, previous + 1, left)
          ..triangle(left, previous + 1, left + 1);
      }
      previous = left;
    }
    final (x, y) = path.at(neck);
    final (dirX, dirY) = path.directionAt(neck + 3, spread: 5);
    if (_brush.projection.depthAt(x, y) < Projection.near) return;
    int at(double forward, double side) => _brush.place(
      x + dirX * forward - dirY * side,
      y + dirY * forward + dirX * side,
      color,
      z,
    );
    _brush.batch.triangle(
      at(9 * size + rim * 1.9, 0),
      at(-rim, 6.2 * size + rim * 1.7),
      at(-rim, -6.2 * size - rim * 1.7),
    );
  }

  // ── Tiges ───────────────────────────────────────────────────────────────

  /// Relie chaque repère flottant à son point du sol.
  void paintStems() {
    final p = _brush.projection;
    for (final stem in _brush.frame.stems) {
      final foot = p.toScreen(stem.x, stem.y);
      final head = p.toScreen(stem.x, stem.y, stem.height);
      if (foot == null || head == null) continue;
      final depth = p.depthAt(stem.x, stem.y);
      final alpha = 256 - _brush.hazeAt(depth);
      _brush.disc(
        stem.x,
        stem.y,
        3.2,
        withAlpha(_navy, alpha * 120 ~/ 256),
        withAlpha(_navy, 0),
        sides: 14,
      );
      _brush.batch.reserve(_brush.canvas, 8, 12);
      for (final (width, color) in [
        (2.4, withAlpha(_navy, alpha * 150 ~/ 256)),
        (1.3, withAlpha(_edge, alpha * 250 ~/ 256)),
      ]) {
        _brush.quad(
          _brush.batch.vertex(foot.dx - width, foot.dy, color),
          _brush.batch.vertex(foot.dx + width, foot.dy, color),
          _brush.batch.vertex(head.dx + width, head.dy, color),
          _brush.batch.vertex(head.dx - width, head.dy, color),
        );
      }
    }
    _brush.flush();
  }

  // ── Ondes ───────────────────────────────────────────────────────────────

  void paintBeacons() {
    for (final beacon in _brush.frame.beacons) {
      final color = beacon.color & 0xFFFFFF;
      final pulse = _brush.frame.pulse;
      for (final shift in [
        if (pulse > 0) ...const [0.0, 0.5],
      ]) {
        final t = (_brush.frame.seconds / 2.4 + shift) % 1;
        final radius = beacon.radius * (0.15 + 0.85 * t);
        final fade = (1 - t) * (1 - t);
        _brush.ring(
          beacon.x,
          beacon.y,
          math.max(0, radius - 5),
          radius,
          withAlpha(color, 0),
          withAlpha(color, (fade * pulse * 190).toInt()),
        );
      }
      _brush.disc(
        beacon.x,
        beacon.y,
        beacon.radius * 0.3,
        withAlpha(color, 150),
        withAlpha(color, 40),
      );
    }
    _brush.flush();
  }
}
