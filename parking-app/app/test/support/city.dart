import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:parking_app/scene3d/city_tile.dart';
import 'package:parking_app/scene3d/city_tile_store.dart';
import 'package:parking_app/services/network_client.dart';

typedef TilePoint = (double east, double south);

/// Tuile vectorielle écrite à la main, au format « Mapbox Vector Tile ».
///
/// Tout se donne en mètres depuis son coin nord-ouest : vers l'est, puis vers
/// le sud.
class TileDraft {
  TileDraft({this.meters = 1600});

  final double meters;

  static const _extent = 4096;

  final Map<String, List<_Feature>> _layers = {};

  void line(
    String layer,
    List<TilePoint> points, {
    Map<String, Object> tags = const {},
  }) => _add(layer, 2, [points], tags);

  void road(
    List<TilePoint> points, {
    String kind = 'minor',
    Map<String, Object> tags = const {},
  }) => line('transportation', points, tags: {'class': kind, ...tags});

  void name(List<TilePoint> points, Map<String, Object> tags) =>
      line('transportation_name', points, tags: {'class': 'minor', ...tags});

  /// Rectangle, percé de [hole] s'il y en a un.
  void area(
    String layer,
    TilePoint corner,
    double width,
    double depth, {
    (TilePoint corner, double width, double depth)? hole,
    Map<String, Object> tags = const {},
  }) => _add(layer, 3, [
    _box(corner, width, depth),
    if (hole != null) _box(hole.$1, hole.$2, hole.$3).reversed.toList(),
  ], tags);

  void building(
    TilePoint corner,
    double width,
    double depth, {
    double height = 18,
    (TilePoint corner, double width, double depth)? hole,
    Map<String, Object> tags = const {},
  }) => area(
    'building',
    corner,
    width,
    depth,
    hole: hole,
    tags: {'render_height': height, ...tags},
  );

  static List<TilePoint> _box(TilePoint corner, double width, double depth) {
    final (west, north) = corner;
    return [
      (west, north),
      (west + width, north),
      (west + width, north + depth),
      (west, north + depth),
    ];
  }

  void _add(
    String layer,
    int type,
    List<List<TilePoint>> parts,
    Map<String, Object> tags,
  ) => (_layers[layer] ??= []).add(_Feature(type, parts, tags));

  Uint8List encode() {
    final tile = _Message();
    for (final MapEntry(key: name, value: features) in _layers.entries) {
      final keys = <String>[];
      final values = <Object>[];
      int indexOf<T>(List<T> list, T value) {
        final index = list.indexOf(value);
        if (index >= 0) return index;
        list.add(value);
        return list.length - 1;
      }

      final layer = _Message()
        ..number(15, 2)
        ..text(1, name);
      for (final feature in features) {
        layer.message(
          2,
          _Message()
            ..number(1, 987654321012)
            ..packed(2, [
              for (final MapEntry(:key, :value) in feature.tags.entries) ...[
                indexOf(keys, key),
                indexOf(values, value),
              ],
            ])
            ..number(3, feature.type)
            ..packed(4, _commands(feature)),
        );
      }
      for (final key in keys) {
        layer.text(3, key);
      }
      for (final value in values) {
        layer.message(4, _value(value));
      }
      layer.number(5, _extent);
      tile.message(3, layer);
    }
    return tile.bytes;
  }

  static _Message _value(Object value) => switch (value) {
    final String text => _Message()..text(1, text),
    final double number => _Message()..float64(3, number),
    final int number when number < 0 => _Message()..number(6, _zigzag(number)),
    final int number => _Message()..number(5, number),
    final bool flag => _Message()..number(7, flag ? 1 : 0),
    _ => throw ArgumentError.value(value),
  };

  List<int> _commands(_Feature feature) {
    var x = 0;
    var y = 0;
    final commands = <int>[];
    void move(TilePoint point) {
      final nextX = (point.$1 / meters * _extent).round();
      final nextY = (point.$2 / meters * _extent).round();
      commands
        ..add(_zigzag(nextX - x))
        ..add(_zigzag(nextY - y));
      x = nextX;
      y = nextY;
    }

    for (final part in feature.parts) {
      commands.add(1 << 3 | 1);
      move(part.first);
      commands.add((part.length - 1) << 3 | 2);
      part.skip(1).forEach(move);
      if (feature.type == 3) commands.add(1 << 3 | 7);
    }
    return commands;
  }

