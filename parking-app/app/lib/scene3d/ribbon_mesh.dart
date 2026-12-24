import 'dart:math' as math;
import 'dart:typed_data';

/// Cercle qui contient un objet : il suffit à l'écarter quand il est hors
/// champ.
class Bounds {
  const Bounds(this.x, this.y, this.radius);

  factory Bounds.of(Float32List xy) {
    var west = double.infinity;
    var east = double.negativeInfinity;
    var south = double.infinity;
    var north = double.negativeInfinity;
    for (var index = 0; index < xy.length; index += 2) {
      final x = xy[index];
      final y = xy[index + 1];
      if (x < west) west = x;
      if (x > east) east = x;
      if (y < south) south = y;
      if (y > north) north = y;
    }
    final width = east - west;
    final height = north - south;
    return Bounds(
      (west + east) / 2,
      (south + north) / 2,
      math.sqrt(width * width + height * height) / 2,
    );
  }

  /// Cercle qui réunit [parts].
  factory Bounds.around(List<Bounds> parts) {
    final corners = Float32List(4 * parts.length);
    for (final (index, Bounds(:x, :y, :radius)) in parts.indexed) {
      corners[4 * index] = x - radius;
      corners[4 * index + 1] = y - radius;
      corners[4 * index + 2] = x + radius;
      corners[4 * index + 3] = y + radius;
    }
    return Bounds.of(corners);
  }

  final double x;
  final double y;
  final double radius;
}

/// Ruban posé au sol : chaque sommet est un point de l'axe et un écart, à
/// multiplier par la demi-largeur voulue. Le même ruban sert donc au bord et à
/// la chaussée, et peut garder une largeur visible au loin.
class RibbonMesh {
  RibbonMesh._(this.axis, this.offsets, this.indices)
    : bounds = Bounds.of(axis);

  /// Null si la ligne n'a pas de longueur.
  static RibbonMesh? along(Float32List line) =>
      (_RibbonBuilder()..add(line)).build();

  /// Tirets de [dash] mètres, séparés de [gap] mètres.
  static RibbonMesh? dashed(Float32List line, double dash, double gap) {
    final builder = _RibbonBuilder();
    var piece = <double>[];
    var drawing = true;
    var left = dash;
    void close() {
      if (piece.length >= 4) builder.add(Float32List.fromList(piece));
      piece = <double>[];
    }

    piece.addAll([line[0], line[1]]);
    for (var index = 2; index < line.length; index += 2) {
      var x = line[index - 2];
      var y = line[index - 1];
      var rest = _length(line[index] - x, line[index + 1] - y);
      while (rest > 1e-3) {
        final step = math.min(rest, left);
        x += (line[index] - x) * step / rest;
        y += (line[index + 1] - y) * step / rest;
        rest -= step;
        left -= step;
        if (drawing) piece.addAll([x, y]);
        if (left > 1e-6) continue;
        close();
        drawing = !drawing;
        left = drawing ? dash : gap;
        if (drawing) piece.addAll([x, y]);
      }
    }
    close();
    return builder.build();
  }

  final Float32List axis;
  final Float32List offsets;
  final Uint16List indices;
  final Bounds bounds;

  /// Vrai si l'axe passe à moins de [within] mètres de ([x], [y]), dans la
  /// direction ([dx], [dy]) ou l'inverse. Une rue qui le croise n'en est pas.
  bool runsBy(double x, double y, double dx, double dy, double within) {
    final reach = bounds.radius + within;
    final fromX = x - bounds.x;
    final fromY = y - bounds.y;
    if (fromX * fromX + fromY * fromY > reach * reach) return false;
    final heading = _length(dx, dy);
    if (heading == 0) return false;
    for (var index = 2; index < axis.length; index += 2) {
      final startX = axis[index - 2];
      final startY = axis[index - 1];
      final alongX = axis[index] - startX;
      final alongY = axis[index + 1] - startY;
      final length = _length(alongX, alongY);
      // Chaque point de l'axe porte deux sommets, un par bord.
      if (length < 0.1) continue;
      final cosine = (alongX * dx + alongY * dy) / (length * heading);
      if (cosine.abs() < 0.85) continue;
      final part =
          (((x - startX) * alongX + (y - startY) * alongY) / (length * length))
              .clamp(0.0, 1.0);
      if (_length(x - startX - part * alongX, y - startY - part * alongY) <=
          within) {
        return true;
      }
    }
    return false;
  }
}

