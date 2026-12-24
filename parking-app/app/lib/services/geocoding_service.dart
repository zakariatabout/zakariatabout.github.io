import 'dart:async';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../l10n/l10n.dart';
import '../models/geocoding_result.dart';
import 'network_client.dart';
import 'osm_place_search.dart';
import 'readable_name.dart';
import 'text_fold.dart';
import 'ttl_cache.dart';
import 'world_city_index.dart';

export '../models/geocoding_result.dart';

/// Recherche d'adresses et de lieux, partout dans le monde.
///
/// - Grandes villes : annuaire embarqué, sans réseau.
/// - France : API officielle IGN Géoplateforme (adresses BAN et lieux).
/// - Ailleurs : Photon (OpenStreetMap). S'il ne répond pas, la ville citée ou
///   la ville où l'on se trouve est cherchée directement dans OpenStreetMap.
///
/// Une position n'est envoyée qu'arrondie à 0,1° (environ 11 km) : elle ne
/// sert qu'à préférer la rue de Rivoli de Paris à celle de Lille.
///
/// Les anciens endpoints IGN `completion` et Nominatim restent parsés
/// uniquement lorsqu'ils sont explicitement injectés pour une migration.
class GeocodingService {
  GeocodingService({
    http.Client? client,
    String? endpoint,
    String? worldEndpoint,
    Duration? timeout,
    this.worldTimeout = const Duration(seconds: 4),
    this._cities,
    OsmPlaceSearch? placeSearch,
    DateTime Function()? clock,
  }) : _endpoint = parseHttpEndpoint(
         endpoint ?? AppConfig.resolvedGeocodingSearchUrl,
         configName: 'GEOCODING_SEARCH_URL',
       ),
       _worldEndpoint = parseHttpEndpoint(
         worldEndpoint ?? AppConfig.photonSearchUrl,
         configName: 'PHOTON_SEARCH_URL',
       ),
       _network = NetworkClient(
         client: client,
         timeout: timeout ?? AppConfig.networkTimeout,
       ),
       // Une saisie n'attend pas : une seule tentative, puis le secours.
       _worldNetwork = NetworkClient(
         client: client,
         timeout: worldTimeout,
         maxGetRetries: 0,
       ),
       _places = placeSearch ?? OsmPlaceSearch(client: client),
       _clock = clock ?? DateTime.now {
    _cache = TtlCache(ttl: const Duration(minutes: 10), clock: _clock);
  }

  final Uri _endpoint;
  final Uri _worldEndpoint;
  final NetworkClient _network;
  final NetworkClient _worldNetwork;
  final OsmPlaceSearch _places;
  final WorldCityIndex? _cities;
  final DateTime Function() _clock;
  final Duration worldTimeout;
  late final TtlCache<String, List<GeocodingResult>> _cache;

  WorldCityIndex get _index => _cities ?? WorldCityIndex.shared;

  static const _paris = LatLng(48.8566, 2.3522);
  static const _maxResults = 8;

  /// Après un échec, le moteur mondial est laissé tranquille ce temps-là :
  /// chaque lettre tapée ne doit pas attendre un service en panne.
  static const worldPause = Duration(minutes: 2);
  DateTime? _worldPausedUntil;

  /// Vrai si la dernière recherche avait besoin du moteur mondial et qu'il
  /// n'a pas répondu : l'écran propose alors de préciser la ville ou de
  /// toucher la carte.
  bool get worldSearchUnavailable => _worldSearchUnavailable;
  bool _worldSearchUnavailable = false;

  /// Grandes villes que désigne probablement une saisie en cours, sans aucun
  /// appel réseau : elles s'affichent dès la frappe.
  List<GeocodingResult> suggestCities(String query, {LatLng? near}) {
    final anchor = coarse(near ?? _paris);
    final home = _index.areaOf(anchor)?.countryCode;
    return [
      for (final item in _index.suggest(query, near: anchor))
        if (item.isProminent(homeCountry: home)) _cityResult(item.city),
    ];
  }

  static GeocodingResult _cityResult(WorldCity city) => GeocodingResult(
    displayName: city.displayName,
    location: city.location,
    kind: GeocodingKind.city,
  );

