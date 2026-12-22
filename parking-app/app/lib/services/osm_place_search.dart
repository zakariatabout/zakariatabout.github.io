import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../models/geocoding_result.dart';
import 'network_client.dart';
import 'text_fold.dart';
import 'world_city_index.dart';

/// Recherche de secours : rues, adresses et lieux d'une ville connue, lus
/// directement dans OpenStreetMap quand le moteur de recherche mondial ne
/// répond pas.
///
/// Elle porte sur le centre élargi de la ville : une requête sur le monde
/// entier serait trop lourde pour un service partagé.
class OsmPlaceSearch {
  OsmPlaceSearch({
    http.Client? client,
    String? postpassUrl,
    Duration timeout = const Duration(seconds: 9),
  }) : _endpoint = parseHttpEndpoint(
         postpassUrl ?? AppConfig.postpassUrl,
         configName: 'POSTPASS_URL',
       ),
       _network = NetworkClient(client: client, timeout: timeout);

  final Uri _endpoint;
  final NetworkClient _network;

  /// Rayon de la recherche tolérante (accents, mots incomplets).
  static const nearKilometers = 4.0;

  /// Rayon de la recherche d'un nom ou d'une adresse exacts.
  static const wideKilometers = 12.0;

  /// Lieux de [city] qui répondent à [words], les meilleurs d'abord. Lève
  /// l'erreur réseau : l'appelant décide quoi en dire.
  ///
  /// [fullQuery] est la recherche entière, ville comprise : « shibuya
  /// crossing » nomme un carrefour de Shibuya, pas n'importe quel « crossing ».
  Future<List<GeocodingResult>> search(
    List<String> words, {
    required WorldCity city,
    String fullQuery = '',
    int limit = 6,
  }) async {
    if (words.join().length < 3) return const [];
    final response = await _network.post(
      _endpoint,
      headers: const {
        'User-Agent': kUserAgent,
        'Accept': 'application/json',
        'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8',
      },
      body: 'data=${Uri.encodeQueryComponent(query(words, city.location))}',
    );
    _network.requireSuccess(
      response,
      _endpoint,
      acceptedStatusCodes: const {200},
    );
    final decoded = _network.decodeJson(response, _endpoint);
    if (decoded is! Map || decoded['features'] is! List) {
      throw NetworkPayloadException(
        'Réponse OpenStreetMap invalide',
        uri: _endpoint,
      );
    }
    return parse(
      decoded['features'] as List,
      words,
      city: city,
      fullQuery: fullQuery,
      limit: limit,
    );
  }

