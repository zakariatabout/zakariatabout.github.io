import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../l10n/l10n.dart';
import '../models/parking_spot.dart';
import 'network_client.dart';
import 'street_names.dart';
import 'text_fold.dart';
import 'ttl_cache.dart';

/// Récupère le référentiel officiel des emplacements de stationnement en
/// voirie à Paris (Opendatasoft Explore API v2.1).
///
/// Le parseur tolère les variantes de noms de champs et de géométries.
/// [fetchSpots] conserve un comportement historique tolérant ;
/// l'orchestration de production utilise [fetchSpotsOrThrow] afin qu'une panne
/// de cet inventaire de régimes bloque les recommandations (fail-closed).
class ParisParkingService {
  ParisParkingService({
    http.Client? client,
    String? baseUrl,
    Duration? timeout,
    Duration cacheTtl = const Duration(hours: 6),
    DateTime Function()? clock,
  }) : _baseUri = parseHttpEndpoint(
         baseUrl ?? AppConfig.parisDataBaseUrl,
         configName: 'PARIS_DATA_BASE_URL',
       ),
       _network = NetworkClient(
         client: client,
         timeout: timeout ?? AppConfig.networkTimeout,
       ),
       _cache = TtlCache(ttl: cacheTtl, clock: clock);

  final Uri _baseUri;
  final NetworkClient _network;

  /// Cache de réponses complètes : re-sélectionner la même destination ne
  /// re-télécharge pas l'inventaire. La clé quantifie le centre à ~11 m pour
  /// absorber le bruit de géocodage sans servir une zone différente.
  final TtlCache<String, List<ParkingSpot>> _cache;

  static String _cacheKey(LatLng center, int radiusMeters, int? maxRecords) =>
      '${center.latitude.toStringAsFixed(4)},'
      '${center.longitude.toStringAsFixed(4)},$radiusMeters,$maxRecords';

  static const _dataset = 'stationnement-voie-publique-emplacements';

  /// Boîte englobante approximative de Paris intra-muros.
  static bool isInParis(LatLng p) =>
      p.latitude >= 48.80 &&
      p.latitude <= 48.91 &&
      p.longitude >= 2.22 &&
      p.longitude <= 2.47;

  Future<List<ParkingSpot>> fetchSpots(
    LatLng center, {
    int radiusMeters = 400,
    int limit = 100,
    int? maxRecords,
  }) async {
    if (!isInParis(center)) return const [];
    try {
      return await fetchSpotsOrThrow(
        center,
        radiusMeters: radiusMeters,
        limit: limit,
        maxRecords: maxRecords,
      );
    } catch (_) {
      return const [];
    }
  }

