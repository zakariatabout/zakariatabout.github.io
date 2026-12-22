import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../models/city_insights.dart';
import 'network_client.dart';
import 'osm_area_service.dart';
import 'osm_garage_parser.dart';
import 'paris_parking_service.dart';
import 'ttl_cache.dart';

/// Données de quartier autour d'une destination, lues dans les jeux
/// officiels de Paris Data (Opendatasoft Explore API v2.1). Les parkings
/// couverts de la Ville (parcs concédés) sont complétés par les parkings
/// privés d'OpenStreetMap, via [OsmAreaService].
///
/// [fetchInsights] est tolérant : il n'échoue jamais et liste les sources en
/// panne dans `unavailableSources`. Les méthodes par source lèvent au
/// contraire une [NetworkException] typée, pour la télémétrie et les tests.
///
/// Hors de Paris, aucune requête n'est émise.
class ParisCityDataService {
  ParisCityDataService({
    http.Client? client,
    String? baseUrl,
    Duration? timeout,
    Duration cacheTtl = const Duration(minutes: 10),
    Duration liveCacheTtl = const Duration(seconds: 90),
    DateTime Function()? clock,
    OsmAreaService? osmArea,
    this.osmPatience = defaultOsmPatience,
  }) : _baseUri = parseHttpEndpoint(
         baseUrl ?? AppConfig.parisDataBaseUrl,
         configName: 'PARIS_DATA_BASE_URL',
       ),
       _network = NetworkClient(
         client: client,
         timeout: timeout ?? AppConfig.networkTimeout,
       ),
       _clock = clock ?? DateTime.now,
       _cache = TtlCache(ttl: cacheTtl, maxEntries: 256, clock: clock),
       _liveCache = TtlCache(ttl: liveCacheTtl, clock: clock),
       // Par défaut, le service OpenStreetMap partage le client HTTP injecté
       // (les tests restent hermétiques) mais garde son propre délai, plus
       // long que celui de Paris Data.
       _osmArea = osmArea ?? OsmAreaService(client: client, clock: clock),
       _ownsOsmArea = osmArea == null;

  // Rayons de recherche par défaut, en mètres.
  static const int defaultGarageRadiusMeters = 1200;
  static const int defaultChargingRadiusMeters = 500;
  static const int defaultRoadworkRadiusMeters = 700;
  static const int defaultMarketRadiusMeters = 400;
  static const int defaultMeterRadiusMeters = 250;

  /// Nombre d'horodateurs conservés (les plus proches).
  static const int defaultMaxMeters = 5;

  /// Parkings privés d'OpenStreetMap : rayon plus court que celui de la
  /// Ville, pour qu'un parking en bord de zone ait toujours sa fiche
  /// officielle dans la zone de la Ville (pas de doublon en lisière).
  static const int defaultPrivateGarageRadiusMeters =
      OsmAreaService.facilityRadiusMeters;

  /// Temps laissé à OpenStreetMap par [fetchInsights] avant de rendre les
  /// données de la Ville sans lui : c'est un service partagé, qui peut être
  /// lent. La fiche de destination n'attend pas.
  static const Duration defaultOsmPatience = Duration(seconds: 3);

  static const garagesDataset = 'stationnement-en-ouvrage';
  static const chargingDataset =
      'belib-points-de-recharge-pour-vehicules-electriques-'
      'disponibilite-temps-reel';
  static const roadworksDataset = 'chantiers-perturbants';
  static const tariffDataset =
      'stationnement-sur-voie-publique-zones-tarifaires';
  static const marketsDataset = 'marches-decouverts';
  static const limitedTrafficDataset = 'ztl';
  static const parisRespireDataset = 'secteurs-paris-respire';
  static const residentialDataset =
      'stationnement-sur-voie-publique-secteurs-residentiels';
  static const metersDataset = 'horodateurs-mobiliers';