  /// Lieux répondant à [rawQuery], les plus probables d'abord. [near] est la
  /// position autour de laquelle on cherche ; Paris par défaut.
  Future<List<GeocodingResult>> search(String rawQuery, {LatLng? near}) async {
    // L'API IGN exige 3 à 200 caractères commençant par une lettre ou un
    // chiffre et répond 400 sinon. Une saisie comme « &é rue… » (pavé
    // numérique AZERTY sans majuscule) n'est pas une panne réseau : on la
    // nettoie, et faute de texte exploitable on ne cherche simplement pas.
    var query = rawQuery.trim().replaceFirst(
      RegExp(r'^[^\p{L}\p{N}]+', unicode: true),
      '',
    );
    if (query.length > 200) query = query.substring(0, 200);
    _worldSearchUnavailable = false;
    if (query.length < 3) return const [];
    if (_isLegacyEndpoint) return _searchLegacy(query);

    final anchor = coarse(near ?? _paris);
    final key = '${foldText(query)}@${anchor.latitude},${anchor.longitude}';
    final cached = _cache.get(key);
    if (cached != null) return cached;
    final results = await _searchEverywhere(query, anchor);
    // Un résultat amputé d'un service en panne n'est pas gardé.
    if (!_worldSearchUnavailable && results.isNotEmpty) {
      _cache.set(key, results);
    }
    return results;
  }

  /// Position arrondie envoyée aux moteurs de recherche. À Paris, le centre
  /// de la ville : la requête ne dit rien de plus que « à Paris ».
  static LatLng coarse(LatLng position) {
    if ((position.latitude - _paris.latitude).abs() < 0.06 &&
        (position.longitude - _paris.longitude).abs() < 0.12) {
      return _paris;
    }
    double round(double value) => (value * 10).roundToDouble() / 10;
    return LatLng(
      round(position.latitude).clamp(-90, 90),
      round(position.longitude).clamp(-180, 180),
    );
  }

  Future<List<GeocodingResult>> _searchEverywhere(
    String query,
    LatLng anchor,
  ) async {
    final words = foldedWords(query);
    final mention = _index.mentionedIn(query);
    final homeArea = _index.areaOf(anchor);
    final fromFrance = homeArea == null
        ? anchor == _paris
        : homeArea.countryCode == 'FR';
    final abroad = mention == null
        ? !fromFrance
        : mention.city.countryCode != 'FR';
    final suggestions = _index.suggest(query, near: anchor);
    List<_Candidate> pick({required bool prominent}) => [
      for (final item in suggestions)
        if (item.isProminent(homeCountry: homeArea?.countryCode) == prominent)
          _Candidate(_cityResult(item.city), words: words, complete: true),
    ];
    final cities = pick(prominent: true);
    final otherCities = pick(prominent: false);
    // « londres », « barcel… » : l'annuaire répond déjà, sans le moteur
    // mondial. L'IGN n'ajoute que les communes homonymes (Vienne, Valence).
    final isCityQuery = cities.isNotEmpty;

    Object? failure;
    Future<List<_Candidate>> france(LatLng near) async {
      try {
        return await _searchFrance(query, words, near);
      } catch (error) {
        failure = error;
        return const [];
      }
    }

    if (isCityQuery) {
      final french = fromFrance ? await france(anchor) : const <_Candidate>[];
      final merged = _merge([
        cities,
        if (abroad && mention != null)
          french.where((item) => item.isTown && item.exact)
        else
          french.where((item) => item.complete || item.score >= _fairScore),
        otherCities,
      ]);
      if (merged.isEmpty && failure != null) throw failure!;
      return merged;
    }

    if (abroad) {
      final target = mention?.city ?? homeArea;
      final (world, french) = await (
        _searchWorld(
          query,
          words,
          near: mention == null ? anchor : coarse(mention.city.location),
          city: target,
          cityWords: mention?.rest ?? words,
        ),
        fromFrance ? france(anchor) : Future.value(const <_Candidate>[]),
      ).wait;
      var results = _merge([
        world,
        french.where((item) => item.strong),
        otherCities,
        if (mention != null)
          [_Candidate(_cityResult(mention.city), words: words)],
      ]);
      if (results.isEmpty && !fromFrance) {
        results = _merge([(await france(anchor)).where((item) => item.strong)]);
      }
      if (results.isEmpty && failure != null) throw failure!;
      return results;
    }

    final near = mention == null ? anchor : coarse(mention.city.location);
    final french = await france(near);
    final good = [
      for (final item in french)
        if (item.complete || item.score >= _fairScore) item,
    ];
    // Une réponse française suffit si c'est une rue, si sa ville est citée, ou
    // si elle porte à peu près le nom cherché tout près d'ici. Sinon, le lieu
    // voulu est peut-être ailleurs : « central park » n'est pas une résidence
    // de Pontault-Combault.
    final settled = good.any(
      (item) =>
          item.strong &&
          (mention != null ||
              _namesAStreet(words) ||
              (item.startsAsAsked && item.isNear(near))),
    );
    if (settled) return _merge([good, otherCities]);
    final world = await _searchWorld(query, words, near: near);
    final results = _merge([
      good.where((item) => item.exact && item.isNear(near)),
      world.where((item) => item.exact),
      good.where((item) => item.strong && item.isNear(near)),
      world,
      good,
      otherCities,
    ]);
    if (results.isEmpty && failure != null) throw failure!;
    return results;
  }

