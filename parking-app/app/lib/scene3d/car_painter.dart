import 'dart:math' as math;

import 'scene_brush.dart';
import 'scene_frame.dart';
import 'triangle_batch.dart';

/// Peint la voiture, en volume.
class CarPainter {
  CarPainter(this._brush);

  final SceneBrush _brush;

  static const _length = 4.3;

  /// Longueur voulue à l'écran : à l'échelle de la rue, elle serait trop petite
  /// pour se voir d'un coup d'œil.
  static const _wantedPixels = 62.0;

  static final List<_Face> _faces = _buildFaces();

  void paint() {
    final car = _brush.frame.car;
    if (car == null || car.opacity < 0.02) return;
    final p = _brush.projection;
    if (p.depthAt(car.x, car.y) < 10) return;
    final scale = (_wantedPixels / (_length * p.scaleAt(car.x, car.y))).clamp(
      1.0,
      40.0,
    );
    final heading = car.bearing * math.pi / 180;
    final sine = math.sin(heading);
    final cosine = math.cos(heading);
    // Repère de la voiture : x à droite, y devant.
    int at(double x, double y, double z, int color) => _brush.place(
      car.x + scale * (x * cosine + y * sine),
      car.y + scale * (-x * sine + y * cosine),
      withAlpha(color, (((color >> 24) & 0xFF) * car.opacity).toInt()),
      z * scale,
    );

    final night = _brush.palette.window.a;
    _halo(car, scale);
    if (night > 0.05) _beams(at, night);
    _shadow(at);
    _body(car, scale, sine, cosine, at);
    _lamps(car, at, night);
    _brush.flush();
  }

  /// Disque clair sous la voiture : elle se détache de n'importe quelle rue.
  void _halo(SceneCar car, double scale) {
    final alpha = car.opacity;
    _brush
      ..disc(
        car.x,
        car.y,
        3.6 * scale,
        withAlpha(0x2F80FF, (110 * alpha).toInt()),
        withAlpha(0x2F80FF, (56 * alpha).toInt()),
      )
      ..ring(
        car.x,
        car.y,
        3.35 * scale,
        3.6 * scale,
        withAlpha(0xFFFFFF, (235 * alpha).toInt()),
        withAlpha(0xFFFFFF, (235 * alpha).toInt()),
      );
  }

  void _beams(_At at, double night) {
    final near = withAlpha(0xFFF1C2, (night * 120).toInt());
    const far = 0x00FFF1C2;
    for (final side in const [-0.62, 0.62]) {
      _brush.batch.reserve(_brush.canvas, 4, 6);
      _brush.quad(
        at(side - 0.25, 2.1, 0.02, near),
        at(side + 0.25, 2.1, 0.02, near),
        at(side * 1.6 + 2.6, 15, 0.02, far),
        at(side * 1.6 - 2.6, 15, 0.02, far),
      );
    }
  }

  void _shadow(_At at) {
    const sides = 16;
    _brush.batch.reserve(_brush.canvas, 2 * sides + 1, 9 * sides);
    final center = at(0, 0, 0, 0xA0000814);
    final inner = <int>[];
    final outer = <int>[];
    for (var side = 0; side < sides; side++) {
      final angle = side * 2 * math.pi / sides;
      // Ellipse au carré adouci : la forme d'une voiture vue du dessus.
      double soft(double value) => value.sign * math.pow(value.abs(), 0.6);
      final x = soft(math.cos(angle));
      final y = soft(math.sin(angle));
      inner.add(at(x * 0.95, y * 2.15, 0, 0x90000814));
      outer.add(at(x * 1.35, y * 2.6, 0, 0x00000814));
    }
    for (var side = 0; side < sides; side++) {
      final next = (side + 1) % sides;
      _brush.batch.triangle(center, inner[side], inner[next]);
      _brush.quad(inner[side], outer[side], outer[next], inner[next]);
    }
  }