  static int _zigzag(int value) => value < 0 ? -2 * value - 1 : 2 * value;
}

class _Feature {
  const _Feature(this.type, this.parts, this.tags);

  final int type;
  final List<List<TilePoint>> parts;
  final Map<String, Object> tags;
}

/// Message « protocol buffers » en cours d'écriture.
class _Message {
  final _bytes = BytesBuilder();

  Uint8List get bytes => _bytes.toBytes();

  void _varint(int value) {
    var rest = value;
    while (rest >= 0x80) {
      _bytes.addByte(rest & 0x7F | 0x80);
      rest ~/= 0x80;
    }
    _bytes.addByte(rest);
  }

  void number(int field, int value) {
    _varint(field << 3);
    _varint(value);
  }

  void float64(int field, double value) {
    _varint(field << 3 | 1);
    _bytes.add(
      (ByteData(8)..setFloat64(0, value, Endian.little)).buffer.asUint8List(),
    );
  }

  void _block(int field, List<int> bytes) {
    _varint(field << 3 | 2);
    _varint(bytes.length);
    _bytes.add(bytes);
  }

  void text(int field, String value) => _block(field, utf8.encode(value));

  void message(int field, _Message message) => _block(field, message.bytes);

  void packed(int field, List<int> values) {
    final inner = _Message();
    values.forEach(inner._varint);
    message(field, inner);
  }
}

/// Une rue tous les 100 m dans les deux sens, un immeuble dans chaque pâté de
/// maisons, un parc et un bassin : la même ville partout. [street] nomme les
/// rues est-ouest.
Uint8List gridCity({String street = 'Rue'}) {
  final draft = TileDraft();
  for (var at = 50.0; at < 1600; at += 100) {
    final kind = at % 400 == 50 ? 'primary' : 'minor';
    final rank = at ~/ 100;
    draft
      ..road([(0, at), (1600, at)], kind: kind)
      ..road([(at, 0), (at, 1600)])
      ..name([(0, at), (1600, at)], {'class': kind, 'name': '$street $rank'})
      ..name(
        [(at, 0), (at, 1600)],
        {'name': '通り $rank', 'name:latin': 'Dori $rank'},
      );
  }
  draft.name(
    [(450, 0), (450, 1600)],
    {'name': '神宮通り', 'name:latin': 'Jingu-dori'},
  );
  for (var west = 65.0; west < 1500; west += 100) {
    for (var north = 65.0; north < 1500; north += 100) {
      final isPark = west < 300 && north > 1200;
      if (isPark) {
        draft.area(
          'landcover',
          (west, north),
          70,
          70,
          tags: {'class': 'grass'},
        );
      } else {
        draft.building((west, north), 70, 70, height: 9 + (west + north) % 23);
      }
    }
  }
  draft.area('water', (900, 1565), 200, 30);
  return draft.encode();
}

/// Fournisseur de tuiles factice : la même tuile partout.
class FakeCityServer {
  FakeCityServer([Uint8List? tile]) : tile = tile ?? gridCity();

  static const _template = 'https://tuiles.example.test/{z}/{x}/{y}.pbf';

  Uint8List tile;

  /// Réponse à la place de la tuile, si ce n'est pas 200.
  int status = 200;

  final List<Uri> requests = [];

  Completer<void>? _held;

  /// Retient les réponses jusqu'à ce que le retour soit complété.
  Completer<void> hold() => _held = Completer<void>();

  Iterable<Uri> get tileRequests =>
      requests.where((uri) => uri.path.endsWith('.pbf'));

  late final http.Client client = MockClient((request) async {
    requests.add(request.url);
    if (!request.url.path.endsWith('.pbf')) {
      return http.Response(
        jsonEncode({
          'tiles': [_template],
        }),
        200,
      );
    }
    await _held?.future;
    return status == 200
        ? http.Response.bytes(tile, 200)
        : http.Response('', status);
  });

  CityTileStore store() => CityTileStore(
    client: NetworkClient(client: client, maxGetRetries: 0),
    builder: buildCityTile,
  );
}
