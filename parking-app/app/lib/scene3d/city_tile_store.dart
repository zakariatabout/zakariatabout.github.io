import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../map/tilejson.dart';
import '../services/network_client.dart';
import 'city_tile.dart';
import 'local_frame.dart';

typedef CityTileBuilder = Future<CityTile> Function(CityTileSource source);

/// Tuiles de la ville, téléchargées à la demande et gardées en mémoire.
///
/// Rien n'échoue bruyamment : sans réseau, la scène montre l'itinéraire et le
/// véhicule sur un sol nu, et ce qui a manqué est redemandé plus tard.
class CityTileStore extends ChangeNotifier {
  CityTileStore({NetworkClient? client, CityTileBuilder? builder})
    : _client =
          client ??
          NetworkClient(timeout: const Duration(seconds: 12), maxGetRetries: 1),
      _builder = builder ?? _inBackground;

  /// Zoom le plus fin des tuiles : le seul qui porte tous les immeubles.
  static const zoom = 14;

  static const _most = 18;
  static const _retryAfter = Duration(seconds: 15);
  static const _together = 3;

  final NetworkClient _client;
  final CityTileBuilder _builder;

  LocalFrame? _frame;
  Future<String?>? _template;

  /// Tuiles prêtes, de la plus anciennement demandée à la plus récente.
  final Map<(int, int), CityTile> _ready = {};

  /// Tuiles de la dernière demande, la première d'abord.
  Set<(int, int)> _wanted = const {};
  final Set<(int, int)> _running = {};
  List<(int, int)> _queue = const [];

  /// Tuiles qui ont manqué, la plus ancienne d'abord.
  final Set<(int, int)> _missed = {};
  Timer? _retry;
  bool _disposed = false;

  Iterable<CityTile> get tiles => _ready.values;

  final Map<String, String> _readableNames = {};

  /// Version lisible d'un nom de rue vu sur la carte dans l'écriture du pays :
  /// « 神宮通り » → « Jingu-dori Street ». Null si elle n'en donne pas.
  String? readableNameOf(String written) => _readableNames[written];

  /// Vrai si la tuile qui contient [place] est prête.
  bool has(LatLng place) {
    final frame = _frame;
    return frame != null && _around(frame, place, 0).every(_ready.containsKey);
  }

  /// Vrai quand plus rien de ce qui a été demandé ne manque.
  bool get isComplete => _queue.isEmpty && _running.isEmpty;

  /// Un navigateur n'a qu'un seul fil : la tuile s'y construit par petits bouts,
  /// entre deux images.
  static Future<CityTile> _inBackground(CityTileSource source) => kIsWeb
      ? buildCityTile(source, rest: () => Future<void>.delayed(Duration.zero))
      : compute(buildCityTile, source, debugLabel: 'tuile 3D');

  /// Demande les tuiles autour de chacun de [places], la première d'abord.
  void request(
    LocalFrame frame,
    Iterable<({LatLng place, double radius})> places,
  ) {
    if (_frame != frame) {
      _frame = frame;
      _ready.clear();
      _missed.clear();
      _readableNames.clear();
    }
    _wanted = {
      for (final (:place, :radius) in places) ..._around(frame, place, radius),
    };
    for (final key in _wanted) {
      // Une tuile encore utile repasse en dernier : elle partira la dernière.
      if (_ready.remove(key) case final tile?) _ready[key] = tile;
    }
    _fetchMissing();
  }

  void _fetchMissing() {
    _queue = [
      for (final key in _wanted)
        if (!_ready.containsKey(key) &&
            !_running.contains(key) &&
            !_missed.contains(key))
          key,
    ];
    _pump();
  }

  /// Plus personne ne regarde la ville : rien d'autre ne part.
  void rest() {
    _wanted = const {};
    _queue = const [];
  }

  /// Une vue immobile ne demande plus rien : ce qui a manqué revient seul.
  void _miss((int, int) key) {
    _missed.add(key);
    _retry ??= Timer(_retryAfter, _sendScout);
  }

  /// Une seule tuile repart, pour ne pas accabler un serveur en panne ; les
  /// autres la suivent si elle arrive.
  void _sendScout() {
    _retry = null;
    _missed.retainAll(_wanted);
    final scout = _missed.firstOrNull;
    if (scout == null) return;
    _missed.remove(scout);
    _running.add(scout);
    unawaited(_load(scout, isScout: true));
  }

  Iterable<(int, int)> _around(LocalFrame frame, LatLng place, double radius) {
    final side = frame.tileMeters(zoom);
    final (west, north) = frame.tileCorner(zoom, 0, 0);
    final column = (frame.x(place.longitude) - west) / side;
    final row = (north - frame.y(place.latitude)) / side;
    final reach = radius / side;
    final last = (1 << zoom) - 1;
    return [
      for (var y = (row - reach).floor(); y <= (row + reach).floor(); y++)
        for (
          var x = (column - reach).floor();
          x <= (column + reach).floor();
          x++
        )
          if (y >= 0 && y <= last) (x & last, y),
    ];
  }

  void _pump() {
    while (!_disposed && _running.length < _together && _queue.isNotEmpty) {
      final key = _queue.removeAt(0);
      _running.add(key);
      unawaited(_load(key));
    }
  }

  Future<void> _load((int, int) key, {bool isScout = false}) async {
    final frame = _frame!;
    CityTile? tile;
    try {
      final template = await (_template ??= _findTemplate());
      if (template == null) {
        _template = null;
      } else {
        final (column, row) = key;
        final uri = Uri.parse(
          template
              .replaceAll('{z}', '$zoom')
              .replaceAll('{x}', '$column')
              .replaceAll('{y}', '$row'),
        );
        final response = await _client.get(uri, headers: _headers);
        if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
          final (west, north) = frame.tileCorner(zoom, column, row);
          tile = await _builder(
            CityTileSource(
              bytes: response.bodyBytes,
              west: west,
              north: north,
              meters: frame.tileMeters(zoom),
            ),
          );
        } else if (response.statusCode == 404) {
          tile = CityTile.empty; // Pleine mer.
        }
      }
    } catch (_) {
      // Hors ligne, délai dépassé ou tuile illisible : on réessaiera.
    }
    _running.remove(key);
    if (_disposed) return;
    if (identical(frame, _frame)) {
      if (tile == null) {
        _miss(key);
      } else {
        _ready[key] = tile;
        for (final name in tile.names) {
          if (name.written case final written?) {
            _readableNames[written] = name.text;
          }
        }
        while (_ready.length > _most) {
          _ready.remove(_ready.keys.first);
        }
        notifyListeners();
        if (isScout) {
          _missed.clear();
          _fetchMissing();
        }
      }
    }
    _pump();
  }

  Future<String?> _findTemplate() async {
    const fixed = AppConfig.vectorTileUrlTemplate;
    if (fixed.isNotEmpty) return fixed;
    final uri = Uri.tryParse(AppConfig.vectorTileJsonUrl);
    if (uri == null || uri.scheme != 'https') return null;
    final response = await _client.get(uri, headers: _headers);
    if (response.statusCode != 200) return null;
    return parseTileJsonTemplate(response.body);
  }

  /// Un navigateur s'annonce lui-même et refuse qu'on change ce nom.
  static const Map<String, String>? _headers = kIsWeb
      ? null
      : {
          'User-Agent':
              'ParkRadar/${AppConfig.appVersion} '
              '(fr.zakariatabout.parkingApp)',
        };

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    if (_client.ownsClient) _client.close();
    super.dispose();
  }
}
