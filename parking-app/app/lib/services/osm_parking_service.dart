import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../models/city_insights.dart';
import 'network_client.dart';
import 'ttl_cache.dart';

/// Parkings couverts hors voirie relevés dans OpenStreetMap (API Overpass)
/// autour d'un point : ils complètent le jeu de la Ville de Paris, qui ne
/// recense que les parcs concédés (Indigo, Saemes…), avec les parkings
/// privés (Q-Park, Zenpark, hôtels, commerces…).
///
/// Les contributeurs d'OpenStreetMap ne publient presque jamais de tarif :
/// les fiches rendues n'ont donc en général ni prix ni horaires, et
/// l'interface doit le dire (« Tarif non publié ») plutôt que d'en déduire.
class OsmParkingService {
  OsmParkingService({
    http.Client? client,
    String? endpoint,
    String? fallbackEndpoint,
    Duration? timeout,
    Duration cacheTtl = const Duration(hours: 24),
    DateTime Function()? clock,
  }) : _endpoints = _buildEndpoints(endpoint, fallbackEndpoint),
       _network = NetworkClient(
         client: client,
         timeout: timeout ?? AppConfig.overpassTimeout,
       ),
       _cache = TtlCache(ttl: cacheTtl, clock: clock);

  /// Rayon par défaut, en mètres. Volontairement plus court que celui des
  /// parkings de la Ville (1 200 m), de la marge de dédoublonnage au moins :
  /// un parking OpenStreetMap en bord de zone a ainsi toujours sa fiche
  /// officielle dans la zone de la Ville, et n'apparaît pas en double.
  static const int defaultRadiusMeters = 1000;

  static const int minRadiusMeters = 50;
  static const int maxRadiusMeters = 2000;

  final List<Uri> _endpoints;
  final NetworkClient _network;

  /// Un parking ne se construit pas en un jour : 24 h de cache évitent de
  /// réinterroger Overpass à chaque re-sélection de la même destination.
  final TtlCache<String, List<ParkingGarage>> _cache;

  /// Requêtes en cours : Overpass peut mettre plusieurs dizaines de secondes
  /// à répondre, deux demandes identiques partagent le même appel.
  final Map<String, Future<List<ParkingGarage>>> _inFlight = {};

  /// Parkings couverts ouverts au public de passage (ou réservés aux
  /// clients, étiquetés comme tels) dans un rayon de [radiusMeters] autour
  /// de [center], du plus proche au plus éloigné, sans doublon.
  ///
  /// Lève une [NetworkException] typée si Overpass ne répond pas
  /// correctement ; une erreur n'est jamais mise en cache.
  Future<List<ParkingGarage>> fetchParkings(
    LatLng center, {
    int radiusMeters = defaultRadiusMeters,
  }) async {
    if (!center.latitude.isFinite ||
        !center.longitude.isFinite ||
        center.latitude < -90 ||
        center.latitude > 90 ||
        center.longitude < -180 ||
        center.longitude > 180 ||
        radiusMeters < minRadiusMeters ||
        radiusMeters > maxRadiusMeters) {
      throw ArgumentError('Centre ou rayon Overpass invalide');
    }
    final cacheKey =
        '${center.latitude.toStringAsFixed(4)},'
        '${center.longitude.toStringAsFixed(4)},$radiusMeters';
    if (_cache.get(cacheKey) case final cached?) return cached;
    if (_inFlight[cacheKey] case final pending?) return pending;

    final future = _fetch(center, radiusMeters);
    _inFlight[cacheKey] = future;
    try {
      final parkings = await future;
      _cache.set(cacheKey, parkings);
      return parkings;
    } finally {
      if (identical(_inFlight[cacheKey], future)) _inFlight.remove(cacheKey);
    }
  }

  Future<List<ParkingGarage>> _fetch(LatLng center, int radiusMeters) async {
    NetworkException? lastError;
    for (final endpoint in _endpoints) {
      try {
        return await _fetchFrom(endpoint, center, radiusMeters);
      } on NetworkException catch (error) {
        lastError = error;
      }
    }
    throw lastError ?? StateError('Aucun endpoint Overpass configuré');
  }

  Future<List<ParkingGarage>> _fetchFrom(
    Uri endpoint,
    LatLng center,
    int radiusMeters,
  ) async {
    final response = await _network.post(
      endpoint,
      headers: const {'User-Agent': kUserAgent},
      body: {'data': buildQuery(center, radiusMeters)},
    );
    _network.requireSuccess(
      response,
      endpoint,
      acceptedStatusCodes: const {200},
    );
    final data = _network.decodeObject(response, endpoint);
    // Overpass répond 200 même quand la requête a échoué en cours de route
    // (délai ou mémoire dépassés) : il le signale dans `remark`, avec une
    // liste d'éléments vide ou tronquée qu'il ne faut pas prendre pour
    // « aucun parking ».
    final remark = data['remark'];
    if (remark is String && remark.toLowerCase().contains('error')) {
      throw NetworkPayloadException(
        'Requête Overpass interrompue côté serveur',
        uri: endpoint,
        cause: remark,
      );
    }
    final elements = data['elements'];
    if (elements is! List) {
      throw NetworkPayloadException(
        'Le champ elements d’Overpass est invalide',
        uri: endpoint,
      );
    }
    return parseElements(elements, center);
  }