  /// Seuil au-dessous duquel une réponse IGN incomplète n'a plus de rapport
  /// avec la question (mesuré : « 350 5th avenue new york » → « Avenue de
  /// New York 75116 Paris » à 0,52).
  static const _fairScore = 0.55;

  static const _streetWords = {
    'rue', 'avenue', 'av', 'ave', 'boulevard', 'bd', 'blvd', 'place', 'pl', //
    'quai', 'impasse', 'allee', 'allees', 'chemin', 'route', 'square', //
    'cours', 'passage', 'villa', 'cite', 'faubourg', 'fbg', 'esplanade', //
    'promenade', 'mail', 'sentier', 'venelle', 'voie', 'residence', //
  };

  static bool _namesAStreet(List<String> words) =>
      words.any(_streetWords.contains);

  /// Réunit des groupes déjà classés, sans doublon.
  static List<GeocodingResult> _merge(Iterable<Iterable<_Candidate>> groups) {
    final kept = <_Candidate>[];
    for (final group in groups) {
      for (final item in group) {
        if (kept.length >= _maxResults) break;
        if (kept.any(item.isSameAs)) continue;
        kept.add(item);
      }
    }
    return List.unmodifiable([for (final item in kept) item.result]);
  }

  // ── France : IGN Géoplateforme ───────────────────────────────────────────

  Future<List<_Candidate>> _searchFrance(
    String query,
    List<String> words,
    LatLng near,
  ) async {
    final uri = _endpoint.replace(
      queryParameters: {
        'q': query,
        // L'API accepte cette liste CSV et renvoie dans un seul appel les
        // adresses BAN et les lieux/POI IGN. Cela couvre aussi bien « 10 rue
        // de Rivoli » que « Tour Eiffel » sans doubler le quota.
        'index': 'address,poi',
        'limit': '6',
        'lat': '${near.latitude}',
        'lon': '${near.longitude}',
      },
    );
    final response = await _network.get(uri, headers: _headers);
    _network.requireSuccess(response, uri, acceptedStatusCodes: const {200});
    final decoded = _network.decodeJson(response, uri);
    try {
      final payload = (decoded as Map).cast<String, dynamic>();
      final features = payload['features'] as List? ?? const [];
      final candidates = [
        for (final raw in features) ?_parseFrench(raw, words),
      ];
      // « louvre » : le musée avant la commune de Louvres. Les lieux-dits et
      // les ruines passent après les vraies adresses.
      int tier(_Candidate item) => item.isMinor
          ? 2
          : item.isWhole
          ? 0
          : 1;
      return [
        for (var level = 0; level < 3; level++)
          ...candidates.where((item) => tier(item) == level),
      ];
    } catch (error) {
      throw NetworkPayloadException(
        'Résultat IGN invalide',
        uri: uri,
        cause: error,
      );
    }
  }

