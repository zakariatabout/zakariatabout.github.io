import 'package:latlong2/latlong.dart';

import '../../config.dart';
import '../../models/parking_spot.dart';
import '../../models/street_source.dart';
import '../curb_rules.dart';
import '../network_client.dart';
import 'geo_box.dart';

typedef Json = Map<String, dynamic>;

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

/// Un bout de trottoir tel qu'une ville le publie.
class CityCurb {
  CityCurb({
    required this.id,
    required this.points,
    required this.rules,
    required this.regime,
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
    regime: regime ?? regimeOf([otherwise, ...terms]),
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
    int limit = 20000,
  }) async {
    final uri = Uri.https(host, '/resource/$dataset.json', {
      r'$select': ?select,
      r'$where': ?where,
      r'$limit': '$limit',
    });
    return rows(await json(uri), uri);
  }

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

/// « HILL ST » → « Hill St », « 24TH ST » → « 24th St ».
String titled(String text) => text
    .split(' ')
    .where((word) => word.isNotEmpty)
    .map((word) => word[0].toUpperCase() + word.substring(1).toLowerCase())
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