  // Seuls les champs utiles sont demandés : `geo_shape` (polygones lourds)
  // sert de filtre côté serveur mais n'est jamais téléchargé.
  static const _garageFields =
      'id,nom,adresse,url,type_usagers,gratuit,nb_places,nb_pmr,'
      'nb_voitures_electriques,nb_2_rm,nb_velo,hauteur_max,'
      // Grille horaire voiture, du palier le plus court au plus long.
      'tf_15mn_e,tf_30mn_e,tarif_1h,tf_1h30_e,tarif_2h,tarif_3h,tarif_4h,'
      'tf_7h_e,tf_8h_e,tf_9h_e,tf_10h_e,tf_11h_e,tf_12h_e,tarif_24h,'
      // Grille horaire deux-roues motorisé et tarif Pass 2RM.
      'tf_15mn_mo,tf_30mn_mo,tmoto_1ehe,tf_24h_mot,pass_2rm_1h,'
      'abo_resident,abo_non_resident,date_th,'
      'horaire_na,deleg,tel,mis_a_jour,parc_relai,info,geo_point_2d';
  static const _chargingFields =
      'id_pdc,statut_pdc,last_updated,adresse_station,coordonneesxy';
  static const _roadworkFields =
      'identifiant,voie,objet,description,precision_localisation,'
      'date_debut,date_fin,impact_circulation,impact_circulation_detail,'
      'niveau_perturbation,statut,geo_point_2d';
  static const _tariffFields =
      'zone,'
      'vis_vl_h1_lv,vis_vl_h2_lv,vis_vl_h3_lv,'
      'vis_vl_h4_lv,vis_vl_h5_lv,vis_vl_h6_lv,'
      'vis_vl_h1_s,vis_vl_h2_s,vis_vl_h3_s,'
      'vis_vl_h4_s,vis_vl_h5_s,vis_vl_h6_s,'
      'vis_2rm_h1_lv,vis_2rm_h2_lv,vis_2rm_h3_lv,'
      'vis_2rm_h4_lv,vis_2rm_h5_lv,vis_2rm_h6_lv,'
      'vis_2rm_h1_s,vis_2rm_h2_s,vis_2rm_h3_s,'
      'vis_2rm_h4_s,vis_2rm_h5_s,vis_2rm_h6_s,'
      'vis_suv_h1,vis_suv_h2,vis_suv_h3,vis_suv_h4,vis_suv_h5,vis_suv_h6';
  static const _marketFields =
      'id_marche,nom_court,nom_long,produit,localisation,jours_tenue,'
      'lundi,mardi,mercredi,jeudi,vendredi,samedi,dimanche,'
      'h_deb_sem_1,h_fin_sem_1,h_deb_sam,h_fin_sam,h_deb_dim,h_fin_dim,'
      'geo_point_2d,geo_shape';
  static const _limitedTrafficFields = 'id,arrete,url_arrete';
  static const _parisRespireFields =
      'nom,type_secteurs,jours,horaires_annee,periode_estivale,'
      'horaires_ete,dates_specifiques,url';
  static const _residentialFields = 'nom';
  static const _meterFields =
      'numhoro,adresse,regime,acces_pmr,paiement,tarifhor_voiture,'
      'tarifhor_2r,geo_point_2d';

  /// Taille de page maximale acceptée par l'API.
  static const int _pageSize = 100;

  final Uri _baseUri;
  final NetworkClient _network;
  final DateTime Function() _clock;

  /// Parkings privés d'OpenStreetMap ; fermé avec ce service seulement s'il
  /// a été créé ici.
  final OsmAreaService _osmArea;
  final bool _ownsOsmArea;

  /// Temps laissé à OpenStreetMap par [fetchInsights] (voir
  /// [defaultOsmPatience]).
  final Duration osmPatience;

  /// Référentiels peu mouvants (parkings, chantiers, zones, marchés…).
  final TtlCache<String, _CachedValue> _cache;

  /// Disponibilité Belib' : temps réel, donc durée de vie courte.
  final TtlCache<String, _CachedValue> _liveCache;

  /// Requêtes en cours, pour ne pas télécharger deux fois la même réponse
  /// quand deux appels identiques se chevauchent.
  final Map<String, Future<Object?>> _inFlight = {};

