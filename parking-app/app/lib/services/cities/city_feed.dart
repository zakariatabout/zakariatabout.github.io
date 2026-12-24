import 'package:latlong2/latlong.dart';

import '../../config.dart';
import '../../models/parking_spot.dart';
import '../../models/street_source.dart';
import '../curb_rules.dart';
import '../network_client.dart';
import 'geo_box.dart';

typedef Json = Map<String, dynamic>;

/// Objet d'une couche géographique : ses colonnes et ses tracés.
typedef CityFeature = ({Json fields, List<List<LatLng>> lines});

/// Inventaire de trottoirs publié par une ville.
///
/// Une ville = une correspondance, de ses colonnes vers des [CityCurb]. Tout
/// ce qui suit (rangement dans les rues, statut à l'heure du lieu, carte) est
/// commun.
abstract class CityFeed {
  const CityFeed();

  StreetSource get source;

  /// Cadre où la ville publie. Il déborde de ses limites : chez ses voisines,
  /// elle répond « rien ».
  GeoBox get area;

  /// Distance demandée de part et d'autre du lieu, en mètres.
  double get reach => 400;

  /// Durée pendant laquelle une réponse reste bonne.
  Duration get shelfLife => const Duration(hours: 24);

  /// Trottoirs publiés dans [window]. Lève une [NetworkException] si la ville
  /// ne répond pas.
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader);
}

/// Jusqu'où va un trottoir dont la ville ne donne pas les deux bouts.
enum CurbExtent {
  /// D'un bout à l'autre du tracé.
  asDrawn,

  /// Du début du tracé au carrefour vers lequel il se dirige.
  toBlockEnd,

  /// D'un carrefour à l'autre.
  wholeBlock,
}

/// Un bout de trottoir tel qu'une ville le publie.
class CityCurb {
  CityCurb({
    required this.id,
    required this.points,
    required this.rules,
    required this.regime,
    this.facing,
    this.extent = CurbExtent.asDrawn,
    this.streetName,
    this.houseNumber,
    this.stretch,
    this.capacity,
    this.isCounted = false,
    this.layout,
    this.spaces = const [],
    this.occupancyAsOf,
    this.updatedAt,
  });

  /// Un trottoir dont la ville dit la règle période par période.
  factory CityCurb.of(
    List<CurbTerm> terms, {
    required String id,
    required List<LatLng> points,
    CurbTerm otherwise = const CurbTerm.forbidden(),
    ParkingRegime? regime,
    double? facing,
    CurbExtent extent = CurbExtent.asDrawn,
    String? streetName,
    String? stretch,
    int? capacity,
    bool isCounted = false,
    String? layout,
    bool isPriceOnly = false,
    String? zone,
    List<String> rawRules = const [],
    DateTime? updatedAt,
  }) => CityCurb(
    id: id,
    points: points,
    rules: CurbRules.of(
      terms,
      otherwise: otherwise,
      zone: zone,
      isPriceOnly: isPriceOnly,
      rawRules: rawRules,
    ),
    regime:
        regime ??
        regimeOf([
          if (terms.every((term) => term.when != null)) otherwise,
          ...terms,
        ]),
    facing: facing,
    extent: extent,
    streetName: streetName,
    stretch: stretch,
    capacity: capacity,
    isCounted: isCounted,
    layout: layout,
    updatedAt: updatedAt,
  );

  /// Identifiant de la ville.
  final String id;

  /// Tracé, ou un seul point.
  final List<LatLng> points;
  final CurbRules rules;

  /// Direction de la rue vers le trottoir, en degrés, si la ville ne donne que
  /// le côté : [points] dit alors où le long de la rue, pas à quelle distance
  /// de son milieu.
  final double? facing;
  final CurbExtent extent;

  /// Ce que le trottoir offre de mieux dans la semaine.
  final ParkingRegime regime;
  final String? streetName;
  final String? houseNumber;

  /// Pâté de maisons, si la ville en donne un : il sert quand la rue manque à
  /// OpenStreetMap.
  final String? stretch;
  final int? capacity;

  /// Vrai si la ville a compté les places, faux si elle les a calculées.
  final bool isCounted;

  /// « Longitudinal », « Epi », « Bataille ».
  final String? layout;
  final List<CurbSpace> spaces;
  final DateTime? occupancyAsOf;
  final DateTime? updatedAt;

  static ParkingRegime regimeOf(Iterable<CurbTerm> terms) {
    bool any(bool Function(CurbTerm term) test) => terms.any(test);
    bool isOpen(CurbTerm term) => term.restriction == 'none';
    if (any((term) => isOpen(term) && term.fee == 'yes')) {
      return ParkingRegime.payant;
    }
    if (any((term) => isOpen(term) && term.fee == 'no')) {
      return ParkingRegime.gratuit;
    }
    if (any(isOpen)) return ParkingRegime.autre;
    if (any((term) => term.restriction == 'loading_only')) {
      return ParkingRegime.livraison;
    }
    return any((term) => !CurbRules.isBan(term.restriction))
        ? ParkingRegime.resident
        : ParkingRegime.interdit;
  }
}

/// Lit les portails de données des villes, dialecte par dialecte.
class CityReader {
  const CityReader(this._network);

  final NetworkClient _network;

  Future<Object?> json(Uri uri) async {
    final response = await _network.get(uri, headers: kIdentity);
    _network.requireSuccess(response, uri, acceptedStatusCodes: const {200});
    return _network.decodeJson(response, uri);
  }

