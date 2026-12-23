import 'dart:math' as math;
import 'dart:typed_data';

import 'scene_brush.dart';
import 'scene_camera.dart';
import 'tree_planter.dart';
import 'triangle_batch.dart';

/// Peint les arbres des parcs et des bois : une boule de feuillage éclairée
/// d'en haut, un tronc de près.
class TreePainter {
  TreePainter(this._brush);

  final SceneBrush _brush;

  /// Au-delà, on n'en verrait pas plus.
  static const _most = 900;
  static const _sides = 8;
  static final Float64List _cosines = Float64List.fromList([
    for (var side = 0; side < _sides; side++)
      math.cos(side * 2 * math.pi / _sides),
  ]);
  static final Float64List _sines = Float64List.fromList([
    for (var side = 0; side < _sides; side++)
      math.sin(side * 2 * math.pi / _sides),
  ]);

  /// Nombre d'arbres dans l'image.
  int count = 0;
  final Float32List _x = Float32List(_most);
  final Float32List _y = Float32List(_most);
  final Float32List _height = Float32List(_most);
  final Float32List _depth = Float32List(_most);

  double depthOf(int tree) => _depth[tree];

  void begin() => count = 0;

  /// Choisit les arbres visibles de [grove]. [part] : part montrée de leur
  /// hauteur, de 0 à 1.
  void add(Grove grove, double part) {
    final p = _brush.projection;
    final frame = _brush.frame;
    final camera = frame.camera;
    final bounds = grove.bounds;
    if (!p.canSee(bounds.x, bounds.y, bounds.radius + 6, 13)) return;
    final farthest = frame.reach * 0.9;
    const radians = math.pi / 180;
    final sine = math.sin(camera.bearing * radians);
    final cosine = math.cos(camera.bearing * radians);
    final xy = grove.xy;
    for (var index = 0; index < grove.heights.length; index++) {
      if (count == _most) return;
      final x = xy[2 * index];
      final y = xy[2 * index + 1];
      final depth = p.depthAt(x, y);
      if (depth < Projection.near + 8) continue;
      final dx = x - camera.x;
      final dy = y - camera.y;
      final distance = math.sqrt(dx * dx + dy * dy);
      if (distance > farthest) continue;
      var height =
          grove.heights[index] *
          part *
          (1 - smoothStep(farthest * 0.75, farthest, distance));
      if (frame.clearsView) {
        // Aucun arbre entre la caméra et la voiture.
        final ahead = dx * sine + dy * cosine;
        final aside = (dx * cosine - dy * sine).abs();
        final past = math.max(0.0, ahead - 12);
        height *= smoothStep(7, 16, math.sqrt(aside * aside + past * past));
      }
      if (_radiusOf(height) * p.focal < 1.4 * depth) continue;
      if (!p.canSee(x, y, height, height)) continue;
      _x[count] = x;
      _y[count] = y;
      _height[count] = height;
      _depth[count++] = depth;
    }
  }

  static double _radiusOf(double height) => height * 0.4;

  /// Ombre d'un arbre : le soleil la décale de ([shiftX], [shiftY]) par mètre
  /// de hauteur.
  void paintShadow(int tree, double shiftX, double shiftY, int color) {
    final height = _height[tree];
    _brush.disc(
      _x[tree] + shiftX * height * 0.55,
      _y[tree] + shiftY * height * 0.55,
      _radiusOf(height),
      color,
      color,
      sides: _sides,
    );
  }

  void paint(int tree) {
    final p = _brush.projection;
    final palette = _brush.palette;
    final batch = _brush.batch;
    final x = _x[tree];
    final y = _y[tree];
    final height = _height[tree];
    final depth = _depth[tree];
    final radius = _radiusOf(height);
    final pixels = radius * p.focal / depth;
    // Chaque arbre a sa nuance, toujours la même.
    final shade = ((x * 7.1 + y * 3.3).abs() * 32).toInt() % 96;
    final lit = mixColors(
      palette.leafLit.toARGB32(),
      palette.leafDark.toARGB32(),
      shade,
    );
    final dark = _brush.hazed(palette.leafDark.toARGB32(), depth);
    final right = p.focal * (p.rightX * x + p.rightY * y + p.right0);
    final up = p.upX * x + p.upY * y + p.up0;
    // Où se projette le point de l'arbre à la hauteur [z].
    double acrossAt(double z) => p.centerX + right / (depth + p.depthZ * z);
    double downAt(double z) =>
        p.centerY - p.focal * (up + p.upZ * z) / (depth + p.depthZ * z);
    batch.reserve(_brush.canvas, _sides + 5, 3 * _sides + 6);
    if (pixels > 5) {
      final trunk = _brush.hazed(palette.trunk.toARGB32(), depth);
      final wide = 0.28 * p.focal / depth;
      final fork = height * 0.4;
      _brush.quad(
        batch.vertex(acrossAt(0) - wide, downAt(0), trunk),
        batch.vertex(acrossAt(0) + wide, downAt(0), trunk),
        batch.vertex(acrossAt(fork) + wide, downAt(fork), trunk),
        batch.vertex(acrossAt(fork) - wide, downAt(fork), trunk),
      );
    }
    final bright = _brush.hazed(lit, depth);
    final heart = height * 0.62;
    final centerX = acrossAt(heart);
    final centerY = downAt(heart);
    // Le cœur clair est en haut à gauche : la boule paraît ronde.
    final middle = batch.vertex(
      centerX - 0.22 * pixels,
      centerY - 0.38 * pixels,
      bright,
    );
    for (var side = 0; side < _sides; side++) {
      batch.vertex(
        centerX + _cosines[side] * pixels,
        centerY + _sines[side] * pixels * 1.08,
        mixColors(bright, dark, (128 + 128 * _sines[side]).toInt()),
      );
    }
    for (var side = 0; side < _sides; side++) {
      batch.triangle(
        middle,
        middle + 1 + side,
        middle + 1 + (side + 1) % _sides,
      );
    }
  }
}