  static _Candidate? _parseFrench(Object? raw, List<String> words) {
    if (raw is! Map) return null;
    final properties = raw['properties'];
    final location = _pointOf(raw);
    if (properties is! Map || location == null) return null;
    final data = properties.cast<String, dynamic>();
    final rawName =
        _firstText(data['name']) ??
        _firstText(data['toponym']) ??
        _firstText(data['label']);
    if (rawName == null) return null;
    final name = _capitalized(rawName);
    final type = _firstText(data['type']);
    final categories = [
      if (data['category'] case final List<dynamic> list)
        for (final value in list)
          if (value is String) value,
    ];
    if (categories.contains('gare fret uniquement')) return null;
    final isTown =
        type == 'municipality' ||
        categories.contains('commune') ||
        categories.contains('administratif');
    final postcode = _firstText(data['postcode']);
    final city = _townName(data['city']);
    final department = _department(data['context']);
    final place = [?postcode, ?city].join(' ');
    final displayName = [
      name,
      if (isTown)
        if (department != null && department != name) department else ?postcode
      else if (place.isNotEmpty)
        place,
    ].join(', ');
    final isPoi = data['_type'] == 'poi';
    final isMinor =
        type == 'locality' ||
        categories.any(
          (value) => value.startsWith('lieu-dit') || value == 'ruines',
        );
    final nameWords = foldedWords(name);
    final placeWords = [
      ...nameWords,
      ?postcode,
      if (city != null) ...foldedWords(city),
      if (department != null) ...foldedWords(department),
    ];
    final complete = containsAllWords(words, placeWords);
    final score = switch (data['score'] ?? data['_score']) {
      final num value => value.toDouble(),
      _ => 1.0,
    };
    return _Candidate(
      GeocodingResult(
        displayName: displayName,
        location: location,
        kind: isTown
            ? GeocodingKind.city
            : isPoi
            ? _frenchKind(categories)
            : type == 'housenumber'
            ? GeocodingKind.address
            : GeocodingKind.street,
      ),
      words: words,
      complete: complete,
      isWhole: words.every(placeWords.contains),
      strong:
          complete &&
          !isMinor &&
          score >= 0.6 &&
          // « Londrès 29520 Saint-Thois » est rangé parmi les rues : un nom
          // d'un seul mot n'est pas une rue.
          (isTown || isPoi || nameWords.length > 1),
      isMinor: isMinor,
      isTown: isTown,
      score: score,
    );
  }

  static GeocodingKind _frenchKind(List<String> categories) {
    for (final value in categories) {
      if (value.startsWith('gare') || value.startsWith('station de')) {
        return GeocodingKind.station;
      }
      if (value.startsWith('aéro')) return GeocodingKind.airport;
      if (value == 'parking') return GeocodingKind.parking;
    }
    return GeocodingKind.place;
  }

  /// « 95, Val-d'Oise, Île-de-France » → « Val-d'Oise ».
  static String? _department(Object? context) {
    if (context is! String) return null;
    final parts = context.split(',');
    return parts.length < 2 ? null : parts[1].trim();
  }

  /// La commune plutôt que son arrondissement, déjà dit par le code postal.
  static String? _townName(Object? value) {
    if (value is List) {
      final names = value.whereType<String>().where((name) => name.isNotEmpty);
      for (final name in names) {
        if (!name.contains('Arrondissement')) return name;
      }
      return names.firstOrNull?.split(' ').first;
    }
    return _firstText(value);
  }

  // ── Monde : Photon, puis OpenStreetMap ───────────────────────────────────