  /// Même requête que [fetchSpots], avec pagination complète et erreurs
  /// réseau typées. [limit] représente la taille d'une page (100 maximum),
  /// et non plus un plafond silencieux sur le nombre total de résultats.
  Future<List<ParkingSpot>> fetchSpotsOrThrow(
    LatLng center, {
    int radiusMeters = 400,
    int limit = 100,
    int? maxRecords,
  }) async {
    if (!isInParis(center)) return const [];
    if (radiusMeters <= 0 ||
        limit <= 0 ||
        (maxRecords != null && maxRecords <= 0)) {
      throw ArgumentError(
        'radiusMeters, limit et maxRecords doivent être positifs',
      );
    }

    final cacheKey = _cacheKey(center, radiusMeters, maxRecords);
    if (_cache.get(cacheKey) case final cached?) return cached;

    // Centre arrondi à ~11 m : le rayon fait 400 m, la précision du GPS
    // n'apporte rien au fournisseur.
    final point =
        "geom'POINT(${center.longitude.toStringAsFixed(4)} "
        "${center.latitude.toStringAsFixed(4)})'";
    // L'orthographe des rues part en même temps que l'inventaire.
    final officialNames = _officialStreetNames(point, radiusMeters);
    final where = 'within_distance(geo_shape, $point, ${radiusMeters}m)';
    final records =
        (maxRecords == null ? await _exportRecords(where) : null) ??
        await _fetchRecords(
          where,
          pageSize: limit.clamp(1, 100),
          maxRecords: maxRecords,
        );
    final names = await officialNames;
    final spots = <ParkingSpot>[];
    try {
      for (final raw in records) {
        if (raw is! Map) continue;
        final record = raw.cast<String, dynamic>();
        final geometry = _extractGeometry(record['geo_shape']);
        if (geometry.isEmpty) continue;
        final label = _extractLabel(record);
        final streetName = _extractStreetName(record);
        final capacity = _extractCapacity(record);
        final capacitySource = _extractCapacitySource(record);
        final sourceId = _extractSourceId(record);
        final sourceUpdate = _extractSourceUpdate(record);
        for (final line in geometry) {
          if (line.length < 2) continue;
          spots.add(
            ParkingSpot(
              regime: _classify(label, record),
              points: line,
              rawLabel: label,
              streetName: streetName == null
                  ? null
                  : names[_streetKey(streetName)] ?? streetName,
              capacity: capacity,
              capacitySource: capacitySource,
              sourceId: sourceId,
              sourceUpdatedAt: sourceUpdate.date,
              sourceUpdatedField: sourceUpdate.field,
              position: _extractPoint(record['geo_shape']),
              primaryRegime: _cleanField(record['regpri']),
              detailedRegime: _cleanField(record['regpar']),
              layout: _cleanField(record['typsta']),
              houseNumber: _extractHouseNumber(record),
              arrondissement: _extractArrondissement(record),
              residentialZone: _cleanField(record['zoneres']),
              surveyedAt: _extractDay(record['datereleve']),
            ),
          );
        }
      }
    } catch (error) {
      throw NetworkPayloadException(
        'Enregistrement Paris Data invalide',
        uri: _datasetUri(_dataset, 'records'),
        cause: error,
      );
    }
    // Seules les réponses complètes et valides sont mémorisées : une erreur
    // relance toujours un vrai téléchargement (fail-closed inchangé).
    _cache.set(cacheKey, List.unmodifiable(spots));
    return spots;
  }

  Uri _datasetUri(String dataset, String endpoint) => _baseUri.replace(
    path:
        '${_baseUri.path.replaceFirst(RegExp(r'/$'), '')}/'
        '$dataset/$endpoint',
  );

  /// Champs lus. N'en demander que ceux-là divise la réponse par trois.
  static const _fields = [
    'geo_shape',
    'regpri',
    'regpar',
    'typsta',
    'arrond',
    'placal',
    'plarel',
    'zoneres',
    'numvoie',
    'typevoie',
    'nomvoie',
    'compnumvoie',
    'id',
    'nummob',
    'id_old',
    'mtlast_edit_date_field',
    'datereleve',
    ..._slotFields,
  ];

  /// Heures où la règle change.
  static const _slotFields = [
    'plage_hor1_debut',
    'plage_hor1_fin',
    'plage_hor2_debut',
    'plage_hor2_fin',
    'plage_hor3_debut',
    'plage_hor3_fin',
  ];

  static int get _mostRecords =>
      100 * AppConfig.parisDataMaxPages.clamp(1, 1000);

  /// Les mêmes lignes en une seule requête, trois fois plus vite que page par
  /// page ; `null` si la Ville ne répond plus à cette question-là, un champ
  /// ayant changé de nom.
  Future<List<Object?>?> _exportRecords(String where) async {
    final uri = _datasetUri(_dataset, 'exports/json').replace(
      queryParameters: {
        'where': where,
        'select': _fields.join(','),
        'limit': '$_mostRecords',
      },
    );
    final response = await _network.get(uri, headers: kIdentity);
    if (response.statusCode >= 500) _network.requireSuccess(response, uri);
    if (response.statusCode != 200) return null;
    final rows = _network.decodeJson(response, uri);
    if (rows is! List) return null;
    if (rows.length < _mostRecords) return rows;
    throw NetworkPayloadException(
      'Inventaire Paris Data anormalement long',
      uri: uri,
    );
  }

