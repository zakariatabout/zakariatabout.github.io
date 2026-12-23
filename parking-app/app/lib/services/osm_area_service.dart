import 'dart:async';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../models/osm_area.dart';
import 'network_client.dart';
import 'osm_region.dart';
import 'ttl_cache.dart';

/// Lit dans OpenStreetMap, en une seule requête par destination, tout ce qui
/// sert à se garer : rues et leurs règles, places dessinées, emplacements
/// motos, parkings, entrées, bornes de recharge.
///
/// Deux interlocuteurs possibles, au choix du déploiement :
///  - Postpass (Geofabrik), par défaut : une base OpenStreetMap mondiale
///    interrogée en SQL. Service « au mieux », pour un usage modéré ;
///  - Overpass, si `OVERPASS_URL` est renseigné (instance contractuelle ou
///    hébergée par l'éditeur).
///
/// Une seule zone se lit à la fois, et une zone déjà lue est gardée 24 h. Si la
/// source est en panne ou tarde, une autre base OpenStreetMap prend le relais.
class OsmAreaService {
  OsmAreaService({
    http.Client? client,
    String? postpassUrl,
    String? overpassUrl,
    String? backupUrl,
    Duration? timeout,
    this.patience = const Duration(seconds: 4),
    Duration cacheTtl = const Duration(hours: 24),
    DateTime Function()? clock,
  }) : _overpass = _optional(
         overpassUrl ?? AppConfig.overpassUrl,
         configName: 'OVERPASS_URL',
       ),
       _backupUrl = (backupUrl ?? AppConfig.overpassBackupUrl).trim(),
       _postpass = parseHttpEndpoint(
         postpassUrl ?? AppConfig.postpassUrl,
         configName: 'POSTPASS_URL',
       ),
       _network = NetworkClient(
         client: client,
         timeout: timeout ?? AppConfig.overpassTimeout,
       ),
       _clock = clock ?? DateTime.now,
       _cache = TtlCache(ttl: cacheTtl, clock: clock);

  /// Rues, places dessinées : là où l'on accepte de marcher.
  static const int streetRadiusMeters = 450;

  /// Parkings et bornes : on accepte un peu plus loin.
  static const int facilityRadiusMeters = 1000;

  static const int _maxFeatures = 4000;

  static Uri? _optional(String url, {required String configName}) =>
      url.trim().isEmpty
      ? null
      : parseHttpEndpoint(url, configName: configName);

  /// Attente au bout de laquelle le secours est appelé aussi.
  final Duration patience;

  final Uri? _overpass;
  final String _backupUrl;
  final Uri _postpass;
  final NetworkClient _network;
  final DateTime Function() _clock;
  final TtlCache<String, OsmArea> _cache;
  final Map<String, Future<OsmArea>> _inFlight = {};
  Future<void> _queue = Future.value();

  /// Demandes faites à la source, l'une après l'autre : elle le demande, et le
  /// secours a pu répondre avant elle à la précédente.
  Future<void> _usualQueue = Future.value();

  /// Dernière fois que la source a manqué. Pendant [_troubleSpan], le secours
  /// est interrogé en même temps qu'elle, sans attendre.
  DateTime? _troubledAt;

  static const _troubleSpan = Duration(minutes: 10);

  /// Zone autour de [center]. Lève une [NetworkException] si le service ne
  /// répond pas correctement ; une erreur n'est jamais gardée en mémoire.
  Future<OsmArea> fetch(LatLng center) {
    if (!center.latitude.isFinite ||
        !center.longitude.isFinite ||
        center.latitude.abs() > 85 ||
        center.longitude.abs() > 180) {
      return Future.error(ArgumentError('Centre invalide'));
    }
    final key =
        '${center.latitude.toStringAsFixed(4)},'
        '${center.longitude.toStringAsFixed(4)}';
    if (_cache.get(key) case final cached?) return Future.value(cached);
    if (_inFlight[key] case final pending?) return pending;
    final future = _enqueue(() => _fetch(center)).then((area) {
      _cache.set(key, area);
      return area;
    });
    _inFlight[key] = future;
    void forget() {
      if (identical(_inFlight[key], future)) _inFlight.remove(key);
    }

    future.then((_) => forget(), onError: (Object _) => forget());
    return future;
  }