  Future<List<_Candidate>> _searchWorld(
    String query,
    List<String> words, {
    required LatLng near,
    WorldCity? city,
    List<String> cityWords = const [],
  }) async {
    final pausedUntil = _worldPausedUntil;
    if (pausedUntil == null || !_clock().isBefore(pausedUntil)) {
      try {
        final found = await _searchPhoton(query, words, near);
        _worldPausedUntil = null;
        return found;
      } on NetworkException {
        _worldPausedUntil = _clock().add(worldPause);
      }
    }
    if (city != null && cityWords.isNotEmpty) {
      try {
        final found = await _places.search(
          cityWords,
          city: city,
          fullQuery: query,
        );
        if (found.isNotEmpty) {
          return [
            for (final result in found)
              _Candidate(result, words: cityWords, complete: true),
          ];
        }
      } on NetworkException {
        // Le message ci-dessous dit déjà quoi faire.
      }
    }
    _worldSearchUnavailable = true;
    return const [];
  }

  Future<List<_Candidate>> _searchPhoton(
    String query,
    List<String> words,
    LatLng near,
  ) async {
    final features = await _askPhoton(query, near, language: _photonLanguage);
    // À Dubaï ou à Séoul, un lieu sans nom traduit revient dans l'écriture
    // du pays : on demande alors son nom anglais, que l'on sait lire.
    final english = <String, Map<Object?, Object?>>{};
    if (!hasForeignScript(query) && features.take(5).any(_isUnreadable)) {
      try {
        for (final raw in await _askPhoton(query, near, language: 'en')) {
          if (_objectId(raw) case final id?) {
            english[id] = (raw as Map)['properties'] as Map;
          }
        }
      } on NetworkException {
        // Faute de mieux, l'écriture du pays.
      }
    }
    final candidates = <_Candidate>[];
    final addresses = <String, LatLng>{};
    for (final raw in features) {
      final candidate = _parseWorld(raw, words, english: english);
      if (candidate == null) continue;
      // L'Empire State Building et les dix radios logées au même numéro : une
      // seule destination.
      final address = _addressKey(raw);
      final place = candidate.result.location;
      if (address != null) {
        final known = addresses[address];
        if (known != null && _Candidate._kilometers(known, place) < 0.12) {
          continue;
        }
        addresses[address] = place;
      }
      candidates.add(candidate);
    }
    // Un arrêt de bus ou une station de vélos ne passe pas avant le lieu.
    return [
      ...candidates.where((item) => !item.isMinor),
      ...candidates.where((item) => item.isMinor),
    ];
  }

  /// Photon ne traduit que dans trois langues ; pour les autres, les noms du
  /// pays, ceux des panneaux.
  static String get _photonLanguage => switch (appLanguage) {
    AppLanguage.french ||
    AppLanguage.english ||
    AppLanguage.german => appLanguage.code,
    _ => 'default',
  };

  Future<List<Object?>> _askPhoton(
    String query,
    LatLng near, {
    required String language,
  }) async {
    final uri = _worldEndpoint.replace(
      queryParameters: {
        'q': query,
        'limit': '7',
        'lang': language,
        'lat': '${near.latitude}',
        'lon': '${near.longitude}',
        // Part de la notoriété face à la distance, et rayon du voisinage :
        // depuis Paris, « central park » mène à New York et non à un bar ;
        // depuis Berlin, « bahnhofstrasse » reste à Berlin (mesuré).
        'location_bias_scale': '0.6',
        'zoom': '12',
      },
    );
    final response = await _worldNetwork.get(uri, headers: _headers);
    _worldNetwork.requireSuccess(
      response,
      uri,
      acceptedStatusCodes: const {200},
    );
    final decoded = _worldNetwork.decodeJson(response, uri);
    if (decoded is! Map || decoded['features'] is! List) {
      throw NetworkPayloadException('Résultat Photon invalide', uri: uri);
    }
    return decoded['features'] as List;
  }

  static bool _isUnreadable(Object? raw) {
    if (raw is! Map || raw['properties'] is! Map) return false;
    final name = _firstText((raw['properties'] as Map)['name']);
    return name != null && latinPart(name) == null;
  }

  /// Identité d'un objet OpenStreetMap, la même dans toutes les langues.
  static String? _objectId(Object? raw) {
    if (raw is! Map || raw['properties'] is! Map) return null;
    final properties = raw['properties'] as Map;
    final id = properties['osm_id'];
    return id is num ? '${properties['osm_type']}$id' : null;
  }