  void _body(SceneCar car, double scale, double sine, double cosine, _At at) {
    final p = _brush.projection;
    // Œil dans le repère de la voiture : ne reste que les faces qu'il voit.
    final dx = (p.eyeX - car.x) / scale;
    final dy = (p.eyeY - car.y) / scale;
    final eyeX = dx * cosine - dy * sine;
    final eyeY = dx * sine + dy * cosine;
    final eyeZ = p.eyeZ / scale;
    final azimuth = _brush.frame.sun.azimuth * math.pi / 180;
    final sunX = math.sin(azimuth) * cosine - math.cos(azimuth) * sine;
    final sunY = math.sin(azimuth) * sine + math.cos(azimuth) * cosine;
    final night = _brush.palette.window.a;
    final visible = <(double, _Face)>[];
    for (final face in _faces) {
      final (x, y, z) = face.points.first;
      final facing =
          face.normalX * (eyeX - x) +
          face.normalY * (eyeY - y) +
          face.normalZ * (eyeZ - z);
      if (facing <= 0) continue;
      final gapX = eyeX - face.centerX;
      final gapY = eyeY - face.centerY;
      final gapZ = eyeZ - face.centerZ;
      visible.add((gapX * gapX + gapY * gapY + gapZ * gapZ - face.lift, face));
    }
    visible.sort((a, b) => b.$1.compareTo(a.$1));
    for (final (_, face) in visible) {
      var color = face.color;
      if (face.isPainted) {
        final light =
            0.62 +
            0.22 * face.normalZ +
            0.16 * (face.normalX * sunX + face.normalY * sunY);
        color = mixColors(0xFF24324F, color, (light * 256).toInt());
        color = mixColors(color, 0xFF1B2745, (night * 60).toInt());
      }
      if (face.isStopLamp) {
        color = car.isBraking
            ? 0xFFFF2B2B
            : mixColors(0xFFC01F2E, 0xFFE8303C, (night * 256).toInt());
      }
      final points = face.points;
      _brush.batch.reserve(_brush.canvas, points.length, 3 * points.length);
      var first = -1;
      for (var index = 0; index < points.length; index++) {
        final (x, y, z) = points[index];
        final vertex = at(x, y, z, color);
        if (first < 0) first = vertex;
      }
      for (var index = 2; index < points.length; index++) {
        _brush.batch.triangle(first, first + index - 1, first + index);
      }
    }
  }

  /// Halos des feux allumés : stop, clignotants, phares la nuit.
  void _lamps(SceneCar car, _At at, double night) {
    void glow(double x, double y, double z, double radius, int color) {
      const sides = 12;
      _brush.batch.reserve(_brush.canvas, sides + 1, 3 * sides);
      final center = at(x, y, z, color);
      var first = -1;
      for (var side = 0; side < sides; side++) {
        final angle = side * 2 * math.pi / sides;
        // Face à la caméra, donc droit quelle que soit la route.
        final vertex = at(
          x + radius * math.cos(angle),
          y,
          z + radius * math.sin(angle),
          color & 0xFFFFFF,
        );
        if (first < 0) first = vertex;
      }
      for (var side = 0; side < sides; side++) {
        _brush.batch.triangle(center, first + side, first + (side + 1) % sides);
      }
    }

    if (car.isBraking || night > 0.3) {
      final color = withAlpha(0xFF2B2B, car.isBraking ? 210 : 110);
      glow(-0.66, -2.2, 0.72, car.isBraking ? 0.75 : 0.5, color);
      glow(0.66, -2.2, 0.72, car.isBraking ? 0.75 : 0.5, color);
    }
    final side = switch (car.blinker) {
      Blinker.none => 0,
      Blinker.left => -1,
      Blinker.right => 1,
    };
    // Une fois et demie par seconde, comme les vrais.
    if (side != 0 && _brush.frame.seconds * 1.5 % 1 < 0.55) {
      glow(0.92 * side, -2.12, 0.72, 1.15, 0xF5FFA31A);
      glow(0.92 * side, 2.0, 0.66, 0.9, 0xF5FFA31A);
    }
  }

  // ── Volume ──────────────────────────────────────────────────────────────

  static const _paint = 0xFFFDFEFF;
  static const _glass = 0xFF1C2B47;
  static const _glassTop = 0xFF2B4068;
  static const _dark = 0xFF10182B;

