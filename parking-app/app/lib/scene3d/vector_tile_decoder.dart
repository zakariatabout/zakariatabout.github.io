import 'dart:convert';
import 'dart:typed_data';

enum TileGeometry { point, line, polygon }

/// Objet d'une tuile vectorielle : ses étiquettes et ses tracés, en unités de
/// tuile (x vers l'est, y vers le sud).
class TileFeature {
  const TileFeature(this.geometry, this.tags, this.parts);

  final TileGeometry geometry;
  final Map<String, Object> tags;

  /// Lignes ou anneaux : x et y alternés. Un anneau n'est pas refermé.
  final List<Int32List> parts;

  double number(String key, [double fallback = 0]) => switch (tags[key]) {
    final num value => value.toDouble(),
    _ => fallback,
  };

  String? text(String key) => switch (tags[key]) {
    final String value => value,
    _ => null,
  };
}

class TileLayer {
  const TileLayer(this.name, this.extent, this.features);

  final String name;

  /// Côté de la tuile, en unités de tuile.
  final int extent;

  /// Objets de la couche, lus au fur et à mesure qu'on les parcourt.
  final Iterable<TileFeature> features;
}

/// Lit les couches [wanted] d'une tuile « Mapbox Vector Tile » 2.1.
///
/// Les autres sont sautées sans être lues : dans un centre-ville, les
/// commerces à eux seuls pèsent plus que les rues et les immeubles.
Map<String, TileLayer> decodeVectorTile(
  Uint8List bytes, {
  required Set<String> wanted,
}) {
  final layers = <String, TileLayer>{};
  final reader = _Reader(bytes, 0, bytes.length);
  while (reader.hasMore) {
    final key = reader.varint();
    if (key >> 3 == 3 && key & 7 == 2) {
      final layer = _layer(reader.message(), wanted);
      if (layer != null) layers[layer.name] = layer;
    } else {
      reader.skip(key & 7);
    }
  }
  return layers;
}

TileLayer? _layer(_Reader reader, Set<String> wanted) {
  var name = '';
  var extent = 4096;
  final keys = <String>[];
  final values = <Object>[];
  final features = <_Reader>[];
  while (reader.hasMore) {
    final key = reader.varint();
    switch (key >> 3) {
      case 1:
        name = reader.text();
        if (!wanted.contains(name)) return null;
      case 2:
        features.add(reader.message());
      case 3:
        keys.add(reader.text());
      case 4:
        values.add(_value(reader.message()));
      case 5:
        extent = reader.varint();
      default:
        reader.skip(key & 7);
    }
  }
  if (!wanted.contains(name)) return null;
  return TileLayer(
    name,
    extent,
    features
        .map((feature) => _feature(feature.fromStart(), keys, values))
        .nonNulls,
  );
}

Object _value(_Reader reader) {
  Object value = '';
  while (reader.hasMore) {
    final key = reader.varint();
    switch (key >> 3) {
      case 1:
        value = reader.text();
      case 2:
        value = reader.float32();
      case 3:
        value = reader.float64();
      case 4 || 5:
        value = reader.varint();
      case 6:
        value = _zigzag(reader.varint());
      case 7:
        value = reader.varint() != 0;
      default:
        reader.skip(key & 7);
    }
  }
  return value;
}

TileFeature? _feature(_Reader reader, List<String> keys, List<Object> values) {
  var type = 0;
  final tags = <String, Object>{};
  var parts = const <Int32List>[];
  while (reader.hasMore) {
    final key = reader.varint();
    switch (key >> 3) {
      case 2:
        final packed = reader.message();
        while (packed.hasMore) {
          final name = packed.varint();
          final value = packed.varint();
          if (name < keys.length && value < values.length) {
            tags[keys[name]] = values[value];
          }
        }
      case 3:
        type = reader.varint();
      case 4:
        parts = _parts(reader.message());
      default:
        reader.skip(key & 7);
    }
  }
  if (type < 1 || type > 3 || parts.isEmpty) return null;
  return TileFeature(TileGeometry.values[type - 1], tags, parts);
}

List<Int32List> _parts(_Reader reader) {
  final parts = <Int32List>[];
  var current = <int>[];
  var x = 0;
  var y = 0;
  void close() {
    if (current.isNotEmpty) parts.add(Int32List.fromList(current));
    current = <int>[];
  }

  while (reader.hasMore) {
    final command = reader.varint();
    final action = command & 7;
    if (action == 7) continue; // Fermeture : implicite.
    for (var left = command >> 3; left > 0 && reader.hasMore; left--) {
      x += _zigzag(reader.varint());
      y += _zigzag(reader.varint());
      if (action == 1) close();
      current
        ..add(x)
        ..add(y);
    }
  }
  close();
  return parts;
}

int _zigzag(int value) => value.isOdd ? -((value + 1) >> 1) : value >> 1;

/// Lecture d'un message « protocol buffers ».
class _Reader {
  _Reader(this._bytes, this._position, this._end);

  final Uint8List _bytes;
  int _position;
  final int _end;

  bool get hasMore => _position < _end;

  /// Même message, à relire depuis là où l'on en est.
  _Reader fromStart() => _Reader(_bytes, _position, _end);

  /// Entier de 32 bits au plus : les identifiants, plus longs, ne servent pas.
  int varint() {
    var result = 0;
    for (var shift = 0; ; shift += 7) {
      final byte = _bytes[_position++];
      if (shift < 28) {
        result |= (byte & 0x7F) << shift;
      } else if (shift == 28) {
        // Une addition : un décalage donnerait un nombre négatif sur le web.
        result += (byte & 0x0F) * 0x10000000;
      }
      if (byte < 0x80) return result;
    }
  }

  _Reader message() {
    final length = varint();
    final start = _position;
    _position += length;
    return _Reader(_bytes, start, _position);
  }

  String text() {
    final length = varint();
    final start = _position;
    _position += length;
    return utf8.decode(
      Uint8List.sublistView(_bytes, start, _position),
      allowMalformed: true,
    );
  }

  double float32() {
    final value = ByteData.sublistView(
      _bytes,
      _position,
      _position + 4,
    ).getFloat32(0, Endian.little);
    _position += 4;
    return value;
  }

  double float64() {
    final value = ByteData.sublistView(
      _bytes,
      _position,
      _position + 8,
    ).getFloat64(0, Endian.little);
    _position += 8;
    return value;
  }

  void skip(int wireType) {
    switch (wireType) {
      case 0:
        varint();
      case 1:
        _position += 8;
      case 2:
        final length = varint();
        _position += length;
      case 5:
        _position += 4;
      default:
        throw FormatException('Tuile illisible (type $wireType)');
    }
  }
}