  static String? _addressKey(Object? raw) {
    if (raw is! Map || raw['properties'] is! Map) return null;
    final properties = raw['properties'] as Map;
    final number = _firstText(properties['housenumber']);
    final street = _firstText(properties['street']);
    return number == null || street == null
        ? null
        : foldText('$number $street');
  }

  static _Candidate? _parseWorld(
    Object? raw,
    List<String> words, {
    Map<String, Map<Object?, Object?>> english = const {},
  }) {
    if (raw is! Map) return null;
    final properties = raw['properties'];
    final location = _pointOf(raw);
    if (properties is! Map || location == null) return null;
    final inEnglish = english[_objectId(raw)];
    // « 彌敦道 Nathan Road » se réduit à « Nathan Road ».
    String? text(String key) {
      final value = _firstText(properties[key]);
      return latinPart(value) ??
          latinPart(_firstText(inEnglish?[key])) ??
          value;
    }

    final key = text('osm_key');
    final value = text('osm_value');
    // Un pays ou une région n'est pas une destination.
    if (const {
      'country',
      'state',
      'region',
      'county',
      'continent',
      'province',
    }.contains(value)) {
      return null;
    }
    final isTown =
        key == 'place' &&
        const {'city', 'town', 'village', 'municipality'}.contains(value);
    final number = text('housenumber');
    final street = text('street');
    final name = text('name');
    final city = text('city') ?? text('county') ?? text('state');
    final code = text('countrycode');
    final district = text('district') ?? text('locality');
    // « Burj Khalifa, شارع الشيخ محمد بن راشد 1 » : une précision illisible
    // n'en est pas une. L'adresse seule, elle, garde son écriture.
    bool isReadable(String? value) => value != null && !hasForeignScript(value);
    final readable = isReadable(name);
    final displayName = GeocodingResult.compose(
      name: name,
      houseNumber: number,
      street: readable && !isReadable(street) ? null : street,
      postcode: text('postcode'),
      district: isTown || (readable && !isReadable(district)) ? null : district,
      city: isTown ? text('state') : city,
      // « États-Unis » plutôt que « États-Unis d'Amérique ».
      country: countryName(code) ?? text('country'),
      countryCode: code,
    );
    if (displayName == null) return null;
    return _Candidate(
      GeocodingResult(
        displayName: displayName,
        location: location,
        kind: switch ((key, value)) {
          _ when isTown => GeocodingKind.city,
          ('aeroway', _) => GeocodingKind.airport,
          ('railway' || 'public_transport', _) => GeocodingKind.station,
          ('amenity', 'parking' || 'parking_entrance') => GeocodingKind.parking,
          ('highway', _) => GeocodingKind.street,
          _ when name == null && number != null => GeocodingKind.address,
          _ => GeocodingKind.place,
        },
      ),
      words: words,
      complete: true,
      strong: true,
      isTown: isTown,
      isMinor:
          (name != null && !readable && !words.any(hasForeignScript)) ||
          const {
            'bus_stop',
            'stop',
            'stop_position',
            'platform',
            'subway_entrance',
            'bicycle_rental',
            'bicycle_parking',
            'atm',
            'vending_machine',
          }.contains(value),
    );
  }

  // ── Anciens endpoints injectés ───────────────────────────────────────────

  bool get _isLegacyNominatim =>
      _endpoint.host.toLowerCase().contains('nominatim');
  bool get _isLegacyCompletion =>
      _endpoint.path.toLowerCase().contains('/completion');
  bool get _isLegacyEndpoint => _isLegacyNominatim || _isLegacyCompletion;