  /// Toutes les lignes de l'inventaire qui vérifient [where]. Dès que la
  /// première page a dit combien il y en a, les autres partent ensemble.
  Future<List<Object?>> _fetchRecords(
    String where, {
    required int pageSize,
    required int? maxRecords,
  }) async {
    final uri = _datasetUri(_dataset, 'records');
    int sizeAt(int offset) =>
        maxRecords == null ? pageSize : math.min(pageSize, maxRecords - offset);
    Future<({List<Object?> rows, int? total})> page(int offset) async {
      final pageUri = uri.replace(
        queryParameters: {
          'where': where,
          'limit': '${sizeAt(offset)}',
          'offset': '$offset',
        },
      );
      final response = await _network.get(pageUri, headers: kIdentity);
      _network.requireSuccess(
        response,
        pageUri,
        acceptedStatusCodes: const {200},
      );
      final data = _network.decodeObject(response, pageUri);
      final rows = data['results'];
      if (rows is! List) {
        throw NetworkPayloadException(
          'Le champ results de Paris Data est invalide',
          uri: pageUri,
        );
      }
      final total = data['total_count'];
      return (rows: rows, total: total is num ? total.toInt() : null);
    }

    void checkPageCount(int pages) {
      if (pages <= AppConfig.parisDataMaxPages.clamp(1, 1000)) return;
      throw NetworkPayloadException(
        'Pagination Paris Data anormalement longue',
        uri: uri,
      );
    }

    final first = await page(0);
    final rows = [...first.rows];
    if (first.total case final published?) {
      final total = math.min(published, maxRecords ?? published);
      final offsets = [
        for (var offset = pageSize; offset < total; offset += pageSize) offset,
      ];
      checkPageCount(offsets.length + 1);
      for (final next in await Future.wait(offsets.map(page))) {
        rows.addAll(next.rows);
      }
      return rows;
    }
    // Total non publié : page après page, jusqu'à la première incomplète.
    var received = first.rows.length;
    for (var pages = 1; received == sizeAt(rows.length - received); pages++) {
      if (sizeAt(rows.length) <= 0) break;
      checkPageCount(pages + 1);
      final next = await page(rows.length);
      received = next.rows.length;
      if (received == 0) break;
      rows.addAll(next.rows);
    }
    return rows;
  }

  // ── Orthographe des rues ────────────────────────────────────────────────

  static const _namesDataset = 'denominations-emprises-voies-actuelles';

  /// Au-delà, les rues gardent le nom de l'inventaire.
  static const _namesPatience = Duration(seconds: 3);

  /// Nom officiel des rues autour de [point], par nom sans accents ni casse.
  ///
  /// L'inventaire écrit « BD DE LA REPUBLIQUE » ; la nomenclature de la Ville
  /// publie « boulevard de la République ». C'est un confort de lecture : une
  /// panne rend une table vide.
  Future<Map<String, String>> _officialStreetNames(
    String point,
    int radiusMeters,
  ) async {
    final uri = _datasetUri(_namesDataset, 'exports/json').replace(
      queryParameters: {
        // Le bord d'une place peut dépasser le tracé de sa rue.
        'where': 'within_distance(geo_shape, $point, ${radiusMeters + 60}m)',
        'select': 'typo_min',
      },
    );
    try {
      final response = await _network
          .get(uri, headers: kIdentity)
          .timeout(_namesPatience);
      _network.requireSuccess(response, uri, acceptedStatusCodes: const {200});
      return {
        for (final row in _network.decodeList(response, uri))
          if (row is Map)
            if (_cleanField(row['typo_min']) case final name?)
              _streetKey(name): '${name[0].toUpperCase()}${name.substring(1)}',
      };
    } catch (_) {
      return const {};
    }
  }

  static String _streetKey(String name) => foldText(prettyStreetName(name));

  void close() => _network.close();

  void dispose() => close();

  // ── Parsing tolérant ────────────────────────────────────────────────────

  String? _cleanField(Object? raw) {
    if (raw is! String) return null;
    final text = raw.trim();
    return text.isEmpty ? null : text;
  }