  /// Requête SQL. Seuls des lettres et des chiffres repliés y entrent, jamais
  /// le texte saisi tel quel.
  static String query(List<String> words, LatLng center) {
    final (:number, :names) = _split(words);
    final near = _box(center, nearKilometers);
    final wide = _box(center, wideKilometers);
    final point =
        'ST_SetSRID(ST_MakePoint(${center.longitude.toStringAsFixed(4)},'
        '${center.latitude.toStringAsFixed(4)}),4326)';
    final pattern = "'${_pattern(names)}'";
    // Le nom local, français ou anglais : à Tokyo, « 渋谷駅前 » se cherche
    // « shibuya crossing ».
    final exact =
        '(${[
          for (final name in _titleVariants(names))
            for (final key in const ['name', 'name:fr', 'name:en']) "tags @> '${jsonEncode({key: name})}'",
        ].join(' OR ')})';
    const known = "(tags ? 'wikidata') DESC";
    return [
      if (number != null)
        "(SELECT 'address' AS source, $_fields, ST_PointOnSurface(geom) AS "
            'geom FROM postpass_pointpolygon WHERE '
            "tags @> '${jsonEncode({'addr:housenumber': number})}' AND "
            "geom && $wide AND tags->>'addr:street' ~* $pattern LIMIT 6)",
      "(SELECT 'place' AS source, $_fields, ST_PointOnSurface(geom) AS geom "
          'FROM postpass_pointpolygon WHERE $exact AND geom && $wide '
          'ORDER BY $known LIMIT 8)',
      "(SELECT 'street' AS source, $_fields, ST_ClosestPoint(geom, $point) "
          'AS geom FROM postpass_line WHERE $exact AND '
          "tags ? 'highway' AND geom && $wide ORDER BY geom <-> $point "
          'LIMIT 2)',
      "(SELECT 'place' AS source, $_fields, ST_PointOnSurface(geom) AS geom "
          "FROM postpass_pointpolygon WHERE tags ? 'name' AND geom && $near "
          'AND $_anyName ~* $pattern '
          "ORDER BY $known, length(tags->>'name') LIMIT 14)",
      "(SELECT DISTINCT ON (tags->>'name') 'street' AS source, $_fields, "
          'ST_ClosestPoint(geom, $point) AS geom FROM postpass_line WHERE '
          "tags ? 'highway' AND geom && $near AND $_anyName ~* $pattern "
          "ORDER BY tags->>'name', geom <-> $point LIMIT 6)",
    ].join(' UNION ALL ');
  }

  static const _anyName =
      "concat_ws('|', tags->>'name', tags->>'name:fr', tags->>'name:en')";

  static const _fields =
      "tags->>'name' AS name, tags->>'name:fr' AS name_fr, "
      "tags->>'name:en' AS name_en, tags->>'addr:street' AS street, "
      "tags->>'addr:housenumber' AS number, "
      "tags->>'addr:suburb' AS district, "
      "COALESCE(tags->>'railway', tags->>'aeroway', "
      "tags->>'public_transport', tags->>'amenity', tags->>'highway', "
      "tags->>'tourism', tags->>'place') AS kind, "
      "(tags ? 'wikidata') AS known";

  /// Trie, déduplique et nomme les objets reçus.
  static List<GeocodingResult> parse(
    List<Object?> features,
    List<String> words, {
    required WorldCity city,
    String fullQuery = '',
    int limit = 6,
  }) {
    final (:number, :names) = _split(words);
    final wanted = names.join(' ');
    final whole = foldText(fullQuery);
    final found = <({GeocodingResult result, String title, double rank})>[];
    for (final raw in features) {
      if (raw is! Map) continue;
      final geometry = raw['geometry'];
      final properties = raw['properties'];
      if (geometry is! Map || properties is! Map) continue;
      final coordinates = geometry['coordinates'];
      if (coordinates is! List || coordinates.length < 2) continue;
      final longitude = coordinates[0];
      final latitude = coordinates[1];
      if (longitude is! num || latitude is! num) continue;
      final location = LatLng(latitude.toDouble(), longitude.toDouble());
      String? text(String key) {
        final value = properties[key];
        return value is String && value.trim().isNotEmpty ? value.trim() : null;
      }

      final source = text('source');
      final kind = text('kind');
      // Les quais et arrêts portent le nom du lieu qu'ils desservent : seuls,
      // ils n'apprennent rien au conducteur.
      if (_stops.contains(kind)) continue;
      final isAddress = source == 'address';
      final title = isAddress
          ? null
          : _readableName(text('name'), text('name_fr'), text('name_en'));
      if (!isAddress && title == null) continue;
      final displayName = GeocodingResult.compose(
        name: title,
        houseNumber: isAddress ? number : text('number'),
        street: _readableName(text('street'), null, null, strict: true),
        district: text('district'),
        city: city.name,
        country: city.countryName,
        countryCode: city.countryCode,
      );
      if (displayName == null) continue;
      final folded = foldText(title ?? '');
      final rank =
          (isAddress
              ? 0.0
              : folded == wanted || folded == whole
              ? 1.0
              : folded.startsWith(wanted)
              ? 2.0
              : 3.0) +
          (properties['known'] == true ? 0.0 : 0.4) +
          math.min(0.3, _degrees(city.location, location));
      found.add((
        result: GeocodingResult(
          displayName: displayName,
          location: location,
          kind: isAddress
              ? GeocodingKind.address
              : source == 'street'
              ? GeocodingKind.street
              : _kindOf(kind),
        ),
        title: foldText(displayName.split(',').first),
        rank: rank,
      ));
    }
    found.sort((a, b) => a.rank.compareTo(b.rank));
    final kept = <({GeocodingResult result, String title, double rank})>[];
    for (final item in found) {
      if (kept.length >= limit) break;
      if (kept.any(
        (other) =>
            other.title == item.title &&
            _degrees(other.result.location, item.result.location) < 0.012,
      )) {
        continue;
      }
      kept.add(item);
    }
    return [for (final item in kept) item.result];
  }

  /// Nom français, sinon nom local s'il s'écrit en lettres latines, sinon
  /// nom anglais, sinon nom local tel quel.
  /// [strict] : plutôt rien qu'un nom illisible.
  static String? _readableName(
    String? local,
    String? french,
    String? english, {
    bool strict = false,
  }) {
    if (french != null) return french;
    if (local != null && !_nonLatin.hasMatch(local)) return local;
    return english ?? (strict ? null : local);
  }

  static final RegExp _nonLatin = RegExp(
    r'[^\p{Script=Latin}\p{N}\p{P}\p{S}\s]',
    unicode: true,
  );

  static GeocodingKind _kindOf(String? kind) => switch (kind) {
    'station' || 'halt' || 'bus_station' => GeocodingKind.station,
    'aerodrome' || 'terminal' => GeocodingKind.airport,
    'parking' => GeocodingKind.parking,
    _ => GeocodingKind.place,
  };

  static const _stops = {
    'stop',
    'stop_position',
    'platform',
    'bus_stop',
    'tram_stop',
    'subway_entrance',
    'buffer_stop',
    'information',
  };

  /// Numéro de rue en tête ou en fin (« 350 5th avenue », « Oranienstraße
  /// 40 »), et mots du nom.
  static ({String? number, List<String> names}) _split(List<String> words) {
    final clean = [
      for (final word in words)
        if (_folded.hasMatch(word)) word,
    ];
    final isNumber = RegExp(r'^\d{1,5}[a-z]?$');
    if (clean.length > 1 && isNumber.hasMatch(clean.first)) {
      return (number: clean.first, names: clean.sublist(1));
    }
    if (clean.length > 1 && isNumber.hasMatch(clean.last)) {
      return (number: clean.last, names: clean.sublist(0, clean.length - 1));
    }
    return (number: null, names: clean);
  }

  static final RegExp _folded = RegExp(r'^[\p{L}\p{N}]+$', unicode: true);

  /// Écritures probables du nom exact : « Trafalgar Square », « Plaza de
  /// España » ne peut venir que d'une saisie accentuée, que la recherche
  /// tolérante rattrape.
  static List<String> _titleVariants(List<String> words) {
    String capital(String word) =>
        word.isEmpty ? word : word[0].toUpperCase() + word.substring(1);
    final title = [
      for (var index = 0; index < words.length; index++)
        index > 0 && _smallWords.contains(words[index])
            ? words[index]
            : capital(words[index]),
    ].join(' ');
    return {
      title,
      title.replaceAllMapped(
        RegExp('[Ss]trasse'),
        (match) => match[0] == 'Strasse' ? 'Straße' : 'straße',
      ),
    }.toList();
  }

  static const _smallWords = {
    'de',
    'du',
    'des',
    'la',
    'le',
    'les',
    'of',
    'the',
    'di',
    'da',
    'do',
    'del',
    'der',
    'die',
    'das',
    'am',
    'an',
    'van',
    'von',
    'y',
    'e',
    'i',
  };

  /// Expression régulière tolérante aux accents, à la casse et aux
  /// séparateurs : « plaza de espana » trouve « Plaza de España ».
  static String _pattern(List<String> words) {
    final buffer = StringBuffer(r'(^|\W)');
    for (var index = 0; index < words.length; index++) {
      if (index > 0) buffer.write(r'\W+');
      final word = words[index];
      for (var at = 0; at < word.length; at++) {
        if (word.startsWith('ss', at)) {
          buffer.write('(ss|ß)');
          at++;
          continue;
        }
        final letter = word[at];
        buffer.write(_letterClasses[letter] ?? letter);
      }
    }
    return buffer.toString();
  }

  static const _letterClasses = {
    'a': '[aàáâãäåāăą]',
    'c': '[cçćč]',
    'd': '[dđď]',
    'e': '[eèéêëēėęě]',
    'g': '[gğ]',
    'i': '[iìíîïīı]',
    'l': '[lł]',
    'n': '[nñńň]',
    'o': '[oòóôõöøōő]',
    'r': '[rř]',
    's': '[sśşšș]',
    't': '[tţťț]',
    'u': '[uùúûüūůű]',
    'y': '[yýÿ]',
    'z': '[zźżž]',
  };

  static String _box(LatLng center, double kilometers) {
    final dLat = kilometers / 111.32;
    final dLon = dLat / math.max(0.2, math.cos(center.latitudeInRad));
    String at(double value) => value.toStringAsFixed(4);
    return 'ST_MakeEnvelope(${at(center.longitude - dLon)},'
        '${at(center.latitude - dLat)},${at(center.longitude + dLon)},'
        '${at(center.latitude + dLat)},4326)';
  }

  /// Écart en degrés de latitude, longitude ramenée à la même échelle.
  static double _degrees(LatLng a, LatLng b) {
    final dy = a.latitude - b.latitude;
    final dx = (a.longitude - b.longitude) * math.cos(a.latitudeInRad);
    return math.sqrt(dx * dx + dy * dy);
  }

  void close() => _network.close();
}