  Future<List<GeocodingResult>> _searchLegacy(String query) async {
    final nominatim = _isLegacyNominatim;
    final uri = _endpoint.replace(
      queryParameters: nominatim
          ? {
              'q': query,
              'format': 'jsonv2',
              'limit': '6',
              'addressdetails': '0',
              'accept-language': appLanguage.code,
            }
          : {
              'text': query,
              'type': 'StreetAddress',
              'maximumResponses': '6',
              'bbox': '2.224,48.815,2.469,48.902',
            },
    );
    final response = await _network.get(uri, headers: _headers);
    _network.requireSuccess(response, uri, acceptedStatusCodes: const {200});
    final decoded = _network.decodeJson(response, uri);
    try {
      if (nominatim) {
        return [
          for (final raw in decoded as List)
            if (raw is Map)
              GeocodingResult(
                displayName: raw['display_name'] as String,
                location: LatLng(
                  double.parse(raw['lat'] as String),
                  double.parse(raw['lon'] as String),
                ),
              ),
        ];
      }
      final payload = (decoded as Map).cast<String, dynamic>();
      if (payload['status'] != 'OK') {
        throw const FormatException('Statut IGN différent de OK');
      }
      return [
        for (final raw in payload['results'] as List? ?? const [])
          if (raw is Map && raw['x'] is num && raw['y'] is num)
            GeocodingResult(
              displayName:
                  (raw['fulltext'] ?? raw['label'] ?? raw['name']) as String,
              location: LatLng(
                (raw['y'] as num).toDouble(),
                (raw['x'] as num).toDouble(),
              ),
            ),
      ];
    } catch (error) {
      throw NetworkPayloadException(
        nominatim ? 'Résultat Nominatim invalide' : 'Résultat IGN invalide',
        uri: uri,
        cause: error,
      );
    }
  }

  static const _headers = {...kIdentity, 'Accept': 'application/json'};

  static LatLng? _pointOf(Map<Object?, Object?> feature) {
    final geometry = feature['geometry'];
    if (geometry is! Map) return null;
    final coordinates = geometry['coordinates'];
    if (coordinates is! List || coordinates.length < 2) return null;
    final longitude = coordinates[0];
    final latitude = coordinates[1];
    if (longitude is! num || latitude is! num) return null;
    if (latitude.abs() > 90 || longitude.abs() > 180) return null;
    return LatLng(latitude.toDouble(), longitude.toDouble());
  }

  static String? _firstText(Object? value) {
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (value is List) {
      for (final item in value) {
        if (item is String && item.trim().isNotEmpty) return item.trim();
      }
    }
    return null;
  }

  static String _capitalized(String value) =>
      value.isEmpty ? value : value[0].toUpperCase() + value.substring(1);

  void close() {
    _network.close();
    _worldNetwork.close();
    _places.close();
  }

  void dispose() => close();
}

/// Résultat en cours de classement.
class _Candidate {
  _Candidate(
    this.result, {
    required List<String> words,
    this.complete = false,
    this.isWhole = false,
    this.strong = false,
    this.isMinor = false,
    this.isTown = false,
    this.score = 1,
  }) : _query = words.join(' ');

  final GeocodingResult result;
  final String _query;

  /// Tous les mots cherchés y figurent, le dernier parfois seulement commencé.
  final bool complete;

  /// Tous les mots cherchés y figurent en entier.
  final bool isWhole;

  /// Réponse complète et digne de foi : inutile de chercher ailleurs.
  final bool strong;

  /// Lieu-dit, ruine : rarement une destination.
  final bool isMinor;
  final bool isTown;
  final double score;

  late final String title = foldText(result.title);

  /// Le titre est exactement ce qui a été cherché.
  bool get exact => title == _query;

  /// Le titre commence par ce qui a été cherché.
  bool get startsAsAsked => title.startsWith(_query);

  bool isNear(LatLng point) =>
      _kilometers(result.location, point) <= _nearKilometers;

  static const _nearKilometers = 60.0;

  bool isSameAs(_Candidate other) {
    if (title != other.title) return false;
    final bothTowns =
        result.kind == GeocodingKind.city &&
        other.result.kind == GeocodingKind.city;
    return _kilometers(result.location, other.result.location) <=
        (bothTowns ? 15 : 1.2);
  }

  static double _kilometers(LatLng a, LatLng b) {
    const kilometersPerDegree = 111.32;
    final dy = a.latitude - b.latitude;
    var dLon = (a.longitude - b.longitude).abs();
    if (dLon > 180) dLon = 360 - dLon;
    final dx = dLon * math.cos((a.latitudeInRad + b.latitudeInRad) / 2);
    return math.sqrt(dx * dx + dy * dy) * kilometersPerDegree;
  }
}