  /// Requête Overpass QL. Le centre est arrondi à 4 décimales (~11 m) : le
  /// rayon se compte en centaines de mètres, la précision du GPS n'apporte
  /// rien au fournisseur.
  ///
  /// - `amenity=parking` souterrain ou à étages, sauf `access=private|no` ;
  /// - `amenity=parking_entrance` seulement si l'accès est explicitement
  ///   ouvert (`yes`, `permissive`) ou réservé aux clients : la plupart des
  ///   entrées cartographiées sont des portes de garages d'immeubles.
  ///
  /// `out center tags` : une position par élément, sans géométrie.
  static String buildQuery(LatLng center, int radiusMeters) {
    final around =
        'around:$radiusMeters,${center.latitude.toStringAsFixed(4)},'
        '${center.longitude.toStringAsFixed(4)}';
    return '''
[out:json][timeout:25];
(
  nwr($around)["amenity"="parking"]["parking"~"^(underground|multi-storey)\$"]["access"!~"^(private|no)\$"];
  node($around)["amenity"="parking_entrance"]["access"~"^(yes|permissive|customers)\$"];
);
out center tags;
''';
  }

  /// Convertit les éléments bruts d'Overpass en parkings, du plus proche au
  /// plus éloigné de [center]. Fonction pure : un élément malformé ou non
  /// accessible au public est ignoré, jamais fatal.
  ///
  /// Un même ouvrage est souvent cartographié plusieurs fois (le parking,
  /// ses entrées, parfois deux fiches) : une seule est gardée, la plus
  /// renseignée, l'ouvrage lui-même passant avant ses entrées.
  static List<ParkingGarage> parseElements(
    List<Object?> elements,
    LatLng center,
  ) {
    final candidates = <_Candidate>[];
    for (final raw in elements) {
      if (raw is! Map) continue;
      try {
        final element = raw.cast<String, dynamic>();
        final garage = ParkingGarage.fromOsmElement(element);
        if (garage == null) continue;
        final tags = element['tags'];
        candidates.add(
          _Candidate(
            garage,
            distance: garage.distanceTo(center),
            isEntrance: tags is Map && tags['amenity'] == 'parking_entrance',
            isNamed: tags is Map && tags['name'] != null,
          ),
        );
      } catch (_) {
        // La factory est défensive ; ce filet garantit qu'un élément
        // inattendu ne fait jamais échouer toute la source.
        continue;
      }
    }
    candidates.sort((a, b) {
      if (a.isEntrance != b.isEntrance) return a.isEntrance ? 1 : -1;
      final byDetail = b.detail.compareTo(a.detail);
      return byDetail != 0 ? byDetail : a.distance.compareTo(b.distance);
    });
    final kept = <_Candidate>[];
    for (final candidate in candidates) {
      if (kept.any((k) => k.garage.isSameFacilityAs(candidate.garage))) {
        continue;
      }
      kept.add(candidate);
    }
    kept.sort((a, b) => a.distance.compareTo(b.distance));
    return List.unmodifiable([for (final candidate in kept) candidate.garage]);
  }

  static List<Uri> _buildEndpoints(String? endpoint, String? fallbackEndpoint) {
    final primary = parseHttpEndpoint(
      endpoint ?? AppConfig.overpassUrl,
      configName: 'OVERPASS_URL',
    );
    // Même règle qu'`OverpassService` : un endpoint explicitement injecté
    // est isolé ; le secours ne s'active que pour la configuration
    // embarquée, et seulement s'il a été configuré.
    final fallbackRaw =
        fallbackEndpoint ??
        (endpoint == null ? AppConfig.overpassFallbackUrl : '');
    if (fallbackRaw.trim().isEmpty) return [primary];
    final fallback = parseHttpEndpoint(
      fallbackRaw,
      configName: 'OVERPASS_FALLBACK_URL',
    );
    return fallback == primary ? [primary] : [primary, fallback];
  }

  void close() => _network.close();

  void dispose() => close();
}

/// Parking candidat, avec de quoi choisir la meilleure fiche d'un ouvrage
/// cartographié plusieurs fois.
class _Candidate {
  _Candidate(
    this.garage, {
    required this.distance,
    required this.isEntrance,
    required bool isNamed,
  }) : detail =
           (isNamed ? 2 : 0) +
           [
             garage.operatorName,
             garage.totalSpaces,
             garage.url,
             garage.hoursLabel,
             garage.heightLimitCm,
             garage.phone,
             garage.address,
           ].nonNulls.length;

  final ParkingGarage garage;
  final double distance;
  final bool isEntrance;

  /// Nombre d'informations utiles portées par la fiche.
  final int detail;
}