double _length(double dx, double dy) => math.sqrt(dx * dx + dy * dy);

class _RibbonBuilder {
  final _axis = <double>[];
  final _offsets = <double>[];
  final _indices = <int>[];

  /// Un ruban trop long traverserait le plan de la caméra.
  static const _longest = 50.0;

  RibbonMesh? build() => _indices.isEmpty
      ? null
      : RibbonMesh._(
          Float32List.fromList(_axis),
          Float32List.fromList(_offsets),
          Uint16List.fromList(_indices),
        );

  int _vertex(double x, double y, double dx, double dy) {
    _axis
      ..add(x)
      ..add(y);
    _offsets
      ..add(dx)
      ..add(dy);
    return _axis.length ~/ 2 - 1;
  }

  void add(Float32List line) {
    final points = _dense(line);
    final count = points.length ~/ 2;
    // 16 bits par indice : une ligne aussi longue n'existe pas dans une tuile.
    if (count < 2 || _axis.length ~/ 2 + 6 * count > 60000) return;
    var left = -1;
    var right = -1;
    for (var index = 0; index < count; index++) {
      final x = points[2 * index];
      final y = points[2 * index + 1];
      final before = index == 0 ? null : _direction(points, index - 1);
      final after = index == count - 1 ? null : _direction(points, index);
      final (inX, inY) = before ?? after!;
      final (outX, outY) = after ?? before!;
      if (index == 0 || index == count - 1) _disc(x, y);
      // Demi-angle du virage : au-delà, le coin partirait en pointe.
      final cosine = math.sqrt(math.max(0, (1 + inX * outX + inY * outY) / 2));
      if (cosine < 0.75) {
        final endLeft = _vertex(x, y, -inY, inX);
        final endRight = _vertex(x, y, inY, -inX);
        _quad(left, right, endLeft, endRight);
        _disc(x, y);
        left = _vertex(x, y, -outY, outX);
        right = _vertex(x, y, outY, -outX);
        continue;
      }
      final miterX = -(inY + outY) / 2 / (cosine * cosine);
      final miterY = (inX + outX) / 2 / (cosine * cosine);
      final nextLeft = _vertex(x, y, miterX, miterY);
      final nextRight = _vertex(x, y, -miterX, -miterY);
      if (index > 0) _quad(left, right, nextLeft, nextRight);
      left = nextLeft;
      right = nextRight;
    }
  }

  void _quad(int left, int right, int nextLeft, int nextRight) {
    if (left < 0) return;
    _indices.addAll([left, right, nextLeft, nextLeft, right, nextRight]);
  }

  /// Bout rond : deux voies qui se rejoignent se fondent l'une dans l'autre.
  void _disc(double x, double y) {
    const sides = 8;
    final center = _vertex(x, y, 0, 0);
    for (var side = 0; side < sides; side++) {
      final angle = side * 2 * math.pi / sides;
      _vertex(x, y, math.cos(angle), math.sin(angle));
      _indices.addAll([
        center,
        center + 1 + side,
        center + 1 + (side + 1) % sides,
      ]);
    }
  }

  static (double, double) _direction(List<double> points, int index) {
    final dx = points[2 * index + 2] - points[2 * index];
    final dy = points[2 * index + 3] - points[2 * index + 1];
    final length = _length(dx, dy);
    return (dx / length, dy / length);
  }

  static List<double> _dense(Float32List line) {
    final points = <double>[line[0], line[1]];
    for (var index = 2; index < line.length; index += 2) {
      final x0 = points[points.length - 2];
      final y0 = points.last;
      final dx = line[index] - x0;
      final dy = line[index + 1] - y0;
      final length = _length(dx, dy);
      if (length < 0.2) continue;
      final pieces = (length / _longest).ceil();
      for (var piece = 1; piece <= pieces; piece++) {
        points
          ..add(x0 + dx * piece / pieces)
          ..add(y0 + dy * piece / pieces);
      }
    }
    return points;
  }
}