  /// Charge toutes les sources en parallèle. N'échoue JAMAIS : une source en
  /// panne est listée dans `unavailableSources` et son champ reste vide.
  Future<CityInsights> fetchInsights(LatLng center) async {
    if (!ParisParkingService.isInParis(center)) {
      return const CityInsights.empty();
    }
    final unavailable = <CityDataSource>{};
    Future<T> guarded<T>(
      CityDataSource source,
      Future<T> Function() load,
      T fallback,
    ) async {
      try {
        return await load();
      } catch (_) {
        unavailable.add(source);
        return fallback;
      }
    }

    // Les neuf chargements démarrent ici, avant le premier `await`.
    final garages = guarded(
      CityDataSource.garages,
      () => fetchGarages(center),
      const <ParkingGarage>[],
    );
    // OpenStreetMap est gardé à part : sa panne ou sa lenteur ne retire rien
    // aux parkings de la Ville. Passé le délai de patience, l'agrégat part
    // sans lui ; l'appel se poursuit et alimente le cache, pour la prochaine
    // sélection de la même destination.
    final osmGarages =
        guarded(
          CityDataSource.osmGarages,
          () => fetchPrivateGarages(center),
          const <ParkingGarage>[],
        ).timeout(
          osmPatience,
          onTimeout: () {
            unavailable.add(CityDataSource.osmGarages);
            return const <ParkingGarage>[];
          },
        );
    final charging = guarded(
      CityDataSource.charging,
      () => fetchChargingStations(center),
      const <ChargingStation>[],
    );
    final roadworks = guarded(
      CityDataSource.roadworks,
      () => fetchRoadworks(center),
      const <Roadwork>[],
    );
    final tariff = guarded<StreetParkingTariff?>(
      CityDataSource.tariff,
      () => fetchTariff(center),
      null,
    );
    // Un complément : sans lui, la zone de la destination reste connue.
    final allTariffs = fetchTariffs().onError(
      (_, _) => const <StreetParkingTariff>[],
    );
    final markets = guarded(
      CityDataSource.markets,
      () => fetchMarkets(center),
      const <StreetMarket>[],
    );
    final restrictedZones = guarded(
      CityDataSource.restrictedZones,
      () => fetchRestrictedZones(center),
      const <RestrictedZone>[],
    );
    final residentialSector = guarded<String?>(
      CityDataSource.residentialSector,
      () => fetchResidentialSector(center),
      null,
    );
    final meters = guarded(
      CityDataSource.meters,
      () => fetchMeters(center),
      const <ParkingMeter>[],
    );

    final here = await tariff;
    return CityInsights(
      garages: mergeGarages(await garages, await osmGarages, origin: center),
      chargingStations: await charging,
      roadworks: await roadworks,
      tariff: here,
      otherTariffs: [
        for (final other in await allTariffs)
          if (other.zone != here?.zone) other,
      ],
      markets: await markets,
      restrictedZones: await restrictedZones,
      residentialSector: await residentialSector,
      meters: await meters,
      // Lu après tous les `await` : l'ensemble est alors complet.
      unavailableSources: Set.unmodifiable(unavailable),
      fetchedAt: _clock(),
    );
  }

  /// Parkings en ouvrage de la Ville dans le rayon, du plus proche au plus
  /// éloigné (abonnés compris : filtrer avec `isPublic`). Les parkings
  /// privés d'OpenStreetMap sont rendus par [fetchPrivateGarages] ;
  /// [fetchInsights] réunit les deux sans doublon.
  Future<List<ParkingGarage>> fetchGarages(
    LatLng center, {
    int radiusMeters = defaultGarageRadiusMeters,
  }) async {
    if (!ParisParkingService.isInParis(center)) return const [];
    _requirePositive(radiusMeters, 'radiusMeters');
    return _cached(
      _cache,
      _key(garagesDataset, center, radiusMeters),
      () async {
        final records = await _fetchRecords(
          garagesDataset,
          where: _withinDistance('geo_point_2d', center, radiusMeters),
          select: _garageFields,
        );
        final garages = _parse(records, ParkingGarage.fromRecord);
        return _sortedByDistance(garages, (g) => g.distanceTo(center));
      },
    );
  }