  /// Point publié d'un emplacement ; null pour toute autre géométrie.
  LatLng? _extractPoint(Object? geoShape) {
    if (geoShape is! Map) return null;
    final geometry = geoShape['geometry'] is Map
        ? geoShape['geometry'] as Map
        : geoShape;
    if (geometry['type'] != 'Point') return null;
    final coordinates = geometry['coordinates'];
    if (coordinates is! List || coordinates.length < 2) return null;
    final longitude = coordinates[0];
    final latitude = coordinates[1];
    if (longitude is! num || latitude is! num) return null;
    if (latitude < -90 || latitude > 90) return null;
    if (longitude < -180 || longitude > 180) return null;
    return LatLng(latitude.toDouble(), longitude.toDouble());
  }

  /// « 2 », « 12 bis » ; null si la source ne publie pas de numéro (0).
  String? _extractHouseNumber(Map<String, dynamic> record) {
    final number = _positiveInt(record['numvoie']);
    if (number == null) return null;
    final complement = _cleanField(record['compnumvoie'])?.toLowerCase();
    return complement == null ? '$number' : '$number $complement';
  }

  int? _extractArrondissement(Map<String, dynamic> record) {
    final value = _positiveInt(record['arrond']);
    return value != null && value <= 20 ? value : null;
  }

