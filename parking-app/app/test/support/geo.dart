import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'osm.dart';

/// Vraies réponses de l'IGN aux requêtes de l'app (« saisie|lat|lon »),
/// enregistrées le 22/12/2026.
final Map<String, Object?> recordedIgn =
    (jsonDecode(utf8.decode(gunzip('test/fixtures/geo/ign.json.gz'))) as Map)
        .cast<String, Object?>();

/// Vraies réponses de Photon, le moteur mondial, enregistrées le 22/12/2026
/// (par saisie).
final Map<String, Object?> _recordedPhoton =
    (jsonDecode(utf8.decode(gunzip('test/fixtures/geo/photon.json.gz'))) as Map)
        .cast<String, Object?>();

List<Map<String, Object?>> recordedPhoton(String query) => [
  for (final feature in (_recordedPhoton[query]! as Map)['features'] as List)
    (feature as Map).cast<String, Object?>(),
];

/// Vraie réponse d'OpenStreetMap (Postpass) à la recherche de secours,
/// enregistrée le 22/12/2026.
List<int> recordedPlaces(String name) =>
    gunzip('test/fixtures/geo/$name.json.gz');

/// Les trois services de recherche, et ce qui leur a été demandé.
class FakeSearchServers {
  FakeSearchServers({
    this.photon,
    this.photonInEnglish,
    this.places,
    this.ignDown = false,
    this.onIgn,
  });

  /// Réponse de Photon ; `null` = connexion refusée, comme le 22/12/2026.
  final List<Map<String, Object?>>? photon;

  /// Sa réponse à la même recherche en anglais ; `null` = connexion refusée.
  final List<Map<String, Object?>>? photonInEnglish;

  /// Réponse d'OpenStreetMap à la recherche de secours ; `null` = en panne.
  final List<int>? places;
  final bool ignDown;
  final Object? Function(Uri uri)? onIgn;
  final List<Uri> requests = [];
  final List<String> placeQueries = [];

  Iterable<Uri> to(String host) => requests.where((uri) => uri.host == host);
  Iterable<Uri> get ign => to('data.geopf.fr');
  Iterable<Uri> get world => to('photon.example.test');

  late final http.Client client = MockClient((request) async {
    final uri = request.url;
    requests.add(uri);
    http.Response json(Object? body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    switch (uri.host) {
      case 'data.geopf.fr':
        if (ignDown) throw http.ClientException('hors ligne', uri);
        final query = uri.queryParameters;
        return json(
          onIgn?.call(uri) ??
              recordedIgn['${query['q']}|${query['lat']}|${query['lon']}'] ??
              {'type': 'FeatureCollection', 'features': <Object>[]},
        );
      case 'photon.example.test':
        final features = uri.queryParameters['lang'] == 'en'
            ? photonInEnglish
            : photon;
        if (features == null) {
          throw http.ClientException('Connection refused', uri);
        }
        return json({'type': 'FeatureCollection', 'features': features});
      case 'postpass.geofabrik.de':
        placeQueries.add(Uri.splitQueryString(request.body)['data']!);
        final body = places;
        if (body == null) throw http.ClientException('en panne', uri);
        return http.Response.bytes(body, 200);
    }
    throw StateError('Service inattendu : $uri');
  });
}

/// Lieu au format de Photon.
Map<String, Object?> photonPlace({
  required double lat,
  required double lon,
  String? name,
  String? housenumber,
  String? street,
  String? postcode,
  String? district,
  String? city,
  String? state,
  required String country,
  required String countrycode,
  String osmKey = 'place',
  String osmValue = 'square',
  int? osmId,
}) => {
  'type': 'Feature',
  'geometry': {
    'type': 'Point',
    'coordinates': [lon, lat],
  },
  'properties': {
    'name': ?name,
    'housenumber': ?housenumber,
    'street': ?street,
    'postcode': ?postcode,
    'district': ?district,
    'city': ?city,
    'state': ?state,
    'country': country,
    'countrycode': countrycode,
    'osm_key': osmKey,
    'osm_value': osmValue,
    if (osmId != null) ...{'osm_type': 'W', 'osm_id': osmId},
  },
};
