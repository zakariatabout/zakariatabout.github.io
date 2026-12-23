import 'dart:typed_data';
import 'dart:ui';

/// Réunit des milliers de triangles colorés en quelques appels de dessin.
class TriangleBatch {
  static const _mostVertices = 0xFFFF;

  final Float32List _positions = Float32List(2 * _mostVertices);
  final Int32List _colors = Int32List(_mostVertices);
  final Uint16List _indices = Uint16List(6 * 0x8000);
  final Paint _paint = Paint();
  int _vertices = 0;
  int _count = 0;

  /// Triangles dessinés depuis le début de l'image.
  int drawn = 0;

  /// Garantit la place de [vertices] sommets et [indices] indices, au besoin en
  /// dessinant ce qui attendait.
  void reserve(Canvas canvas, int vertices, int indices) {
    if (_vertices + vertices > _mostVertices ||
        _count + indices > _indices.length) {
      flush(canvas);
    }
  }

  int vertex(double x, double y, int color) {
    final index = _vertices++;
    _positions[2 * index] = x;
    _positions[2 * index + 1] = y;
    _colors[index] = color;
    return index;
  }

  void triangle(int a, int b, int c) {
    _indices[_count] = a;
    _indices[_count + 1] = b;
    _indices[_count + 2] = c;
    _count += 3;
  }

  void flush(Canvas canvas) {
    if (_count > 0) {
      final vertices = Vertices.raw(
        VertexMode.triangles,
        Float32List.sublistView(_positions, 0, 2 * _vertices),
        colors: Int32List.sublistView(_colors, 0, _vertices),
        indices: Uint16List.sublistView(_indices, 0, _count),
      );
      // Les couleurs sont celles des sommets.
      canvas.drawVertices(vertices, BlendMode.dst, _paint);
      vertices.dispose();
      drawn += _count ~/ 3;
    }
    _vertices = 0;
    _count = 0;
  }
}

/// Mélange deux couleurs opaques ou non ; [part] vaut 0 pour [a], 256 pour [b].
int mixColors(int a, int b, int part) {
  if (part <= 0) return a;
  if (part >= 256) return b;
  final rest = 256 - part;
  final redBlue = ((a & 0xFF00FF) * rest + (b & 0xFF00FF) * part) ~/ 256;
  final green = ((a & 0x00FF00) * rest + (b & 0x00FF00) * part) ~/ 256;
  final alpha = (((a >> 24) & 0xFF) * rest + ((b >> 24) & 0xFF) * part) ~/ 256;
  return (alpha << 24) | (redBlue & 0xFF00FF) | (green & 0x00FF00);
}

/// [color] avec l'opacité [alpha], de 0 à 255.
int withAlpha(int color, int alpha) => (alpha << 24) | (color & 0xFFFFFF);

/// Montée douce de 0 à 1 quand [value] va de [from] à [to].
double smoothStep(double from, double to, double value) {
  final t = ((value - from) / (to - from)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}
