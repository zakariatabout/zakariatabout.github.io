import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;

/// Configuration du backend communautaire Supabase de ParkRadar.
///
/// Les valeurs sont injectées à la compilation :
///   flutter build web --dart-define=SUPABASE_URL=https://xxxx.supabase.co \
///                     --dart-define=SUPABASE_ANON_KEY=eyJ...
///
/// Les valeurs ne suffisent pas à prouver que le backend est opérationnel :
/// le déploiement doit aussi passer `verify_backend.sh`.
class AppConfig {
  /// Version affichée dans l'app. Doit rester égale à celle de pubspec.yaml
  /// (un test le vérifie).
  static const String appVersion = '1.7.0';

  // Valeurs par défaut = projet Supabase de ParkRadar. La clé "publishable"
  // est publique par conception. Son inclusion n'est sûre que si Edge, RPC,
  // RLS et cron ont été déployés et vérifiés ; elle permet aux archives Xcode
  // de configurer le client sans --dart-define.
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://xkhsvwqzuzmrvdrghshv.supabase.co',
  );
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_KmxkQQjvFmvblhBX3WBwHw__of4oMsF',
  );

  static bool get communityEnabled =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  // Endpoints publics remplaçables par environnement, sans modifier le code.
  // Les valeurs sont des URLs complètes (sauf OSRM : racine du profil route).
  static const String parisDataBaseUrl = String.fromEnvironment(
    'PARIS_DATA_BASE_URL',
    defaultValue: 'https://opendata.paris.fr/api/explore/v2.1/catalog/datasets',
  );
  static const String geocodingSearchUrl = String.fromEnvironment(
    'GEOCODING_SEARCH_URL',
    defaultValue: 'https://data.geopf.fr/geocodage/search',
  );
  static const String _legacyNominatimSearchUrl = String.fromEnvironment(
    'NOMINATIM_SEARCH_URL',
  );

  /// Base OpenStreetMap mondiale interrogée en SQL (Postpass, Geofabrik) :
  /// rues, parkings et bornes autour d'une destination. Service public « au
  /// mieux », prévu pour un usage modéré : pour une diffusion large, héberger
  /// sa propre instance et la donner ici.
  static const String postpassUrl = String.fromEnvironment(
    'POSTPASS_URL',
    defaultValue: 'https://postpass.geofabrik.de/api/interpreter',
  );

  /// Instance Overpass contractuelle ou autohébergée : renseignée, elle
  /// remplace Postpass. Vide par défaut — l'instance publique
  /// overpass-api.de déconseille l'usage par des applications et répond
  /// « saturée » aux heures chargées.
  static const String overpassUrl = String.fromEnvironment('OVERPASS_URL');

  /// Secours quand la source ci-dessus est en panne ou tarde : les instances
  /// Overpass de dresel.systems, une par continent (`{region}`, voir
  /// `OsmRegion`). Usage libre, même commercial ; prévenir l'exploitant avant
  /// une diffusion large. Vide : pas de secours.
  static const String overpassBackupUrl = String.fromEnvironment(
    'OVERPASS_BACKUP_URL',
    defaultValue: 'https://ovp.dresel.systems/{region}/interpreter',
  );

  /// Recherche mondiale de lieux (Photon, données OpenStreetMap). Usage
  /// raisonnable seulement, même remarque que pour [postpassUrl].
  static const String photonSearchUrl = String.fromEnvironment(
    'PHOTON_SEARCH_URL',
    defaultValue: 'https://photon.komoot.io/api/',
  );
  static const String osrmDrivingBaseUrl = String.fromEnvironment(
    'OSRM_DRIVING_BASE_URL',
    defaultValue: 'https://router.project-osrm.org/route/v1/driving',
  );

  /// Vitesse permise et tunnels le long d'un itinéraire (Valhalla, serveur
  /// public de l'association FOSSGIS, comme pour OSRM). Une demande par
  /// itinéraire ; l'exploitant souhaite être prévenu avant une diffusion
  /// large. Vide : ni limitation ni tunnel lus d'avance.
  static const String roadRulesUrl = String.fromEnvironment(
    'ROAD_RULES_URL',
    defaultValue: 'https://valhalla1.openstreetmap.de/trace_attributes',
  );

  /// Chemins à pied, le long des rues et des passages (même serveur). Vide :
  /// la flèche montre la voiture à vol d'oiseau.
  static const String walkingRouteUrl = String.fromEnvironment(
    'WALKING_ROUTE_URL',
    defaultValue: 'https://valhalla1.openstreetmap.de/route',
  );

  /// Autres chemins possibles vers le même but, demandés quand on ouvre la vue
  /// d'ensemble d'un trajet (même serveur). Vide : l'itinéraire suivi reste le
  /// seul montré.
  static const String routeOptionsUrl = String.fromEnvironment(
    'ROUTE_OPTIONS_URL',
    defaultValue: 'https://valhalla1.openstreetmap.de/route',
  );

  /// Template OSM « standard » (criard, très détaillé). Conservé comme
  /// référence : quand il est actif, l'app applique un filtre de couleur
  /// pour l'adoucir ; les fonds pré-stylés (CARTO, Stadia) n'en ont pas
  /// besoin.
  static const String osmStandardTileTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  /// Fond raster de repli (web, tests, styles vectoriels indisponibles) :
  /// tuiles OSM standard, adoucies ou assombries par [ParkRadarMapFilters].
  /// Les fonds CARTO sans clé renvoient désormais une tuile filigranée
  /// « API KEY REQUIRED » : ils ne peuvent plus servir de défaut. Pour une
  /// diffusion à fort trafic, injecter un fournisseur contractuel via ces
  /// variables (la politique d'usage de tile.openstreetmap.org exclut les
  /// gros volumes).
  static const String mapTileUrlTemplate = String.fromEnvironment(
    'MAP_TILE_URL_TEMPLATE',
    defaultValue: osmStandardTileTemplate,
  );

  /// Template dédié au thème sombre, en paire avec le clair.
  /// Vide (défaut) = on réutilise le template clair, assombri par filtre.
  static const String _mapTileUrlTemplateDark = String.fromEnvironment(
    'MAP_TILE_URL_TEMPLATE_DARK',
  );
  static String get mapTileUrlTemplateDark => _mapTileUrlTemplateDark.isEmpty
      ? mapTileUrlTemplate
      : _mapTileUrlTemplateDark;
  static const String mapTileAttribution = String.fromEnvironment(
    'MAP_TILE_ATTRIBUTION',
    defaultValue: '© contributeurs OpenStreetMap',
  );

  // ── Rendu vectoriel (VectorTileLayer GPU, styles ParkRadar) ─────────────
  /// Tuiles vectorielles OpenFreeMap : gratuites, sans clé, usage commercial
  /// autorisé, schéma OpenMapTiles.
  ///
  /// L'URL des tuiles est VERSIONNÉE (…/planet/20261101_080013_pt/{z}/…) et
  /// change à chaque import hebdomadaire : l'ancienne forme non versionnée
  /// `…/planet/{z}/{x}/{y}.pbf` répond 200 avec un corps VIDE
  /// (`x-ofm-debug: empty tile wildcard`), donc une carte unie sans erreur.
  /// L'app lit donc ce TileJSON au démarrage pour obtenir le gabarit courant.
  static const String vectorTileJsonUrl = String.fromEnvironment(
    'VECTOR_TILEJSON_URL',
    defaultValue: 'https://tiles.openfreemap.org/planet',
  );

  /// Gabarit explicite (fournisseur contractuel ou autohébergé). Vide
  /// (défaut) = résolu depuis [vectorTileJsonUrl]. Seuls {z} {x} {y} sont
  /// substitués. Le maxzoom réel du tileset planet est 14.
  static const String vectorTileUrlTemplate = String.fromEnvironment(
    'VECTOR_TILE_URL_TEMPLATE',
  );

  /// 'vector' (défaut) = fond vectoriel GPU stylé ParkRadar.
  /// 'raster' = repli CARTO actuel (TileLayer), strictement inchangé.
  /// Ex. : flutter run --dart-define=MAP_RENDERER=raster
  static const String mapRenderer = String.fromEnvironment(
    'MAP_RENDERER',
    defaultValue: 'vector',
  );
  static bool get useVectorRenderer => mapRenderer != 'raster';

  /// Attribution du fond vectoriel (obligation OSM + mention OpenFreeMap).
  static const String vectorTileAttribution = String.fromEnvironment(
    'VECTOR_TILE_ATTRIBUTION',
    // OpenFreeMap exige « © OpenMapTiles » et « OpenStreetMap » (la mention
    // « OpenFreeMap », facultative, figure dans « À propos »).
    defaultValue: '© OpenMapTiles · © OpenStreetMap',
  );

  /// Recette uniquement : ajoute une durée « 1 min » à la feuille « Fin du
  /// ticket », pour vérifier un rappel sans attendre une demi-heure.
  /// Jamais activé dans un build normal.
  static const bool debugShortTimer = bool.fromEnvironment('DEBUG_SHORT_TIMER');

  /// Mode démonstration : rejoue un trajet au simulateur pour montrer le
  /// guidage sans rouler. Actif par défaut sur le web et en développement ;
  /// masqué dans les builds natifs de production, sauf
  /// `--dart-define=ENABLE_SIMULATION=true`.
  static const String _simulation = String.fromEnvironment('ENABLE_SIMULATION');
  static bool get simulationEnabled =>
      _simulation.isEmpty ? (kIsWeb || kDebugMode) : _simulation == 'true';

  static const int networkTimeoutSeconds = int.fromEnvironment(
    'NETWORK_TIMEOUT_SECONDS',
    defaultValue: 30,
  );
  static const int overpassTimeoutSeconds = int.fromEnvironment(
    'OVERPASS_TIMEOUT_SECONDS',
    defaultValue: 18,
  );
  static const int communityTimeoutSeconds = int.fromEnvironment(
    'COMMUNITY_TIMEOUT_SECONDS',
    defaultValue: 12,
  );
  static const int communityEventTtlMinutes = int.fromEnvironment(
    'COMMUNITY_EVENT_TTL_MINUTES',
    defaultValue: 15,
  );
  static const int communityRetentionHours = int.fromEnvironment(
    'COMMUNITY_RETENTION_HOURS',
    defaultValue: 24,
  );
  static const int communityPollIntervalSeconds = int.fromEnvironment(
    'COMMUNITY_POLL_INTERVAL_SECONDS',
    defaultValue: 20,
  );
  static const bool communityLegacyFallback = bool.fromEnvironment(
    'COMMUNITY_LEGACY_FALLBACK',
    // Fail closed by default: the legacy table exposes unaggregated reports.
    // It may only be re-enabled during a short, controlled migration.
    defaultValue: false,
  );
  static const String communityReportUrl = String.fromEnvironment(
    'COMMUNITY_REPORT_URL',
  );
  static const int parisDataMaxPages = int.fromEnvironment(
    'PARIS_DATA_MAX_PAGES',
    defaultValue: 100,
  );

  static Duration get networkTimeout =>
      Duration(seconds: networkTimeoutSeconds.clamp(1, 120));
  static Duration get overpassTimeout =>
      Duration(seconds: overpassTimeoutSeconds.clamp(5, 60));
  static Duration get communityTimeout =>
      Duration(seconds: communityTimeoutSeconds.clamp(1, 60));
  static Duration get communityEventTtl =>
      Duration(minutes: communityEventTtlMinutes.clamp(1, 60));
  static Duration get communityRetention =>
      Duration(hours: communityRetentionHours.clamp(1, 168));
  static Duration get communityPollInterval =>
      Duration(seconds: communityPollIntervalSeconds.clamp(5, 300));

  /// Un ancien endpoint Nominatim explicitement injecté reste utilisable le
  /// temps d'une migration. Sans define, la recherche adresse + lieu passe
  /// par l'API officielle IGN Géoplateforme.
  static String get resolvedGeocodingSearchUrl =>
      _legacyNominatimSearchUrl.isNotEmpty
      ? _legacyNominatimSearchUrl
      : geocodingSearchUrl;
}

/// Adresse de l'app, sous laquelle elle se présente aux services publics.
const String kClientId = 'zakariatabout.github.io/parking';

/// L'app dans un navigateur : c'est elle qu'ouvre un lien envoyé à un proche.
const String kWebAppUrl = 'https://$kClientId/';

/// En-tête d'identification des appels publics (notamment Overpass).
const String kUserAgent =
    'ParkRadar/${AppConfig.appVersion} (https://$kClientId)';

/// De quoi se présenter aux services publics. Un navigateur s'annonce
/// lui-même : Safari et Firefox enverraient ce nom comme un en-tête à part,
/// et les services qui ne l'attendent pas (Paris Data, OSRM…) refuseraient
/// alors toute la demande.
const Map<String, String> kIdentity = kIsWeb ? {} : {'User-Agent': kUserAgent};
