import 'dart:math' as math;
import 'dart:typed_data';

import 'ribbon_mesh.dart';

/// Arbres d'un même coin de ville.
class Grove {
  Grove(this.xy, this.heights) : bounds = Bounds.of(xy);

  /// Pied de chaque arbre, x et y alternés.
  final Float32List xy;

  /// Hauteur de chacun, en mètres.
  final Float32List heights;
  final Bounds bounds;
}

/// Plante les arbres d'une tuile dans ses espaces verts, jamais sur une voie,
/// de l'eau ou un immeuble.
///
/// Aucune donnée ne dit où est chaque arbre : ceux-ci montrent seulement qu'il
/// y a là un parc, ou un bois.
class TreePlanter {
  TreePlanter({required this.west, required this.north, required double meters})
    : _cell = meters / _across;

  /// Coin nord-ouest de la tuile, en mètres.
  final double west;
  final double north;

  /// Le terrain est quadrillé : une case fait 5 à 8 m selon la latitude.
  static const _across = 320;
  final double _cell;
  final Uint8List _soil = Uint8List(_across * _across);

  static const _bare = 0;
  static const _lawn = 1;
  static const _wood = 2;

  /// Vrai si rien ne peut y pousser.
  bool isBare = true;

  void sowLawn(Float32List xy, Uint16List indices) {
    isBare = false;
    _fill(xy, indices, _lawn);
  }

  void sowWood(Float32List xy, Uint16List indices) {
    isBare = false;
    _fill(xy, indices, _wood);
  }

  /// Rien ne pousse sur cette surface.
  void clear(Float32List xy, Uint16List indices) => _fill(xy, indices, _bare);

  /// Rien ne pousse sur cette voie, ni si près que les branches la couvrent.
  void clearRoad(RibbonMesh mesh, double halfWidth) {
    final axis = mesh.axis;
    final wide = Float32List(axis.length);
    for (var index = 0; index < axis.length; index++) {
      wide[index] = axis[index] + mesh.offsets[index] * (halfWidth + 6);
    }
    _fill(wide, mesh.indices, _bare);
  }

  /// Donne [soil] à toutes les cases dont le centre est dans un triangle.
  void _fill(Float32List xy, Uint16List indices, int soil) {
    int column(double x) => ((x - west) / _cell).floor();
    int row(double y) => ((north - y) / _cell).floor();
    for (var index = 0; index < indices.length; index += 3) {
      final a = 2 * indices[index];
      final b = 2 * indices[index + 1];
      final c = 2 * indices[index + 2];
      final (ax, ay) = (xy[a], xy[a + 1]);
      final (bx, by) = (xy[b], xy[b + 1]);
      final (cx, cy) = (xy[c], xy[c + 1]);
      final left = math.max(0, column(math.min(ax, math.min(bx, cx))));
      final right = math.min(
        _across - 1,
        column(math.max(ax, math.max(bx, cx))),
      );
      final top = math.max(0, row(math.max(ay, math.max(by, cy))));
      final bottom = math.min(_across - 1, row(math.min(ay, math.min(by, cy))));
      for (var line = top; line <= bottom; line++) {
        final y = north - (line + 0.5) * _cell;
        for (var place = left; place <= right; place++) {
          final x = west + (place + 0.5) * _cell;
          final ab = (bx - ax) * (y - ay) - (by - ay) * (x - ax);
          final bc = (cx - bx) * (y - by) - (cy - by) * (x - bx);
          final ca = (ax - cx) * (y - cy) - (ay - cy) * (x - cx);
          final isInside =
              ab >= 0 && bc >= 0 && ca >= 0 || ab <= 0 && bc <= 0 && ca <= 0;
          if (isInside) _soil[line * _across + place] = soil;
        }
      }
    }
  }

  /// Arbres de chaque coin de la tuile, partagée en [across] × [across].
  Map<int, Grove> plant({required int across}) {
    if (isBare) return const {};
    final feet = <int, List<double>>{};
    final heights = <int, List<double>>{};
    // Un arbre tous les quinze mètres dans un bois, plus rare sur l'herbe, et
    // jamais en rang.
    const step = 3;
    for (var line = 0; line < _across; line += step) {
      for (var place = 0; place < _across; place += step) {
        final draw = _shuffled(line * _across + place);
        final row = line + draw % step;
        final column = place + (draw >> 4) % step;
        if (row >= _across || column >= _across) continue;
        final soil = _soil[row * _across + column];
        if (soil == _bare || soil == _lawn && (draw >> 8) % 100 >= 45) continue;
        final cell =
            row * across ~/ _across * across + column * across ~/ _across;
        (feet[cell] ??= [])
          ..add(west + (column + 0.5) * _cell)
          ..add(north - (row + 0.5) * _cell);
        (heights[cell] ??= []).add(
          (soil == _wood ? 9.5 : 7) + (draw >> 12) % 16 / 5,
        );
      }
    }
    return {
      for (final MapEntry(key: cell, value: xy) in feet.entries)
        cell: Grove(
          Float32List.fromList(xy),
          Float32List.fromList(heights[cell]!),
        ),
    };
  }

  /// Nombre sans suite apparente, le même sur téléphone et sur le web.
  static int _shuffled(int value) {
    var hash = (value ^ 0x5bd1) & 0xFFFFF;
    hash = (hash * 1103 + 12345) & 0xFFFFFF;
    hash ^= hash >> 11;
    hash = (hash * 757 + 4051) & 0xFFFFFF;
    return hash ^ hash >> 7;
  }
}