  static List<_Face> _buildFaces() {
    /// Contour vu du dessus : un rectangle aux coins coupés.
    List<_Point> outline(
      double halfWidth,
      double front,
      double rear,
      double cut,
      double Function(double y) height,
    ) => [
      (halfWidth, rear + cut, height(rear + cut)),
      (halfWidth, front - cut, height(front - cut)),
      (halfWidth - cut * 0.7, front, height(front)),
      (-halfWidth + cut * 0.7, front, height(front)),
      (-halfWidth, front - cut, height(front - cut)),
      (-halfWidth, rear + cut, height(rear + cut)),
      (-halfWidth + cut * 0.7, rear, height(rear)),
      (halfWidth - cut * 0.7, rear, height(rear)),
    ];

    final faces = <_Face>[];
    void loft(List<_Point> low, List<_Point> high, List<int> colors) {
      for (var index = 0; index < low.length; index++) {
        final next = (index + 1) % low.length;
        faces.add(
          _Face(
            [low[index], low[next], high[next], high[index]],
            colors[index % colors.length],
            isPainted: colors[index % colors.length] == _paint,
          ),
        );
      }
    }

    final sill = outline(0.84, 2.05, -2.05, 0.4, (_) => 0.24);
    final waist = outline(0.93, 2.16, -2.15, 0.45, (_) => 0.56);
    // Le capot plonge vers l'avant, le coffre reste haut.
    double deck(double y) => y > 0.8 ? 0.92 - (y - 0.8) * 0.13 : 0.93;
    final belt = outline(0.86, 1.98, -2.06, 0.42, deck);
    loft(sill, waist, const [_paint]);
    loft(waist, belt, const [_paint]);
    faces.add(_Face(belt, _paint, isPainted: true));

    final cabin = outline(0.78, 0.98, -1.72, 0.26, (_) => 0.93);
    final roof = outline(0.6, 0.22, -1.12, 0.2, (_) => 1.46);
    loft(cabin, roof, const [_glass]);
    faces.add(_Face(roof, _paint, isPainted: true, lift: 0.4));
    // Reflet du ciel dans la lunette et le pare-brise.
    faces
      ..add(
        _Face(
          const [
            (0.42, 0.7, 1.13),
            (0.36, 0.42, 1.34),
            (-0.36, 0.42, 1.34),
            (-0.42, 0.7, 1.13),
          ],
          _glassTop,
          lift: 0.3,
        ),
      )
      ..add(
        _Face(
          const [
            (-0.44, -1.5, 1.15),
            (-0.38, -1.3, 1.33),
            (0.38, -1.3, 1.33),
            (0.44, -1.5, 1.15),
          ],
          _glassTop,
          lift: 0.3,
        ),
      );

    for (final side in const [-1.0, 1.0]) {
      for (final y in const [-1.3, 1.32]) {
        final wheel = [
          for (var step = 0; step < 10; step++)
            (
              side * 0.95,
              y + 0.36 * math.cos(step * 2 * math.pi / 10),
              0.36 + 0.36 * math.sin(step * 2 * math.pi / 10),
            ),
        ];
        faces.add(
          _Face(side > 0 ? wheel : wheel.reversed.toList(), _dark, lift: 0.5),
        );
      }
    }

    List<_Point> lamp(
      double y,
      double from,
      double to,
      double low,
      double up,
    ) => y < 0
        ? [(from, y, low), (from, y, up), (to, y, up), (to, y, low)]
        : [(to, y, low), (to, y, up), (from, y, up), (from, y, low)];
    for (final (from, to) in const [(-0.8, -0.42), (0.42, 0.8)]) {
      faces
        ..add(
          _Face(
            lamp(-2.17, from, to, 0.62, 0.8),
            _dark,
            isStopLamp: true,
            lift: 0.6,
          ),
        )
        ..add(_Face(lamp(2.18, from, to, 0.58, 0.74), 0xFFFFF6D8, lift: 0.6));
    }
    return faces;
  }
}

typedef _Point = (double x, double y, double z);
typedef _At = int Function(double x, double y, double z, int color);

/// Facette, dont les points tournent dans le sens direct vus de dehors.
class _Face {
  _Face(
    this.points,
    this.color, {
    this.isPainted = false,
    this.isStopLamp = false,
    this.lift = 0,
  }) {
    // Normale de Newell : juste même si la facette n'est pas tout à fait plane.
    for (var index = 0; index < points.length; index++) {
      final (x0, y0, z0) = points[index];
      final (x1, y1, z1) = points[(index + 1) % points.length];
      normalX += (y0 - y1) * (z0 + z1);
      normalY += (z0 - z1) * (x0 + x1);
      normalZ += (x0 - x1) * (y0 + y1);
      centerX += x0 / points.length;
      centerY += y0 / points.length;
      centerZ += z0 / points.length;
    }
    final length = math.sqrt(
      normalX * normalX + normalY * normalY + normalZ * normalZ,
    );
    normalX /= length;
    normalY /= length;
    normalZ /= length;
  }

  final List<_Point> points;
  final int color;

  /// Peinture, plus claire au soleil ; sinon verre, pneu ou feu.
  final bool isPainted;
  final bool isStopLamp;

  /// Avance dans l'ordre de dessin, pour ce qui est posé sur une autre facette.
  final double lift;

  double normalX = 0;
  double normalY = 0;
  double normalZ = 0;
  double centerX = 0;
  double centerY = 0;
  double centerZ = 0;
}