  /// Parkings couverts privés relevés dans OpenStreetMap (hors concession
  /// de la Ville), du plus proche au plus éloigné. Ils peuvent doublonner
  /// ceux de [fetchGarages] : voir `mergeGarages`. Presque aucun ne publie
  /// de tarif.
  Future<List<ParkingGarage>> fetchPrivateGarages(
    LatLng center, {
    int radiusMeters = defaultPrivateGarageRadiusMeters,
  }) async {
    if (!ParisParkingService.isInParis(center)) return const [];
    _requirePositive(radiusMeters, 'radiusMeters');
    return OsmGarageParser.parse(
      await _osmArea.fetch(center),
      center,
      coveredOnly: true,
      radiusMeters: radiusMeters,
    );
  }

  /// Stations Belib' dans le rayon, agrégées par adresse, de la plus proche
  /// à la plus éloignée. Donnée temps réel : cache court.
  Future<List<ChargingStation>> fetchChargingStations(
    LatLng center, {
    int radiusMeters = defaultChargingRadiusMeters,
  }) async {
    if (!ParisParkingService.isInParis(center)) return const [];
    _requirePositive(radiusMeters, 'radiusMeters');
    return _cached(
      _liveCache,
      _key(chargingDataset, center, radiusMeters),
      () async {
        final records = await _fetchRecords(
          chargingDataset,
          where: _withinDistance('coordonneesxy', center, radiusMeters),
          select: _chargingFields,
          // Jeu rafraîchi en continu : un ordre stable évite qu'un point soit
          // compté deux fois (ou oublié) entre deux pages.
          orderBy: 'id_pdc',
        );
        final points = _parse(records, ChargingPoint.fromRecord);
        return _sortedByDistance(
          ChargingStation.fromPoints(points),
          (station) => station.distanceTo(center),
        );
      },
    );
  }

  /// Chantiers perturbants actifs le jour parisien de [at] (par défaut :
  /// maintenant), du plus proche au plus éloigné.
  Future<List<Roadwork>> fetchRoadworks(
    LatLng center, {
    int radiusMeters = defaultRoadworkRadiusMeters,
    DateTime? at,
  }) async {
    if (!ParisParkingService.isInParis(center)) return const [];
    _requirePositive(radiusMeters, 'radiusMeters');
    // Le cache garde tous les chantiers du rayon : le filtre de date est
    // réappliqué à chaque lecture.
    final all = await _cached(
      _cache,
      _key(roadworksDataset, center, radiusMeters),
      () async {
        final records = await _fetchRecords(
          roadworksDataset,
          // Filtre sur l'emprise : un chantier long reste visible même si
          // son centre est hors du rayon.
          where: _withinDistance('geo_shape', center, radiusMeters),
          select: _roadworkFields,
        );
        final roadworks = _parse(records, Roadwork.fromRecord);
        return _sortedByDistance(roadworks, (r) => r.distanceTo(center));
      },
    );
    final day = at ?? _clock();
    return List.unmodifiable(all.where((r) => r.isActiveOn(day)));
  }

  /// Grille tarifaire visiteur de la zone contenant [point] ; `null` si le
  /// point n'est dans aucune zone publiée.
  Future<StreetParkingTariff?> fetchTariff(LatLng point) async {
    if (!ParisParkingService.isInParis(point)) return null;
    return _cached(_cache, _key(tariffDataset, point), () async {
      final records = await _fetchRecords(
        tariffDataset,
        where: _intersects(point),
        select: _tariffFields,
        maxRecords: 2,
      );
      final tariffs = _parse(records, StreetParkingTariff.fromRecord);
      return tariffs.isEmpty ? null : tariffs.first;
    });
  }

  /// Grilles de toutes les zones tarifaires de la ville. La demande ne dit
  /// rien de la destination.
  Future<List<StreetParkingTariff>> fetchTariffs() =>
      _cached(_cache, tariffDataset, () async {
        final records = await _fetchRecords(
          tariffDataset,
          where: 'zone is not null',
          select: _tariffFields,
          maxRecords: 10,
        );
        return _parse(records, StreetParkingTariff.fromRecord);
      });

  /// Marchés découverts dans le rayon, du plus proche au plus éloigné (tous
  /// jours confondus : voir `nextSession`).
  Future<List<StreetMarket>> fetchMarkets(
    LatLng center, {
    int radiusMeters = defaultMarketRadiusMeters,
  }) async {
    if (!ParisParkingService.isInParis(center)) return const [];
    _requirePositive(radiusMeters, 'radiusMeters');
    return _cached(
      _cache,
      _key(marketsDataset, center, radiusMeters),
      () async {
        final records = await _fetchRecords(
          marketsDataset,
          where: _withinDistance('geo_shape', center, radiusMeters),
          select: _marketFields,
        );
        final markets = _parse(records, StreetMarket.fromRecord);
        return _sortedByDistance(markets, (m) => m.distanceToFootprint(center));
      },
    );
  }