  /// Jour civil « AAAA-MM-JJ », à minuit UTC ; null si illisible.
  DateTime? _extractDay(Object? raw) {
    if (raw is! String) return null;
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw.trim());
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final date = DateTime.utc(year, month, day);
    return date.month == month && date.day == day ? date : null;
  }

  /// Cherche le libellé de régime dans plusieurs champs candidats.
  String? _extractLabel(Map<String, dynamic> r) {
    final labels = <String>[];
    for (final key in const ['regpri', 'regpar']) {
      final v = r[key];
      if (v is String && v.trim().isNotEmpty && !labels.contains(v.trim())) {
        labels.add(v.trim());
      }
    }
    if (labels.isNotEmpty) return labels.join(' · ');
    for (final key in const [
      'regime',
      'typ_usa',
      'typsta',
      'typ_reg',
      'categorie',
      'libelle',
    ]) {
      final value = r[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  String? _extractStreetName(Map<String, dynamic> record) {
    final name = record['nomvoie']?.toString().trim();
    if (name == null || name.isEmpty) return null;
    final type = record['typevoie']?.toString().trim();
    return type == null || type.isEmpty ? name : '$type $name';
  }

  int? _extractCapacity(Map<String, dynamic> record) {
    return _positiveInt(record['plarel']) ?? _positiveInt(record['placal']);
  }

  ParkingCapacitySource? _extractCapacitySource(Map<String, dynamic> record) {
    if (_positiveInt(record['plarel']) != null) {
      return ParkingCapacitySource.actual;
    }
    if (_positiveInt(record['placal']) != null) {
      return ParkingCapacitySource.calculated;
    }
    return null;
  }

  int? _positiveInt(Object? raw) {
    final value = raw is num ? raw.toInt() : int.tryParse('$raw');
    return value != null && value > 0 ? value : null;
  }

  String? _extractSourceId(Map<String, dynamic> record) {
    for (final key in const ['id', 'nummob', 'id_old']) {
      final value = record[key];
      if (value != null && '$value'.trim().isNotEmpty) return '$value';
    }
    return null;
  }

  ({DateTime? date, String? field}) _extractSourceUpdate(
    Map<String, dynamic> record,
  ) {
    for (final field in const [
      'mtlast_edit_date_field',
      'datereleve',
      'date_maj',
      'date_mise_a_jour',
      'updated_at',
      'last_update',
    ]) {
      final date = _parseSourceDate(record[field]);
      if (date != null) return (date: date, field: field);
    }
    return (date: null, field: null);
  }

  DateTime? _parseSourceDate(Object? raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw.toUtc();
    final text = '$raw'.trim();
    if (text.isEmpty) return null;
    final dateOnly = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
    if (dateOnly != null) {
      return DateTime.utc(
        int.parse(dateOnly.group(1)!),
        int.parse(dateOnly.group(2)!),
        int.parse(dateOnly.group(3)!),
      );
    }
    return DateTime.tryParse(text)?.toUtc();
  }

  /// Extrait une liste de polylignes depuis un geo_shape GeoJSON
  /// (Feature / Geometry, LineString / MultiLineString / Point).
  List<List<LatLng>> _extractGeometry(dynamic geoShape) {
    if (geoShape is! Map) return const [];
    final geometry =
        (geoShape['geometry'] as Map?) ?? geoShape; // Feature ou Geometry brut
    final type = geometry['type'];
    final coords = geometry['coordinates'];
    if (coords == null) return const [];

    List<LatLng> asLine(List raw) => [
      for (final c in raw)
        if (c is List && c.length >= 2)
          LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
    ];

    switch (type) {
      case 'LineString':
        return [asLine(coords as List)];
      case 'MultiLineString':
        return [for (final l in coords as List) asLine(l as List)];
      case 'Point':
        final c = coords as List;
        if (c.length >= 2) {
          // Un point seul : petit segment fictif pour être visible.
          final p = LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble());
          return [
            [p, LatLng(p.latitude + 0.00002, p.longitude)],
          ];
        }
        return const [];
      case 'Polygon':
        final rings = coords as List;
        return rings.isEmpty ? const [] : [asLine(rings.first as List)];
      default:
        return const [];
    }
  }

  ParkingRegime _classify(String? label, [Map<String, dynamic>? record]) {
    if (label == null) return ParkingRegime.autre;
    final l = label.toLowerCase();
    if (_hasUninterpretedTemporalRestriction(l, record)) {
      return ParkingRegime.autre;
    }
    if (l.contains('interdit') || l.contains('gêne') || l.contains('gene')) {
      return ParkingRegime.interdit;
    }
    if (l.contains('gig') ||
        l.contains('gic') ||
        l.contains('handicap') ||
        l.contains('pmr')) {
      return ParkingRegime.handicap;
    }
    if (l.contains('livraison') || l.contains('logistique')) {
      return ParkingRegime.livraison;
    }
    if (l.contains('taxi')) return ParkingRegime.taxi;
    if (l.contains('autocar') ||
        l.contains('autobus') ||
        l.contains('bus') ||
        l.contains('car ')) {
      return ParkingRegime.autocar;
    }
    // `regpri` vaut souvent « 2 ROUES » : le `regpar` plus précis doit donc
    // faire gagner les vélos, Vélib' et vélos-cargos avant le test « roues ».
    if (l.contains('vélo') ||
        l.contains('velo') ||
        l.contains('vélib') ||
        l.contains('velib') ||
        l.contains('cycle')) {
      return ParkingRegime.velo;
    }
    // Deux-roues motorisés : « 2 ROUES », « DEUX ROUES », « MOTO »…
    if (l.contains('moto') ||
        l.contains('roues') ||
        l.contains('2rm') ||
        l.contains('2 roues') ||
        l.contains('deux-roues')) {
      return ParkingRegime.moto;
    }
    if (l.contains('résident') || l.contains('resident')) {
      return ParkingRegime.resident;
    }
    if (l.contains('gratuit')) return ParkingRegime.gratuit;
    if (l.contains('payant') ||
        l.contains('rotatif') ||
        l.contains('mixte') ||
        l.contains('horodate')) {
      return ParkingRegime.payant;
    }
    return ParkingRegime.autre;
  }

  bool _hasUninterpretedTemporalRestriction(
    String normalizedLabel,
    Map<String, dynamic>? record,
  ) {
    if (normalizedLabel.contains('marché') ||
        normalizedLabel.contains('marche')) {
      return true;
    }
    if (record == null) return false;
    for (final field in _slotFields) {
      final value = record[field];
      if (value != null && '$value'.trim().isNotEmpty) return true;
    }
    return false;
  }
}

extension ParkingRegimeInfo on ParkingRegime {
  String get label => switch (this) {
    ParkingRegime.payant => tr('Payant'),
    ParkingRegime.gratuit => tr('Gratuit'),
    ParkingRegime.resident => tr('Résident'),
    ParkingRegime.moto => tr('Deux-roues'),
    ParkingRegime.velo => tr('Vélo'),
    ParkingRegime.livraison => tr('Livraison'),
    ParkingRegime.handicap => tr('GIG-GIC'),
    ParkingRegime.taxi => tr('Taxi'),
    ParkingRegime.autocar => tr('Autocar'),
    ParkingRegime.interdit => tr('Gêne / interdit'),
    ParkingRegime.autre => tr('Autre'),
  };
}