  Future<OsmArea> _enqueue(Future<OsmArea> Function() request) {
    final result = _queue.then((_) => request());
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<OsmArea> _fetch(LatLng center) async {
    final backup = _backupFor(center);
    if (backup == null) return _askUsual(center);
    final watch = Stopwatch()..start();
    final usual = _askUsual(center);
    final troubledAt = _troubledAt;
    if (troubledAt == null || _clock().difference(troubledAt) >= _troubleSpan) {
      try {
        return await usual.timeout(patience);
      } on NetworkClientClosedException {
        rethrow;
      } on Exception {
        _troubledAt = _clock();
      }
    }
    unawaited(
      usual.then(
        // De nouveau prompte : le secours n'a plus à être dérangé.
        (_) => watch.elapsed < patience ? _troubledAt = null : null,
        onError: (Object _) => _troubledAt = _clock(),
      ),
    );
    // Lente, elle répondra peut-être encore : la première l'emporte.
    return _firstOf([usual, _askBackup(backup, center)]);
  }

  Future<OsmArea> _askUsual(LatLng center) {
    final overpass = _overpass;
    final answer = _usualQueue.then(
      (_) => overpass == null
          ? _ask(_postpass, center, isPostpass: true)
          : _ask(overpass, center),
    );
    _usualQueue = answer.then<void>((_) {}, onError: (Object _) {});
    return answer;
  }

  /// Serveur de secours pour [center] ; null s'il n'y en a pas.
  Uri? _backupFor(LatLng center) {
    if (_backupUrl.isEmpty) return null;
    var url = _backupUrl;
    if (url.contains('{region}')) {
      final region = OsmRegion.of(center);
      if (region == null) return null;
      url = url.replaceAll('{region}', region.path);
    }
    return parseHttpEndpoint(url, configName: 'OVERPASS_BACKUP_URL');
  }

  Future<OsmArea> _askBackup(Uri endpoint, LatLng center) async {
    final area = await _ask(endpoint, center);
    // Il ne connaît qu'un continent : hors de ses limites, il répond « rien ».
    if (area.features.isEmpty) {
      throw NetworkPayloadException(
        'Lieu absent du serveur de secours',
        uri: endpoint,
      );
    }
    return area;
  }

  /// Première réponse valable ; si toutes échouent, l'erreur de la première.
  static Future<OsmArea> _firstOf(List<Future<OsmArea>> attempts) {
    final answer = Completer<OsmArea>();
    var left = attempts.length;
    for (final attempt in attempts) {
      attempt.then(
        (area) {
          if (!answer.isCompleted) answer.complete(area);
        },
        onError: (Object _) {
          if (--left == 0 && !answer.isCompleted) {
            answer.complete(attempts.first);
          }
        },
      );
    }
    return answer.future;
  }

  Future<OsmArea> _ask(
    Uri endpoint,
    LatLng center, {
    bool isPostpass = false,
  }) async {
    final response = await _network.post(
      endpoint,
      headers: kIdentity,
      body: {
        'data': isPostpass ? postpassQuery(center) : overpassQuery(center),
      },
    );
    _network.requireSuccess(
      response,
      endpoint,
      acceptedStatusCodes: const {200},
    );
    final data = _network.decodeObject(response, endpoint);
    try {
      return OsmArea(
        center: center,
        features: List.unmodifiable(
          isPostpass ? parsePostpass(data) : parseOverpass(data),
        ),
      );
    } on NetworkException {
      rethrow;
    } catch (error) {
      throw NetworkPayloadException(
        'Réponse OpenStreetMap invalide',
        uri: endpoint,
        cause: error,
      );
    }
  }

  /// Le centre est arrondi à 4 décimales (~11 m) : le rayon se compte en
  /// centaines de mètres, la précision du GPS n'apporte rien au fournisseur.
  static LatLng _rounded(LatLng center) => LatLng(
    double.parse(center.latitude.toStringAsFixed(4)),
    double.parse(center.longitude.toStringAsFixed(4)),
  );

  static String _envelope(LatLng center, int radiusMeters) {
    final latitudeSpan = radiusMeters / 111320;
    final longitudeSpan =
        latitudeSpan / math.cos(center.latitude * math.pi / 180);
    return 'ST_MakeEnvelope('
        '${(center.longitude - longitudeSpan).toStringAsFixed(4)},'
        '${(center.latitude - latitudeSpan).toStringAsFixed(4)},'
        '${(center.longitude + longitudeSpan).toStringAsFixed(4)},'
        '${(center.latitude + latitudeSpan).toStringAsFixed(4)},4326)';
  }

  static String _sqlList(Iterable<String> values) =>
      values.map((value) => "'$value'").join(',');

  /// Requête SQL pour Postpass. Seules des constantes et des coordonnées
  /// arrondies y entrent, jamais un texte saisi.
  static String postpassQuery(LatLng center) {
    final point = _rounded(center);
    final near = _envelope(point, streetRadiusMeters);
    final wide = _envelope(point, facilityRadiusMeters);
    final streets = _sqlList(OsmArea.streetTypes);
    final curbside = _sqlList(OsmArea.curbsideParkingTypes);
    // Les étiquettes d'une rue sont réduites à celles qui servent (nom,
    // sens, accès, stationnement) : deux fois moins de données à transférer.
    return '''
SELECT osm_type, osm_id,
  (SELECT jsonb_object_agg(key, value) FROM jsonb_each(tags)
   WHERE key ~ '^(parking|highway\$|name\$|name:(fr|en|[a-z]+[-_](Latn|rm))|int_name\$|oneway\$|junction\$|access\$|(motor_)?vehicle\$|motorcar\$|bridge\$|tunnel\$)') AS tags, geom
FROM postpass_line
WHERE geom && $near AND (tags->>'highway') IN ($streets)
UNION ALL
SELECT osm_type, osm_id, tags, geom FROM postpass_pointpolygon
WHERE geom && $wide AND ((tags->>'amenity') IN ('parking_entrance','charging_station')
  OR ((tags->>'amenity') = 'parking'
    AND coalesce(tags->>'parking', '') NOT IN ($curbside)))
UNION ALL
SELECT osm_type, osm_id, tags, geom FROM postpass_pointlinepolygon
WHERE geom && $near AND ((tags->>'amenity') IN ('parking_space','motorcycle_parking')
  OR ((tags->>'amenity') = 'parking' AND (tags->>'parking') IN ($curbside)))
LIMIT $_maxFeatures''';
  }

  /// La même demande en Overpass QL.
  static String overpassQuery(LatLng center) {
    final point = _rounded(center);
    String around(int radius) =>
        'around:$radius,${point.latitude.toStringAsFixed(4)},'
        '${point.longitude.toStringAsFixed(4)}';
    return '''
[out:json][timeout:15][maxsize:67108864];
(
  way(${around(streetRadiusMeters)})["highway"~"^(${OsmArea.streetTypes.join('|')})\$"]["area"!="yes"];
  nwr(${around(streetRadiusMeters)})["amenity"~"^(parking_space|motorcycle_parking)\$"];
  nwr(${around(facilityRadiusMeters)})["amenity"~"^(parking|parking_entrance|charging_station)\$"];
);
out geom tags;
''';
  }

  static const _types = {'N': 'node', 'W': 'way', 'R': 'relation'};

  /// Lit la réponse GeoJSON de Postpass. Un objet malformé est ignoré.
  static List<OsmFeature> parsePostpass(Map<String, dynamic> data) {
    final raw = data['features'];
    if (raw is! List) throw const FormatException('features absent');
    final features = <String, OsmFeature>{};
    for (final item in raw) {
      if (item is! Map) continue;
      final properties = item['properties'];
      final geometry = item['geometry'];
      if (properties is! Map || geometry is! Map) continue;
      final type = _types[properties['osm_type']];
      final id = properties['osm_id'];
      final tags = _tags(properties['tags']);
      final lines = _geoJsonLines(geometry);
      if (type == null || id is! num || tags.isEmpty || lines.isEmpty) continue;
      final kind = '${geometry['type']}';
      final feature = OsmFeature(
        type: type,
        id: id.toInt(),
        tags: tags,
        lines: lines,
        isArea: kind.endsWith('Polygon'),
      );
      features.putIfAbsent(feature.ref, () => feature);
    }
    return features.values.toList();
  }

  /// Lit la réponse JSON d'Overpass (`out geom tags`).
  static List<OsmFeature> parseOverpass(Map<String, dynamic> data) {
    // Overpass répond 200 même quand la requête a échoué en cours de route :
    // il le signale dans `remark`, avec une liste vide ou tronquée qu'il ne
    // faut pas prendre pour « il n'y a rien ».
    final remark = data['remark'];
    if (remark is String && remark.toLowerCase().contains('error')) {
      throw FormatException('Requête interrompue côté serveur', remark);
    }
    final raw = data['elements'];
    if (raw is! List) throw const FormatException('elements absent');
    final features = <String, OsmFeature>{};
    for (final item in raw) {
      if (item is! Map) continue;
      final type = item['type'];
      final id = item['id'];
      final tags = _tags(item['tags']);
      if (type is! String || id is! num || tags.isEmpty) continue;
      final lines = <List<LatLng>>[];
      if (item['geometry'] case final List<Object?> geometry) {
        lines.add([for (final point in geometry) ?_latLon(point)]);
      } else if (item['members'] case final List<Object?> members) {
        for (final member in members) {
          if (member is! Map || member['role'] == 'inner') continue;
          if (member['geometry'] case final List<Object?> geometry) {
            lines.add([for (final point in geometry) ?_latLon(point)]);
          }
        }
      } else if (_latLon(item) ?? _latLon(item['center']) case final point?) {
        lines.add([point]);
      }
      lines.removeWhere((line) => line.isEmpty);
      if (lines.isEmpty) continue;
      final first = lines.first;
      final feature = OsmFeature(
        type: type,
        id: id.toInt(),
        tags: tags,
        lines: lines,
        isArea:
            tags['amenity'] != null &&
            first.length > 3 &&
            (type == 'relation' || first.first == first.last),
      );
      features.putIfAbsent(feature.ref, () => feature);
    }
    return features.values.toList();
  }

  static Map<String, String> _tags(Object? raw) => raw is! Map
      ? const {}
      : {
          for (final entry in raw.entries)
            if (entry.value case final value
                when value is String || value is num)
              '${entry.key}': '$value',
        };

  static LatLng? _latLon(Object? raw) {
    if (raw is! Map) return null;
    return _point(raw['lat'], raw['lon']);
  }

  static LatLng? _point(Object? latitude, Object? longitude) {
    if (latitude is! num || longitude is! num) return null;
    if (latitude.abs() > 90 || longitude.abs() > 180) return null;
    return LatLng(latitude.toDouble(), longitude.toDouble());
  }

  static List<List<LatLng>> _geoJsonLines(Map<Object?, Object?> geometry) {
    final coordinates = geometry['coordinates'];
    if (coordinates is! List) return const [];
    LatLng? position(Object? raw) =>
        raw is List && raw.length >= 2 ? _point(raw[1], raw[0]) : null;
    List<LatLng> line(Object? raw) =>
        raw is List ? [for (final point in raw) ?position(point)] : const [];
    final lines = switch (geometry['type']) {
      'Point' => [
        [?position(coordinates)],
      ],
      'LineString' => [line(coordinates)],
      'MultiLineString' => [for (final part in coordinates) line(part)],
      // Seul le contour extérieur compte : un trou ne change pas la position.
      'Polygon' => [if (coordinates.isNotEmpty) line(coordinates.first)],
      'MultiPolygon' => [
        for (final polygon in coordinates)
          if (polygon is List && polygon.isNotEmpty) line(polygon.first),
      ],
      _ => const <List<LatLng>>[],
    };
    return [
      for (final part in lines)
        if (part.isNotEmpty) part,
    ];
  }

  void close() => _network.close();

  void dispose() => close();
}
