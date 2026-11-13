import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import 'network_client.dart';
import 'ttl_cache.dart';

/// Régime d'une place de stationnement (règle d'usage).
enum ParkingRegime {
  payant,
  gratuit,
  resident,
  moto,
  velo,
  livraison,
  handicap,
  taxi,
  autocar,
  interdit,
  autre,
}

/// Provenance de la capacité publiée par Paris Data.
enum ParkingCapacitySource {
  /// `plarel` : nombre de places réelles relevées.
  actual,

  /// `placal` : capacité calculée, utilisée seulement en repli.
  calculated,
}

class ParkingSpot {
  ParkingSpot({
    required this.regime,
    required this.points,
    this.rawLabel,
    this.streetName,
    this.capacity,
    this.capacitySource,
    this.sourceId,
    this.sourceUpdatedAt,
    this.sourceUpdatedField,
    this.position,
    this.primaryRegime,
    this.detailedRegime,
    this.layout,
    this.houseNumber,
    this.arrondissement,
    this.residentialZone,
    this.surveyedAt,
  });

  final ParkingRegime regime;
  final List<LatLng> points;

  /// Point publié de l'emplacement (la Ville publie un point par
  /// emplacement, pas son tracé). Null si la géométrie est d'un autre type.
  final LatLng? position;

  /// `regpri` et `regpar` bruts : « PAYANT MIXTE » / « Mixte Marché ».
  final String? primaryRegime;
  final String? detailedRegime;

  /// `typsta` : « Longitudinal », « Epi », « Bataille ».
  final String? layout;

  /// Numéro de voie le plus proche (`numvoie` + complément), ou null.
  final String? houseNumber;

  /// Arrondissement (1 à 20), ou null.
  final int? arrondissement;

  /// Zone résidentielle (`zoneres`, ex. « 11H »), ou null.
  final String? residentialZone;

  /// Date du relevé sur le terrain (`datereleve`), ou null.
  final DateTime? surveyedAt;

  /// Où poser l'emplacement sur la carte : le point publié, sinon le
  /// premier point du tracé.
  LatLng get anchor => position ?? points.first;

  /// Libellé brut renvoyé par l'open data (pour affichage / debug).
  final String? rawLabel;

  /// Libellé de voie et capacité déclarée par le référentiel, lorsqu'ils sont
  /// disponibles. Ils alimentent les unités de décision conservatrices.
  final String? streetName;
  final int? capacity;
  final ParkingCapacitySource? capacitySource;
  final String? sourceId;

  /// Dernière date métier publiée par la source pour cet enregistrement.
  /// Elle reste nullable : la date d'un appel HTTP ne prouve pas l'âge du
  /// contenu retourné.
  final DateTime? sourceUpdatedAt;

  /// Champ Paris Data ayant fourni [sourceUpdatedAt], pour audit.
  final String? sourceUpdatedField;
}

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

    final pageSize = limit.clamp(1, 100);
    final recordsUri = _baseUri.replace(
      path:
          '${_baseUri.path.replaceFirst(RegExp(r'/$'), '')}/'
          '$_dataset/records',
    );
    final spots = <ParkingSpot>[];
    var offset = 0;
    var page = 0;
    int? totalCount;

    while (true) {
      if (page >= AppConfig.parisDataMaxPages.clamp(1, 1000)) {
        throw NetworkPayloadException(
          'Pagination Paris Data anormalement longue',
          uri: recordsUri,
        );
      }
      final remaining = maxRecords == null ? pageSize : maxRecords - offset;
      if (remaining <= 0) break;
      final currentPageSize = remaining < pageSize ? remaining : pageSize;
      final uri = recordsUri.replace(
        queryParameters: {
          'where':
              // Centre arrondi à ~11 m : le rayon fait 400 m, la précision
              // du GPS n'apporte rien au fournisseur.
              "within_distance(geo_shape, "
              "geom'POINT(${center.longitude.toStringAsFixed(4)} "
              "${center.latitude.toStringAsFixed(4)})', ${radiusMeters}m)",
          'limit': '$currentPageSize',
          'offset': '$offset',
        },
      );

      final resp = await _network.get(
        uri,
        headers: const {'User-Agent': kUserAgent},
      );
      _network.requireSuccess(resp, uri, acceptedStatusCodes: const {200});
      final data = _network.decodeObject(resp, uri);
      final rawResults = data['results'];
      if (rawResults is! List) {
        throw NetworkPayloadException(
          'Le champ results de Paris Data est invalide',
          uri: uri,
        );
      }
      final countValue = data['total_count'];
      if (countValue is num) totalCount = countValue.toInt();

      try {
        for (final raw in rawResults) {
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
                streetName: streetName,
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
          uri: uri,
          cause: error,
        );
      }

      final received = rawResults.length;
      offset += received;
      page++;
      if (received == 0 || received < currentPageSize) break;
      if (totalCount != null && offset >= totalCount) break;
      if (maxRecords != null && offset >= maxRecords) break;
    }
    // Seules les réponses complètes et valides sont mémorisées : une erreur
    // relance toujours un vrai téléchargement (fail-closed inchangé).
    _cache.set(cacheKey, List.unmodifiable(spots));
    return spots;
  }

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
    for (final field in const [
      'plage_hor1_debut',
      'plage_hor1_fin',
      'plage_hor2_debut',
      'plage_hor2_fin',
      'plage_hor3_debut',
      'plage_hor3_fin',
    ]) {
      final value = record[field];
      if (value != null && '$value'.trim().isNotEmpty) return true;
    }
    return false;
  }
}

extension ParkingRegimeInfo on ParkingRegime {
  String get label => switch (this) {
    ParkingRegime.payant => 'Payant',
    ParkingRegime.gratuit => 'Gratuit',
    ParkingRegime.resident => 'Résident',
    ParkingRegime.moto => 'Deux-roues',
    ParkingRegime.velo => 'Vélo',
    ParkingRegime.livraison => 'Livraison',
    ParkingRegime.handicap => 'GIG-GIC',
    ParkingRegime.taxi => 'Taxi',
    ParkingRegime.autocar => 'Autocar',
    ParkingRegime.interdit => 'Gêne / interdit',
    ParkingRegime.autre => 'Autre',
  };
}
