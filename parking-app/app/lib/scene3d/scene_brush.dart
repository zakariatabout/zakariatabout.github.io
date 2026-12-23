import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'scene_camera.dart';
import 'scene_frame.dart';
import 'scene_palette.dart';
import 'triangle_batch.dart';

/// Ce que partagent tous les peintres pendant une image.
class SceneBrush {
  final TriangleBatch batch = TriangleBatch();

  late Canvas canvas;
  late Projection projection;
  late SceneFrame frame;
  late int _haze;

  ScenePalette get palette => frame.palette;

  void begin(Canvas canvas, Size size, SceneFrame frame) {
    this.canvas = canvas;
    this.frame = frame;
    projection = Projection(
      frame.camera,
      size,
      visible: frame.visible,
      shown: frame.shown,
    );
    _haze = frame.palette.haze.toARGB32();
    batch.drawn = 0;
  }

  void flush() => batch.flush(canvas);

  /// Part de brume à [depth] mètres de la caméra, sur 256.
  int hazeAt(double depth) {
    final near = frame.camera.distance;
    return (smoothStep(
              near + frame.reach * 0.35,
              near + frame.reach * 2.2,
              depth,
            ) *
            240)
        .toInt();
  }

  /// [color], fondue dans la brume à [depth] mètres.
  int hazed(int color, double depth) {
    final part = hazeAt(depth);
    if (part == 0) return color;
    final alpha = color & 0xFF000000;
    return mixColors(color, _haze, part) & 0xFFFFFF | alpha;
  }

  /// Ajoute un sommet au point (x, y, z) de la scène.
  int place(double x, double y, int color, [double z = 0]) {
    final p = projection;
    final depth = math.max(Projection.near, p.depthAt(x, y, z));
    final scale = p.focal / depth;
    return batch.vertex(
      p.centerX + scale * (p.rightX * x + p.rightY * y + p.right0),
      p.centerY - scale * (p.upX * x + p.upY * y + p.upZ * z + p.up0),
      color,
    );
  }

  /// Ajoute tous les sommets de [xy], décalés de ([dx], [dy]), à la hauteur [z]
  /// et d'une seule couleur ; rend le premier.
  int placeAll(Float32List xy, double dx, double dy, double z, int color) {
    final p = projection;
    final focal = p.focal;
    final centerX = p.centerX;
    final centerY = p.centerY;
    final rightX = p.rightX;
    final rightY = p.rightY;
    final right = p.right0 + rightX * dx + rightY * dy;
    final upX = p.upX;
    final upY = p.upY;
    final up = p.up0 + upX * dx + upY * dy + p.upZ * z;
    final depthX = p.depthX;
    final depthY = p.depthY;
    final deep = p.depth0 + depthX * dx + depthY * dy + p.depthZ * z;
    var first = -1;
    for (var index = 0; index < xy.length; index += 2) {
      final x = xy[index];
      final y = xy[index + 1];
      final depth = depthX * x + depthY * y + deep;
      final scale = focal / (depth < Projection.near ? Projection.near : depth);
      final vertex = batch.vertex(
        centerX + scale * (rightX * x + rightY * y + right),
        centerY - scale * (upX * x + upY * y + up),
        color,
      );
      if (first < 0) first = vertex;
    }
    return first;
  }

  /// Mur vertical de [base] à [top] mètres, [low] en bas et [high] en haut.
  void wall(
    double x0,
    double y0,
    double x1,
    double y1,
    double base,
    double top,
    int low,
    int high,
  ) {
    const near = Projection.near;
    final p = projection;
    batch.reserve(canvas, 4, 6);
    final right0 = p.rightX * x0 + p.rightY * y0 + p.right0;
    final up0 = p.upX * x0 + p.upY * y0 + p.up0;
    final depth0 = p.depthX * x0 + p.depthY * y0 + p.depth0;
    final right1 = p.rightX * x1 + p.rightY * y1 + p.right0;
    final up1 = p.upX * x1 + p.upY * y1 + p.up0;
    final depth1 = p.depthX * x1 + p.depthY * y1 + p.depth0;
    int corner(double right, double up, double depth, double z, int color) {
      final deep = depth + p.depthZ * z;
      final scale = p.focal / (deep < near ? near : deep);
      return batch.vertex(
        p.centerX + scale * right,
        p.centerY - scale * (up + p.upZ * z),
        color,
      );
    }

    quad(
      corner(right0, up0, depth0, base, low),
      corner(right1, up1, depth1, base, low),
      corner(right1, up1, depth1, top, high),
      corner(right0, up0, depth0, top, high),
    );
  }

  /// Quadrilatère ; les couleurs sont celles des côtés [a]–[b] et [c]–[d].
  void quad(int a, int b, int c, int d) {
    batch
      ..triangle(a, b, c)
      ..triangle(a, c, d);
  }

  /// Disque au sol, de [center] au milieu à [edge] au bord.
  void disc(
    double x,
    double y,
    double radius,
    int center,
    int edge, {
    double z = 0,
    int sides = 28,
  }) {
    if (projection.depthAt(x, y) < Projection.near + radius) return;
    batch.reserve(canvas, sides + 1, 3 * sides);
    final middle = place(x, y, center, z);
    final first = _circle(x, y, radius, edge, z, sides);
    for (var side = 0; side < sides; side++) {
      batch.triangle(middle, first + side, first + (side + 1) % sides);
    }
  }

  /// Anneau au sol, de [inner] à [outer] mètres du centre.
  void ring(
    double x,
    double y,
    double inner,
    double outer,
    int innerColor,
    int outerColor, {
    double z = 0,
    int sides = 36,
  }) {
    if (projection.depthAt(x, y) < Projection.near + outer) return;
    batch.reserve(canvas, 2 * sides, 6 * sides);
    final a = _circle(x, y, inner, innerColor, z, sides);
    final b = _circle(x, y, outer, outerColor, z, sides);
    for (var side = 0; side < sides; side++) {
      final next = (side + 1) % sides;
      quad(a + side, b + side, b + next, a + next);
    }
  }

  int _circle(
    double x,
    double y,
    double radius,
    int color,
    double z,
    int sides,
  ) {
    var first = -1;
    for (var side = 0; side < sides; side++) {
      final angle = side * 2 * math.pi / sides;
      final vertex = place(
        x + radius * math.cos(angle),
        y + radius * math.sin(angle),
        color,
        z,
      );
      if (first < 0) first = vertex;
    }
    return first;
  }
}