  /// Zones à circulation restreinte contenant [point] : zone à trafic limité
  /// puis secteurs Paris Respire. Échoue si l'un des deux jeux est en panne.
  Future<List<RestrictedZone>> fetchRestrictedZones(LatLng point) async {
    if (!ParisParkingService.isInParis(point)) return const [];
    final limitedTraffic = _cached(
      _cache,
      _key(limitedTrafficDataset, point),
      () async => _parse(
        await _fetchRecords(
          limitedTrafficDataset,
          where: _intersects(point),
          select: _limitedTrafficFields,
          maxRecords: 5,
        ),
        RestrictedZone.fromLimitedTrafficRecord,
      ),
    );
    final parisRespire = _cached(
      _cache,
      _key(parisRespireDataset, point),
      () async => _parse(
        await _fetchRecords(
          parisRespireDataset,
          where: _intersects(point),
          select: _parisRespireFields,
          maxRecords: 20,
        ),
        RestrictedZone.fromParisRespireRecord,
      ),
    );
    // Future.wait relaie la première erreur typée et absorbe l'autre : aucune
    // erreur asynchrone ne reste sans destinataire.
    final results = await Future.wait([limitedTraffic, parisRespire]);
    return List.unmodifiable([...results[0], ...results[1]]);
  }

  /// Nom du secteur de stationnement résidentiel contenant [point]
  /// (« 4E », « 20M »…) ; `null` si le point n'est dans aucun secteur.
  Future<String?> fetchResidentialSector(LatLng point) async {
    if (!ParisParkingService.isInParis(point)) return null;
    return _cached(_cache, _key(residentialDataset, point), () async {
      final records = await _fetchRecords(
        residentialDataset,
        where: _intersects(point),
        select: _residentialFields,
        maxRecords: 2,
      );
      for (final record in records) {
        final name = record['nom'];
        if (name is String && name.trim().isNotEmpty) return name.trim();
      }
      return null;
    });
  }

  /// Les [maxResults] horodateurs les plus proches dans le rayon. Attention :
  /// jeu daté (dernière publication en février 2024).
  Future<List<ParkingMeter>> fetchMeters(
    LatLng center, {
    int radiusMeters = defaultMeterRadiusMeters,
    int maxResults = defaultMaxMeters,
  }) async {
    if (!ParisParkingService.isInParis(center)) return const [];
    _requirePositive(radiusMeters, 'radiusMeters');
    _requirePositive(maxResults, 'maxResults');
    return _cached(
      _cache,
      _key(metersDataset, center, radiusMeters, maxResults),
      () async {
        final records = await _fetchRecords(
          metersDataset,
          where: _withinDistance('geo_point_2d', center, radiusMeters),
          select: _meterFields,
          // Tri côté serveur : la troncature garde bien les plus proches.
          orderBy: 'distance(geo_point_2d, ${_geomPoint(center)})',
          maxRecords: maxResults,
        );
        final meters = _parse(records, ParkingMeter.fromRecord);
        return _sortedByDistance(meters, (m) => m.distanceTo(center));
      },
    );
  }

  void close() {
    _network.close();
    if (_ownsOsmArea) _osmArea.close();
  }

  void dispose() => close();

  // ── Requêtes ────────────────────────────────────────────────────────────

  /// Point arrondi à ~11 m : les rayons vont de 250 m à 1,2 km, la
  /// précision du GPS n'apporte rien au fournisseur.
  static String _geomPoint(LatLng point) =>
      "geom'POINT(${point.longitude.toStringAsFixed(4)} "
      "${point.latitude.toStringAsFixed(4)})'";

  static String _withinDistance(String field, LatLng center, int radius) =>
      'within_distance($field, ${_geomPoint(center)}, ${radius}m)';

  static String _intersects(LatLng point) =>
      'intersects(geo_shape, ${_geomPoint(point)})';