  /// Lignes d'un jeu Socrata.
  Future<List<Json>> socrata(
    String host,
    String dataset, {
    String? where,
    String? select,
    String? group,
    int limit = 20000,
  }) async {
    final uri = Uri.https(host, '/resource/$dataset.json', {
      r'$select': ?select,
      r'$where': ?where,
      r'$group': ?group,
      r'$limit': '$limit',
    });
    return rows(await json(uri), uri);
  }

  /// Lignes d'un jeu Opendatasoft. L'export ne s'arrête pas à cent lignes,
  /// contrairement à `/records`.
  Future<List<Json>> opendatasoft(
    String host,
    String dataset, {
    required String where,
    String? select,
  }) async {
    final uri = Uri.https(
      host,
      '/api/explore/v2.1/catalog/datasets/$dataset/exports/json',
      {'select': ?select, 'where': where},
    );
    return rows(await json(uri), uri);
  }

  /// Lignes que rend une requête SQL à un portail CKAN (`/data/api/3/action`
  /// et consorts : [action] est l'adresse qui précède `datastore_search_sql`).
  Future<List<Json>> ckan(String action, String sql) async {
    final uri = Uri.parse(
      '$action/datastore_search_sql',
    ).replace(queryParameters: {'sql': sql});
    return switch (await json(uri)) {
      {'result': {'records': final Object? records}} => rows(records, uri),
      _ => throw NetworkPayloadException('Lignes attendues', uri: uri),
    };
  }

  /// Objets d'une couche ArcGIS dans [window], page après page : un serveur
  /// n'en rend souvent que mille ou deux mille à la fois.
  Future<List<CityFeature>> arcgis(
    String layer,
    GeoBox window, {
    required List<String> fields,
    String where = '1=1',
    int maxPages = 6,
  }) async {
    final found = <CityFeature>[];
    for (var page = 0; page < maxPages; page++) {
      final uri = Uri.parse('$layer/query').replace(
        queryParameters: {
          'f': 'geojson',
          'where': where,
          'geometry': window.bounds,
          'geometryType': 'esriGeometryEnvelope',
          'spatialRel': 'esriSpatialRelIntersects',
          'inSR': '4326',
          'outSR': '4326',
          'outFields': fields.join(','),
          'geometryPrecision': '6',
          if (page > 0) 'resultOffset': '${found.length}',
        },
      );
      final data = await json(uri);
      final features = featuresOf(data, uri);
      found.addAll(features);
      final isCut = switch (data) {
        {'exceededTransferLimit': true} ||
        {'properties': {'exceededTransferLimit': true}} => true,
        _ => false,
      };
      if (!isCut || features.isEmpty) break;
    }
    return found;
  }

  /// Objets d'une collection GeoJSON (longitude, latitude), telle que la rend
  /// un service WFS.
  Future<List<CityFeature>> features(Uri uri) async =>
      featuresOf(await json(uri), uri);

  static List<CityFeature> featuresOf(Object? data, Uri uri) => switch (data) {
    {'features': final List<Object?> features} => [
      for (final feature in features)
        if (feature case {'properties': final Json fields})
          (fields: fields, lines: linesOf(feature['geometry'])),
    ],
    // Un serveur ArcGIS dit « 200 » même quand il refuse.
    _ => throw NetworkPayloadException('Collection attendue', uri: uri),
  };

  static List<Json> rows(Object? data, Uri uri) => data is List
      ? [
          for (final item in data)
            if (item is Json) item,
        ]
      : throw NetworkPayloadException('Liste attendue', uri: uri);
}

/// Texte d'une colonne ; null s'il est vide.
String? textOf(Object? raw) {
  final text = raw?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

double? numberOf(Object? raw) =>
    raw is num ? raw.toDouble() : double.tryParse(textOf(raw) ?? '');

/// « $3.50 /h », comme l'écrivent les parcmètres : [currency] précède le
/// montant s'il est un symbole, le suit s'il est un code.
String hourly(String currency, double amount) =>
    '$currency${amount.toStringAsFixed(2)} /h';

/// « HILL ST » → « Hill St », « 24TH ST NW » → « 24th St NW », « O'FARRELL
/// ST » → « O'Farrell St ».
String titled(String text) => text
    .split(' ')
    .where((word) => word.isNotEmpty)
    .map(
      (word) => const {'NE', 'NW', 'SE', 'SW'}.contains(word)
          ? word
          : word.toLowerCase().replaceFirstMapped(
              RegExp(r"^(?:\w['’])?\w", unicode: true),
              (start) => start[0]!.toUpperCase(),
            ),
    )
    .join(' ');

/// Tracés d'une géométrie GeoJSON (longitude, latitude) : chaque ligne, le
/// contour de chaque surface, ou un point seul.
List<List<LatLng>> linesOf(Object? geometry) {
  if (geometry is! Map) return const [];
  LatLng? point(Object? raw) => switch (raw) {
    [final num x, final num y, ...] when y.abs() <= 90 && x.abs() <= 180 =>
      LatLng(y.toDouble(), x.toDouble()),
    _ => null,
  };
  List<LatLng> line(Object? raw) => [
    if (raw is List)
      for (final item in raw) ?point(item),
  ];
  final raw = geometry['coordinates'];
  final lines = switch (geometry['type']) {
    'Point' => [
      [?point(raw)],
    ],
    'LineString' => [line(raw)],
    'MultiLineString' ||
    'Polygon' when raw is List => [for (final part in raw) line(part)],
    'MultiPolygon' when raw is List => [
      for (final polygon in raw)
        if (polygon is List)
          for (final ring in polygon) line(ring),
    ],
    _ => const <List<LatLng>>[],
  };
  return [
    for (final points in lines)
      if (points.isNotEmpty) points,
  ];
}