  /// Clé de cache : le centre est quantifié à ~11 m (4 décimales) pour
  /// absorber le bruit de géocodage sans servir un autre quartier.
  static String _key(String dataset, LatLng center, [int? a, int? b]) =>
      '$dataset|${center.latitude.toStringAsFixed(4)},'
      '${center.longitude.toStringAsFixed(4)}|$a|$b';

  static void _requirePositive(int value, String name) {
    if (value <= 0) {
      throw ArgumentError.value(value, name, 'doit être positif');
    }
  }

  /// Télécharge toutes les pages d'une requête et retourne les lignes
  /// brutes. Lève une [NetworkException] typée ; jamais de liste partielle.
  Future<List<Map<String, dynamic>>> _fetchRecords(
    String dataset, {
    required String where,
    required String select,
    String? orderBy,
    int? maxRecords,
  }) async {
    final recordsUri = _baseUri.replace(
      path:
          '${_baseUri.path.replaceFirst(RegExp(r'/$'), '')}/'
          '$dataset/records',
    );
    final records = <Map<String, dynamic>>[];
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
      final remaining = maxRecords == null ? _pageSize : maxRecords - offset;
      if (remaining <= 0) break;
      final currentPageSize = remaining < _pageSize ? remaining : _pageSize;
      final uri = recordsUri.replace(
        queryParameters: {
          'where': where,
          'select': select,
          'order_by': ?orderBy,
          'limit': '$currentPageSize',
          'offset': '$offset',
        },
      );

      final response = await _network.get(
        uri,
        headers: const {'User-Agent': kUserAgent},
      );
      _network.requireSuccess(response, uri, acceptedStatusCodes: const {200});
      final data = _network.decodeObject(response, uri);
      final rawResults = data['results'];
      if (rawResults is! List) {
        throw NetworkPayloadException(
          'Le champ results de Paris Data est invalide',
          uri: uri,
        );
      }
      final countValue = data['total_count'];
      if (countValue is num) totalCount = countValue.toInt();

      for (final raw in rawResults) {
        // Une ligne qui n'est pas un objet JSON est ignorée, pas fatale.
        if (raw is Map<String, dynamic>) records.add(raw);
      }

      final received = rawResults.length;
      offset += received;
      page++;
      if (received == 0 || received < currentPageSize) break;
      if (totalCount != null && offset >= totalCount) break;
    }
    return records;
  }

  /// Convertit les lignes en modèles ; une ligne malformée est ignorée.
  static List<T> _parse<T>(
    List<Map<String, dynamic>> records,
    T? Function(Map<String, dynamic> record) fromRecord,
  ) {
    final parsed = <T>[];
    for (final record in records) {
      try {
        final value = fromRecord(record);
        if (value != null) parsed.add(value);
      } catch (_) {
        // Les factories sont défensives ; ce filet garantit qu'une ligne
        // inattendue ne fait jamais échouer toute la source.
        continue;
      }
    }
    return parsed;
  }

  static List<T> _sortedByDistance<T extends Object>(
    List<T> items,
    double Function(T item) distanceOf,
  ) {
    final distances = {for (final item in items) item: distanceOf(item)};
    final sorted = [...items]
      ..sort((a, b) => distances[a]!.compareTo(distances[b]!));
    return List.unmodifiable(sorted);
  }

  /// Sert la valeur en cache, sinon charge et mémorise. Seules les réponses
  /// complètes et valides sont mémorisées : une erreur relance toujours un
  /// vrai téléchargement.
  Future<T> _cached<T>(
    TtlCache<String, _CachedValue> cache,
    String key,
    Future<T> Function() load,
  ) async {
    if (cache.get(key) case final hit?) return hit.value as T;
    if (_inFlight[key] case final pending?) return await pending as T;
    final future = load();
    _inFlight[key] = future;
    try {
      final value = await future;
      cache.set(key, _CachedValue(value));
      return value;
    } finally {
      if (identical(_inFlight[key], future)) _inFlight.remove(key);
    }
  }
}

/// Enveloppe de cache : distingue « valeur nulle mémorisée » (point hors de
/// toute zone) de « absent du cache ».
class _CachedValue {
  const _CachedValue(this.value);

  final Object? value;
}
