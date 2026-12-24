import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../l10n/l10n.dart';
import '../models/parking_spot.dart';
import '../config.dart';
import '../controllers/destination_view.dart';
import '../controllers/parking_map_controller.dart';
import '../controllers/stay_options.dart';
import '../controllers/street_options.dart';
import '../controllers/walk_controller.dart';
import '../design_system/design_system.dart';
import '../map/place_layers.dart';
import '../map/scene_layers.dart';
import '../map/silent_tiles.dart';
import '../map/vector_base_map.dart';
import '../models/city_insights.dart';
import '../models/saved_place.dart';
import '../models/shared_place.dart';
import '../models/street_source.dart';
import '../navigation/dead_reckoning.dart';
import '../navigation/maneuver.dart';
import '../navigation/nav_pose_animator.dart';
import '../navigation/parking_detector.dart';
import '../navigation/route_options.dart';
import '../navigation/route_simulator.dart';
import '../navigation/speed_reader.dart';
import '../navigation/speed_unit.dart';
import '../navigation/tour_progress.dart';
import '../scene3d/city_scene.dart';
import '../scene3d/city_scene_controller.dart';
import '../scene3d/drive_camera.dart';
import '../scene3d/flat_view.dart';
import '../scene3d/scene_camera.dart';
import '../scene3d/scene_palette.dart';
import '../services/app_settings_store.dart';
import '../services/cities/city_rules_service.dart';
import '../services/community_service.dart';
import '../services/compass.dart';
import '../services/curb_spot_rules.dart';
import '../services/flutter_test_environment.dart';
import '../services/garage_summary.dart';
import '../services/geocoding_service.dart';
import '../services/haptics_service.dart';
import '../services/launch_requests.dart';
import '../services/live_status.dart';
import '../services/location_service.dart';
import '../services/map_camera_animator.dart';
import '../services/osm_area_service.dart';
import '../services/paris_city_data_service.dart';
import '../services/paris_parking_rules.dart';
import '../services/paris_parking_service.dart';
import '../services/paris_time.dart';
import '../services/parked_curb.dart';
import '../services/parking_reminder_service.dart';
import '../services/parking_session_store.dart';
import '../services/parking_timer_store.dart';
import '../services/probability_calibrator.dart';
import '../services/probability_engine.dart';
import '../services/readable_name.dart';
import '../services/road_rules_service.dart';
import '../services/route_options_service.dart';
import '../services/route_progress_tracker.dart';
import '../services/routing_service.dart';
import '../services/saved_places_store.dart';
import '../services/share_sheet.dart';
import '../services/place_context.dart';
import '../services/search_outcome_store.dart';
import '../services/street_names.dart';
import '../services/street_photos.dart';
import '../services/street_rules_service.dart';
import '../services/trip_store.dart';
import '../services/voice_guidance_service.dart';
import '../services/walking.dart';
import '../services/walking_route_service.dart';
import '../services/world_city_data_service.dart';
import '../services/world_city_index.dart';
import '../widgets/park_about_sheet.dart';
import '../widgets/park_arrival_sheet.dart';
import '../widgets/park_compass_needle.dart';
import '../widgets/park_curb_spots.dart';
import '../widgets/park_destination_panel.dart';
import '../widgets/park_garage_sheet.dart';
import '../widgets/park_insights.dart';
import '../widgets/park_motion.dart';
import '../widgets/park_modal_sheet.dart';
import '../widgets/park_nav_banner.dart';
import '../widgets/park_nav_bottom_bar.dart';
import '../widgets/park_onboarding_sheet.dart';
import '../widgets/park_parked_card.dart';
import '../widgets/park_route_tag.dart';
import '../widgets/park_search_list.dart';
import '../widgets/park_settings_sheet.dart';
import '../widgets/park_shared_car_panel.dart';
import '../widgets/park_sheet_parts.dart';
import '../widgets/nav_countdown.dart';
import '../widgets/park_voice_sheet.dart';
import '../widgets/park_speedometer.dart';
import '../widgets/park_station_sheet.dart';
import '../widgets/park_stay_sheet.dart';
import '../widgets/park_street_photo.dart';
import '../widgets/park_trip_details.dart';
import '../widgets/park_vehicle_arrow.dart';
import '../widgets/park_walk_panel.dart';
import '../widgets/park_welcome_panel.dart';
import '../widgets/widgets.dart';

enum _ParkingSaveMode { deviceOnly, shareZone }

/// Expérience cartographique principale de ParkRadar.
///
/// [ParkingMapController] reste l'unique source de vérité produit. Les seuls
/// états locaux concernent le rendu de la carte, le suivi GPS et le HUD de
/// navigation. Le constructeur injectable permet de tester l'écran sans GPS
/// ni appels réseau.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    this.controller,
    this.locationService,
    this.parkingSessionStore,
    this.speechEngine,
    this.calibrator,
    this.clock,
    this.timerStore,
    this.reminderScheduler,
    this.settingsStore,
    this.savedPlacesStore,
    this.scene,
    this.detectParking = ParkingDetector.new,
    this.compass,
    this.fetchWalkingRoute,
    this.launchRequests,
    this.sharedPlaces,
    this.shareSheet,
    this.streetPhotos,
    this.tripStore,
    this.liveStatus,
    this.onSettings,
  });

  final ParkingMapController? controller;
  final LocationService? locationService;
  final ParkingSessionStore? parkingSessionStore;

  /// Minuteur de stationnement (défaut : stockage local de l'appareil).
  final ParkingTimerStore? timerStore;

  /// Rappels de fin de ticket (défaut : notifications locales natives).
  final ParkingReminderScheduler? reminderScheduler;

  /// Réglages (défaut : stockage local de l'appareil).
  final AppSettingsStore? settingsStore;

  /// Appelé à chaque réglage : l'app en suit la langue et les distances.
  final ValueChanged<AppSettings>? onSettings;

  /// Lieux enregistrés (défaut : stockage local de l'appareil).
  final SavedPlacesStore? savedPlacesStore;

  /// Moteur vocal injectable pour les tests (défaut : TTS de la plateforme).
  final SpeechEngine? speechEngine;

  /// Ville en relief (défaut : tuiles d'OpenFreeMap, sauf sous `flutter test`).
  final CitySceneController? scene;

  /// Ce qui comprend, à chaque trajet, qu'on vient de se garer.
  final ParkingDetector Function(DateTime start) detectParking;

  /// Boussole (défaut : celle du téléphone, sauf sous `flutter test`).
  final Compass? compass;

  /// Chemins à pied (défaut : le service public de FOSSGIS).
  final WalkingRouteFetcher? fetchWalkingRoute;

  /// Ce qu'on demande depuis l'icône de l'app ou à Siri (défaut : le
  /// téléphone, sauf sous `flutter test`).
  final LaunchRequests? launchRequests;

  /// Lieux reçus d'un proche dans un lien (défaut : aucun).
  final Stream<SharedPlace>? sharedPlaces;

  /// Ce qui envoie un message (défaut : la feuille de partage du téléphone).
  final ShareSheet? shareSheet;

  /// La rue en photo (défaut : celles du téléphone, s'il en a).
  final StreetPhotos? streetPhotos;

  /// Trajet en cours, à reprendre si l'app s'est fermée (défaut : stockage
  /// local de l'appareil).
  final TripStore? tripStore;

  /// Trajet et fin du ticket, sur l'écran verrouillé (défaut : le téléphone,
  /// sauf sous `flutter test`).
  final LiveStatus? liveStatus;

  /// Calibrateur de probabilité appliqué au moteur de prédiction quand
  /// l'écran construit son propre contrôleur (chargé par [CalibrationStore]
  /// au démarrage). Ignoré si un contrôleur est injecté.
  final ProbabilityCalibrator? calibrator;

  /// Heure à laquelle se lisent les règles et les tickets (défaut : celle du
  /// téléphone). Les mesures du GPS se datent à part.
  final DateTime Function()? clock;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with TickerProviderStateMixin {
  static const _parisCenter = LatLng(48.8566, 2.3522);
  static const _distance = Distance();

  final _mapController = MapController();
  late final MapCameraAnimator _camera;
  final _searchController = TextEditingController();
  late final _searchFocusNode = FocusNode()..addListener(_onSearchFocusChanged);

  /// Carte « Places » : filtre choisi.
  CurbSpotFilter _spotFilter = CurbSpotFilter.all;

  /// Famille de lieux choisie par l'utilisateur ; null tant que l'app choisit
  /// pour lui. Repart de zéro à chaque destination.
  PlaceLens? _lens;

  /// Temps qu'on compte rester, pour comparer la rue et les parkings.
  Duration _stayDuration = StayOptions.usual;

  /// Place laissée à la fiche, sur un téléphone.
  ParkSheetExtent _sheetExtent = ParkSheetExtent.half;
  final _panelKey = GlobalKey<ParkResponsiveMapPanelState>();
  final _sheetKey = GlobalKey();
  final _searchFieldKey = GlobalKey();
  final _legendKey = GlobalKey();
  final _noticeKey = GlobalKey();
  final _bannerKey = GlobalKey();
  final _controlsKey = GlobalKey();
  final _guidanceFabKey = GlobalKey();
  final _guidanceRowKey = GlobalKey();
  final _aboveSheetKey = GlobalKey();
  final _attributionKey = GlobalKey();

  /// Vrai dès que l'utilisateur a déplacé la carte : elle ne se recadre plus
  /// toute seule.
  bool _mapMovedByUser = false;

  /// Contenu pour lequel la carte est déjà cadrée.
  Object? _framedFor;

  /// Centre de la carte visible quand elle s'est éloignée de la destination :
  /// « Chercher ici » est alors proposé.
  LatLng? _searchHere;

  /// Texte en cours de saisie ; null quand la recherche est refermée.
  String? _typedQuery;

  /// Trottoir touché sur la carte.
  final LayerHitNotifier<ParkingSpot> _curbHit = ValueNotifier(null);

  late final ParkingMapController _controller;
  late final LocationService _locationService;
  late final ParkingSessionStore _parkingSessionStore;
  late final ParkingTimerStore _timerStore;
  late final ParkingReminderScheduler _reminders;
  late final AppSettingsStore _settingsStore;
  late final bool _ownsController;

  /// Fin du ticket et repère de la session garée en cours.
  ParkingTimer _timer = ParkingTimer.empty;

  /// Réglages de l'utilisateur (véhicule, carte PMR, voix).
  AppSettings _settings = const AppSettings();

  late final SavedPlacesStore _savedPlacesStore;

  /// Domicile, Travail, favoris et destinations récentes.
  SavedPlaces _savedPlaces = SavedPlaces.empty;
  late final Future<void> _savedPlacesLoaded;
  late final Future<void> _parkingSessionLoaded;

  /// Non nul pendant qu'on choisit l'adresse du Domicile ou du Travail : la
  /// prochaine suggestion touchée est enregistrée au lieu d'être rejointe.
  SavedPlaceKind? _definingPlace;

  late final LaunchRequests _launches;
  late final LiveStatus _live;
  StreamSubscription<LaunchRequest>? _launchSubscription;
  final _mapOpened = Completer<void>();

  /// Raccourcis de l'icône, tels que le téléphone les connaît.
  List<LaunchRequest>? _shortcuts;

  late final TripStore _tripStore;

  /// Trajet que la fermeture de l'app a interrompu.
  OngoingTrip? _interruptedTrip;

  /// Trajet qu'on suit, ou qu'on reprend.
  OngoingTrip? _trip;

  /// Vrai quand une destination a été choisie APRÈS s'être garé : sa fiche
  /// prime alors sur la fiche « voiture garée » (on prépare le trajet
  /// suivant).
  bool _destinationOverParked = false;

  GeocodingService? _ownedGeocoding;
  OsmAreaService? _ownedOsmArea;
  RoutingService? _ownedRouting;
  RoadRulesService? _ownedRoadRules;
  RouteOptionsService? _ownedRouteOptions;
  WalkingRouteService? _ownedWalking;
  CommunityService? _ownedCommunity;
  ParisParkingService? _ownedParisParking;
  CityRulesService? _ownedCityRules;
  ParisCityDataService? _ownedCityData;
  WorldCityDataService? _ownedWorldData;

  /// Suivi en cours : celui du trajet, sinon celui du point bleu.
  StreamSubscription<LocationSample>? _positionSubscription;
  int _trackingGeneration = 0;
  late final AppLifecycleListener _lifecycle;
  bool _isOnScreen = true;

  /// Vrai tant que la carte montre où l'on est : elle suit alors le point bleu.
  bool _isMapOnMe = false;
  late ParkingMapState _lastState;
  final _routeProgressTracker = RouteProgressTracker();
  int _guidanceStepIndex = 0;
  RouteProgressSnapshot? _guidanceSnapshot;
  LocationSample? _lastSample;

  /// Chemin fait entre la dernière mesure et son arrivée dans l'app.
  double _metersSinceSample = 0;
  SpeedReader _speedReader = SpeedReader();
  bool _celebrating = false;
  Timer? _celebrationTimer;
  late final VoiceGuidanceService _voiceGuidance;
  bool _voiceMuted = false;
  bool _cameraFollowing = true;
  GpsSignal _gps = GpsSignal.good;

  // ── Conduite ─────────────────────────────────────────────────────────────
  /// Lisse la pose du véhicule entre deux mesures GPS (flèche + caméra).
  late final NavPoseAnimator _poseAnimator;

  /// Ville en relief, au-dessus de la carte à plat ; null si elle est
  /// indisponible.
  CitySceneController? _scene;
  SceneCover _cover = const SceneCover();

  /// Direction du haut de la carte.
  final ValueNotifier<double> _bearing = ValueNotifier(0);

  /// Vrai pendant que la carte à plat reprend la vue de la scène.
  bool _isMirroring = false;
  Object? _memoSceneKey;
  Object? _memoPinsKey;
  List<ScenePin> _scenePins = const [];

  /// La scène quand l'utilisateur veut la voir.
  CitySceneController? get _relief => _settings.prefersFlatMap ? null : _scene;

  /// Vrai quand la scène remplace la carte à plat pour suivre le véhicule.
  bool get _isDrivingInRelief {
    final scene = _relief;
    return scene != null && scene.isFollowing && scene.opacity > 0;
  }

  /// Pose lissée : seule la couche du véhicule l'écoute, la carte entière
  /// n'est pas reconstruite à chaque image.
  final ValueNotifier<NavPose?> _vehiclePose = ValueNotifier(null);

  /// Vrai pendant une démonstration : les positions viennent du simulateur,
  /// rien n'est mémorisé ni partagé.
  bool _simulating = false;

  /// Où l'on était avant la démonstration, si elle a commencé.
  ({LatLng? position})? _beforeDemo;

  /// Vue d'ensemble de l'itinéraire (la caméra ne suit plus le véhicule).
  bool _overview = false;

  /// Les autres itinéraires se voient, de la vue d'ensemble au retour sur la
  /// voiture : on peut déplacer la carte entre-temps.
  bool _showsChoices = false;

  /// Depuis quand on ne touche plus à la carte qu'on a déplacée en route : un
  /// peu, puis assez pour qu'elle revienne sur la voiture.
  _MapCalm _mapCalm = _MapCalm.touched;
  Timer? _mapCalmTimer;

  /// Cran de la fiche de conduite : baissée, elle laisse la place à la route.
  ParkSheetExtent _tripExtent = ParkSheetExtent.low;
  Timer? _tripRestTimer;

  /// Où l'on en est dans les rues du tour.
  TourProgress _tour = TourProgress.none();

  /// Vrai pendant qu'on demande l'itinéraire d'un trajet que l'utilisateur
  /// vient de lancer. Un nouvel itinéraire sans demande est un recalcul.
  bool _startingTrip = false;

  /// Fin d'itinéraire atteinte (boucle terminée ou cible directe rejointe).
  bool _arrived = false;

  /// On a quitté l'itinéraire et le nouveau n'est pas encore là.
  bool _rerouting = false;
  Timer? _rerouteTimer;

  /// Le nouvel itinéraire arrive presque toujours avant : au-delà, la voix dit
  /// qu'on le cherche.
  static const _rerouteSilence = Duration(milliseconds: 2500);

  /// Vrai quelques secondes après un changement d'itinéraire en route.
  bool _hasNewRoute = false;
  Timer? _newRouteTimer;

  /// Hauteur utile de la carte : sert à placer le véhicule au tiers bas.
  double _viewportHeight = 800;

  /// Présentation en panneau latéral (tablette, téléphone en paysage) : la
  /// carte n'est alors pas recouverte par une feuille basse.
  bool _sidePanelLayout = false;

  /// Tant que cette échéance n'est pas passée, la caméra finit son
  /// recentrage animé avant de reprendre le suivi image par image.
  DateTime? _recenterUntil;
  Timer? _gpsRetryTimer;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  /// Voit qu'on s'est garé sans que rien ne soit touché.
  late ParkingDetector _parkingDetector = widget.detectParking(DateTime.now());

  /// Vrai si l'endroit est déjà gardé sans qu'on ait encore dit oui.
  bool _isCarNoted = false;

  /// Bat tant qu'un trajet se suit écran éteint.
  Timer? _hiddenTripTimer;
  int _gpsRetryDelaySeconds = 3;

  /// Sans mesure exploitable aussi longtemps alors qu'on roulait, le signal est
  /// perdu : dans un tunnel, le téléphone se tait sans rien signaler.
  static const _gpsSilence = Duration(seconds: 10);
  Timer? _gpsSilenceTimer;

  /// En deçà, la voiture dessinée roule déjà sur sa lancée.
  static const _shortSilence = Duration(seconds: 2);

  /// De quoi avancer sans GPS depuis la dernière mesure ; null quand on ne
  /// roulait pas sur l'itinéraire.
  DeadReckoning? _reckoning;

  /// Retard de la dernière mesure à son arrivée, en mètres, et abscisse de la
  /// voiture à cet instant.
  double _sampleLag = 0;
  double _sampleAlong = 0;
  final _outcomeStore = SearchOutcomeStore();
  PendingSearchContext? _pendingSearch;
  // Mémoïsation : la fiche et les couches de la carte ne sont recalculées que
  // quand leurs entrées changent, jamais à chaque échantillon GPS. L'état du
  // contrôleur étant immuable, comparer ses parties suffit.
  DestinationView? _memoView;
  Object? _memoViewKey;
  _MapLayers? _memoLayers;
  Object? _memoLayersKey;
  Map<CurbSpotFilter, int>? _memoSpotCounts;
  Object? _memoSpotCountsKey;

  /// Zoom arrondi au demi-niveau : l'épaisseur des traits et la place des
  /// étiquettes changent par paliers, pas à chaque image d'un pincement.
  double _zoomStep = _cityZoom;

  /// Zoom qui montre toute une ville, quand on ne sait pas où est l'utilisateur.
  static const double _cityZoom = 13;

  /// Zoom d'un quartier. Les résultats s'y cadrent le plus souvent : s'en
  /// éloigner en attendant ferait charger le fond de carte deux fois.
  static const double _districtZoom = 15.4;

  /// En relief, on regarde la ville de plus près : ses immeubles se voient.
  static const double _streetZoom = 16;
  double get _aroundZoom => _relief == null ? 15 : _streetZoom;

  /// Où ouvrir la carte ; null le temps de le savoir, le plus souvent moins
  /// d'une image.
  ({LatLng target, double zoom})? _opening;
  bool _mapReady = false;
  bool _tileUnavailable = false;

  /// Le clavier est à l'écran : la carte n'a pas sa taille définitive.
  bool _isTyping = false;

  /// Dernier cadrage demandé pendant que le clavier était à l'écran.
  VoidCallback? _framingAfterTyping;

  /// Message qui attend que le clavier ait fini de se fermer.
  VoidCallback? _messageAfterTyping;

  /// Vecteur actif : opt-in config, là où il sait dessiner (ni le web ni
  /// Android, cf. map/vector_base_map.dart), jamais sous `flutter test`
  /// (flutter_gpu indisponible + fetchs HTTP 400 => async errors non
  /// rattrapées dans MapTiles._start), et seulement une fois les styles
  /// parsés.
  bool get _vectorRendererActive =>
      AppConfig.useVectorRenderer &&
      vectorRendererAvailable &&
      !isFlutterTestEnvironment &&
      vectorStylesReady;
  bool _parkedSharedWithCommunity = false;
  int _parkingSessionGeneration = 0;
  Future<void> _sessionStoreTail = Future<void>.value();

  @override
  void initState() {
    super.initState();
    _locationService = widget.locationService ?? const DeviceLocationService();
    _parkingSessionStore =
        widget.parkingSessionStore ?? SharedPreferencesParkingSessionStore();
    _timerStore = widget.timerStore ?? SharedPreferencesParkingTimerStore();
    _reminders = widget.reminderScheduler ?? NativeParkingReminderScheduler();
    _settingsStore =
        widget.settingsStore ?? SharedPreferencesAppSettingsStore();
    _savedPlacesStore =
        widget.savedPlacesStore ?? SharedPreferencesSavedPlacesStore();
    _ownsController = widget.controller == null;

    if (widget.controller case final injected?) {
      _controller = injected;
    } else {
      final geocoding = _ownedGeocoding = GeocodingService();
      // Une seule lecture d'OpenStreetMap par destination : les règles de
      // rue, les parkings et les bornes viennent de la même réponse.
      final osmArea = _ownedOsmArea = OsmAreaService();
      final routing = _ownedRouting = RoutingService();
      final roadRules = _ownedRoadRules = AppConfig.roadRulesUrl.isEmpty
          ? null
          : RoadRulesService();
      final routeOptions = _ownedRouteOptions =
          AppConfig.routeOptionsUrl.isEmpty ? null : RouteOptionsService();
      if (AppConfig.walkingRouteUrl.isNotEmpty) {
        _ownedWalking = WalkingRouteService();
      }
      final community = _ownedCommunity = CommunityService();
      final parisParking = _ownedParisParking = ParisParkingService();
      final cityRules = _ownedCityRules = CityRulesService();
      final streetRules = StreetRulesService(
        osmArea: osmArea,
        paris: parisParking,
        cities: cityRules,
      );
      // Données de quartier : facultatives, donc délai court — une source
      // lente ne doit pas retenir la fiche de destination.
      final parisData = _ownedCityData = ParisCityDataService(
        osmArea: osmArea,
        timeout: const Duration(seconds: 8),
      );
      final worldData = _ownedWorldData = WorldCityDataService(
        osmArea: osmArea,
      );

      _controller = ParkingMapController(
        searchAddresses: (query) =>
            geocoding.search(query, near: _searchCenter),
        suggestInstantly: (query) =>
            geocoding.suggestCities(query, near: _searchCenter),
        fetchSegments: streetRules.fetchStreets,
        fetchSpots: streetRules.fetchSpots,
        fetchEvents: (center) => community.recentEventsNearOrThrow(center),
        fetchRoute: routing.route,
        fetchDrivingTimes: routing.drivingTimes,
        fetchRoadRules: roadRules?.along,
        fetchPaths: routeOptions?.between,
        fetchRouteThrough: routing.route,
        fetchInsights: (center) => PlaceContext.of(center).isParis
            ? parisData.fetchInsights(center)
            : worldData.fetchInsights(center),
        reportEvent: (type, position) async {
          await community.reportOrThrow(type, position);
          return true;
        },
        engine: ProbabilityEngine(
          calibrator:
              widget.calibrator ?? const IdentityProbabilityCalibrator(),
        ),
        communityPollInterval: AppConfig.communityPollInterval,
      );
    }

    _camera = MapCameraAnimator(vsync: this, controller: _mapController)
      ..isHop = _isHop
      ..onHop = () => _relief?.arrive();
    _poseAnimator = NavPoseAnimator(vsync: this, onPose: _onVehiclePose);
    _voiceGuidance = VoiceGuidanceService(
      engine: widget.speechEngine ?? SpeechEngine.device(),
    );
    _scene =
        widget.scene ??
        (isFlutterTestEnvironment ? null : CitySceneController());
    _scene?.cover.addListener(_onSceneCover);
    _lifecycle = AppLifecycleListener(onHide: _onHidden, onShow: _onShown);
    _lastState = _controller.state;
    _searchController.text = shownName(_lastState.query);
    _controller.addListener(_handleControllerChanged);
    _parkingSessionLoaded = _restoreParkingSession();
    unawaited(_loadSettings());
    _savedPlacesLoaded = _loadSavedPlaces();
    _tripStore = widget.tripStore ?? SharedPreferencesTripStore();
    unawaited(_loadInterruptedTrip());
    _live =
        widget.liveStatus ??
        (isFlutterTestEnvironment
            ? const NoLiveStatus()
            : LiveStatus.device(onAllowed: _startPositionTracking));
    _launches =
        widget.launchRequests ??
        (isFlutterTestEnvironment
            ? const NoLaunchRequests()
            : LaunchRequests.device());
    unawaited(
      Future.wait([_savedPlacesLoaded, _parkingSessionLoaded]).then((_) {
        if (!mounted) return;
        _offerShortcuts();
        _launchSubscription = _launches.asked.listen(
          (request) => unawaited(_answer(request)),
        );
      }),
    );
    _sharedPlacesSubscription = widget.sharedPlaces?.listen((place) {
      _linkedPlace = place.position;
      unawaited(_showSharedPlace(place));
    });
    unawaited(_chooseOpening());
    if (AppConfig.useVectorRenderer && !isFlutterTestEnvironment) {
      // Déjà lancé par main() : ensureLoaded est idempotent. Un seul
      // setState au chargement pour basculer raster → vecteur.
      ensureVectorStylesLoaded().then((_) {
        if (mounted && vectorStylesReady) {
          setState(() {});
        }
      });
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handleControllerChanged);
    _lifecycle.dispose();
    _trackingGeneration++;
    _gpsRetryTimer?.cancel();
    _gpsSilenceTimer?.cancel();
    _rerouteTimer?.cancel();
    _newRouteTimer?.cancel();
    _hiddenTripTimer?.cancel();
    _mapCalmTimer?.cancel();
    _tripRestTimer?.cancel();
    _cityTimer?.cancel();
    _celebrationTimer?.cancel();
    _scene?.cover.removeListener(_onSceneCover);
    if (widget.scene == null) _scene?.dispose();
    _camera.dispose();
    _poseAnimator.dispose();
    _vehiclePose.dispose();
    _bearing.dispose();
    _curbHit.dispose();
    _walk?.dispose();
    unawaited(_compassReading?.cancel());
    unawaited(_launchSubscription?.cancel());
    unawaited(_sharedPlacesSubscription?.cancel());
    _heading.dispose();
    WakelockPlus.disable().ignore();
    unawaited(_voiceGuidance.dispose());
    final positionSubscription = _positionSubscription;
    _positionSubscription = null;
    unawaited(positionSubscription?.cancel());
    if (_ownsController) {
      _controller.dispose();
      _ownedGeocoding?.close();
      _ownedOsmArea?.close();
      _ownedRouting?.close();
      _ownedRoadRules?.close();
      _ownedRouteOptions?.close();
      _ownedWalking?.close();
      _ownedCommunity?.close();
      _ownedParisParking?.close();
      _ownedCityRules?.close();
      _ownedCityData?.close();
      _ownedWorldData?.close();
    }
    _mapController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  /// Point autour duquel chercher une adresse : la destination affichée, sinon
  /// la position connue. Le service l'arrondit avant tout envoi.
  LatLng? get _searchCenter {
    final state = _controller.state;
    return state.destination ?? state.userPosition;
  }

  void _handleControllerChanged() {
    final previous = _lastState;
    final next = _controller.state;
    _lastState = next;

    // Une destination choisie referme le clavier, d'où qu'elle vienne, et
    // donne son nom au champ.
    final isJustChosen =
        next.destination != null && next.destination != previous.destination;
    if (isJustChosen) _searchFocusNode.unfocus();
    final isTyping = _searchFocusNode.hasFocus && !isJustChosen;
    final query = shownName(next.query);
    if (!isTyping && _searchController.text != query) {
      _searchController.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }

    if (previous.destination != next.destination) {
      // Une destination choisie alors qu'on est garé prend la main sur la
      // fiche « voiture garée » ; l'effacer la lui rend.
      _destinationOverParked =
          next.destination != null && next.parkedPosition != null;
      // Nouveau lieu : la fiche se rouvre, l'app rechoisit quoi montrer.
      _lens = null;
      _sheetExtent = ParkSheetExtent.half;
      _mapMovedByUser = false;
      _isMapOnMe = false;
      _framedFor = null;
      _framingAfterTyping = null;
      _searchHere = null;
      _typedQuery = null;
      _spotFilter = CurbSpotFilter.all;
    }
    if (previous.parkedPosition != next.parkedPosition) {
      // Nouvelle place, ou place libérée : la fiche de stationnement repart
      // de zéro.
      _destinationOverParked = false;
      _endWalk();
      _offerShortcuts();
    }
    if (next.parkedPosition != null &&
        (previous.insights != next.insights ||
            previous.curbSpots != next.curbSpots)) {
      _completeTimer();
    }
    if (_layerMode(previous) == _MapLayerMode.route &&
        _layerMode(next) != _MapLayerMode.route) {
      // Fin du trajet : la carte revient à ce que la fiche propose.
      _mapMovedByUser = false;
      _framedFor = null;
      _sheetExtent = ParkSheetExtent.half;
    }
    if (previous.destination != next.destination) {
      _relief?.cancelLanding();
      _isLanding = false;
    }
    if (previous.destination != next.destination && next.destination != null) {
      _goToDestination(next.destination!);
    } else {
      _frameResults(next);
    }
    if (!previous.showLegalLayer && next.showLegalLayer) {
      _frameNearestSpots(next);
    }
    // Recalcul en cours de guidage : on le dit (voix + bandeau) puis on
    // repart sur le nouvel itinéraire.
    final guidingBefore = previous.phase == ParkingMapPhase.guiding;
    final guidingNow = next.phase == ParkingMapPhase.guiding;
    // Le trajet a ses propres mesures : celles d'avant ne disent rien de lui.
    if (!guidingBefore && guidingNow) _lastSample = null;
    _syncRerouting();
    if (guidingBefore &&
        guidingNow &&
        !_startingTrip &&
        !identical(previous.route, next.route)) {
      _hasNewRoute = true;
      _newRouteTimer?.cancel();
      _newRouteTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _hasNewRoute = false);
      });
    }

    if (_overview &&
        (previous.choices?.options.length, previous.choices?.isComplete) !=
            (next.choices?.options.length, next.choices?.isComplete)) {
      // Leurs tracés, et l'avis qui prend plus ou moins de place.
      _afterMapReady(_fitOverview);
    }
    // Recalcul sous la vue d'ensemble : d'autres itinéraires partent d'ici.
    if (_showsChoices && next.choices == null) _controller.searchChoices();
    if (!identical(previous.route, next.route)) {
      _relief?.setRoute(
        _layerMode(next) == _MapLayerMode.route ? next.route : null,
      );
    }
    if (!identical(previous.route, next.route) && next.route != null) {
      _spokenSteps.clear();
      if (guidingNow) {
        // Nouvel itinéraire : la fin n'est plus atteinte.
        _arrived = false;
        _tour = _tourAlong(next);
        if (_startingTrip) {
          _voiceGuidance.startTrip(isTour: !next.isDirectGuidance);
        }
      }
      _syncGuidanceStep(next);
      if (next.phase == ParkingMapPhase.preview) {
        // Le départ approche : la ville y sera déjà.
        _relief?.warmUp(next.route!.points.first);
        _afterMapReady(() => _fitCameraTo(next.route!.points));
      }
    } else if (next.phase == ParkingMapPhase.guiding) {
      _syncGuidanceStep(next);
    }

    if (previous.phase == ParkingMapPhase.guiding &&
        next.phase != ParkingMapPhase.guiding) {
      _exitGuidanceSideEffects();
      unawaited(_followMe());
    }
    _showLiveTrip();
    _leaveIfReady(next);
    if (mounted) setState(() {});
  }

  /// Vrai tant que la carte attend la ville où elle va se poser.
  bool _isLanding = false;

  /// La carte va à la destination dès que la ville y est : la fiche, elle, a
  /// déjà changé.
  void _goToDestination(LatLng destination) {
    _isLanding =
        _relief?.landAt(destination, () {
          _isLanding = false;
          if (!mounted || _mapMovedByUser) return;
          _flyTo(destination);
          _afterMapReady(() => _frameResults(_controller.state));
        }) ??
        false;
    if (!_isLanding) _flyTo(destination);
  }

  void _flyTo(LatLng destination) => _afterMapReady(() {
    final zoom = _zoomShowing(destination);
    if (zoom != _mapController.camera.zoom) _relief?.arrive();
    _camera.animateTo(
      center: _centerShowing(destination, zoom, rotation: 0),
      zoom: zoom,
      rotation: 0,
    );
  });

  /// D'un quartier à l'autre, vus de près, il n'y a que du vide à survoler.
  bool _isHop(MapView from, MapView to) {
    final scene = _relief;
    return scene != null &&
        scene.isReady &&
        from.zoom >= _overviewMinZoom &&
        to.zoom >= _overviewMinZoom &&
        !scene.isReadyBetween(from.center, to.center);
  }

  /// Suit la recherche d'un nouvel itinéraire : l'écran la montre tout de
  /// suite, la voix n'en parle que si elle dure.
  void _syncRerouting() {
    final state = _controller.state;
    final isRerouting =
        state.phase == ParkingMapPhase.guiding &&
        !_startingTrip &&
        (state.routing || _controller.isOffRoute);
    if (isRerouting == _rerouting) return;
    _rerouting = isRerouting;
    _rerouteTimer?.cancel();
    if (!isRerouting) return;
    _rerouteTimer = Timer(_rerouteSilence, () {
      if (mounted) unawaited(_voiceGuidance.announceRerouting());
    });
  }

  /// Lance un trajet à la demande de l'utilisateur.
  Future<bool> _startTrip(Future<bool> Function() load) async {
    _startingTrip = true;
    try {
      return await load();
    } finally {
      _startingTrip = false;
      if (mounted) setState(() {});
    }
  }

  /// Effets de bord d'entrée en conduite : écran maintenu allumé, caméra
  /// asservie. [from] : mesure d'où l'on part.
  void _enterGuidanceSideEffects({LocationSample? from}) {
    if (_simulating) {
      _beforeDemo ??= (position: _controller.state.userPosition);
    }
    _endWalk();
    _restCompass();
    _cameraFollowing = true;
    _overview = _showsChoices = false;
    _tripExtent = ParkSheetExtent.low;
    _gps = from == null || from.isUsable(DateTime.now())
        ? GpsSignal.good
        : GpsSignal.rough;
    _gpsRetryDelaySeconds = 3;
    _parkingDetector = widget.detectParking(DateTime.now());
    _isCarNoted = false;
    _keepTrip();
    _syncMute();
    _showLiveTrip();
    // Un navigateur peut refuser (batterie faible, page masquée).
    WakelockPlus.enable().ignore();
  }

  void _exitGuidanceSideEffects() {
    _gpsRetryTimer?.cancel();
    _gpsSilenceTimer?.cancel();
    _rerouteTimer?.cancel();
    _newRouteTimer?.cancel();
    _hiddenTripTimer?.cancel();
    _mapCalmTimer?.cancel();
    _tripRestTimer?.cancel();
    if (_controller.state.parkedPosition == null) unawaited(_forgetNotedCar());
    _isCarNoted = false;
    _forgetTrip();
    _live.showTrip(null);
    _parkingDetector.dismiss();
    _syncMute();
    _hasNewRoute = false;
    _reckoning = null;
    _gps = GpsSignal.good;
    _awaitedOrigin = null;
    _lastSample = null;
    _speedReader = SpeedReader();
    // La voiture de la démonstration n'était pas la vôtre.
    if (_beforeDemo case final before? when _simulating) {
      _controller.restoreUserPosition(before.position);
    }
    _beforeDemo = null;
    _simulating = false;
    _overview = _showsChoices = false;
    _arrived = false;
    _rerouting = false;
    _tour = TourProgress.none();
    _poseAnimator.stop();
    _vehiclePose.value = null;
    WakelockPlus.disable().ignore();
    unawaited(_voiceGuidance.stop());
    _finalizePendingSearch(SearchOutcome.abandoned);
    _resumeMap();
    _scene?.stop();
    // La carte de conduite est orientée selon le cap : on la remet au nord.
    if (_mapReady && _mapController.camera.rotation != 0) {
      _camera.animateTo(rotation: 0);
    }
  }

  // ── Trajet interrompu ───────────────────────────────────────────────────

  /// Garde le trajet qui commence : le téléphone peut fermer l'app en route.
  void _keepTrip() {
    final state = _controller.state;
    final target = state.directTarget ?? state.destination;
    setState(() => _interruptedTrip = null);
    if (_simulating || target == null) return;
    final trip = _trip = OngoingTrip(
      target: target,
      name:
          (state.isDirectGuidance ? state.directTargetLabel : null) ??
          state.destinationLabel ??
          OwnNames.destination,
      isTour: !state.isDirectGuidance,
      startedAt: DateTime.now(),
      garage: _targetGarage,
    );
    unawaited(_tripStore.save(trip).catchError((Object _) {}));
  }

  void _forgetTrip() {
    if (_interruptedTrip != null) setState(() => _interruptedTrip = null);
    unawaited(_tripStore.clear().catchError((Object _) {}));
  }

  Future<void> _loadInterruptedTrip() async {
    final OngoingTrip? trip;
    try {
      trip = await _tripStore.load();
      await _parkingSessionLoaded;
    } catch (_) {
      return;
    }
    if (trip == null || !mounted) return;
    final state = _controller.state;
    if (state.phase == ParkingMapPhase.guiding) return;
    // La voiture est garée : on est arrivé.
    if (state.parkedPosition != null) return _forgetTrip();
    setState(() => _interruptedTrip = trip);
  }

  /// Le trajet à reprendre, si l'on n'y est pas déjà.
  OngoingTrip? get _tripToResume {
    final trip = _interruptedTrip;
    final me = _controller.state.userPosition;
    return trip != null && me != null && _distance(me, trip.target) < 150
        ? null
        : trip;
  }

  Future<void> _resumeTrip(OngoingTrip trip) {
    Haptics.selection();
    _voiceGuidance.engine.prepare();
    _trip = trip;
    if (!trip.isTour) {
      return _startDirectGuidance(trip.target, addressLines(trip.name).title);
    }
    return _leaveWhenKnown(
      trip.target,
      _controller.selectDestination(
        GeocodingResult(displayName: trip.name, location: trip.target),
      ),
    );
  }

  // ── Icône de l'app et Siri ──────────────────────────────────────────────

  /// Appui long sur l'icône : ce qui sert maintenant.
  void _offerShortcuts() {
    final shortcuts = [
      _controller.state.parkedPosition == null
          ? LaunchRequest.park
          : LaunchRequest.car,
      if (_savedPlaces.home != null) LaunchRequest.home,
      if (_savedPlaces.work != null) LaunchRequest.work,
      LaunchRequest.around,
    ];
    if (listEquals(shortcuts, _shortcuts)) return;
    _shortcuts = shortcuts;
    unawaited(_launches.offer(shortcuts));
  }

  Future<void> _answer(LaunchRequest request) async {
    // Une question ou une fiche ouverte n'est plus le sujet.
    if (_settings.onboardingSeen) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    await _mapOpened.future;
    if (!mounted) return;
    final parked = _controller.state.parkedPosition;
    switch (request) {
      case LaunchRequest.park:
        await _parkHere();
      case LaunchRequest.car when parked == null:
        _showSnack(
          tr('Aucune voiture notée pour le moment.'),
          actionLabel: tr('Je suis garé'),
          onAction: _parkHere,
        );
      case LaunchRequest.car:
        await _startWalk(parked!, isToCar: true);
      case LaunchRequest.home:
        await _goTo(_savedPlaces.home, SavedPlaceKind.home);
      case LaunchRequest.work:
        await _goTo(_savedPlaces.work, SavedPlaceKind.work);
      case LaunchRequest.around:
        _stopEverything();
        await _goAroundMe();
    }
  }

  /// Vers le Domicile ou le Travail ; [place] inconnu, on demande son adresse.
  Future<void> _goTo(SavedPlace? place, SavedPlaceKind kind) async {
    _stopEverything();
    if (place == null) return _startDefiningPlace(kind);
    await _leaveFor(place);
  }

  // ── Partage ──────────────────────────────────────────────────────────────

  late final ShareSheet _shareSheet = widget.shareSheet ?? ShareSheet.device();
  late final StreetPhotos _streetPhotos =
      widget.streetPhotos ?? StreetPhotos.device();
  StreamSubscription<SharedPlace>? _sharedPlacesSubscription;

  /// Lieu reçu que l'on est venu voir : la carte s'ouvre sur lui, et la
  /// bienvenue attendra.
  LatLng? _linkedPlace;

  Future<void> _showSharedPlace(SharedPlace place) async {
    if (_settings.onboardingSeen) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    await _mapOpened.future;
    if (!mounted) return;
    _stopEverything();
    final area = WorldCityIndex.shared.areaOf(place.position);
    await _controller.selectDestination(
      GeocodingResult(
        displayName: [
          if (place.isCar)
            OwnNames.sharedCar
          else
            place.name ?? OwnNames.mapPoint,
          ?area?.displayName,
        ].join(', '),
        location: place.position,
        kind: place.isCar
            ? GeocodingKind.car
            : place.name == null
            ? GeocodingKind.mapPoint
            : GeocodingKind.place,
      ),
    );
  }

  Future<void> _share(String text, {required String title}) async {
    Haptics.selection();
    final outcome = await _shareSheet.share(
      text,
      title: title,
      from: _rectOf(_sheetKey),
    );
    if (!mounted) return;
    switch (outcome) {
      case ShareOutcome.shown:
        break;
      case ShareOutcome.copied:
        _showSnack(tr('Message copié\u00A0: collez-le où vous voulez.'));
      case ShareOutcome.failed:
        _showSnack(tr('Le partage n’a pas pu s’ouvrir.'));
    }
  }

  /// Dit à un proche où est la voiture, et ce qu'il faut savoir pour elle.
  void _shareCar() {
    final parked = _controller.state.parkedPosition;
    if (parked == null) return;
    final where = _timer.garage?.name ?? _controller.streetNear(parked);
    final now = _now();
    final endsAt = _timer.endsAt;
    final limit = endsAt == null || !endsAt.isAfter(now)
        ? null
        : switch (_timer.changeAt(endsAt, isParis: _isOnParisStreet)) {
            null => tr('Ticket {until}.', {
              'until': grammar.until(endsAt.toLocal(), now),
            }),
            final change =>
              tr(change.isBan ? 'Interdit {from}.' : 'Payant {from}.', {
                'from': grammar.from(
                  change.localTime,
                  _timer.curb?.localTime(now) ?? atParis(now),
                ),
              }),
          };
    unawaited(
      _share(
        [
          where == null
              ? '${shownName(OwnNames.sharedCar)}.'
              : '${shownName(OwnNames.sharedCar)} ($where).',
          if (_timer.note case final note?)
            tr('Repère\u00A0: {note}.', {'note': note}),
          ?limit,
          SharedPlace(parked, isCar: true).link,
        ].join('\n'),
        title: tr('Où est la voiture'),
      ),
    );
  }

  /// Dit à ceux qui attendent quand on arrive, et où.
  void _shareArrival() {
    final state = _controller.state;
    final place = state.directTarget ?? state.destination;
    final next = _nextArrival(state);
    if (place == null || next == null) return;
    final title = addressLines(
      state.directTargetLabel ?? state.destinationLabel ?? OwnNames.mapPoint,
    ).title;
    // « Autour de moi » ne dirait rien à personne.
    final name = _unnamed.contains(title) ? null : title;
    final where = name == null ? '' : ' (${shownName(name)})';
    final hour = _formatEta(next.seconds);
    unawaited(
      _share(
        [
          state.isDirectGuidance
              ? tr('J’arrive vers {hour}{where}.', {
                  'hour': hour,
                  'where': where,
                })
              : _tour.searched > 0
              ? tr('Je suis sur place{where}, je cherche où me garer.', {
                  'where': where,
                })
              : tr('J’arrive vers {hour}{where}, le temps de me garer.', {
                  'hour': hour,
                  'where': where,
                }),
          SharedPlace(place, name: name).link,
        ].join('\n'),
        title: tr('Mon heure d’arrivée'),
      ),
    );
  }

  void _stopEverything() {
    if (_walk != null) _stopWalk();
    if (_controller.state.phase == ParkingMapPhase.guiding) {
      _controller.stopGuidance();
    }
  }

  // ── Ville en relief ─────────────────────────────────────────────────────

  /// La ville arrive d'ordinaire en une seconde. Le temps de l'attendre, la
  /// carte à plat ne télécharge pas des dizaines d'images que personne ne
  /// verrait, et l'écran ne passe pas d'une carte à une autre.
  static const _cityPatience = Duration(seconds: 2);
  Timer? _cityTimer;
  bool _hasCovered = false;

  void _awaitCity() {
    if (_relief == null) return;
    _cityTimer = Timer(_cityPatience, () {
      if (mounted) setState(() {});
    });
  }

  /// Vrai tant que la ville va paraître d'un instant à l'autre.
  bool get _awaitsCity =>
      _relief != null &&
      !_hasCovered &&
      (_cover.isShown || (_cityTimer?.isActive ?? false));

  void _onSceneCover() {
    if (!mounted) return;
    final wasReady = _cover.isReady;
    setState(() => _cover = _scene!.cover.value);
    _hasCovered |= !_cover.needsMap;
    // La ville paraît : on s'en approche.
    if (_cover.isReady && !wasReady) _frameResults(_controller.state);
  }

  /// La scène a bougé sous le doigt ou derrière le véhicule : la carte à plat
  /// montre la même chose.
  void _onSceneCamera(FlatView view, {required bool byHand}) {
    if (!_mapReady) return;
    _camera.stop();
    _isMirroring = true;
    _mapController.moveAndRotate(view.center, view.zoom, -view.bearing);
    _isMirroring = false;
    if (byHand) _handleMapGesture(_mapController.camera);
  }

  /// La carte à plat reprend la main là où la scène l'a laissée : tout cadrage
  /// part ainsi de ce que l'on voit.
  void _resumeMap() {
    final scene = _relief;
    if (scene == null || !scene.leads) return;
    if (scene.opacity > 0) {
      if (scene.flatView case final view?) {
        _onSceneCamera(view, byHand: false);
      }
    }
    scene.release();
  }

  /// Ce que l'interface recouvre : la ville se centre sur le reste.
  EdgeInsets _sceneInsets() {
    final guiding = _controller.state.phase == ParkingMapPhase.guiding;
    if (_sidePanelLayout) {
      final sides = _sideInsets;
      if (!guiding) return sides.copyWith(top: 8, bottom: 8);
      // La voiture roule entre le compteur, son bouton et la fiche. L'avis qui
      // s'ajoute au bout de la rangée ne compte pas : il ne laisserait rien.
      final buttons = _rectOf(_guidanceFabKey)?.right ?? 0;
      return sides.copyWith(
        left: math.max(sides.left, buttons + ParkRadarSpacing.xs),
        top: _bottomOf(_bannerKey) ?? 0,
        bottom: 8,
      );
    }
    return EdgeInsets.only(
      top: guiding
          ? _bottomOf(_bannerKey) ?? 0
          : math.max(0, _topOverlayHeight - 22),
      bottom: math.min(_sheetHeight, _viewportHeight * 0.7),
    );
  }

  /// Ce qui est posé sur la ville, où aucun nom de rue ne doit s'écrire.
  List<Rect> _sceneObstacles() => [
    for (final key in [
      _controlsKey,
      _guidanceFabKey,
      _legendKey,
      _noticeKey,
      _aboveSheetKey,
      // Écran large : la ville passe aussi sous ces deux-là.
      if (_sidePanelLayout) ...[_searchFieldKey, _attributionKey],
    ])
      ?_rectOf(key),
  ];

  /// Place d'un élément à l'écran ; `null` s'il n'est pas affiché.
  Rect? _rectOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    // Pendant qu'une image se peint, un élément retiré n'est plus dans l'arbre.
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    if (box.size.isEmpty) return null;
    return box.localToGlobal(
          Offset.zero,
          ancestor: context.findRenderObject(),
        ) &
        box.size;
  }

  /// Couches de la carte, posées dans la ville.
  void _furnishScene(ParkingMapState state, _MapLayers layers) {
    final scene = _relief;
    final frame = scene?.frame;
    if (scene == null || frame == null) return;
    final key = (layers, frame, state.destination);
    if (_memoSceneKey != key) {
      _memoSceneKey = key;
      scene.content = sceneContent(
        frame,
        // Un même chemin qui raccourcit n'est pas un nouveau dessin : il
        // reparaîtrait à chaque pas.
        subject: (
          frame,
          state.destination,
          _viewFor(state).lens,
          _walk,
          _walk?.ahead.isEmpty,
        ),
        bands: layers.bands,
        path: layers.path,
        otherRoutes: layers.otherRoutes,
        curbs: layers.curbs,
        spaces: layers.spaces,
        destination: state.directTarget ?? state.destination,
      );
    }
    final isGuiding = state.phase == ParkingMapPhase.guiding;
    final showsUser = !isGuiding && _showsUser(state);
    // Le point bleu bouge à chaque pas : le reste ne se refait pas pour lui.
    final pinsKey = (key, isGuiding, showsUser ? state.userPosition : null);
    if (_memoPinsKey == pinsKey) return;
    _memoPinsKey = pinsKey;
    _scenePins = scenePins([
      ...layers.markers,
      if (showsUser) _userMarker(state),
    ], raised: isGuiding ? state.directTarget : null);
  }

  double _screenWidth = 0;
  EdgeInsets _notch = EdgeInsets.zero;

  /// Téléphone couché ou redressé, fenêtre élargie : la carte garde en vue ce
  /// qu'elle montrait, là où la fiche ne la recouvre pas.
  void _keepLookingAt(LatLng place) {
    // En conduite, la caméra suit la voiture.
    if (_controller.state.phase == ParkingMapPhase.guiding) return;
    _afterMapReady(() {
      final zoom = _mapController.camera.zoom;
      _camera.animateTo(
        center: _centerShowing(place, zoom),
        duration: Duration.zero,
      );
      _reframe();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final width = MediaQuery.sizeOf(context).width;
    if (width != _screenWidth) {
      final isTurned = _screenWidth > 0 && _mapReady;
      if (isTurned && _overview) {
        _afterMapReady(_fitOverview);
      } else if (isTurned) {
        // Ce qu'on regardait se mesure sur l'écran d'avant.
        _keepLookingAt(_visibleCenter(_mapController.camera));
      }
      _screenWidth = width;
    }
    _notch = MediaQuery.paddingOf(context);
    final isTyping = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (_isTyping == isTyping) return;
    _isTyping = isTyping;
    final message = _messageAfterTyping;
    _messageAfterTyping = null;
    message?.call();
    final framing = _framingAfterTyping;
    _framingAfterTyping = null;
    if (framing != null && _controller.state.phase != ParkingMapPhase.guiding) {
      _afterMapReady(framing);
    }
  }

  /// Cadre la carte une fois l'image posée ; clavier ouvert, seulement quand il
  /// lui aura rendu sa place.
  void _afterMapReady(VoidCallback action) {
    if (_isTyping) {
      _framingAfterTyping = action;
      return;
    }
    if (_mapReady) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_mapReady) return;
        _framedSheetHeight = _sheetHeight;
        action();
      });
      // Rien d'autre n'en demande peut-être une.
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  /// Hauteur de la fiche quand la carte a été cadrée.
  double _framedSheetHeight = 0;

  /// Un rappel, un repère de plus : la fiche grandit sur place, et recouvrirait
  /// ce que la carte montre.
  void _onSheetResized() {
    _relief?.refresh();
    if ((_sheetHeight - _framedSheetHeight).abs() > 12) _reframe();
  }

  void _onMapReady() {
    _mapReady = true;
    if (!_mapOpened.isCompleted) _mapOpened.complete();
    _relief?.look(flatViewOf(_mapController.camera));
    final state = _controller.state;
    if (state.route != null && state.phase == ParkingMapPhase.preview) {
      _fitCameraTo(state.route!.points);
    } else if (state.destination != null) {
      _mapController.move(
        _centerShowing(state.destination!, _districtZoom),
        _districtZoom,
      );
      _frameResults(state);
    } else if (_opening case (:final target, :final zoom)?) {
      // La fiche a maintenant une hauteur : la cible se place au-dessus d'elle.
      _mapController.move(_centerShowing(target, zoom), zoom);
      // On a pu apprendre où l'on est pendant que la carte se construisait.
      if (state.userPosition case final me?) _keepMeInView(me);
    }
  }

  /// Grande ville où ouvrir la carte sans rien savoir de l'utilisateur : Paris,
  /// ou la plus grande du pays de l'appareil.
  static LatLng _homeCity() {
    final country =
        WidgetsBinding.instance.platformDispatcher.locale.countryCode;
    // L'annuaire des villes ne se lit pas au démarrage pour rien.
    if (country == null || country == 'FR') return _parisCenter;
    return WorldCityIndex.shared.largestIn(country)?.location ?? _parisCenter;
  }

  /// La carte n'attend pas plus longtemps de savoir où s'ouvrir.
  static const Duration _openingPatience = Duration(milliseconds: 400);

  /// Choisit où ouvrir la carte avant de la construire : sur la voiture garée,
  /// sinon là où l'on est si l'app a déjà le droit de le savoir, sinon sur le
  /// dernier lieu cherché. Rien n'est demandé ; seul le fond de carte du
  /// quartier est chargé.
  Future<void> _chooseOpening() async {
    if (_lastState.destination case final destination?) {
      _opening = (target: destination, zoom: _districtZoom);
      _awaitCity();
      unawaited(_followMe());
      return;
    }
    final service = _locationService;
    final position = service is QuietLocation
        ? (service as QuietLocation).lastKnown()
        : Future<LocationSample?>.value();
    LocationSample? here;
    var isLate = false;
    await Future.wait([
      _savedPlacesLoaded,
      _parkingSessionLoaded,
      position.then((known) => here = known),
    ]).timeout(
      _openingPatience,
      onTimeout: () {
        isLate = true;
        return const [];
      },
    );
    if (!mounted) return;
    final state = _controller.state;
    final linked = _linkedPlace;
    final familiar =
        linked ??
        state.parkedPosition ??
        here?.position ??
        (_savedPlaces.recents.firstOrNull ??
                _savedPlaces.home ??
                _savedPlaces.favorites.firstOrNull)
            ?.position;
    final opening = familiar == null
        ? (target: _homeCity(), zoom: _relief == null ? _cityZoom : _streetZoom)
        : (
            target: familiar,
            zoom: linked != null || state.parkedPosition == null
                ? _aroundZoom
                : 17.0,
          );
    setState(() {
      _opening = opening;
      _zoomStep = opening.zoom;
      _isMapOnMe =
          linked == null &&
          state.destination == null &&
          state.parkedPosition == null;
    });
    _awaitCity();
    if (isLate) {
      unawaited(position.then(_seeLastKnown));
    } else {
      _seeLastKnown(here);
    }
    unawaited(_followMe());
  }

  /// [last] : ce que le téléphone gardait en mémoire. La carte y va, mais le
  /// point bleu ne s'y pose que si c'est récent.
  void _seeLastKnown(LocationSample? last) {
    if (last == null || !mounted || _controller.state.userPosition != null) {
      return;
    }
    if (last.isUsable(
      DateTime.now(),
      maxAge: _LocationUse.look.maxAge,
      maxAccuracyMeters: _LocationUse.look.maxAccuracyMeters,
    )) {
      _controller.updateUserPosition(last.position);
    }
    _keepMeInView(last.position);
  }

  // ── Point bleu ───────────────────────────────────────────────────────────

  /// Fait vivre le point bleu tant que l'app est à l'écran, hors trajet. Rien
  /// n'est demandé : sans autorisation, il reste où il est.
  Future<void> _followMe() async {
    if (_controller.state.phase == ParkingMapPhase.guiding) return;
    final generation = ++_trackingGeneration;
    final previous = _positionSubscription;
    _positionSubscription = null;
    await previous?.cancel();
    final service = _locationService;
    if (service is! QuietLocation ||
        !mounted ||
        !_isOnScreen ||
        generation != _trackingGeneration) {
      return;
    }
    if (!_compass.needsTap || _walk != null) _readCompass();
    _positionSubscription = (service as QuietLocation)
        .follow(closely: _walk != null)
        .listen(
          (sample) {
            if (mounted && generation == _trackingGeneration) _seeMe(sample);
          },
          onError: (Object _) {},
          onDone: () {
            if (generation == _trackingGeneration) _positionSubscription = null;
          },
        );
  }

  void _seeMe(LocationSample sample) {
    if (_controller.state.phase == ParkingMapPhase.guiding ||
        !sample.isUsable(DateTime.now(), maxAccuracyMeters: 150)) {
      return;
    }
    // Une mesure plus vague qui confirme la dernière ne la remplace pas.
    if (_lastSample case final last?
        when sample.accuracyMeters > last.accuracyMeters * 1.5 &&
            _distance(last.position, sample.position) < sample.accuracyMeters) {
      return;
    }
    _lastSample = sample;
    final walk = _walk;
    final shown = _controller.state.userPosition;
    // Un téléphone immobile hésite de quelques mètres.
    if (shown == null ||
        _distance(shown, sample.position) >= (walk == null ? 4 : 2)) {
      _controller.updateUserPosition(sample.position);
      _keepMeInView(sample.position);
    }
    if (_compassReading != null && !_compass.needsTap) _readCompass();
    walk?.moveTo(sample);
  }

  /// Écart toléré entre le point bleu et le milieu de la carte, en pixels : elle
  /// ne glisse pas à chaque pas.
  static const double _slack = 56;

  /// La carte qui montre où l'on est suit le point bleu, jusqu'au premier geste
  /// ou au premier lieu choisi.
  void _keepMeInView(LatLng me) {
    if (!_isMapOnMe || !_mapReady || _isTyping) return;
    final camera = _mapController.camera;
    final zoom = math.max(camera.zoom, _aroundZoom);
    final gap =
        camera.latLngToScreenOffset(me) -
        camera.latLngToScreenOffset(_visibleCenter(camera));
    if (zoom == camera.zoom && gap.distance < _slack) return;
    _camera.animateTo(center: _centerShowing(me, zoom), zoom: zoom);
  }

  /// L'app quitte l'écran : la position n'est plus lue, sauf en trajet, où la
  /// voix continue de guider.
  void _onHidden() {
    _isOnScreen = false;
    if (_controller.state.phase != ParkingMapPhase.guiding) {
      unawaited(_stopPositionTracking());
      return;
    }
    // Écran éteint, un GPS qu'on arrête ne repart plus : celui-ci reste ouvert.
    _gpsRetryTimer?.cancel();
    // On vient de regarder l'app : une longue attente n'est pas un oubli.
    _parkingDetector.stayAwake(DateTime.now());
    // Un navigateur caché n'entend plus le GPS.
    if (kIsWeb) _parkingDetector.lookAway();
    _hiddenTripTimer?.cancel();
    _hiddenTripTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _restIfIdle(),
    );
    _restIfIdle();
  }

  void _onShown() {
    _isOnScreen = true;
    _hiddenTripTimer?.cancel();
    if (_controller.state.phase != ParkingMapPhase.guiding) {
      unawaited(_followMe());
    } else if (_parkingDetector.guess == ParkingGuess.certain) {
      unawaited(_reportParked(isAutomatic: true));
    } else if (_positionSubscription == null || _gps == GpsSignal.lost) {
      unawaited(_startPositionTracking());
    }
  }

  /// Écran éteint et plus rien à suivre : le GPS se repose.
  void _restIfIdle() {
    if (_simulating ||
        _controller.state.phase != ParkingMapPhase.guiding ||
        !_parkingDetector.isIdle(DateTime.now(), hasArrived: _arrived)) {
      return;
    }
    _hiddenTripTimer?.cancel();
    unawaited(_noteCar().whenComplete(_stopPositionTracking));
    _showLiveTrip();
  }

  /// Vrai quand on semble être descendu de voiture.
  bool get _isCarLeft =>
      _isCarNoted || _parkingDetector.guess != ParkingGuess.none;

  /// Vrai aussi une fois arrivé, au pas : on descend, ou on manœuvre.
  bool _isOnFoot(LocationSample sample) =>
      _isCarLeft || _arrived && sample.speedMetersPerSecond < 2.5;

  void _watchParking(LocationSample sample) {
    if (_simulating) return;
    final before = _parkingDetector.guess;
    final guess = _parkingDetector.read(
      sample,
      isOnRoute: _guidanceSnapshot?.isOnRoute ?? false,
    );
    // Elle est repartie : ce n'était pas sa place.
    final isBack = _isCarNoted && _parkingDetector.car == null;
    if (guess == before && !isBack) return;
    if (isBack) unawaited(_forgetNotedCar());
    setState(_syncMute);
    if (guess == ParkingGuess.none) return;
    if (!_isOnScreen) {
      _restIfIdle();
    } else if (before == ParkingGuess.none) {
      Haptics.medium();
    }
  }

  /// La voix ne poursuit pas un piéton.
  void _syncMute() => _voiceGuidance.muted = _voiceMuted || _isCarLeft;

  /// Garde l'endroit où la voiture est restée, avant toute question : d'ici à
  /// ce qu'on rouvre l'app, le téléphone peut l'avoir fermée.
  Future<void> _noteCar() async {
    final car = _parkingDetector.car;
    if (car == null || _isCarNoted) return;
    _isCarNoted = true;
    _syncMute();
    try {
      await _enqueueSessionStore(
        () => _parkingSessionStore.save(
          car.position,
          car.timestamp.toLocal(),
          sharedWithCommunity: false,
        ),
      );
    } catch (_) {
      // La question se posera quand même au retour dans l'app.
    }
  }

  Future<void> _forgetNotedCar() async {
    if (!_isCarNoted) return;
    _isCarNoted = false;
    try {
      await _enqueueSessionStore(_parkingSessionStore.clear);
    } catch (_) {
      // Un stationnement noté ou effacé plus tard le remplacera.
    }
  }

  /// « Non, je continue ».
  void _keepDriving() {
    Haptics.selection();
    setState(_parkingDetector.dismiss);
    unawaited(_forgetNotedCar());
    _syncMute();
    _showLiveTrip();
  }

  /// Hauteur occupée en haut par la recherche, puis par la légende ou les
  /// filtres de la carte « Places », avec la moitié d'une pastille.
  double get _topOverlayHeight {
    // À pied, il n'y a rien en haut de l'écran.
    if (_walk != null) return MediaQuery.paddingOf(context).top + 22;
    // La légende, ou l'avis qui prend sa place, tient sur une ligne ou
    // plusieurs selon l'écran et la taille du texte : une fois affiché, il se
    // mesure.
    if (_bottomOf(_legendKey) ?? _bottomOf(_noticeKey) case final bottom?) {
      return bottom + 22;
    }
    return _searchFieldBottom +
        (_controller.state.showLegalLayer && !_sidePanelLayout ? 92 : 58);
  }

  /// Bas du champ de recherche, qui commence sous l'encoche et grandit avec
  /// le texte.
  double get _searchFieldBottom =>
      _bottomOf(_searchFieldKey) ?? MediaQuery.paddingOf(context).top + 58;

  /// Bas d'un élément posé sur la carte ; `null` s'il n'est pas affiché.
  double? _bottomOf(GlobalKey key) {
    return _rectOf(key)?.bottom;
  }

  /// Hauteur d'écran prise par la fiche, marge du bas comprise, une fois
  /// arrivée à son cran.
  double get _sheetHeight {
    final sheet = _sheetKey.currentContext?.findRenderObject();
    if (sheet is! RenderBox || !sheet.hasSize) return _viewportHeight * 0.5;
    final screen = context.findRenderObject()! as RenderBox;
    return screen.size.height -
        sheet.localToGlobal(Offset.zero, ancestor: screen).dy +
        (_panelKey.currentState?.remainingTravel ?? 0);
  }

  /// Au-dessus de la fiche : l'attribution, et la moitié d'un repère.
  double get _aboveSheetHeight => (_rectOf(_attributionKey)?.height ?? 22) + 30;

  /// Écran large : les boutons d'un côté, la fiche de l'autre.
  EdgeInsets get _sideInsets => EdgeInsets.only(
    left:
        math.max(ParkRadarSpacing.sm, _notch.left) + ParkRadarSizes.mapFab + 4,
    right: _sidePanelExtent + ParkRadarSpacing.lg,
  );

  /// Ce que la fiche latérale prend à droite, sa marge comprise.
  double get _sidePanelExtent =>
      ParkRadarBreakpoints.panelWidth(_screenWidth) +
      math.max(ParkRadarSpacing.lg, _notch.right);

  /// Décalage, en pixels, entre le milieu de l'écran et celui de la carte
  /// VISIBLE. La fiche recouvre le bas d'un téléphone, le côté d'un écran
  /// large : centrer bêtement cacherait la cible dessous.
  Offset get _visibleShift {
    if (_sidePanelLayout) {
      final sides = _sideInsets;
      return Offset((sides.left - sides.right) / 2, 0);
    }
    final hidden = (_sheetHeight - _topOverlayHeight) / 2;
    return Offset(0, -hidden.clamp(0.0, _viewportHeight * 0.3));
  }

  /// Centre de caméra qui place [target] au milieu de la carte visible,
  /// tournée de [rotation] ou comme elle l'est déjà.
  LatLng _centerShowing(LatLng target, double zoom, {double? rotation}) {
    final current = _mapController.camera;
    final camera = current
        .withPosition(center: target, zoom: zoom)
        .withRotation(rotation ?? current.rotation);
    return camera.screenOffsetToLatLng(
      camera.nonRotatedSize.center(Offset.zero) - _visibleShift,
    );
  }

  /// Zoom pour montrer un lieu choisi : celui de la carte s'il y est déjà bien
  /// visible.
  double _zoomShowing(LatLng place) {
    final camera = _mapController.camera;
    final isInView =
        camera.zoom >= 15 &&
        camera.zoom <= 17 &&
        camera.visibleBounds.contains(place);
    return isInView ? camera.zoom : math.max(_districtZoom, _aroundZoom);
  }

  /// Point au milieu de la carte visible.
  LatLng _visibleCenter(MapCamera camera) => camera.screenOffsetToLatLng(
    camera.nonRotatedSize.center(Offset.zero) + _visibleShift,
  );

  // ── Ce que la fiche et la carte montrent ─────────────────────────────────

  /// Un seul calcul pour la fiche, la carte et les boutons.
  DestinationView _viewFor(ParkingMapState state) {
    final now = _now();
    final key = (
      state.destination,
      state.curbSpots,
      state.coverage,
      state.loop,
      state.route,
      state.insights,
      state.insightsStatus,
      state.legalStatus,
      state.streetStatus,
      state.isTourPending,
      state.plannedArrival,
      _lens,
      _stayDuration,
      _tariffVehicle,
      _settings.hasPmrPermit,
      now.millisecondsSinceEpoch ~/ 60000,
    );
    if (_memoViewKey != key) {
      _memoView = DestinationView.of(
        state,
        now: now,
        vehicle: _tariffVehicle,
        hasDisabledPermit: _settings.hasPmrPermit,
        chosenLens: _lens,
        stay: _stayDuration,
      );
      _memoViewKey = key;
    }
    return _memoView!;
  }

  /// Cadre la voiture, et la destination si l'on y va à pied.
  void _frameParked(LatLng parked, LatLng? destination) {
    final content = (parked, destination);
    if (_framedFor == content) return;
    _framedFor = content;
    if (_isMapStrip) {
      _afterMapReady(() => _keepInStrip(parked));
      return;
    }
    _isMapOnMe = false;
    final isNear = destination != null && _distance(parked, destination) < 1500;
    _afterMapReady(
      () => _fitCameraTo([parked, if (isNear) destination], maxZoom: 17),
    );
  }

  /// Fiche déployée sur un téléphone : il ne reste qu'une bande de carte.
  bool get _isMapStrip =>
      !_sidePanelLayout && _sheetExtent == ParkSheetExtent.tall;

  /// Garde [place], son repère compris, dans la bande de carte que laisse une
  /// fiche déployée. L'échelle ne change pas.
  void _keepInStrip(LatLng place) {
    final camera = _mapController.camera;
    final strip = EdgeInsets.fromLTRB(
      40,
      _searchFieldBottom,
      40,
      _sheetHeight + (_rectOf(_attributionKey)?.height ?? 0),
    ).deflateRect(Offset.zero & camera.nonRotatedSize);
    if (_fitRelief([_pinGroup(place)], maxZoom: camera.zoom, within: strip)) {
      return;
    }
    _camera.animateTo(
      center: _centerShowing(place, camera.zoom, rotation: 0),
      zoom: camera.zoom,
      rotation: 0,
    );
  }

  /// Cadre la destination et ce que l'app conseille autour, une fois par
  /// contenu, tant que l'utilisateur n'a pas bougé la carte.
  void _frameResults(ParkingMapState state) {
    if (_mapMovedByUser || _isLanding) return;
    final destination = state.destination;
    final mode = _layerMode(state);
    if (mode == _MapLayerMode.parked) {
      _frameParked(state.parkedPosition!, destination);
      return;
    }
    if (destination == null || mode != _MapLayerMode.overview) return;
    final view = _viewFor(state);
    final places = _nearby(destination, _places(view).take(4));
    final tour = [
      if (view.advice.hasTour)
        for (final scored in state.loop!.orderedSegments) scored.segment,
    ];
    final advised = view.lens != PlaceLens.street
        ? [
            for (final (index, place) in places.indexed)
              index == 0
                  ? FitGroup(
                      [place.position],
                      label: place.labelRect(Offset.zero),
                      isAdvice: true,
                    )
                  : FitGroup([place.position]),
          ]
        : [
            // Les étapes d'abord, puis les rues dans toute leur longueur.
            for (final street in tour) FitGroup([street.midpoint]),
            for (final street in tour) FitGroup(street.points),
          ];
    final points = advised.expand((group) => group.points).toList();
    // Le tour se resserre quand les temps de conduite arrivent : la carte suit.
    // Quand la ville paraît, on s'en approche.
    final content = (
      destination,
      view.lens,
      Object.hashAll(points),
      _relief?.isReady,
    );
    if (points.isEmpty || _framedFor == content) return;
    _framedFor = content;
    _isMapOnMe = false;
    if (_isMapStrip) {
      _afterMapReady(() => _keepInStrip(destination));
      return;
    }
    _afterMapReady(() {
      if (_fitRelief([
        _pinGroup(destination),
        ...advised,
      ], maxZoom: _overviewMaxZoom)) {
        return;
      }
      var shown = [destination, ...points];
      // Tout près de la destination, le lieu conseillé se confondrait avec son
      // repère : on s'approche, quitte à en montrer moins d'autres.
      var label = Size.zero;
      if (places.firstOrNull case final place?) {
        label = Size(place.labelRect(Offset.zero).width, 0);
        while (shown.length > 2 && _hidesDestination(place, shown)) {
          shown = shown.sublist(0, shown.length - 1);
        }
      }
      _fitCameraTo(
        shown,
        minZoom: _overviewMinZoom,
        maxZoom: _overviewMaxZoom,
        label: label,
      );
    });
  }

  /// Zooms entre lesquels un quartier se lit d'un coup d'œil.
  static const double _overviewMinZoom = 14.5;
  static const double _overviewMaxZoom = 17;

  /// Vrai si, la carte cadrée sur [shown], l'étiquette de [place] couvrirait le
  /// repère de la destination.
  bool _hidesDestination(MapPlace place, List<LatLng> shown) {
    final camera = _cameraFit(
      shown,
      minZoom: _overviewMinZoom,
      maxZoom: _overviewMaxZoom,
      label: Size(place.labelRect(Offset.zero).width, 0),
    ).fit(_mapController.camera.withRotation(0));
    return place
        .labelRect(camera.latLngToScreenOffset(place.position))
        .overlaps(destinationPinRect(camera.latLngToScreenOffset(shown.first)));
  }

  /// Carte « Places » : on s'approche assez pour lire les pastilles les plus
  /// proches de la destination, sauf si l'utilisateur a déjà choisi où
  /// regarder d'aussi près.
  void _frameNearestSpots(ParkingMapState state) {
    final destination = state.destination;
    if (destination == null) return;
    final spots = [for (final spot in state.curbSpots) spot.anchor]
      ..sort(
        (a, b) =>
            _distance(a, destination).compareTo(_distance(b, destination)),
      );
    _afterMapReady(() {
      if (_mapMovedByUser && _mapController.camera.zoom >= spotBadgeMinZoom) {
        return;
      }
      _fitCameraTo(
        [destination, ...spots.take(24)],
        minZoom: spotBadgeMinZoom,
        maxZoom: 17.4,
      );
    });
  }

  /// Lieux à montrer ensemble : le premier, et ceux qui restent assez près
  /// pour ne pas réduire la carte à un plan de ville.
  static List<MapPlace> _nearby(
    LatLng destination,
    Iterable<MapPlace> places,
  ) => [
    for (final (index, place) in places.indexed)
      if (index == 0 || _distance(place.position, destination) <= 600) place,
  ];

  void _selectLens(PlaceLens lens) {
    Haptics.selection();
    setState(() {
      _departure = null;
      _lens = lens;
      if (_sheetExtent == ParkSheetExtent.low) {
        _sheetExtent = ParkSheetExtent.half;
      }
      _mapMovedByUser = false;
      _framedFor = null;
    });
    _frameResults(_controller.state);
  }

  /// Un geste sur la carte rend la main à l'utilisateur : en conduite, elle
  /// cesse de suivre le véhicule ; sinon, la fiche se baisse.
  void _handleMapGesture(MapCamera camera) {
    final state = _controller.state;
    if (state.phase == ParkingMapPhase.guiding) {
      _awaitMapCalm();
      if (_cameraFollowing || _overview) {
        setState(() {
          _cameraFollowing = false;
          _overview = false;
        });
      }
      return;
    }
    if (_walk != null) {
      if (_isWalkFollowed) setState(() => _isWalkFollowed = false);
      return;
    }
    _mapMovedByUser = true;
    _isMapOnMe = false;
    _framingAfterTyping = null;
    final here = _isFarFromDestination(state, camera)
        ? _visibleCenter(camera)
        : null;
    final changesOffer = (here == null) != (_searchHere == null);
    _searchHere = here;
    if (_sheetExtent != ParkSheetExtent.low || changesOffer) {
      setState(() => _sheetExtent = ParkSheetExtent.low);
    }
  }

  /// Vrai si la carte montre un autre quartier que celui de la fiche.
  bool _isFarFromDestination(ParkingMapState state, MapCamera camera) {
    if (camera.zoom < 14.5 ||
        state.phase == ParkingMapPhase.preview ||
        _definingPlace != null) {
      return false;
    }
    final destination = state.destination;
    return destination == null ||
        _distance(_visibleCenter(camera), destination) > 700;
  }

  /// Titres d'un endroit qui n'a pas, ou pas encore, de nom.
  static const _unnamed = {
    OwnNames.mapPoint,
    OwnNames.aroundMe,
    OwnNames.savedPoint,
  };

  /// Un point désigné sur la carte devient la destination ; il prendra le nom
  /// de la rue la plus proche une fois le quartier chargé.
  void _selectMapPoint(LatLng point, {String title = OwnNames.mapPoint}) {
    _searchFocusNode.unfocus();
    final area = WorldCityIndex.shared.areaOf(point);
    unawaited(
      _controller.selectDestination(
        GeocodingResult(
          displayName: [title, ?area?.displayName].join(', '),
          location: point,
          kind: GeocodingKind.mapPoint,
        ),
      ),
    );
  }

  /// [isEstimated] : sans GPS, la position est déduite de l'allure.
  void _syncGuidanceStep(ParkingMapState state, {bool isEstimated = false}) {
    final route = state.route;
    if (route == null || route.steps.isEmpty || state.userPosition == null) {
      return;
    }
    final snapshot = _routeProgressTracker.update(
      route,
      state.userPosition!,
      headingDegrees: _lastSample?.course?.headingDegrees,
      aheadMeters: _metersSinceSample,
    );
    _guidanceSnapshot = snapshot;
    _guidanceStepIndex = snapshot.stepIndex;
    if (state.phase != ParkingMapPhase.guiding) return;
    final index = snapshot.stepIndex.clamp(0, route.steps.length - 1);
    final step = route.steps[index];
    final nextStep = index + 1 < route.steps.length
        ? route.steps[index + 1]
        : null;
    // La rue où l'on entre passe avant la manœuvre suivante, plus lointaine.
    _trackSearchZone(state, snapshot);
    // Hors de l'itinéraire, ses instructions ne valent plus rien.
    if (!_controller.isOffRoute) {
      unawaited(
        _voiceGuidance.onProgress(
          snapshot,
          // La voix garde le nom qu'elle a donné en premier.
          _spokenSteps.putIfAbsent(step, () => _legible(step)),
          nextStep: nextStep,
          speedMetersPerSecond: _lastSample?.speedMetersPerSecond ?? 0,
        ),
      );
    }
    if (!isEstimated) _detectArrival(state, snapshot);
  }

  final Map<RouteStep, RouteStep> _spokenSteps = Map.identity();

  /// [step], avec le nom que la carte donne à la rue quand l'itinéraire ne le
  /// connaît que dans l'écriture du pays.
  RouteStep _legible(RouteStep step) {
    final written = step.streetName;
    if (written == null || !hasForeignScript(written)) return step;
    final name = _scene?.readableNameOf(written);
    return name == null ? step : step.named(name);
  }

  /// Rues du tour que dessert l'itinéraire de [state].
  TourProgress _tourAlong(ParkingMapState state) {
    final loop = state.loop;
    if (loop == null || state.isDirectGuidance) return TourProgress.none();
    final first = state.routeFirstStop;
    return TourProgress([
      for (var index = 0; index < first; index++) null,
      ..._routeProgressTracker.stretchesAlong(
        state.route!,
        loop.orderedSegments.skip(first).map((stop) => stop.segment),
      ),
    ], index: first);
  }

  /// Où l'on arrive d'abord. Un tour mène à une rue où chercher, puis à la
  /// suivante : compter tout le tour ferait croire la destination plus loin
  /// qu'elle n'est.
  ({double seconds, double meters, String? label})? _nextArrival(
    ParkingMapState state,
  ) {
    final route = state.route;
    if (route == null) return null;
    final snapshot = _guidanceSnapshot;
    final seconds = snapshot?.remainingDurationSeconds ?? route.durationSeconds;
    final along = snapshot?.alongRouteMeters ?? 0;
    final next = _tour.nextMeters;
    if (next == null || next <= along) {
      return (
        seconds: seconds,
        meters: snapshot?.remainingRouteMeters ?? route.distanceMeters,
        label: _tour.isEmpty ? null : tr('Fin du tour'),
      );
    }
    return (
      seconds: math.max(0, seconds - _routeProgressTracker.secondsLeft(next)),
      meters: next - along,
      label: _tour.searched == 0 ? null : tr('Rue suivante'),
    );
  }

  /// Annonce l'entrée dans chaque rue du tour : c'est là qu'il faut chercher.
  void _trackSearchZone(ParkingMapState state, RouteProgressSnapshot snapshot) {
    final entered = _tour.advance(snapshot.alongRouteMeters);
    _controller.searchedStops = _tour.searched;
    final loop = state.loop;
    if (!entered || loop == null) return;
    Haptics.light();
    unawaited(
      _voiceGuidance.announceSearchZone(
        shownName(
          prettyStreetName(loop.orderedSegments[_tour.index].segment.name),
        ),
        index: _tour.index,
        total: loop.orderedSegments.length,
        isExploration: loop.isExploration,
      ),
    );
  }

  void _detectArrival(ParkingMapState state, RouteProgressSnapshot snapshot) {
    if (_arrived || snapshot.remainingRouteMeters > 25) return;
    _arrived = true;
    Haptics.medium();
    final label = state.directTargetLabel;
    final place = label == null
        ? ''
        : tr(' : {label}', {'label': shownName(label)});
    final arrived = switch (state.route?.steps.lastOrNull?.kind) {
      ManeuverKind.arriveLeft => tr(
        'Vous êtes arrivé{place}, sur votre gauche.',
        {'place': place},
      ),
      ManeuverKind.arriveRight => tr(
        'Vous êtes arrivé{place}, sur votre droite.',
        {'place': place},
      ),
      _ => tr('Vous êtes arrivé{place}.', {'place': place}),
    };
    unawaited(
      _voiceGuidance.announceArrival(
        state.isDirectGuidance
            ? arrived
            : state.loop?.isExploration ?? false
            ? tr(
                'Fin du tour. Si rien ne convient, relancez un tour ou '
                'choisissez un parking.',
              )
            : tr(
                'Fin du tour. Si vous n’avez pas trouvé de place, '
                'relancez un tour ou choisissez un parking couvert.',
              ),
      ),
    );
  }

  /// Rue du tour où l'on cherche, ou vers laquelle on roule.
  StreetOption? _searchedStreet(ParkingMapState state) {
    if (state.isDirectGuidance || _arrived) return null;
    final street = _viewFor(state).streets.elementAtOrNull(_tour.index);
    return street?.step == _tour.index + 1 ? street : null;
  }

  /// Repère de boucle affiché sous le bandeau (« Étape 2/6 · Rue X »). Le
  /// mot « zone » est pris : à Paris, c'est la zone tarifaire.
  String? _zoneLabel(ParkingMapState state) {
    final loop = state.loop;
    if (loop == null || state.isDirectGuidance || _arrived) return null;
    final zones = loop.orderedSegments;
    if (_tour.index >= zones.length) return null;
    final name = shownName(prettyStreetName(zones[_tour.index].segment.name));
    if (!_tour.isSearching) {
      return tr('Étape {step}/{total} · {street}', {
        'step': _tour.index + 1,
        'total': zones.length,
        'street': name,
      });
    }
    final advice = loop.isExploration
        ? tr('Lisez les panneaux')
        : tr('Cherchez ici');
    return '$advice · $name';
  }

  /// Montre tous les [points] dans la carte visible.
  void _fitCameraTo(
    List<LatLng> points, {
    double minZoom = 3,
    double maxZoom = 18,
    Size label = Size.zero,
  }) {
    if (!_mapReady || points.isEmpty) return;
    _isMapOnMe = false;
    final destination = _controller.state.destination;
    final others = [
      for (final point in points)
        if (point != destination) point,
    ];
    if (_fitRelief([
      if (others.length < points.length) _pinGroup(destination!),
      if (others.isNotEmpty) FitGroup.around(others, label),
    ], maxZoom: maxZoom)) {
      return;
    }
    _camera.animateFit(
      _cameraFit(
        points,
        minZoom: minZoom,
        maxZoom: maxZoom,
        label: label,
        pin: others.length < points.length ? destination : null,
      ),
    );
  }

  /// Cadrage des [points] là où rien ne recouvre la carte, au plus près. Leurs
  /// étiquettes, larges et hautes comme [label], y tiennent aussi, et le repère
  /// planté sur [pin].
  CameraFit _cameraFit(
    List<LatLng> points, {
    required double minZoom,
    required double maxZoom,
    Size label = Size.zero,
    LatLng? pin,
  }) {
    CameraFit fit(EdgeInsets padding) => CameraFit.coordinates(
      coordinates: points,
      minZoom: minZoom,
      maxZoom: maxZoom,
      padding: padding,
    );
    final upright = _mapController.camera.withRotation(0);
    final fits = [
      for (final (:top, :padding) in _clearFrames(label))
        if (pin == null)
          fit(padding)
        else
          // Il s'élève au-dessus de son point : tout en haut du cadre, la
          // recherche et la légende le couvriraient.
          fit(
            padding.copyWith(
              top:
                  padding.top +
                  math.max(
                    0,
                    top +
                        4 +
                        destinationPinHeight -
                        fit(padding).fit(upright).latLngToScreenOffset(pin).dy,
                  ),
            ),
          ),
    ];
    return fits.reduce(
      (best, next) =>
          next.fit(upright).zoom > best.fit(upright).zoom ? next : best,
    );
  }

  /// Parties de la carte que rien ne recouvre : leur bord haut, et les marges
  /// d'un cadrage dont les étiquettes mesurent [label]. Téléphone couché et en
  /// route, il y en a plusieurs.
  List<({double top, EdgeInsets padding})> _clearFrames([
    Size label = Size.zero,
  ]) {
    final half = label.center(Offset.zero);
    ({double top, EdgeInsets padding}) frame({
      required double left,
      required double top,
      required double right,
      required double bottom,
    }) => (
      top: top,
      padding: EdgeInsets.fromLTRB(left, top + 16 + half.dy, right, bottom),
    );

    final guiding = _controller.state.phase == ParkingMapPhase.guiding;
    final top = guiding ? _bottomOf(_bannerKey) ?? 0 : _topOverlayHeight;
    if (!_sidePanelLayout) {
      // En route, un bouton et son avis suivent le bandeau.
      final button = guiding ? _bottomOf(_guidanceRowKey) : null;
      final highest = button ?? top;
      final side = math.max(40.0, half.dx + 8);
      return [
        frame(
          left: side,
          top: highest,
          // La colonne de boutons, à droite, recouvre aussi la carte.
          right: button == null ? math.max(56, half.dx + 68) : side,
          bottom: math.min(
            _sheetHeight +
                // Le compteur est posé sur la fiche.
                math.max(
                  _aboveSheetHeight,
                  (_rectOf(_aboveSheetKey)?.height ?? 0) + 12,
                ) +
                half.dy,
            // Il doit rester de quoi montrer la carte.
            math.max(0, _viewportHeight - highest - 120),
          ),
        ),
      ];
    }

    final sides = _sideInsets;
    final right = sides.right + 4 + half.dx;
    final dials = guiding ? _rectOf(_controlsKey) : null;
    if (dials == null) {
      return [
        frame(
          left: sides.left + 8 + half.dx,
          top: top,
          right: right,
          bottom: 72 + half.dy,
        ),
      ];
    }
    final banner = _rectOf(_bannerKey)?.right ?? 0;
    final button = _rectOf(_guidanceFabKey)?.right ?? dials.right;
    final sheet = _sheetHeight + 8 + half.dy;
    // À la suite du bouton, un avis dit qu'on cherche d'autres itinéraires, ou
    // qu'il n'y en a pas.
    final hasNote =
        _showsChoices && (_controller.state.choices?.options.isEmpty ?? false);
    return [
      frame(
        left: math.max(ParkRadarSpacing.sm, _notch.left) + 8 + half.dx,
        top: top,
        right: right,
        bottom: _viewportHeight - dials.top + 8 + half.dy,
      ),
      if (!hasNote)
        frame(
          left: button + 8 + half.dx,
          top: top,
          right: right,
          bottom: 32 + half.dy,
        ),
      if (_viewportHeight - _notch.top - sheet > 120)
        frame(
          left: banner + 8 + half.dx,
          top: _notch.top,
          right: math.max(ParkRadarSpacing.sm, _notch.right) + 8 + half.dx,
          bottom: sheet,
        ),
    ];
  }

  static FitGroup _pinGroup(LatLng destination) =>
      FitGroup([destination], label: destinationPinRect(Offset.zero));

  /// Cadre la ville en relief sur les [groups] de lieux, du plus important au
  /// moins important : vue de biais, elle montre plus de profondeur, donc de
  /// plus près. Faux si elle ne peut pas montrer l'essentiel.
  bool _fitRelief(
    List<FitGroup> groups, {
    required double maxZoom,
    Rect? within,
  }) {
    final scene = _relief;
    if (scene == null || !scene.isReady || !_mapReady) return false;
    final size = _mapController.camera.nonRotatedSize;
    final screen = Offset.zero & size;
    final free = _sceneInsets().deflateRect(screen);
    FlatView? view;
    for (final frame
        in within == null
            ? _clearFrames().map((frame) => frame.padding.deflateRect(screen))
            : [within]) {
      final next = scene.fit(
        groups,
        within: frame,
        free: free,
        size: size,
        maxZoom: maxZoom,
      );
      if (next != null && next.zoom > (view?.zoom ?? 0)) view = next;
    }
    if (view == null) return false;
    _camera.animateTo(
      center: view.center,
      zoom: view.zoom,
      rotation: 0,
      duration: const Duration(milliseconds: 900),
    );
    return true;
  }

  /// Au-delà, le dernier point du trajet ne dit plus où est la voiture.
  static const _lastPointLife = Duration(minutes: 10);

  /// Vrai pendant qu'on cherche où est le téléphone, sans vouloir partir.
  bool _isLocating = false;

  /// Où est le téléphone, assez précisément pour [use] ; `null` sinon, une
  /// fois dit pourquoi.
  Future<LocationSample?> _locate(_LocationUse use) async {
    _searchFocusNode.unfocus();
    if (use == _LocationUse.leave) return _measure(use);
    setState(() => _isLocating = true);
    final sample = await _measure(use);
    if (mounted) setState(() => _isLocating = false);
    return sample;
  }

  Future<LocationSample?> _measure(_LocationUse use) async {
    final service = _locationService;
    final mustPause =
        service is QuietLocation &&
        !(service as QuietLocation).measuresWhileFollowing &&
        _controller.state.phase != ParkingMapPhase.guiding;
    final LocationResult result;
    try {
      if (mustPause) await _stopPositionTracking();
      result = await locatePrecisely(service);
    } catch (_) {
      if (mounted) _showSnack(tr('Position indisponible pour le moment.'));
      return null;
    } finally {
      if (mustPause && mounted) unawaited(_followMe());
    }
    if (!mounted) return null;
    final sample = result.sample;
    if (sample == null) {
      // Un site ne peut pas ouvrir les réglages du navigateur.
      final canOpenSettings =
          !kIsWeb &&
          (result.failure == LocationFailure.servicesDisabled ||
              result.failure == LocationFailure.permissionDeniedForever);
      _showSnack(
        result.userMessage,
        actionLabel: canOpenSettings ? tr('Réglages') : null,
        onAction: canOpenSettings ? _locationService.openSettings : null,
      );
      return null;
    }
    final now = DateTime.now();
    final error = formatError(sample.accuracyMeters);
    if (!sample.isUsable(
      now,
      maxAge: use.maxAge,
      maxAccuracyMeters: use.maxAccuracyMeters,
    )) {
      _showSnack(
        now.difference(sample.timestamp) > use.maxAge
            ? tr('Position GPS trop ancienne. Réessayez dans un instant.')
            : sample.accuracyMeters > _LocationUse.look.maxAccuracyMeters
            ? tr(
                'Position connue à {error} près seulement. Vérifiez que la '
                'position exacte est autorisée.',
                {'error': error},
              )
            : sample.accuracyMeters > use.maxAccuracyMeters
            ? tr(
                'Position à {error} près\u00A0: trop vague pour noter la voiture.',
                {'error': error},
              )
            : tr('Position indisponible pour le moment.'),
      );
      return null;
    }
    if (use == _LocationUse.look && !sample.isUsable(now)) {
      final isPreciseButOld = sample.isUsable(now, maxAge: use.maxAge);
      _showSnack(
        isPreciseButOld
            ? tr('Dernière position connue\u00A0: le GPS cherche encore.')
            : tr('Votre position est connue à {error} près.', {'error': error}),
      );
    }
    _controller.updateUserPosition(sample.position);
    if (_controller.state.phase != ParkingMapPhase.guiding) {
      _lastSample = sample;
      // L'accord vient peut-être d'être donné : le point bleu prend vie.
      if (use != _LocationUse.leave && _positionSubscription == null) {
        unawaited(_followMe());
      }
    }
    return sample;
  }

  Future<void> _showMyPosition() async {
    final sample = await _locate(_LocationUse.look);
    if (sample == null || !mounted || !_mapReady) return;
    if (_walk case final walk?) {
      setState(() => _isWalkFollowed = true);
      _faceWalk(walk);
      return;
    }
    // Il a choisi où regarder : les résultats qui arrivent ne l'en éloignent
    // pas.
    _mapMovedByUser = true;
    _isMapOnMe = true;
    _camera.animateTo(center: _centerShowing(sample.position, 17), zoom: 17);
  }

  /// Montre le trajet : la fiche se baisse pour lui laisser la carte.
  Future<void> _previewRoute() async {
    setState(() {
      _sheetExtent = ParkSheetExtent.low;
      _mapMovedByUser = false;
    });
    final isShown = await _controller.previewRoute(
      origin: _controller.state.userPosition,
    );
    if (!isShown && mounted) {
      setState(() => _sheetExtent = ParkSheetExtent.half);
    }
  }

  /// La fiche a fini de se baisser ou de se déployer.
  void _onSheetSettled() {
    // Déjà cadrée pour cette hauteur, la carte hésiterait.
    if ((_sheetHeight - _framedSheetHeight).abs() >= 2) _reframe();
  }

  /// La carte profite de la place qu'elle a, sauf si l'utilisateur a choisi où
  /// regarder.
  void _reframe() {
    if (_mapMovedByUser) return;
    final state = _controller.state;
    if (state.phase == ParkingMapPhase.preview) {
      _afterMapReady(() => _fitCameraTo(state.route!.points));
      return;
    }
    _framedFor = null;
    _frameResults(state);
  }

  /// Position qu'un départ attend.
  Future<LocationSample?>? _awaitedOrigin;

  /// Vrai du toucher de « Y aller » jusqu'au guidage.
  bool get _isLeaving =>
      _departure != null || _awaitedOrigin != null || _startingTrip;

  /// D'où partir ; `null` si on ne le sait pas, si l'on y renonce ou si l'on
  /// change de destination entre-temps. [asked] : position déjà demandée, au
  /// moment du toucher.
  Future<LocationSample?> _originOfTrip(Future<LocationSample?>? asked) async {
    final destination = _controller.state.destination;
    final request = asked ?? _locate(_LocationUse.leave);
    setState(() {
      _awaitedOrigin = request;
    });
    final origin = await request;
    if (!mounted || !identical(_awaitedOrigin, request)) return null;
    setState(() => _awaitedOrigin = null);
    return _controller.state.destination == destination ? origin : null;
  }

  /// La destination n'est jamais prise pour point de départ : sans position,
  /// pas de guidage.
  Future<void> _startGuidance({Future<LocationSample?>? from}) async {
    _voiceGuidance.engine.prepare();
    final origin = await _originOfTrip(from);
    if (origin == null || !mounted) return;
    final started = await _startTrip(
      () => _controller.startGuidance(origin.position, course: origin.course),
    );
    if (!started || !mounted) return;
    Haptics.medium();
    _releaseForNewTrip();
    _enterGuidanceSideEffects(from: origin);
    _capturePendingSearch();
    _placeVehicleAtStart(origin.position);
    await _startPositionTracking();
  }

  /// Repartir en guidage, c'est quitter sa place : la session garée se
  /// termine (et le signal « libérée » part si la zone avait été partagée).
  void _releaseForNewTrip() {
    unawaited(_reportFreed(silent: true));
  }

  // ── Départ d'un seul toucher ─────────────────────────────────────────────

  /// Départ demandé, en attendant de savoir où se garer.
  _Departure? _departure;

  /// Part vers [place] sans passer par sa fiche.
  Future<void> _leaveFor(SavedPlace place) {
    // Un navigateur ne laisse parler l'app que si un toucher l'a demandé.
    _voiceGuidance.engine.prepare();
    return _leaveWhenKnown(place.position, _goToSavedPlace(place));
  }

  /// « Y aller » alors que les rues se chargent encore : le toucher compte.
  Future<void> _leaveEarly() {
    Haptics.selection();
    _voiceGuidance.engine.prepare();
    return _leaveWhenKnown(
      _controller.state.destination!,
      _controller.destinationSettled,
    );
  }

  /// Le guidage démarre dès que les rues sont connues. [selection] : fini
  /// quand toutes les sources ont répondu.
  Future<void> _leaveWhenKnown(
    LatLng destination,
    Future<void> selection,
  ) async {
    // La position se cherche pendant que les rues se chargent.
    final departure = _Departure(destination, _locate(_LocationUse.leave));
    setState(() => _departure = departure);
    unawaited(
      departure.origin.then((origin) {
        if (origin == null && mounted && _departure == departure) _stay();
      }),
    );
    // Une source lente ne retient pas un départ déjà possible.
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 2500)).then((_) {
        departure.isPressing = true;
        if (mounted) _leaveIfReady(_controller.state);
      }),
    );
    await selection;
    departure.isKnown = true;
    if (mounted) _leaveIfReady(_controller.state);
  }

  /// Renonce au départ : la fiche reste ouverte.
  void _stay() => setState(() {
    _departure = null;
    _awaitedOrigin = null;
  });

  void _leaveIfReady(ParkingMapState state) {
    final departure = _departure;
    if (departure == null || state.routing || _startingTrip) return;
    if (state.destination != departure.destination) {
      _departure = null;
      return;
    }
    final view = _viewFor(state);
    final from = departure.origin;
    final Future<void> Function() leave;
    if (view.advice == StreetAdvice.loop && view.lens == PlaceLens.street) {
      final isSettled = departure.isKnown || departure.isPressing;
      if (!isSettled || !state.canStartGuidance) return;
      leave = () => _startGuidance(from: from);
    } else if (!departure.isKnown ||
        view.advice == StreetAdvice.loading ||
        view.arePlacesLoading) {
      return;
    } else {
      // Aucune rue où l'on sache pouvoir se garer : le parking conseillé,
      // sinon l'adresse. Un tour de rues inconnues ne s'impose pas.
      final garage = view.targetGarage?.garage;
      leave = () => _startDirectGuidance(
        garage?.position ?? departure.destination,
        garage?.name ??
            addressLines(state.destinationLabel ?? OwnNames.destination).title,
        from: from,
      );
    }
    _departure = null;
    // L'état vient de changer : on agit une fois qu'il est posé.
    scheduleMicrotask(() {
      if (mounted) unawaited(leave());
    });
  }

  /// Démonstration du guidage : le trajet est rejoué par un simulateur, pour
  /// voir l'app conduire sans rouler. Rien n'est mémorisé ni partagé.
  Future<void> _startDemo() async {
    final state = _controller.state;
    final destination = state.destination;
    if (destination == null || state.routing) return;
    _voiceGuidance.engine.prepare();
    // Sans position connue, on part d'un point fictif à ~1 km au sud-ouest.
    final origin =
        state.userPosition ??
        LatLng(destination.latitude - 0.0062, destination.longitude - 0.0084);
    _simulating = true;
    final started = await _startTrip(() => _controller.startGuidance(origin));
    if (!started || !mounted) {
      _simulating = false;
      return;
    }
    Haptics.medium();
    _enterGuidanceSideEffects();
    _controller.updateUserPosition(origin);
    _placeVehicleAtStart(origin);
    await _startPositionTracking();
  }

  /// Guidage direct vers un point choisi (parking couvert…). [demo] rejoue
  /// le trajet au simulateur au lieu d'utiliser le GPS.
  Future<void> _startDirectGuidance(
    LatLng target,
    String label, {
    bool demo = false,
    Future<LocationSample?>? from,
  }) async {
    _voiceGuidance.engine.prepare();
    final measured = demo ? null : await _originOfTrip(from);
    if ((measured == null && !demo) || !mounted) return;
    final origin =
        measured?.position ??
        _controller.state.userPosition ??
        LatLng(target.latitude - 0.0062, target.longitude - 0.0084);
    final wasGuiding = _controller.state.phase == ParkingMapPhase.guiding;
    final wasSimulating = _simulating;
    _simulating = demo;
    final started = await _startTrip(
      () => _controller.startDirectGuidance(
        origin,
        target,
        label: label,
        course: measured?.course,
      ),
    );
    if (!mounted) return;
    if (!started) {
      _simulating = wasGuiding && wasSimulating;
      return;
    }
    Haptics.medium();
    if (!demo) _releaseForNewTrip();
    _enterGuidanceSideEffects(from: measured);
    _controller.updateUserPosition(origin);
    _placeVehicleAtStart(origin);
    await _startPositionTracking();
  }

  /// Pose de départ : véhicule sur l'origine, orienté selon le début de
  /// l'itinéraire, caméra déjà en vue de conduite (sans animation de suivi).
  void _placeVehicleAtStart(LatLng origin) {
    final pose = NavPose(
      position: origin,
      bearingDegrees: _initialRouteBearing(_controller.state.route),
      zoom: 17.2,
    );
    _recenterUntil = DateTime.now().add(MapCameraAnimator.defaultDuration);
    _poseAnimator.setTarget(pose, jump: true);
    _relief?.start(
      at: origin,
      bearing: pose.bearingDegrees,
      route: _controller.state.route,
      target: _controller.state.directTarget,
    );
    if (_mapReady && !_isDrivingInRelief) {
      final camera = _navCameraFor(pose);
      _camera.animateTo(
        center: camera.center,
        zoom: pose.zoom,
        rotation: camera.rotation,
      );
    }
  }

  /// Mémorise la prédiction affichée au départ du guidage : c'est elle qui
  /// sera confrontée à l'issue réelle (trouvé / abandonné) pour la
  /// calibration supervisée.
  void _capturePendingSearch() {
    final state = _controller.state;
    final loop = state.loop;
    // Sans estimation, il n'y a rien à confronter à l'issue.
    if (loop == null || !loop.isEstimated) return;
    _pendingSearch = PendingSearchContext(
      startedAt: DateTime.now(),
      predictedProbability: loop.cumulativeProbability,
      isCalibrated: loop.isCalibrated,
      plannedHour: (state.plannedArrival ?? atParis(DateTime.now())).hour,
    );
  }

  void _finalizePendingSearch(SearchOutcome outcome) {
    final pending = _pendingSearch;
    _pendingSearch = null;
    if (pending == null) return;
    unawaited(_outcomeStore.record(pending.finish(outcome)));
  }

  Future<void> _startPositionTracking() async {
    final generation = ++_trackingGeneration;
    final previous = _positionSubscription;
    _positionSubscription = null;
    await previous?.cancel();
    if (!mounted ||
        generation != _trackingGeneration ||
        _controller.state.phase != ParkingMapPhase.guiding) {
      return;
    }
    try {
      final simulatedRoute = _simulating ? _controller.state.route : null;
      final stream = simulatedRoute != null
          ? RouteSimulator(route: simulatedRoute).drive()
          : _locationService.watch();
      final subscription = stream.listen((sample) {
        if (!mounted ||
            generation != _trackingGeneration ||
            _controller.state.phase != ParkingMapPhase.guiding) {
          return;
        }
        if (!sample.isUsable(DateTime.now(), maxAccuracyMeters: 60)) return;
        if (_gps != GpsSignal.good) {
          _gpsRetryTimer?.cancel();
          _gps = GpsSignal.good;
          _gpsRetryDelaySeconds = 3;
        }
        final measured = _speedReader.read(sample);
        _lastSample = measured;
        _sampleLag = _metersSinceSample = measured.metersSince(DateTime.now());
        // À l'arrêt, le silence est normal : rien n'a bougé.
        _watchGpsSilence(
          generation,
          enabled: measured.speedMetersPerSecond > 2,
        );
        // Avant que la voix ne parle : un piéton n'a rien à entendre.
        _watchParking(measured);
        _controller.updateUserPosition(
          measured.position,
          accuracyMeters: measured.accuracyMeters,
          course: measured.course,
          isOnFoot: _isOnFoot(measured),
        );
        _syncRerouting();
        _updateVehiclePose(measured);
        _prepareReckoning(measured);
        _returnToVehicle();
      }, onError: (Object _) => _handleGpsLoss(generation));
      if (!mounted ||
          generation != _trackingGeneration ||
          _controller.state.phase != ParkingMapPhase.guiding) {
        await subscription.cancel();
        return;
      }
      _positionSubscription = subscription;
      _watchGpsSilence(generation);
    } catch (_) {
      _handleGpsLoss(generation);
    }
  }

  void _watchGpsSilence(int generation, {bool enabled = true}) {
    _gpsSilenceTimer?.cancel();
    if (!enabled || _simulating) return;
    _gpsSilenceTimer = Timer.periodic(
      const Duration(seconds: 1),
      (timer) => _onGpsSilence(generation, Duration(seconds: timer.tick)),
    );
  }

  /// Le GPS se tait depuis [silence] : la voiture continue sur l'itinéraire
  /// tant qu'on peut encore dire où elle est.
  void _onGpsSilence(int generation, Duration silence) {
    if (!mounted || generation != _trackingGeneration) return;
    if (_controller.state.phase != ParkingMapPhase.guiding) return;
    if (silence < _shortSilence) return;
    final reckoning = _reckoning;
    final meters = reckoning?.metersAfter(silence, isCovered: _isCovered);
    if (meters != null) {
      setState(() {
        if (reckoning!.isInTunnel) _gps = GpsSignal.tunnel;
        _metersSinceSample = _sampleLag + meters;
        _syncGuidanceStep(_controller.state, isEstimated: true);
        _updateVehiclePose(_lastSample!);
      });
      _showLiveTrip();
    } else if (silence >= _gpsSilence) {
      _handleGpsLoss(generation);
    }
  }

  void _prepareReckoning(LocationSample sample) {
    final snapshot = _guidanceSnapshot;
    if (snapshot == null ||
        !snapshot.isOnRoute ||
        _controller.isLeavingRoute ||
        _simulating) {
      _reckoning = null;
      return;
    }
    _sampleAlong = snapshot.alongRouteMeters;
    _reckoning = DeadReckoning(
      speedMetersPerSecond: sample.speedMetersPerSecond,
      toManeuver: snapshot.distanceToNextManeuverMeters,
    );
  }

  /// Vrai si l'itinéraire est sous un tunnel, [meters] après la dernière
  /// mesure : la carte le sait, ou le nom de la voie le dit.
  bool _isCovered(double meters) {
    final along = _sampleAlong + meters;
    if (_controller.state.roadRules?.isTunnelAt(along) ?? false) return true;
    final here = _routeProgressTracker.positionAt(along);
    final before = _routeProgressTracker.positionAt(math.max(0, along - 5));
    final after = _routeProgressTracker.positionAt(along + 5);
    if (here == null || before == null || after == null || before == after) {
      return false;
    }
    final steps = _controller.state.route?.steps ?? const <RouteStep>[];
    final offsets = _routeProgressTracker.stepOffsets;
    final current = offsets.lastIndexWhere((offset) => offset <= along);
    final street = current < 0
        ? null
        : steps.elementAtOrNull(current)?.streetName?.toLowerCase();
    if (street != null && street.contains('tunnel')) return true;
    return _scene?.isCovered(here, _distance.bearing(before, after)) ?? false;
  }

  /// Cap du premier tronçon mesurable de l'itinéraire : dès le départ, la
  /// carte regarde dans le sens où l'on va rouler.
  double _initialRouteBearing(DrivingRoute? route) {
    final points = route?.points ?? const <LatLng>[];
    for (var index = 0; index + 1 < points.length; index++) {
      final a = points[index];
      final b = points[index + 1];
      if (_distance(a, b) < 3) continue;
      const radians = math.pi / 180;
      final lat1 = a.latitude * radians;
      final lat2 = b.latitude * radians;
      final deltaLon = (b.longitude - a.longitude) * radians;
      final y = math.sin(deltaLon) * math.cos(lat2);
      final x =
          math.cos(lat1) * math.sin(lat2) -
          math.sin(lat1) * math.cos(lat2) * math.cos(deltaLon);
      return (math.atan2(y, x) / radians + 360) % 360;
    }
    return 0;
  }

  /// Vitesse à afficher, `null` sans signal : la dernière connue serait fausse.
  double? get _shownSpeed =>
      _gps == GpsSignal.good ? _lastSample?.speedMetersPerSecond ?? 0 : null;

  /// Vitesse permise là où est la voiture ; `null` hors de l'itinéraire, ou si
  /// la carte ne la dit pas.
  int? get _speedLimit {
    final snapshot = _guidanceSnapshot;
    if (snapshot == null || !snapshot.isOnRoute || _controller.isLeavingRoute) {
      return null;
    }
    return _controller.state.roadRules?.speedLimitAt(snapshot.alongRouteMeters);
  }

  /// Panneaux du pays où l'on roule, cherchés une fois par itinéraire.
  SpeedSigns get _speedSigns {
    final route = _controller.state.route;
    if (route != null && !identical(route, _signedRoute)) {
      _signedRoute = route;
      _signs = speedSignsAt(route.points.first);
    }
    return _signs;
  }

  DrivingRoute? _signedRoute;
  SpeedSigns _signs = (unit: SpeedUnit.kilometers, isPlate: false);

  Widget _buildSpeedometer() => ParkSpeedometer(
    speedMetersPerSecond: _shownSpeed,
    speedLimit: _speedLimit,
    signs: _speedSigns,
  );

  /// Cible de pose pour une nouvelle mesure GPS.
  ///
  /// Tant que la mesure reste dans le couloir de l'itinéraire, le véhicule
  /// est dessiné SUR la route et regarde dans le sens de la route : pas de
  /// flèche qui flotte sur les trottoirs ni de carte qui tournoie à l'arrêt.
  /// Hors itinéraire, on montre la mesure elle-même, avancée du chemin fait
  /// depuis (c'est l'information vraie pendant un recalcul).
  void _updateVehiclePose(LocationSample measured) {
    // Descendu de voiture, on la voit là où elle est restée.
    final left = _isCarLeft ? _parkingDetector.car : null;
    final sample = left ?? measured;
    final snapshot = left == null ? _guidanceSnapshot : null;
    final snapped = snapshot?.snappedPosition;
    final onRoute =
        snapshot != null &&
        snapshot.isOnRoute &&
        snapped != null &&
        !_controller.isLeavingRoute;
    final speed = sample.speedMetersPerSecond;
    final heading = sample.headingDegrees;
    // Le cap GPS n'est fiable qu'en mouvement.
    final headingUsable =
        speed > 1.5 && heading.isFinite && heading >= 0 && heading <= 360;
    final bearing = onRoute && snapshot.routeBearingDegrees != null
        ? snapshot.routeBearingDegrees!
        : headingUsable
        ? heading
        : (_poseAnimator.current?.bearingDegrees ?? 0);
    // Zoom : on se rapproche avant une manœuvre, on prend du recul à
    // vitesse soutenue.
    final toManeuver = snapshot?.distanceToNextManeuverMeters;
    final zoom = toManeuver != null && toManeuver < 90
        ? 17.8
        : speed > 11
        ? 16.5
        : 17.2;
    final position = onRoute
        ? snapped
        : headingUsable
        ? _distance.offset(sample.position, _metersSinceSample, heading)
        : sample.position;
    _relief
      ?..shot = _driveShot
      ..addFix(
        position,
        speed: speed.isFinite && speed > 0 ? speed : 0,
        bearing: bearing,
        routeMeters: onRoute ? snapshot.alongRouteMeters : null,
      );
    _poseAnimator.setTarget(
      NavPose(position: position, bearingDegrees: bearing, zoom: zoom),
      // La scène fait rouler sa propre voiture.
      jump: _isDrivingInRelief,
    );
  }

  /// Ce que la caméra de conduite doit montrer.
  DriveShot get _driveShot => _arrived
      ? DriveShot.arrived
      : _tour.isSearching
      ? DriveShot.search
      : DriveShot.cruise;

  /// Nouvelle pose lissée : déplace la flèche et, si elle suit, la caméra.
  void _onVehiclePose(NavPose pose) {
    _vehiclePose.value = pose;
    if (!_mapReady || !_cameraFollowing || _overview) return;
    if (_controller.state.phase != ParkingMapPhase.guiding) return;
    if (_isDrivingInRelief) return;
    final recenterUntil = _recenterUntil;
    if (recenterUntil != null) {
      if (DateTime.now().isBefore(recenterUntil)) return;
      _recenterUntil = null;
    }
    final camera = _navCameraFor(pose);
    _camera.stop();
    _mapController.moveAndRotate(camera.center, pose.zoom, camera.rotation);
  }

  static double _metersPerPixel(LatLng place, double zoom) =>
      156543.03392 * math.cos(place.latitudeInRad) / math.pow(2, zoom);

  /// Caméra de conduite pour [pose] : carte orientée selon le cap, véhicule
  /// placé au tiers bas de l'écran pour voir loin devant.
  ({LatLng center, double rotation}) _navCameraFor(NavPose pose) {
    final aheadMeters =
        _viewportHeight * 0.17 * _metersPerPixel(pose.position, pose.zoom);
    return (
      center: _distance.offset(pose.position, aheadMeters, pose.bearingDegrees),
      rotation: -pose.bearingDegrees,
    );
  }

  /// Reprend le suivi du véhicule après un déplacement manuel de la carte ou
  /// une vue d'ensemble.
  void _recenterOnVehicle() {
    Haptics.selection();
    _followVehicle();
  }

  void _followVehicle() {
    _mapCalmTimer?.cancel();
    setState(() {
      _cameraFollowing = true;
      _overview = _showsChoices = false;
    });
    _relief?.follow();
    final pose = _vehiclePose.value;
    if (pose == null || !_mapReady || _isDrivingInRelief) return;
    _recenterUntil = DateTime.now().add(MapCameraAnimator.defaultDuration);
    final camera = _navCameraFor(pose);
    _camera.animateTo(
      center: camera.center,
      zoom: pose.zoom,
      rotation: camera.rotation,
    );
  }

  void _awaitMapCalm() {
    _mapCalm = _MapCalm.touched;
    _mapCalmTimer?.cancel();
    _mapCalmTimer = Timer(const Duration(seconds: 6), () {
      _mapCalm = _MapCalm.resting;
      _mapCalmTimer = Timer(
        const Duration(seconds: 9),
        () => _mapCalm = _MapCalm.forgotten,
      );
    });
  }

  /// En roulant, la carte revient d'elle-même sur la voiture, plus tôt si un
  /// virage approche : on n'a pas à lâcher le volant pour retrouver son chemin.
  void _returnToVehicle() {
    if (_cameraFollowing || (_shownSpeed ?? 0) < 3) return;
    final next = _guidanceSnapshot?.distanceToNextManeuverMeters;
    final isPressing = next != null && next < 200;
    if (_mapCalm == _MapCalm.forgotten ||
        isPressing && _mapCalm == _MapCalm.resting) {
      _followVehicle();
    }
  }

  /// Vue d'ensemble : tout l'itinéraire restant, nord en haut, et les autres
  /// façons d'y aller.
  void _showRouteOverview() {
    if (_controller.state.route == null) return;
    Haptics.selection();
    _awaitMapCalm();
    setState(() {
      _overview = true;
      // La démonstration ne roule que sur le sien.
      _showsChoices = !_simulating && !_arrived;
      _cameraFollowing = false;
    });
    _resumeMap();
    if (_showsChoices) _controller.searchChoices();
    _afterMapReady(_fitOverview);
  }

  void _fitOverview() {
    final state = _controller.state;
    final route = state.route;
    if (route == null) return;
    final snapshot = _guidanceSnapshot;
    final options = _showsChoices
        ? state.choices?.options ?? const <RouteOption>[]
        : const <RouteOption>[];
    _fitCameraTo([
      ...snapshot == null
          ? route.points
          : _routeProgressTracker.remainingPoints(route, snapshot),
      for (final option in options) ...option.route.points,
    ], label: options.isEmpty ? Size.zero : ParkRouteTag.pill);
  }

  /// Prend un autre itinéraire, et revient sur la voiture.
  void _chooseRoute(RouteOption option) {
    Haptics.medium();
    _controller.choose(option);
    _followVehicle();
  }

  /// Toucher un trait gris revient à toucher son étiquette.
  void _chooseRouteAt(LatLng point, double metersPerPixel) {
    final option = touchedAt<RouteOption>(
      _memoLayers?.otherRoutes ?? const [],
      point,
      reach: math.max(5, 22 * metersPerPixel),
    );
    if (option != null) _chooseRoute(option);
  }

  /// Une coupure GPS (tunnel, parking couvert) n'arrête plus le guidage :
  /// bannière + reprise automatique avec backoff, tant que la phase dure.
  void _handleGpsLoss(int generation) {
    if (!mounted || generation != _trackingGeneration) return;
    if (_controller.state.phase != ParkingMapPhase.guiding) return;
    _reckoning = null;
    if (_gps != GpsSignal.lost) {
      _gps = GpsSignal.lost;
      unawaited(_voiceGuidance.announceGpsLost());
      if (mounted) setState(() {});
      _showLiveTrip();
    }
    _gpsRetryTimer?.cancel();
    _gpsSilenceTimer?.cancel();
    // Écran éteint, un GPS qu'on arrête ne repart plus : celui-ci reste ouvert.
    if (!_isOnScreen) return;
    _gpsRetryTimer = Timer(Duration(seconds: _gpsRetryDelaySeconds), () {
      if (!mounted || _controller.state.phase != ParkingMapPhase.guiding) {
        return;
      }
      _gpsRetryDelaySeconds = math.min(30, _gpsRetryDelaySeconds * 2);
      unawaited(_startPositionTracking());
    });
  }

  Future<void> _stopPositionTracking() async {
    _restCompass();
    _parkingDetector.lookAway();
    _trackingGeneration++;
    final subscription = _positionSubscription;
    _positionSubscription = null;
    await subscription?.cancel();
  }

  void _stopGuidance() => _controller.stopGuidance();

  /// Dernière mesure du trajet, si elle dit encore où est la voiture.
  LocationSample? get _freshSample {
    final last = _lastSample;
    return last != null &&
            last.isUsable(DateTime.now(), maxAge: const Duration(seconds: 5))
        ? last
        : null;
  }

  /// Parking où mène le trajet ; null s'il mène ailleurs.
  ParkedGarage? get _targetGarage {
    final garage = _controller.state.targetGarage;
    if (garage != null) {
      return ParkedGarage(
        name: garage.name,
        price: garagePriceLabel(
          garage,
          moto: _tariffVehicle == TariffVehicle.motorbike,
        ),
      );
    }
    // Repris après une fermeture de l'app : le quartier n'est plus chargé.
    final trip = _trip;
    return trip?.target == _controller.state.directTarget ? trip?.garage : null;
  }

  /// Parking où l'on vient d'entrer ; null si l'on s'arrête dans la rue. Sous
  /// terre, le GPS se tait : son silence près du but dit qu'on y est.
  ParkedGarage? get _garageEntered {
    final garage = _targetGarage;
    final entrance = _controller.state.directTarget;
    if (garage == null || entrance == null) return null;
    final LocationSample? last;
    final double reach;
    if (_isCarLeft) {
      last = _parkingDetector.car;
      reach = _garageReach;
    } else if (_arrived) {
      return garage;
    } else {
      last = _freshSample == null ? _lastSample : null;
      reach = 250;
    }
    return last != null && _distance(last.position, entrance) < reach
        ? garage
        : null;
  }

  /// Jusqu'où de l'entrée la voiture qu'on a laissée est encore au parking.
  /// Entendue tout du long, elle est plus sûrement dans la rue, faute de place :
  /// la croire au parking priverait d'un ticket.
  double get _garageReach => _parkingDetector.isCarHidden
      ? 120
      : switch (_controller.state.targetGarage?.kind) {
          GarageKind.surface => 120,
          GarageKind.multiStorey || GarageKind.rooftop => 60,
          _ => 30,
        };

  /// Où est la voiture qu'on vient de garer. Le GPS se tait en sous-sol : on
  /// la note alors là où il s'est arrêté, l'entrée du parking le plus souvent.
  Future<LocationSample?> _locateCar() async {
    final last = _lastSample;
    if (last == null ||
        DateTime.now().difference(last.timestamp) > _lastPointLife) {
      return _locate(_LocationUse.park);
    }
    setState(() => _isLocating = true);
    LocationSample? now;
    try {
      final result = await locatePrecisely(
        _locationService,
        patience: const Duration(seconds: 3),
      ).timeout(const Duration(seconds: 4));
      now = result.sample;
    } catch (_) {
      // Pas de réponse à temps : reste le dernier point connu.
    }
    if (mounted) setState(() => _isLocating = false);
    if (now == null ||
        !now.isUsable(
          DateTime.now(),
          maxAge: _LocationUse.park.maxAge,
          maxAccuracyMeters: _LocationUse.park.maxAccuracyMeters,
        )) {
      return last;
    }
    // Une mesure vague qui confirme le dernier point ne le remplace pas.
    final isConfirming =
        !now.isUsable(DateTime.now()) &&
        _distance(now.position, last.position) < now.accuracyMeters + 100;
    return isConfirming ? last : now;
  }

  /// [isAutomatic] : personne n'a rien touché, on l'a compris au retour dans
  /// l'app.
  Future<void> _reportParked({bool isAutomatic = false}) async {
    if (_controller.state.phase != ParkingMapPhase.guiding) return;
    if (_simulating) {
      // Démonstration : on montre la célébration, on n'enregistre rien.
      Haptics.medium();
      _showParkedCelebration();
      _controller.stopGuidance();
      if (mounted) {
        _showSnack(
          tr('Démonstration terminée. Aucune place n’a été enregistrée.'),
        );
      }
      return;
    }
    final direct = _controller.state.isDirectGuidance;
    final garage = _garageEntered;
    final left = _isCarLeft ? _parkingDetector.car : null;
    // Le trajet vient de mesurer la voiture : inutile d'attendre encore.
    final measured = garage == null
        ? left ?? _freshSample ?? await _locateCar()
        : null;
    final position = garage == null
        ? measured?.position
        : _controller.state.directTarget;
    if (position == null ||
        !mounted ||
        _controller.state.phase != ParkingMapPhase.guiding) {
      return;
    }
    // Parking couvert ou adresse choisie : rien à partager avec la
    // communauté de la voirie, on mémorise seulement où est la voiture.
    final saveMode = direct || isAutomatic
        ? _ParkingSaveMode.deviceOnly
        : await _chooseParkingSaveMode();
    if (saveMode == null || !mounted) return;
    // Issue positive : la place a été trouvée pendant ce guidage. À
    // enregistrer avant le changement de phase (qui clôturerait la recherche
    // en « abandonnée »).
    _finalizePendingSearch(SearchOutcome.found);
    Haptics.medium();
    _showParkedCelebration();
    final parkedAt = left?.timestamp.toLocal() ?? DateTime.now();
    final share = saveMode == _ParkingSaveMode.shareZone;
    final sessionGeneration = await _keepCar(
      position,
      parkedAt: parkedAt,
      garage: garage,
    );
    _controller.stopGuidance();
    final state = _controller.state;
    final isStillActive =
        sessionGeneration == _parkingSessionGeneration &&
        state.parkedPosition == position &&
        state.parkedAt == parkedAt;
    if (share && isStillActive) {
      unawaited(_shareParkedAndConfirm(position, parkedAt, sessionGeneration));
    }
    if (isAutomatic) {
      _showSnack(tr('Votre voiture est notée là où vous l’avez laissée.'));
    }
    if (measured == null || left != null) return;
    if (parkedAt.difference(measured.timestamp) > _LocationUse.park.maxAge) {
      _showSnack(
        tr(
          'Pas de GPS ici\u00A0: voiture notée au dernier point connu. Un repère '
          'aidera à la retrouver.',
        ),
      );
    } else if (measured.accuracyMeters > 45) {
      _tellRough(measured);
    }
  }

  /// Note la voiture à [position] ; ce qui concernait l'ancienne place
  /// s'oublie. Rend le numéro de cette session.
  Future<int> _keepCar(
    LatLng position, {
    required DateTime parkedAt,
    ParkedGarage? garage,
  }) async {
    final session = ++_parkingSessionGeneration;
    // `sharedWithCommunity` décrit un fait confirmé par le backend, pas une
    // intention de partage. La session reste donc locale jusqu'au succès du
    // POST `parked`.
    _parkedSharedWithCommunity = false;
    _timer = garage == null
        ? _streetTimerAt(position)
        : ParkingTimer(garage: garage);
    unawaited(_timerStore.save(_timer).catchError((Object _) {}));
    _showLiveTicket();
    unawaited(_reminders.cancel().catchError((Object _) {}));
    unawaited(_reminders.cancelMarketAlert().catchError((Object _) {}));
    _controller.rememberParkedLocally(position, parkedAt: parkedAt);
    await _saveCar(position, parkedAt);
    return session;
  }

  Future<void> _saveCar(LatLng position, DateTime parkedAt) async {
    try {
      await _enqueueSessionStore(
        () => _parkingSessionStore.save(
          position,
          parkedAt,
          sharedWithCommunity: _parkedSharedWithCommunity,
        ),
      );
    } catch (_) {
      if (mounted) {
        _showSnack(
          tr(
            'Stationnement mémorisé pour cette session, mais la sauvegarde locale a échoué.',
          ),
        );
      }
    }
  }

  /// Prix, règles et marchés de la rue, retenus avec la voiture : sa fiche
  /// n'aura pas à renvoyer sa position pour les retrouver. Tout vient des
  /// données déjà chargées ; la distance est mesurée ici.
  ParkingTimer _streetTimerAt(LatLng position) => ParkingTimer(
    tariff: _tariffAt(position),
    curb: ParkedCurb.of(position, _controller.state.curbSpots),
    markets: ParkedMarket.near(
      position,
      _controller.state.insights?.markets ?? const [],
    ),
  );

  /// Les données du quartier arrivent parfois une fois la voiture notée.
  void _completeTimer() {
    final parked = _controller.state.parkedPosition;
    if (parked == null || _timer.garage != null) return;
    if (_timer.knowsStreet) return;
    final known = _streetTimerAt(parked);
    if (!known.knowsStreet) return;
    _saveTimer(
      _timer.withStreet(
        tariff: known.tariff,
        curb: known.curb,
        markets: known.markets,
      ),
    );
  }

  /// Note où est la voiture sans avoir suivi de trajet : ici, ou à l'endroit
  /// [at] montré sur la carte.
  Future<void> _parkHere({LatLng? at}) async {
    if (_controller.state.phase == ParkingMapPhase.guiding) {
      return _reportParked();
    }
    final measured = at == null ? await _locate(_LocationUse.park) : null;
    final position = at ?? measured?.position;
    if (position == null || !mounted) return;
    Haptics.medium();
    final before = _controller.state;
    if (before.parkedAt case final since?
        when _controller.isSameStay(position)) {
      _correctCar(position, since);
      _showSnack(tr('Votre voiture est maintenant ici.'));
      return _saveCar(position, since);
    }
    _showParkedCelebration();
    final destination = before.destination;
    if (destination == null || _distance(destination, position) > 150) {
      // Les règles et les prix de cette rue, pour la fiche de la voiture.
      _selectMapPoint(position, title: OwnNames.myCar);
    }
    await _keepCar(position, parkedAt: DateTime.now());
    if (measured != null && measured.accuracyMeters > 45) _tellRough(measured);
  }

  /// Le GPS l'avait mal placée : son ticket et son repère restent, les règles
  /// sont celles de la bonne rue.
  void _correctCar(LatLng position, DateTime since) {
    final before = _controller.state.parkedPosition!;
    _controller.rememberParkedLocally(position, parkedAt: since);
    // Un parking s'étend, et sa sortie des piétons est parfois loin.
    if (_timer.garage != null && _distance(before, position) < 120) return;
    final endsAt = _timer.endsAt;
    bool isAlert() =>
        endsAt != null &&
        _timer.changeAt(endsAt, isParis: _isOnParisStreet) != null;
    final wasAlert = isAlert();
    _saveTimer(
      _streetTimerAt(position)
          .withEnd(endsAt)
          .withNote(_timer.note)
          .withMarketAlert(_timer.marketAlertAt),
    );
    if (wasAlert && !isAlert()) {
      // « Payant dès 9 h » ne valait que pour l'autre rue.
      _saveTimer(_timer.withEnd(null));
      unawaited(_reminders.cancel().catchError((Object _) {}));
    }
  }

  void _tellRough(LocationSample measured) => _showSnack(
    tr(
      'Voiture notée à {error} près\u00A0: '
      'un repère aidera à la retrouver.',
      {'error': formatError(measured.accuracyMeters)},
    ),
  );

  /// Oublie la voiture garée. [silent] : on repart, rien à dire ni à annuler.
  Future<void> _reportFreed({bool silent = false}) async {
    final ParkingMapState(parkedPosition: position, :parkedAt) =
        _controller.state;
    if (position == null) return;
    final timer = _timer;
    final wasShared = _parkedSharedWithCommunity;
    if (!silent) Haptics.light();
    final session = ++_parkingSessionGeneration;
    _parkedSharedWithCommunity = false;
    _resetParkingTimer();
    // Ce lieu n'était que celui de la voiture : il part avec elle.
    final isOnlyTheCar =
        const {
          GeocodingKind.mapPoint,
          GeocodingKind.car,
        }.contains(_controller.state.destinationKind) &&
        _isTheCar(_controller.state.destination!);
    _controller.clearParkedLocally();
    if (!silent && isOnlyTheCar) _controller.clearDestination();
    final signal = wasShared
        ? _controller.shareCommunityEvent('freed', position)
        : null;
    void tell(String message) {
      if (silent || !mounted || session != _parkingSessionGeneration) return;
      _showSnack(
        message,
        // Touché par erreur, ce bouton ferait perdre la voiture.
        actionLabel: tr('Annuler'),
        onAction: () => _parkAgain(
          position,
          parkedAt ?? DateTime.now(),
          timer,
          freed: signal,
        ),
      );
    }

    tell(tr('Place libérée.'));
    try {
      await _enqueueSessionStore(_parkingSessionStore.clear);
    } catch (_) {
      tell(tr('Place libérée, mais le nettoyage local a échoué.'));
    }
    if (signal != null && !await signal) {
      tell(tr('Place libérée, mais le signal aux autres n’est pas parti.'));
    }
  }

  /// Libérée par erreur : la voiture retrouve sa place, son repère et ses
  /// rappels.
  Future<bool> _parkAgain(
    LatLng position,
    DateTime parkedAt,
    ParkingTimer timer, {
    required Future<bool>? freed,
  }) async {
    final state = _controller.state;
    if (state.parkedPosition != null ||
        state.phase == ParkingMapPhase.guiding) {
      return false;
    }
    final session = ++_parkingSessionGeneration;
    _controller.rememberParkedLocally(position, parkedAt: parkedAt);
    _saveTimer(timer);
    // Les autres la croient libre : on les détrompe, après ce premier signal.
    if (freed != null) {
      unawaited(
        freed.then((_) => _shareParkedAndConfirm(position, parkedAt, session)),
      );
    }
    if (_reminders.isSupported) {
      final now = _now();
      if (timer.endsAt case final endsAt? when endsAt.isAfter(now)) {
        unawaited(_scheduleReminders(endsAt));
      }
      if (timer.marketAlertAt case final at? when at.isAfter(now)) {
        final market = parkedMarketNotice(timer.markets, now);
        if (market != null) unawaited(_scheduleMarketAlert(market));
      }
    }
    try {
      await _enqueueSessionStore(
        () => _parkingSessionStore.save(
          position,
          parkedAt,
          sharedWithCommunity: false,
        ),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _shareParkedAndConfirm(
    LatLng position,
    DateTime parkedAt,
    int sessionGeneration,
  ) async {
    final success = await _controller.shareCommunityEvent('parked', position);
    if (!success) {
      _showSnack(
        tr('Stationnement mémorisé ici\u00A0; le partage n’a pas pu se faire.'),
      );
      return;
    }

    final state = _controller.state;
    final isStillActive =
        sessionGeneration == _parkingSessionGeneration &&
        state.parkedPosition == position &&
        state.parkedAt == parkedAt;
    if (!isStillActive) {
      // La personne a pu libérer la place pendant le POST. Puisque `parked`
      // vient seulement d'être confirmé, compenser sans ressusciter la session.
      unawaited(_controller.shareCommunityEvent('freed', position));
      return;
    }

    _parkedSharedWithCommunity = true;
    try {
      await _enqueueSessionStore(
        () => _parkingSessionStore.save(
          position,
          parkedAt,
          sharedWithCommunity: true,
        ),
      );
    } catch (_) {
      if (mounted) {
        _showSnack(
          tr(
            'Partage confirmé, mais son état n’a pas pu être sauvegardé localement.',
          ),
        );
      }
    }

    final currentState = _controller.state;
    final remainsActive =
        sessionGeneration == _parkingSessionGeneration &&
        currentState.parkedPosition == position &&
        currentState.parkedAt == parkedAt;
    if (!remainsActive) {
      _parkedSharedWithCommunity = false;
      try {
        await _enqueueSessionStore(() async {
          final saved = await _parkingSessionStore.load();
          if (saved?.position == position && saved?.parkedAt == parkedAt) {
            await _parkingSessionStore.clear();
          }
        });
      } catch (_) {
        // Le nettoyage principal a déjà été tenté par `_reportFreed`.
      }
    }
  }

  Future<void> _enqueueSessionStore(Future<void> Function() operation) {
    final result = _sessionStoreTail.then((_) => operation());
    _sessionStoreTail = result.then<void>((_) {}, onError: (_, _) {});
    return result;
  }

  Future<_ParkingSaveMode?> _chooseParkingSaveMode() async {
    // Le partage n'est proposé que si le service communautaire répond :
    // promettre un envoi (et une suppression sous 24 h) à un service
    // injoignable serait mentir. Sinon, on mémorise sur l'appareil, sans
    // dialogue.
    if (_controller.state.communityStatus != DataLayerStatus.fresh) {
      return _ParkingSaveMode.deviceOnly;
    }
    // Sans service distant configuré, « partager » n'aurait aucun
    // destinataire : la question n'a pas lieu d'être posée.
    if (_ownedCommunity case final community? when !community.isRemote) {
      return _ParkingSaveMode.deviceOnly;
    }
    return showDialog<_ParkingSaveMode>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Mémoriser votre stationnement')),
        content: Text(
          tr(
            'ParkRadar peut transmettre une zone arrondie d’environ {from} à {to}. '
            'Le flux public ne montre pas votre GPS exact et tronque '
            'l’horodatage à la minute\u00A0; la ligne privée est supprimée après '
            'environ 24 heures. Vous pouvez aussi tout conserver uniquement sur cet '
            'appareil.',
            {'from': formatDistance(70), 'to': formatDistance(110)},
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Annuler')),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(context, _ParkingSaveMode.deviceOnly),
            child: Text(tr('Sur cet appareil')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _ParkingSaveMode.shareZone),
            child: Text(tr('Partager la zone')),
          ),
        ],
      ),
    );
  }

  Future<void> _restoreParkingSession() async {
    try {
      final session = await _parkingSessionStore.load();
      if (!mounted || session == null) return;
      _parkedSharedWithCommunity = session.sharedWithCommunity;
      _controller.restoreParkedSession(session.position, session.parkedAt);
      if (_controller.state.parkedPosition == null) return;
      final timer = await _timerStore.load();
      if (!mounted) return;
      setState(() => _timer = timer);
      _showLiveTicket();
    } catch (_) {
      // Une préférence locale corrompue ne doit jamais bloquer la carte.
    }
  }

  void _resetParkingTimer() {
    _timer = ParkingTimer.empty;
    unawaited(_timerStore.clear().catchError((Object _) {}));
    unawaited(_reminders.cancel().catchError((Object _) {}));
    unawaited(_reminders.cancelMarketAlert().catchError((Object _) {}));
    _live.showTicket(null);
  }

  void _saveTimer(ParkingTimer timer) {
    setState(() => _timer = timer);
    unawaited(_timerStore.save(timer).catchError((Object _) {}));
    _showLiveTicket();
  }

  /// Montre la fin du ticket là où on la voit sans ouvrir l'app.
  void _showLiveTicket() {
    final endsAt = _timer.endsAt;
    _live.showTicket(
      endsAt == null
          ? null
          : TicketStatus.of(
              endsAt,
              change: _timer.changeAt(endsAt, isParis: _isOnParisStreet),
              note: _timer.note,
            ),
    );
  }

  /// Vrai si la voiture est garée dans une rue de Paris, dont l'app connaît
  /// les horaires et les tarifs. Ailleurs, la fiche renvoie au panneau ; dans
  /// un parking, à son tarif.
  bool get _isOnParisStreet => switch (_controller.state.parkedPosition) {
    final parked? =>
      _timer.garage == null && ParisParkingService.isInParis(parked),
    null => false,
  };

  /// Grille de la voiture garée : celle retenue en se garant, car la
  /// destination affichée peut être ailleurs.
  StreetParkingTariff? get _parkedTariff =>
      _timer.tariff ??
      switch (_controller.state.parkedPosition) {
        final parked? => _tariffAt(parked),
        null => null,
      };

  /// Grille de la zone tarifaire où se trouve [position] : celle de
  /// l'emplacement relevé le plus proche, sinon celle de la destination si
  /// elle est à deux pas.
  StreetParkingTariff? _tariffAt(LatLng position) {
    final state = _controller.state;
    final insights = state.insights;
    if (insights == null) return null;
    ParkingSpot? nearest;
    var shortest = 60.0;
    for (final spot in state.curbSpots) {
      final distance = _distance(spot.anchor, position);
      if (distance < shortest) {
        shortest = distance;
        nearest = spot;
      }
    }
    if (nearest != null) return tariffOfSpot(nearest, insights.tariffs);
    final destination = state.destination;
    return destination != null && _distance(destination, position) < 300
        ? insights.tariff
        : null;
  }

  /// Choix de la fin du ticket, puis programmation des rappels.
  Future<void> _chooseTimer() async {
    final now = _now();
    final isParis = _isOnParisStreet;
    final choice = await showParkSheet<ParkTimerChoice>(
      context,
      builder: (_) => ParkTimerSheet(
        now: now,
        hasTimer: _timer.endsAt != null,
        reminderSupported: _reminders.isSupported,
        isParis: isParis,
        tariff: isParis ? _parkedTariff : null,
        vehicle: _tariffVehicle,
        hasDisabledPermit: _settings.hasPmrPermit,
      ),
    );
    if (choice == null || !mounted) return;
    Haptics.selection();
    final duration = choice.duration;
    if (duration == null) {
      _saveTimer(_timer.withEnd(null));
      await _reminders.cancel();
      return;
    }
    await _setTimerEnd(now.add(duration));
  }

  /// Fin du ticket, ou de la gratuité : gardée, et rappelée si on le peut.
  Future<void> _setTimerEnd(DateTime endsAt) async {
    _saveTimer(_timer.withEnd(endsAt));
    if (!_reminders.isSupported) return;
    final granted = await _scheduleReminders(endsAt);
    if (!granted && mounted) {
      _showSnack(
        tr(
          'Notifications non autorisées\u00A0: le compte à rebours reste visible '
          'dans l’app.',
        ),
      );
    }
  }

  Future<bool> _scheduleReminders(DateTime endsAt) => _reminders.schedule(
    endsAt: endsAt,
    change: _timer.changeAt(endsAt, isParis: _isOnParisStreet),
    placeNote: _timer.note,
  );

  /// Rappel la veille d'un marché proche de la voiture, sur demande.
  Future<void> _scheduleMarketAlert(ParkedMarketNotice notice) async {
    final planned = notice.alertAt;
    if (planned == null) return;
    Haptics.selection();
    // En test manuel, le rappel part une minute plus tard.
    final at = AppConfig.debugShortTimer
        ? _now().add(const Duration(minutes: 1))
        : planned;
    final start = atParis(notice.sessionStart);
    final granted = await _reminders.scheduleMarketAlert(
      at: at,
      title: tr('Marché demain près de votre voiture'),
      body: tr(
        '{market} {from}. Le stationnement peut y être interdit\u00A0: '
        'vérifiez les panneaux.',
        {'market': notice.marketName, 'from': grammar.from(start, start)},
      ),
    );
    if (!mounted) return;
    if (!granted) {
      _showSnack(
        tr(
          'Notifications non autorisées\u00A0: l’avertissement reste visible dans '
          'l’app.',
        ),
      );
      return;
    }
    _saveTimer(_timer.withMarketAlert(at));
  }

  /// Repère libre de la place (« 2e sous-sol, place 214 »).
  Future<void> _editParkingNote() async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _ParkingNoteDialog(initial: _timer.note ?? ''),
    );
    if (note == null || !mounted) return;
    _saveTimer(_timer.withNote(note));
    // Le repère figure dans le rappel : on le reprogramme s'il y en a un.
    final endsAt = _timer.endsAt;
    if (endsAt != null && _reminders.isSupported) {
      unawaited(_scheduleReminders(endsAt));
    }
  }

  // ── À pied ───────────────────────────────────────────────────────────────

  /// Marche en cours, vers la voiture ou la destination.
  WalkController? _walk;

  /// Ce que la carte et la fiche montrent déjà de cette marche.
  Object? _walkShown;

  /// Vrai tant que la carte suit le marcheur et se tourne avec lui.
  bool _isWalkFollowed = false;

  late final Compass _compass =
      widget.compass ??
      (isFlutterTestEnvironment ? const NoCompass() : Compass.device());
  StreamSubscription<double>? _compassReading;

  /// Vers où est tourné le téléphone ; null sans boussole.
  final ValueNotifier<double?> _heading = ValueNotifier(null);

  /// Vrai si la boussole sait où l'on est. Sans cela, celle d'un Android montre
  /// le nord des aimants, à plus de dix degrés du vrai dans certains pays.
  bool _isCompassPlaced = false;

  void _readCompass() {
    final me = _controller.state.userPosition;
    if (_compassReading case final reading?) {
      if (_isCompassPlaced || me == null) return;
      unawaited(reading.cancel());
    }
    _isCompassPlaced = me != null;
    final needle = SteadyNeedle();
    _compassReading = _compass
        .headings(around: me)
        .listen((heading) => _heading.value = needle.read(heading));
  }

  void _restCompass() {
    unawaited(_compassReading?.cancel());
    _compassReading = null;
    _heading.value = null;
  }

  /// Au-delà, on n'y va plus à pied, mais on veut voir où c'est.
  static const _longestWalk = 5000.0;

  /// Conduit à pied jusqu'à [target], sans quitter l'app.
  Future<void> _startWalk(LatLng target, {required bool isToCar}) async {
    Haptics.medium();
    // Une position d'avant le trajet dirait encore la voiture au loin.
    final known = switch (_lastSample) {
      final sample? when sample.isUsable(DateTime.now()) => sample,
      _ => null,
    };
    bool isTooFar(LocationSample me) =>
        _distance(me.position, target) > _longestWalk;
    if (known != null && isTooFar(known)) {
      return _showFarAway(known.position, target, isToCar: isToCar);
    }
    // Tout de suite : un navigateur ne prête sa boussole que pendant l'appui.
    _readCompass();
    _walk?.dispose();
    final walk = WalkController(
      target: target,
      isToCar: isToCar,
      compass: _heading,
      fetchRoute: widget.fetchWalkingRoute ?? _ownedWalking?.between,
    )..addListener(_onWalk);
    setState(() {
      _walk = walk;
      _walkShown = null;
      _isWalkFollowed = true;
      _isMapOnMe = false;
      _sheetExtent = ParkSheetExtent.half;
    });
    WakelockPlus.enable().ignore();
    final sample = known ?? await _locate(_LocationUse.look);
    if (!mounted || _walk != walk) return;
    // [_locate] a dit pourquoi il ne trouve rien.
    if (sample == null) return _stopWalk();
    if (isTooFar(sample)) {
      _stopWalk();
      return _showFarAway(sample.position, target, isToCar: isToCar);
    }
    walk.moveTo(sample);
    // Le GPS mesure maintenant chaque pas.
    await _followMe();
  }

  /// La voiture est à des kilomètres : on la montre, et l'app de cartes du
  /// téléphone connaît les transports.
  void _showFarAway(LatLng me, LatLng target, {required bool isToCar}) {
    _flyTo(target);
    final point =
        '${target.latitude.toStringAsFixed(6)},'
        '${target.longitude.toStringAsFixed(6)}';
    final isApple = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    _showSnack(
      '${isToCar ? tr('Voiture') : tr('Destination')} '
      '${_carLabel(me, target)}.',
      actionLabel: tr('En transports'),
      onAction: () => _openExternalLink(
        isApple
            ? 'https://maps.apple.com/?daddr=$point&dirflg=r'
            : 'https://www.google.com/maps/dir/?api=1&destination=$point'
                  '&travelmode=transit',
      ),
    );
  }

  void _onWalk() {
    final walk = _walk;
    if (walk == null) return;
    final shown = (walk.ahead, walk.direction?.isThere);
    if (shown != _walkShown) setState(() => _walkShown = shown);
    if (_isWalkFollowed) _faceWalk(walk);
  }

  /// Ce qu'on a devant soi, en haut de la carte, de plus près à mesure qu'on
  /// approche. Tant qu'on ignore vers où regarde le marcheur : tout le chemin.
  void _faceWalk(WalkController walk) {
    final me = _controller.state.userPosition;
    final direction = walk.direction;
    if (me == null || direction == null || !_mapReady) return;
    final heading = walk.heading;
    if (heading == null) {
      _fitCameraTo([me, ...walk.ahead, walk.target]);
      return;
    }
    // Le marcheur en bas, ce qui l'attend au-dessus.
    final shownMeters = 1.5 * direction.meters.clamp(60, 250);
    final free = _viewportHeight - _sceneInsets().vertical;
    final metersPerPixel = shownMeters / math.max(200, free);
    final zoom =
        math.log(156543.034 * math.cos(me.latitudeInRad) / metersPerPixel) /
        math.ln2;
    _camera.animateTo(
      center: _centerShowing(
        _distance.offset(me, 0.3 * shownMeters, heading),
        zoom.clamp(16, 18.6),
        rotation: -heading,
      ),
      zoom: zoom.clamp(16, 18.6),
      rotation: -heading,
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeOut,
    );
  }

  /// La marche est finie, ou on l'arrête : la fiche de la voiture revient.
  void _stopWalk() {
    if (_walk == null) return;
    Haptics.selection();
    _endWalk();
    _mapMovedByUser = false;
    _framedFor = null;
    _frameResults(_controller.state);
    unawaited(_followMe());
  }

  void _endWalk() {
    final walk = _walk;
    if (walk == null) return;
    setState(() => _walk = null);
    // Il prévient peut-être en ce moment même.
    scheduleMicrotask(walk.dispose);
    WakelockPlus.disable().ignore();
    if (_mapReady) _camera.animateTo(rotation: 0);
  }

  /// Page officielle « Payer son stationnement » de la Ville de Paris
  /// (applications agréées, horodateurs, tarifs).
  Future<void> _openPayment() =>
      _openExternalLink(ParisStreetParkingRules.sourceUrl);

  // ── Réglages ─────────────────────────────────────────────────────────────

  Future<void> _loadSettings() async {
    final AppSettings settings;
    try {
      settings = await _settingsStore.load();
    } catch (_) {
      // Réglages illisibles : on garde les valeurs par défaut.
      return;
    }
    if (!mounted) return;
    _applySettings(settings, persist: false);
    if (!settings.onboardingSeen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _linkedPlace == null) unawaited(_showOnboarding());
      });
    }
  }

  /// Bienvenue, une seule fois : dès qu'elle a été affichée, on le retient,
  /// qu'elle soit fermée par « Commencer » ou balayée.
  Future<void> _showOnboarding() async {
    var openAbout = false;
    await showParkSheet<void>(
      context,
      builder: (sheetContext) => ParkOnboardingSheet(
        onStart: () => Navigator.pop(sheetContext),
        onAbout: () {
          openAbout = true;
          Navigator.pop(sheetContext);
        },
      ),
    );
    if (!mounted) return;
    _applySettings(_settings.copyWith(onboardingSeen: true));
    if (openAbout) unawaited(_openAbout());
  }

  void _applySettings(AppSettings settings, {bool persist = true}) {
    setState(() {
      _settings = settings;
      _voiceMuted = settings.voiceMuted;
    });
    _syncMute();
    widget.onSettings?.call(settings);
    _configureVoice();
    _controller.setProfile(settings.parkingProfile);
    if (persist) {
      unawaited(_settingsStore.save(settings).catchError((Object _) {}));
    }
  }

  void _configureVoice() => _voiceGuidance.engine.configure(
    voiceId: _settings.voiceId,
    pace: _settings.voicePace,
  );

  /// Langue des raccourcis de l'icône et de la voix.
  AppLanguage _language = appLanguage;

  @override
  void didUpdateWidget(MapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_language == appLanguage) return;
    _language = appLanguage;
    _configureVoice();
    _offerShortcuts();
  }

  /// Choix de la voix, par-dessus les réglages.
  Future<AppSettings> _chooseVoice() async {
    Haptics.selection();
    await showParkSheet<void>(
      context,
      builder: (_) => ParkVoiceSheet(
        settings: _settings,
        voices: _voiceGuidance.engine.voices(),
        onChanged: (settings) {
          _applySettings(settings);
          unawaited(_voiceGuidance.playSample());
        },
      ),
    );
    return _settings;
  }

  Future<void> _openSettings() async {
    Haptics.selection();
    await showParkSheet<void>(
      context,
      builder: (sheetContext) => ParkSettingsSheet(
        settings: _settings,
        version: AppConfig.appVersion,
        onChanged: _applySettings,
        onChooseVoice: _chooseVoice,
        onOpenTariffRules: () => unawaited(_openPayment()),
        onAbout: () {
          Navigator.pop(sheetContext);
          unawaited(_openAbout());
        },
        onEraseData: () {
          Navigator.pop(sheetContext);
          unawaited(_eraseLocalData());
        },
      ),
    );
  }

  /// Efface tout ce que ParkRadar garde sur l'appareil : lieux enregistrés,
  /// voiture garée, minuteur, réglages, historique de recherches et jeton
  /// d'installation. Rien de tout cela n'existe ailleurs.
  Future<void> _eraseLocalData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Effacer mes données locales\u00A0?')),
        content: Text(
          tr(
            'Lieux enregistrés, voiture garée, minuteur, réglages et '
            'historique seront supprimés de cet appareil. Cette action est '
            'définitive.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr('Annuler')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Effacer')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    // Session garée : oubliée sans signal communautaire (on efface, on ne
    // déclare pas une place libérée).
    _parkingSessionGeneration++;
    _parkedSharedWithCommunity = false;
    _resetParkingTimer();
    _controller.clearParkedLocally();
    _controller.dismissNotice();
    setState(() {
      _savedPlaces = SavedPlaces.empty;
      _definingPlace = null;
    });
    _forgetTrip();
    _offerShortcuts();
    _applySettings(const AppSettings(), persist: false);

    Future<void> quietly(Future<void> Function() action) async {
      try {
        await action();
      } catch (_) {
        // Un stockage déjà vide ou indisponible n'empêche pas les autres.
      }
    }

    await quietly(() => _enqueueSessionStore(_parkingSessionStore.clear));
    await quietly(() => _savedPlacesStore.save(SavedPlaces.empty));
    await quietly(() => _settingsStore.save(const AppSettings()));
    await quietly(_timerStore.clear);
    // Tout le reste (historique de recherches, jeton d'installation,
    // calibration) vit dans les préférences de l'app : on les vide en bloc.
    unawaited(
      quietly(() async {
        final preferences = await SharedPreferences.getInstance();
        await preferences.clear();
      }),
    );
    if (mounted) _showSnack(tr('Données locales effacées.'));
  }

  void _showSnack(
    String message, {
    String? actionLabel,
    Future<void> Function()? onAction,
  }) {
    if (!mounted) return;
    // La fiche change souvent avec le message : on attend sa nouvelle taille.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        // Le clavier se ferme : la fiche va encore remonter, et le message avec.
        if (_isTyping && !_searchFocusNode.hasFocus) {
          _messageAfterTyping = () =>
              _showSnack(message, actionLabel: actionLabel, onAction: onAction);
          return;
        }
        // Le dernier message remplace le précédent : une confirmation ne doit
        // pas attendre derrière une consigne déjà périmée.
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(message),
              margin: _messageMargin(),
              actionOverflowThreshold: 0.35,
              // Le temps de lire et de viser, puis la carte se découvre. Un
              // lecteur d'écran, lui, peut avoir besoin de bien plus.
              duration: Duration(seconds: actionLabel == null ? 4 : 8),
              persist:
                  actionLabel != null &&
                  MediaQuery.accessibleNavigationOf(context),
              action: actionLabel == null || onAction == null
                  ? null
                  : SnackBarAction(
                      label: actionLabel,
                      onPressed: () => unawaited(onAction()),
                    ),
            ),
          );
      })
      ..ensureVisualUpdate();
  }

  /// Un message se pose au-dessus de la fiche et de la mention des sources :
  /// il ne cache jamais le bouton qu'on vise. En conduite, il prend la place de
  /// cette mention, à côté du compteur : plus haut, il cacherait la voiture.
  EdgeInsets _messageMargin() {
    if (_sidePanelLayout) {
      final free = _sceneInsets();
      // Le message s'écarte déjà de l'encoche.
      final notch = MediaQuery.paddingOf(context);
      return EdgeInsets.fromLTRB(
        free.left - notch.left,
        0,
        free.right - notch.right,
        12,
      );
    }
    final guiding = _controller.state.phase == ParkingMapPhase.guiding;
    final mention = _rectOf(_attributionKey);
    final row = _rectOf(_aboveSheetKey);
    final edge = (guiding ? row?.bottom : row?.top) ?? _viewportHeight;
    final below = _viewportHeight - edge - MediaQuery.paddingOf(context).bottom;
    return EdgeInsets.fromLTRB(
      guiding ? mention?.left ?? 12 : 12,
      0,
      12,
      (guiding ? below : below + ParkRadarSpacing.xxs).clamp(
        12.0,
        _viewportHeight * 0.78,
      ),
    );
  }

  /// La pastille d'attribution ouvre « À propos » : c'est là que figurent
  /// les mentions complètes et les liens exigés par chaque source
  /// (OpenStreetMap, OpenMapTiles, Ville de Paris, IGN, itinéraire).
  Future<void> _openMapAttribution() => _openAbout();

  Future<void> _openAbout() async {
    await showParkSheet<void>(
      context,
      builder: (_) => ParkAboutSheet(
        version: AppConfig.appVersion,
        onOpenLink: (url) => unawaited(_openExternalLink(url)),
      ),
    );
  }

  Future<void> _pickArrivalHour() async {
    final state = _controller.state;
    final localNow = state.place?.localTime(_now());
    if (localNow == null) return;
    Haptics.selection();
    await showParkSheet<void>(
      context,
      builder: (sheetContext) => ParkArrivalSheet(
        localNow: localNow,
        selectedHour: state.plannedArrival?.hour,
        onSelected: (hour) {
          Navigator.pop(sheetContext);
          _controller.setArrivalHour(hour);
        },
      ),
    );
  }

  /// Durée du séjour : ce que coûtent la rue et le parking.
  Future<void> _pickStay() async {
    final state = _controller.state;
    final options = _viewFor(state).stay;
    final now = _now();
    final arrival = state.plannedArrival ?? state.place?.localTime(now);
    if (options == null || arrival == null) return;
    Haptics.selection();
    await showParkSheet<void>(
      context,
      builder: (sheetContext) => ParkStaySheet(
        options: options,
        arrival: arrival,
        optionsFor: (stay) => StayOptions.of(state, _viewFor(state).garages, (
          now: now,
          vehicle: _tariffVehicle,
          hasDisabledPermit: _settings.hasPmrPermit,
        ), stay),
        onChanged: (stay) => setState(() => _stayDuration = stay),
        onOpenStreet: (spot) => unawaited(_openSpot(spot)),
        onOpenGarage: (summary) => unawaited(_openGarage(summary)),
        onGoToGarage: (summary) {
          Navigator.pop(sheetContext);
          unawaited(
            _startDirectGuidance(summary.garage.position, summary.garage.name),
          );
        },
      ),
    );
  }

  void _onTileError() {
    if (_tileUnavailable || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_tileUnavailable) {
        setState(() => _tileUnavailable = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = _controller.state;
    _camera.reduceMotion = MediaQuery.disableAnimationsOf(context);
    _poseAnimator.reduceMotion = _camera.reduceMotion;
    _scene?.reduceMotion = _camera.reduceMotion;
    // Clavier ouvert : seuls le champ et ses résultats comptent.
    final isTyping = _isTyping;
    final scaffold = Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final sidePanel = ParkRadarBreakpoints.usesSidePanel(
            constraints.biggest,
          );
          if (constraints.maxHeight.isFinite) {
            _viewportHeight = constraints.maxHeight;
          }
          _sidePanelLayout = sidePanel;
          final mode = _layerMode(state);
          // INVARIANT ANTI-« VOILE » — tout enfant non positionné de ce
          // Stack reçoit des contraintes lâches mais bornées : un Align /
          // Center / Container(alignment:) NON facturé s'y étire plein
          // écran. C'est voulu pour positionner (contrôles, overlay haut,
          // panneau, chargement) et sans danger tant que le widget étiré ne
          // porte AUCUNE couleur, décoration ni Semantics bloquant :
          //  - le fond vit sur un descendant shrink-wrappé (Align
          //    widthFactor/heightFactor: 1 — cf. _AttributionPill —, taille
          //    fixe, ou Column/Wrap en mainAxisSize.min) ;
          //  - les couches purement visuelles plein écran passent sous
          //    IgnorePointer (scrim, célébration, chargement).
          // Ne JAMAIS « corriger » en facturant les Align de positionnement
          // (_buildMapControls, ParkMapOverlayShell, ParkResponsiveMapPanel) :
          // le Stack les enverrait en haut-gauche. Régression couverte par le
          // test « anti-voile » de map_screen_test.dart.
          return Stack(
            children: [
              Positioned.fill(child: _buildMap(state, mode, sidePanel)),
              // Scrim dégradé : assoit la lisibilité de la recherche et de la
              // légende sur fond de tuiles claires (pattern Waze/Google Maps).
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                // Couché, un téléphone n'affiche ni heure ni batterie.
                height: sidePanel ? 2 * _notch.top : 120,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        // Même condition que _buildMap : le guidage force
                        // la carte sombre même en thème clair. Sombre : voile
                        // noir. Clair : voile BLANC, pattern carte claire
                        // Apple/Google — il assoit aussi les icônes sombres
                        // de la status bar. (Le token mapScrim reste réservé
                        // aux barriers de modales.)
                        colors: _isMapDark(state)
                            ? const [Color(0xD9000000), Color(0x00000000)]
                            : const [Color(0xBFFFFFFF), Color(0x00FFFFFF)],
                      ),
                    ),
                  ),
                ),
              ),
              if (isTyping)
                const SizedBox.shrink()
              else
                _buildMapControls(state, sidePanel),
              _buildTopOverlay(state, mode),
              Visibility(
                visible: !_isSearchOpen(state),
                maintainState: true,
                child: _buildResponsivePanel(state),
              ),
              if (_celebrating)
                const Positioned.fill(
                  child: IgnorePointer(child: ParkConfetti()),
                ),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedSwitcher(
                    duration: ParkRadarMotion.panel, // pop d'entrée
                    reverseDuration: ParkRadarMotion.standard, // sortie vive
                    transitionBuilder: (child, animation) {
                      // easeOutBack dépasse 1.0 : il ne pilote QUE l'échelle
                      // (une opacité > 1 lèverait un assert).
                      final scale = Tween<double>(begin: 0.4, end: 1).animate(
                        CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutBack,
                          reverseCurve: Curves.easeIn,
                        ),
                      );
                      final fade = CurvedAnimation(
                        parent: animation,
                        curve: const Interval(0, 0.4, curve: Curves.easeOut),
                      );
                      return FadeTransition(
                        opacity: fade,
                        child: ScaleTransition(scale: scale, child: child),
                      );
                    },
                    child: _celebrating
                        ? Center(
                            key: const ValueKey('celebration'),
                            child: _celebrationBadge(),
                          )
                        : const SizedBox.shrink(
                            key: ValueKey('celebration-off'),
                          ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
    // Thème conduite : contraste élevé forcé pendant le guidage, quelle que
    // soit la préférence système — l'écran est lu d'un coup d'œil au volant.
    // L'enveloppe est la même hors guidage : ne la poser qu'au départ
    // recréerait toute la carte et rechargerait ses tuiles.
    final guiding = state.phase == ParkingMapPhase.guiding;
    final theme = Theme.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Carte sombre => icônes de barre d'état claires (heure, batterie).
      value: _isMapDark(state)
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Theme(
        data: guiding ? ParkRadarTheme.dark : theme,
        child: ListenableBuilder(
          listenable: _searchFocusNode,
          builder: (context, child) => PopScope(
            canPop: !_canGoBack(state),
            onPopInvokedWithResult: (hasLeft, _) {
              if (!hasLeft) _goBack();
            },
            child: child!,
          ),
          child: scaffold,
        ),
      ),
    );
  }

  /// Vrai s'il reste quelque chose à refermer avant de quitter l'app.
  bool _canGoBack(ParkingMapState state) =>
      _searchFocusNode.hasFocus ||
      _definingPlace != null ||
      switch (_layerMode(state)) {
        _MapLayerMode.route ||
        _MapLayerMode.walk ||
        _MapLayerMode.spots => true,
        // La fiche de la voiture est l'accueil tant qu'on est garé.
        _MapLayerMode.parked => false,
        _MapLayerMode.overview => state.destination != null,
      };

  /// « Retour » d'Android, ou du navigateur : referme ce qui est ouvert, du
  /// dernier au premier.
  void _goBack() {
    final state = _controller.state;
    if (_searchFocusNode.hasFocus) return _leaveSearch();
    if (state.phase == ParkingMapPhase.guiding) return _goBackWhileDriving();
    switch (_layerMode(state)) {
      case _MapLayerMode.route:
        _controller.stopGuidance();
      case _MapLayerMode.walk:
        _stopWalk();
      case _MapLayerMode.spots:
        _controller.toggleLegalLayer();
      case _MapLayerMode.parked || _MapLayerMode.overview:
        _clearSearch();
    }
  }

  void _goBackWhileDriving() {
    if (_tripExtent != ParkSheetExtent.low) {
      return _openTrip(ParkSheetExtent.low);
    }
    if (!_cameraFollowing || _overview) return _recenterOnVehicle();
    // Un trajet ne se perd pas d'un geste malheureux.
    final last = _lastBackWhileDriving;
    final now = DateTime.now();
    if (_arrived || last != null && now.difference(last).inSeconds < 4) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      _lastBackWhileDriving = null;
      return _stopGuidance();
    }
    _lastBackWhileDriving = now;
    _showSnack(tr('Encore une fois pour arrêter le trajet.'));
  }

  DateTime? _lastBackWhileDriving;

  /// Vrai si la carte est sombre. En conduite, elle suit l'heure qu'il est, en
  /// ville comme à plat : passer à la vue d'ensemble n'éteint pas la lumière.
  bool _isMapDark(ParkingMapState state) {
    if (state.phase != ParkingMapPhase.guiding) {
      return Theme.of(context).brightness == Brightness.dark;
    }
    return _relief == null || !_cover.isBright;
  }

  Widget _buildMap(ParkingMapState state, _MapLayerMode mode, bool sidePanel) {
    final guiding = state.phase == ParkingMapPhase.guiding;
    final isDark = _isMapDark(state);
    final colors = isDark ? ParkRadarColors.dark : ParkRadarColors.light;
    // Un template sombre dédié (env MAP_TILE_URL_TEMPLATE_DARK) est déjà
    // sombre : ne surtout pas l'inverser (la config retombe sur le template
    // clair OSM quand l'env est vide — cas prod).
    // ── Fond de carte ──
    // Chemin nominal : vectoriel GPU (styles ParkRadar sur OpenFreeMap).
    // Replis conservés à l'identique : MAP_RENDERER=raster, flutter test,
    // styles pas encore chargés ou invalides.
    final vectorLayer = _vectorRendererActive
        ? buildVectorBaseLayer(dark: isDark)
        : null;
    final hasNativeDarkTiles =
        AppConfig.mapTileUrlTemplateDark != AppConfig.mapTileUrlTemplate;
    // Le filtre d'adoucissement clair ne vaut que pour l'OSM standard : les
    // fonds pré-stylés (CARTO/Stadia) sont déjà propres.
    final osmStandardLight =
        AppConfig.mapTileUrlTemplate == AppConfig.osmStandardTileTemplate;
    final ColorFilter? tileFilter = isDark
        ? (hasNativeDarkTiles ? null : ParkRadarMapFilters.dark)
        : (osmStandardLight ? ParkRadarMapFilters.light : null);
    final tileLayer = TileLayer(
      urlTemplate: isDark
          ? AppConfig.mapTileUrlTemplateDark
          : AppConfig.mapTileUrlTemplate,
      // Identifie l'app auprès du serveur de tuiles (règle d'usage OSM).
      userAgentPackageName: 'fr.zakariatabout.parkingApp',
      tileProvider: isFlutterTestEnvironment ? SilentTiles() : null,
      maxNativeZoom: 19,
      evictErrorTileStrategy: EvictErrorTileStrategy.notVisible,
      errorTileCallback: (_, _, _) => _onTileError(),
      tileUpdateTransformer: _camera.tileUpdates,
      // Apparition soyeuse des tuiles, alignée sur ParkRadarMotion.standard.
      tileDisplay: const TileDisplay.fadeIn(
        duration: Duration(milliseconds: 200),
      ),
    );
    final Widget baseLayer;
    if (_awaitsCity) {
      baseLayer = const SizedBox.shrink();
    } else if (vectorLayer != null) {
      baseLayer = vectorLayer;
    } else if (tileFilter == null) {
      baseLayer = tileLayer;
    } else {
      baseLayer = ColorFiltered(colorFilter: tileFilter, child: tileLayer);
    }
    // Peint par FlutterMap SOUS les children : il transparaît pendant le
    // chargement et en cas d'erreur de tuile (pas de fade-in en GPU).
    // Vectoriel : EXACTEMENT le background-color du style actif.
    final backdrop =
        (vectorLayer == null ? null : vectorBackgroundColor(dark: isDark)) ??
        (isDark
            ? (hasNativeDarkTiles
                  // Fond CARTO Dark Matter RASTER (dark_all) :
                  // @landmass_fill #090909 — achromatique.
                  ? const Color(0xFF090909)
                  : ParkRadarMapFilters.darkBackdrop)
            : (osmStandardLight
                  ? ParkRadarMapFilters.lightBackdrop
                  // Fond CARTO Positron (@landmass_fill #fafaf8).
                  : const Color(0xFFFAFAF8)));
    final opening = _opening;
    if (opening == null) return ColoredBox(color: backdrop);
    final layers = _layersFor(state, mode, colors);
    final scene = _relief;
    // Entièrement recouverte, la carte à plat n'a rien à dessiner ni à
    // télécharger : elle ne sert plus qu'à calculer les cadrages.
    final needsMap = scene == null || _cover.needsMap;
    if (scene != null) _furnishScene(state, layers);
    final flat = _buildFlatMap(
      state,
      mode,
      layers,
      baseLayer: baseLayer,
      backdrop: backdrop,
      opening: opening,
      colors: colors,
      isDrawn: needsMap,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(offstage: !needsMap, child: flat),
        if (scene != null)
          IgnorePointer(
            ignoring: !_cover.isShown,
            child: ExcludeSemantics(
              excluding: !_cover.isShown,
              child: CityScene(
                controller: scene,
                pins: _cover.isShown ? _scenePins : const [],
                insets: _sceneInsets,
                obstacles: _sceneObstacles,
                palette: guiding
                    ? null
                    : isDark
                    ? ScenePalette.night
                    : ScenePalette.day,
                onCamera: _onSceneCamera,
                onTap: !guiding
                    ? _onSceneTap
                    : _showsChoices
                    ? _chooseRouteAt
                    : null,
                onLongPress: guiding || _walk != null
                    ? null
                    : (point) {
                        Haptics.medium();
                        _selectMapPoint(point);
                      },
              ),
            ),
          ),
        // Téléphone : l'attribution vit au-dessus de la feuille basse
        // (aboveSheet). Ici : panneau latéral uniquement.
        if (sidePanel)
          _MapAttribution(
            pillKey: _attributionKey,
            alignment: Alignment.bottomLeft,
            label: _attributionLabel(state),
            onTap: _openMapAttribution,
          ),
      ],
    );
  }

  /// La carte à plat montre autre chose : la boussole et la ville suivent.
  void _onFlatCamera(MapCamera camera) {
    final step = (camera.zoom * 2).floor() / 2;
    if (step != _zoomStep) setState(() => _zoomStep = step);
    _bearing.value = -camera.rotation;
    if (!_isMirroring) _relief?.look(flatViewOf(camera));
  }

  /// Toucher la carte quitte la recherche : ses réponses s'effacent, la
  /// question reste écrite.
  void _leaveSearch() {
    _searchFocusNode.unfocus();
    // Abandonnée avant sa réponse, elle n'a pas « rien trouvé ».
    _typedQuery = null;
    _controller.dismissSuggestions();
  }

  /// Plus de destination, ni de question.
  void _clearSearch() {
    _typedQuery = null;
    if (_definingPlace != null) setState(() => _definingPlace = null);
    _controller.clearDestination();
  }

  /// Toucher la ville ouvre la règle du trottoir le plus proche.
  void _onSceneTap(LatLng point, double metersPerPixel) {
    _leaveSearch();
    final spot = touchedAt<ParkingSpot>(
      _memoLayers?.curbs ?? const [],
      point,
      reach: math.max(5, 18 * metersPerPixel),
    );
    if (spot == null) return;
    Haptics.selection();
    unawaited(_openSpot(spot));
  }

  Widget _buildFlatMap(
    ParkingMapState state,
    _MapLayerMode mode,
    _MapLayers layers, {
    required Widget baseLayer,
    required Color backdrop,
    required ({LatLng target, double zoom}) opening,
    required ParkRadarColors colors,
    required bool isDrawn,
  }) {
    final guiding = state.phase == ParkingMapPhase.guiding;
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: opening.target,
        initialZoom: opening.zoom,
        // Assez loin pour passer d'une ville à l'autre.
        minZoom: 3,
        maxZoom: 20,
        backgroundColor: backdrop,
        onMapReady: _onMapReady,
        onTap: (_, point) {
          if (!guiding) return _leaveSearch();
          if (_showsChoices) {
            _chooseRouteAt(
              point,
              _metersPerPixel(point, _mapController.camera.zoom),
            );
          }
        },
        // Un appui long choisit ce point comme destination.
        onLongPress: guiding || _walk != null
            ? null
            : (_, point) {
                Haptics.medium();
                _selectMapPoint(point);
              },
        onPositionChanged: (camera, hasGesture) {
          _onFlatCamera(camera);
          if (hasGesture) {
            // La carte est dans la main de l'utilisateur.
            _camera.stop();
            _handleMapGesture(camera);
          }
        },
        // La carte ne signale pas là-haut qu'elle n'a fait que tourner ou
        // changer de taille : clavier ouvert, téléphone couché.
        onMapEvent: (event) {
          if (event is MapEventRotate ||
              event is MapEventNonRotatedSizeChange) {
            // La vue que porte l'annonce d'une taille peut avoir vieilli.
            _onFlatCamera(_mapController.camera);
          }
        },
      ),
      children: !isDrawn
          ? const []
          : [
              baseLayer,
              if (layers.bands.isNotEmpty)
                PolylineLayer(polylines: layers.bands),
              if (layers.path case final path?)
                PolylineLayer(polylines: [path]),
              if (layers.curbs.isNotEmpty)
                // Toucher une rue ouvre sa règle. Rien à toucher en conduite.
                GestureDetector(
                  onTap: guiding ? null : _openTouchedCurb,
                  child: PolylineLayer<ParkingSpot>(
                    polylines: layers.curbs,
                    hitNotifier: _curbHit,
                    minimumHitbox: 14,
                  ),
                ),
              if (layers.spaces.isNotEmpty) CircleLayer(circles: layers.spaces),
              if (layers.otherRoutes.isNotEmpty)
                PolylineLayer(polylines: layers.otherRoutes),
              if (mode == _MapLayerMode.route)
                if (state.route != null)
                  TweenAnimationBuilder<double>(
                    // Nouvelle route => nouvelle clé => la révélation rejoue ;
                    // simple rebuild => aucun redémarrage.
                    key: ValueKey(state.route),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 350),
                    curve: ParkRadarMotion.enter,
                    builder: (context, t, _) {
                      // En conduite, la partie déjà parcourue s'efface derrière
                      // le véhicule : on ne trace que ce qu'il reste à faire.
                      final snapshot = _guidanceSnapshot;
                      final points = guiding && snapshot != null
                          ? _routeProgressTracker.remainingPoints(
                              state.route!,
                              snapshot,
                            )
                          : state.route!.points;
                      final routeColor = guiding
                          ? ParkRadarNav.route
                          : colors.route;
                      final casing = guiding
                          ? ParkRadarNav.routeCasing
                          : colors.routeCasing;
                      return PolylineLayer(
                        polylines: [
                          // 1. Halo lumineux (trait large translucide, pas de blur).
                          Polyline(
                            points: points,
                            strokeWidth: 1 + (guiding ? 21 : 17) * t,
                            color: colors.routeGlow.withValues(
                              alpha: colors.routeGlow.a * t,
                            ),
                          ),
                          // 2. Corps du trait : bleu vif liseré de blanc en
                          // conduite (lisible sur carte sombre), casé selon le
                          // thème en aperçu.
                          Polyline(
                            points: points,
                            strokeWidth: (guiding ? 8 : 6) + 3 * t,
                            borderStrokeWidth: (guiding ? 3.5 : 3) * t,
                            borderColor: casing.withValues(alpha: t),
                            color: routeColor.withValues(
                              alpha: 0.25 + 0.75 * t,
                            ),
                          ),
                          // 3. Cœur clair : le « double-trait » d'un GPS.
                          if (!guiding)
                            Polyline(
                              points: points,
                              strokeWidth: 3,
                              color: colors.routeInner.withValues(alpha: t),
                            ),
                        ],
                      );
                    },
                  ),
              // rotate: true => les pastilles et l'épingle restent droites quand
              // la carte tourne selon le cap (sinon les numéros se lisent penchés).
              MarkerLayer(rotate: true, markers: layers.markers),
              if (guiding)
                // Conduite : flèche lissée, recalée sur la route. Seule cette
                // couche se reconstruit à chaque image.
                ValueListenableBuilder<NavPose?>(
                  valueListenable: _vehiclePose,
                  builder: (context, pose, _) {
                    final position = pose?.position ?? state.userPosition;
                    if (position == null) return const SizedBox.shrink();
                    return MarkerLayer(
                      markers: [
                        Marker(
                          point: position,
                          width: 52,
                          height: 52,
                          // Non contre-tourné : la flèche tourne avec la carte,
                          // son angle local est donc le cap géographique.
                          child: Semantics(
                            label: tr('Votre véhicule'),
                            child: ExcludeSemantics(
                              child: ParkVehicleArrow(
                                screenHeadingDegrees: pose?.bearingDegrees ?? 0,
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                )
              else if (_showsUser(state)) ...[
                // Halo de précision GPS réel (rayon en mètres).
                if (_lastSample case final sample?)
                  CircleLayer(
                    circles: [
                      CircleMarker(
                        point: state.userPosition!,
                        radius: sample.accuracyMeters.clamp(5, 120),
                        useRadiusInMeter: true,
                        color: colors.route.withValues(alpha: 0.14),
                        borderColor: colors.route.withValues(alpha: 0.35),
                        borderStrokeWidth: 1.5,
                      ),
                    ],
                  ),
                MarkerLayer(rotate: true, markers: [_userMarker(state)]),
              ],
            ],
    );
  }

  /// Fond de carte, et source des règles ou des places libres montrées. En
  /// conduite, le fond seul : le compteur prend la place, et la liste
  /// complète reste à un toucher.
  String _attributionLabel(ParkingMapState state) => [
    _vectorRendererActive || _relief != null && _cover.isShown
        ? AppConfig.vectorTileAttribution
        : AppConfig.mapTileAttribution,
    if (state.phase != ParkingMapPhase.guiding)
      ...switch (state.sources) {
        _ when state.place?.isParis ?? false => [tr('Ville de Paris')],
        [] => state.insights?.attributions ?? const <String>[],
        final sources => [for (final source in sources) source.publisher],
      },
  ].join(' · ');

  // ── Couches de la carte ──────────────────────────────────────────────────

  _MapLayers _layersFor(
    ParkingMapState state,
    _MapLayerMode mode,
    ParkRadarColors colors,
  ) {
    final now = _now();
    final at = _arrivalOf(state);
    final view = _viewFor(state);
    final choices = _showsChoices ? state.choices : null;
    final key = (
      view,
      mode,
      colors,
      _zoomStep,
      _spotFilter,
      state.communityEvents,
      state.parkedPosition,
      state.directTarget,
      _walk?.ahead,
      choices,
      // Le statut d'une place change à heure fixe (7 h, 9 h, 20 h) : un
      // recalcul par quart d'heure suffit.
      at.millisecondsSinceEpoch ~/ (15 * 60 * 1000),
    );
    if (_memoLayersKey != key) {
      _memoLayers = _buildLayers(
        state,
        view,
        mode,
        colors,
        now: now,
        at: at,
        choices: choices ?? const RouteChoices(),
      );
      _memoLayersKey = key;
    }
    return _memoLayers!;
  }

  _MapLayers _buildLayers(
    ParkingMapState state,
    DestinationView view,
    _MapLayerMode mode,
    ParkRadarColors colors, {
    required DateTime now,
    required DateTime at,
    required RouteChoices choices,
  }) {
    // Vers un parking précis, le tour de rues n'a plus rien à dire.
    final showsTour =
        view.advice.hasTour &&
        !state.isDirectGuidance &&
        (mode == _MapLayerMode.route ||
            (mode == _MapLayerMode.overview && view.lens == PlaceLens.street));
    final spots = switch (mode) {
      _MapLayerMode.spots => _visibleSpots(state, at),
      _MapLayerMode.overview when view.lens == PlaceLens.street =>
        state.curbSpots,
      _MapLayerMode.route when showsTour => tourSpots(state).toList(),
      _ => const <ParkingSpot>[],
    };
    final curbs = state.isParis && mode == _MapLayerMode.spots
        // Un point par emplacement : sa pastille suffit.
        ? (
            lines: const <Polyline<ParkingSpot>>[],
            accesses: const <CurbSpotAccess>{},
          )
        : curbLines(
            spots,
            at: at,
            colors: colors,
            zoom: _zoomStep,
            vehicle: _tariffVehicle,
            hasDisabledPermit: _settings.hasPmrPermit,
          );
    return (
      bands: showsTour
          ? tourBands([
              for (final (index, scored) in state.loop!.orderedSegments.indexed)
                (
                  street: scored.segment,
                  color: switch (view.streets
                      .where((street) => street.step == index + 1)
                      .firstOrNull) {
                    final street? => streetColor(street, colors),
                    null => colors.brand,
                  },
                ),
            ], zoom: _zoomStep)
          : const [],
      path: switch (_walk?.ahead) {
        final ahead? when ahead.length > 1 => Polyline(
          points: ahead,
          strokeWidth: 7,
          color: colors.route,
          borderStrokeWidth: 2.5,
          borderColor: colors.routeCasing,
        ),
        _ => null,
      },
      otherRoutes: routeOptionLines(choices),
      curbs: curbs.lines,
      accesses: curbs.accesses,
      spaces: state.isParis
          ? const []
          : spaceDots(spots, now: now, colors: colors, zoom: _zoomStep),
      markers: [
        if (mode == _MapLayerMode.spots)
          ...spotMarkers(
            spots,
            around: state.destination!,
            now: now,
            arrival: state.plannedArrival,
            zoom: _zoomStep,
            vehicle: _tariffVehicle,
            hasDisabledPermit: _settings.hasPmrPermit,
            tariffs: state.insights?.tariffs ?? const [],
            onTap: (spot) => unawaited(_openSpot(spot)),
          ),
        ..._markers(state, view, mode, colors, showsTour: showsTour),
        ...routeOptionTags(choices, onTap: _chooseRoute),
      ],
    );
  }

  TariffVehicle get _tariffVehicle => _settings.vehicle.tariffVehicle;

  /// Instant pour lequel les règles sont lues : l'arrivée prévue, sinon
  /// maintenant. Le même partout, de la carte à la fiche d'un trottoir.
  DateTime _arrivalOf(ParkingMapState state) => state.plannedArrival ?? _now();

  /// Emplacements à montrer sous le filtre courant.
  List<ParkingSpot> _visibleSpots(ParkingMapState state, DateTime at) => [
    for (final spot in state.curbSpots)
      if (curbSpotMatches(
        spot,
        _spotFilter,
        at,
        vehicle: _tariffVehicle,
        hasDisabledPermit: _settings.hasPmrPermit,
      ))
        spot,
  ];

  /// Ouvre la règle du trottoir touché sur la carte.
  void _openTouchedCurb() {
    final spot = _curbHit.value?.hitValues.firstOrNull;
    if (spot == null) return;
    Haptics.selection();
    unawaited(_openSpot(spot));
  }

  /// Fiche d'une rue conseillée : celle de sa rangée la plus utile.
  Future<void> _openStreet(StreetOption street) =>
      _openSpot(street.spot!, streetPlaces: street.places);

  /// Fiche d'un emplacement ; [streetPlaces] rappelle le nombre de places
  /// annoncé pour la rue d'où l'on vient.
  Future<void> _openSpot(ParkingSpot spot, {int? streetPlaces}) {
    final street = spot.streetName;
    final label = street == null ? tr('Place') : prettyStreetName(street);
    return showParkSheet<void>(
      context,
      builder: (sheetContext) => ParkSpotSheet(
        spot: spot,
        streetPlaces: streetPlaces,
        now: _now(),
        arrival: _controller.state.plannedArrival,
        vehicle: _tariffVehicle,
        hasDisabledPermit: _settings.hasPmrPermit,
        tariffs: _controller.state.insights?.tariffs ?? const [],
        photo: ParkStreetLink(photos: _streetPhotos, place: spot.anchor),
        onGo: () {
          Navigator.pop(sheetContext);
          unawaited(_startDirectGuidance(spot.anchor, label));
        },
        onPay: () {
          Navigator.pop(sheetContext);
          unawaited(_openPayment());
        },
      ),
    );
  }

  /// À côté de sa voiture, c'est elle qu'on montre.
  bool _showsUser(ParkingMapState state) =>
      state.userPosition != null && (_walk != null || !_isBesideCar(state));

  /// Vrai si l'on est à côté de sa voiture garée, à la précision du GPS.
  bool _isBesideCar(ParkingMapState state) =>
      state.userPosition != null && _isTheCar(state.userPosition!);

  /// Vrai si [place] est celle de la voiture garée, à la précision du GPS.
  bool _isTheCar(LatLng place) {
    final parked = _controller.state.parkedPosition;
    return parked != null && _distance(place, parked) < 25;
  }

  /// Position hors guidage : pastille pulsante, et ce que l'on a devant soi
  /// quand le téléphone a une boussole.
  Marker _userMarker(ParkingMapState state) {
    return Marker(
      key: const ValueKey('user-position'),
      point: state.userPosition!,
      width: 96,
      height: 96,
      child: Semantics(
        container: true,
        label: tr('Votre position'),
        child: ExcludeSemantics(
          child: ParkUserMarker(heading: _heading, mapBearing: _bearing),
        ),
      ),
    );
  }

  /// Repères posés sur la carte : une seule famille de lieux à la fois.
  /// Parkings ou bornes de l'onglet choisi, du plus utile au moins utile.
  List<MapPlace> _places(DestinationView view) => switch (view.lens) {
    PlaceLens.street => const [],
    PlaceLens.garages => [
      for (final summary in view.garages)
        MapPlace.garage(
          summary,
          isBest: identical(summary, view.bestGarage),
          onTap: () => unawaited(_openGarage(summary)),
        ),
    ],
    PlaceLens.charging => [
      for (final station in view.stations)
        MapPlace.station(
          station,
          isBest: identical(station, view.bestStation),
          onTap: () => unawaited(_openStation(station)),
        ),
    ],
  };

  List<Marker> _markers(
    ParkingMapState state,
    DestinationView view,
    _MapLayerMode mode,
    ParkRadarColors colors, {
    required bool showsTour,
  }) {
    final markers = <Marker>[];
    final isOverview = mode == _MapLayerMode.overview;
    // Aperçu & conduite : la carte se vide comme Waze en navigation — seuls
    // l'itinéraire triple-trait, la boucle et les pastilles d'étapes restent.
    // Les signaux communauté sont déjà intégrés aux probabilités affichées ;
    // les re-montrer au volant est du bruit non actionnable.
    if (isOverview && view.lens == PlaceLens.street) {
      final closed = [
        for (final work in state.insights?.roadworks ?? const <Roadwork>[])
          if (work.isRoadClosed) work,
      ];
      for (final work in closed.take(8)) {
        markers.add(_closedRoadMarker(work, colors));
      }
      for (final event in state.communityEvents.take(24)) {
        final elapsed = _now().difference(event.createdAt);
        final age = _formatAge(elapsed);
        final tone = event.isFreed ? colors.success : colors.danger;
        // Point discret façon Waze : plus de pilule texte 88x34 qui recouvre
        // la rue. Le sens du signal est porté par le glyphe +/− (jamais la
        // couleur seule), l'information complète (sens + âge) reste dans
        // Semantics, et le point s'estompe en vieillissant (signal frais =
        // signal visible).
        final fadeOpacity = (1 - elapsed.inMinutes / 120)
            .clamp(0.35, 1.0)
            .toDouble();
        markers.add(
          Marker(
            point: event.position,
            width: 20,
            height: 20,
            child: Semantics(
              label: event.isFreed
                  ? tr('Signal de place libérée dans cette zone il y a {age}', {
                      'age': age,
                    })
                  : tr('Signal de place prise dans cette zone il y a {age}', {
                      'age': age,
                    }),
              child: ExcludeSemantics(
                child: Opacity(
                  opacity: fadeOpacity,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: tone.foreground,
                      shape: BoxShape.circle,
                      border: Border.all(color: colors.mapCasing, width: 2),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x33000000),
                          blurRadius: 4,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Icon(
                        event.isFreed ? Icons.add : Icons.remove,
                        size: 12,
                        // routeCasing = blanc en clair / bleu-nuit en sombre :
                        // toujours opposé au foreground du tone, donc lisible.
                        color: colors.routeCasing,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }

    // Sous les lieux : leur étiquette doit rester lisible à deux pas de la
    // destination. À côté de sa voiture, c'est elle qu'on montre.
    if (state.destination case final destination?
        when !_isTheCar(destination)) {
      markers.add(
        Marker(
          point: destination,
          width: 40,
          height: destinationPinHeight,
          alignment: Alignment.topCenter,
          child: Semantics(
            container: true,
            label: tr('Destination'),
            child: const ExcludeSemantics(child: ParkDestinationPin()),
          ),
        ),
      );
    }

    if (isOverview) {
      markers.addAll(
        placeMarkers(
          _places(view),
          zoom: _zoomStep,
          colors: colors,
          destination: state.destination,
        ),
      );
    }
    // En route vers un parking : c'est lui qu'on doit voir au bout du trait.
    if (mode == _MapLayerMode.route) {
      if (state.directTarget case final target?) {
        markers.addAll(
          placeMarkers(
            [
              MapPlace(
                position: target,
                icon: Icons.local_parking,
                accent: const Color(0xFF1D4ED8),
                isBest: true,
                semanticLabel: switch (state.directTargetLabel) {
                  final label? => shownName(label),
                  null => tr('Arrivée'),
                },
                onTap: () {},
              ),
            ],
            zoom: _zoomStep,
            colors: colors,
          ),
        );
      }
    }

    // Le marqueur de position vit dans sa propre couche (voir _userMarker) :
    // il est le seul à changer à chaque échantillon GPS.

    if (state.parkedPosition case final parked?) {
      markers.add(
        Marker(
          point: parked,
          width: 46,
          height: 46,
          child: Semantics(
            container: true,
            label: tr('Votre voiture est garée ici'),
            child: ExcludeSemantics(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF2563EB),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFFFFFFF), width: 3),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x59000000),
                      blurRadius: 10,
                      offset: Offset(0, 3),
                    ),
                    BoxShadow(
                      color: Color(0x402563EB),
                      blurRadius: 18,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.directions_car_filled,
                  color: Colors.white,
                  size: 24,
                ),
              ),
            ),
          ),
        ),
      );
    }

    // De si loin, les numéros se cacheraient l'un l'autre : l'arrivée suffit.
    if (showsTour && (mode != _MapLayerMode.route || _zoomStep >= 14)) {
      final points = stepPoints(
        [for (final scored in state.loop!.orderedSegments) scored.segment],
        zoom: _zoomStep,
        destination: state.destination,
      );
      // La dernière rue du tour se dessine sous la première.
      for (final (index, street) in view.streets.indexed.toList().reversed) {
        markers.add(
          streetMarker(
            street,
            point: points[index],
            colors: colors,
            onTap: street.spot == null || mode == _MapLayerMode.route
                ? null
                : () => unawaited(_openStreet(street)),
          ),
        );
      }
    }
    return markers;
  }

  /// Rue barrée par un chantier.
  Marker _closedRoadMarker(Roadwork work, ParkRadarColors colors) => Marker(
    point: work.position,
    // Cible tactile de 44 pt autour d'une pastille plus petite.
    width: 44,
    height: 44,
    child: Semantics(
      button: true,
      label: tr('Rue barrée\u00A0: {street}', {'street': work.streets}),
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => unawaited(_openInsightSheet(InsightSection.roadworks)),
          child: Center(
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: const Color(0xFFDC2626),
                shape: BoxShape.circle,
                border: Border.all(color: colors.mapCasing, width: 2),
              ),
              child: const Icon(
                Icons.construction,
                size: 14,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// Fiche d'un parking, depuis la carte ou la liste.
  Future<void> _openGarage(GarageSummary summary) {
    Haptics.selection();
    final garage = summary.garage;
    return showParkSheet<void>(
      context,
      builder: (sheetContext) => ParkGarageSheet(
        summary: summary,
        now: _now(),
        vehicle: _tariffVehicle,
        hasDisabledPermit: _settings.hasPmrPermit,
        photo: _streetPhoto(garage.position, garage.name),
        onGo: () {
          Navigator.pop(sheetContext);
          unawaited(_startDirectGuidance(garage.position, garage.name));
        },
        onDemo: AppConfig.simulationEnabled
            ? () {
                Navigator.pop(sheetContext);
                unawaited(
                  _startDirectGuidance(
                    garage.position,
                    garage.name,
                    demo: true,
                  ),
                );
              }
            : null,
        onOpenLink: (url) => unawaited(_openExternalLink(url)),
      ),
    );
  }

  Widget _streetPhoto(LatLng place, String name) =>
      ParkStreetPhoto(photos: _streetPhotos, place: place, name: name);

  /// Fiche d'une station de recharge touchée sur la carte.
  Future<void> _openStation(ChargingStation station) {
    final state = _controller.state;
    Haptics.selection();
    return showParkSheet<void>(
      context,
      builder: (sheetContext) => ParkStationSheet(
        station: station,
        distanceMeters: station.distanceTo(state.destination!),
        now: _now(),
        sourceLabel: state.isParis
            ? tr('Ville de Paris (Belib’)')
            : 'OpenStreetMap',
        photo: _streetPhoto(station.position, station.address),
        onGo: () {
          Navigator.pop(sheetContext);
          _goToStation(station);
        },
      ),
    );
  }

  void _goToStation(ChargingStation station) =>
      unawaited(_startDirectGuidance(station.position, station.address));

  /// Ouvre le détail d'une rubrique de données de quartier (Paris).
  Future<void> _openInsightSheet(InsightSection section) async {
    final state = _controller.state;
    final insights = state.insights;
    final destination = state.destination;
    if (insights == null || destination == null) return;
    Haptics.selection();
    await showParkSheet<void>(
      context,
      builder: (_) => ParkInsightSheet(
        section: section,
        insights: insights,
        destination: destination,
        nowParis: atParis(_now()),
        arrivalParis: state.plannedArrival,
        vehicle: _tariffVehicle,
        hasDisabledPermit: _settings.hasPmrPermit,
        onOpenLink: (url) => unawaited(_openExternalLink(url)),
      ),
    );
  }

  Future<void> _openExternalLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) {
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) _showSnack(tr('Impossible d’ouvrir ce lien.'));
  }

  /// Parking le plus utile depuis la position courante, proposé en fin de
  /// boucle quand la rue n'a rien donné.
  ParkingGarage? _nearestGarage(ParkingMapState state) {
    final origin = _vehiclePose.value?.position ?? state.userPosition;
    final insights = state.insights;
    if (origin == null || insights == null) return null;
    final now = _now();
    final garages = garageOptions(
      insights,
      origin,
      now: now,
      wall: state.place?.localTime(now),
      moto: _tariffVehicle == TariffVehicle.motorbike,
    );
    final nearest =
        advisedGarage(garages, withinMeters: 1000) ?? garages.firstOrNull;
    return nearest != null && nearest.isUsable ? nearest.garage : null;
  }

  void _showMyCar(LatLng parked) {
    if (!_mapReady) return;
    _isMapOnMe = false;
    _camera.animateTo(center: _centerShowing(parked, 17), zoom: 17);
  }

  /// « à 350 m au nord-est » : où est la voiture, vue d'ici.
  String _carLabel(LatLng user, LatLng parked) {
    return tr('à {distance} {side}', {
      'distance': formatDistance(_distance(user, parked)),
      'side': compassSide(_distance.bearing(user, parked)),
    });
  }

  Widget _buildMapControls(ParkingMapState state, bool sidePanel) {
    if (state.suggestions.isNotEmpty ||
        (!sidePanel && _visibleNotice(state) != null)) {
      return const SizedBox.shrink();
    }
    // Pinch et double-tap zoom sont actifs par défaut dans flutter_map :
    // aucun bouton de zoom nécessaire, comme Waze/Apple Plans.
    final guiding = state.phase == ParkingMapPhase.guiding;
    final isWalking = _walk != null;
    // À pied, un seul : revenir à soi, une fois qu'on a déplacé la carte.
    if (isWalking && _isWalkFollowed) return const SizedBox.shrink();
    // En conduite, sur téléphone, le bouton suit le bandeau de manœuvre, dont
    // la hauteur change avec la voie et la taille du texte (_buildTopOverlay).
    if (guiding && !sidePanel) return const SizedBox.shrink();
    // Le bouton « Places » reste proposé sans destination : il montre
    // alors les places autour de la position actuelle. Pas quand la voiture
    // est déjà garée : la colonne de boutons ne doit pas descendre sous la
    // fiche.
    final spotsAroundMe =
        state.curbSpots.isEmpty &&
        state.destination == null &&
        state.parkedPosition == null &&
        state.phase == ParkingMapPhase.idle;
    final showLegalToggle =
        (state.curbSpots.isNotEmpty || spotsAroundMe) &&
        _layerMode(state) != _MapLayerMode.parked &&
        state.phase != ParkingMapPhase.preview &&
        !guiding;
    return Align(
      // À côté d'une fiche latérale : sous le bandeau ou les filtres, au ras de
      // l'attribution.
      alignment: sidePanel ? Alignment.bottomLeft : Alignment.bottomRight,
      child: SafeArea(
        minimum: const EdgeInsets.all(ParkRadarSpacing.sm),
        child: _FadeAway(
          // La fiche agrandie passe devant les boutons.
          isAway: !sidePanel && _sheetExtent == ParkSheetExtent.tall,
          child: Padding(
            padding: EdgeInsets.only(
              // Sous le champ de recherche.
              top: 64,
              // Au-dessus de l'attribution, ou de la fiche si haute soit-elle
              // à mi-écran : l'attribution y est déjà comptée.
              bottom: sidePanel
                  ? 32
                  : _viewportHeight * ParkResponsiveMapPanel.halfFraction - 44,
            ),
            // Un bouton de plus sur un petit écran les rapetisse un peu.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: sidePanel
                  ? Alignment.bottomLeft
                  : Alignment.bottomRight,
              child: Column(
                key: _controlsKey,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (!guiding) _buildCompass(),
                  if (!guiding)
                    ParkMapFab(
                      icon: const Icon(Icons.my_location),
                      tooltip: tr('Afficher ma position'),
                      isBusy: _isLocating,
                      onPressed: () => unawaited(_showMyPosition()),
                    )
                  else
                    // Côte à côte : sur un téléphone couché, l'avis sous le
                    // bandeau descend presque jusqu'à eux.
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _buildSpeedometer(),
                        const SizedBox(width: ParkRadarSpacing.sm),
                        _guidanceFab(),
                        // Une fois trouvés, leurs étiquettes parlent
                        // d'elles-mêmes : la place manque pour le redire.
                        if (state.choices case final choices?
                            when _showsChoices && choices.options.isEmpty) ...[
                          const SizedBox(width: ParkRadarSpacing.sm),
                          ConstrainedBox(
                            // Jusqu'à la fiche, pas dessous.
                            constraints: BoxConstraints(
                              maxWidth: math.max(
                                80,
                                _screenWidth -
                                    _sidePanelExtent -
                                    (_rectOf(_guidanceFabKey)?.right ?? 0) -
                                    2 * ParkRadarSpacing.sm,
                              ),
                            ),
                            child: ParkRouteChoicesNote(choices: choices),
                          ),
                        ],
                      ],
                    ),
                  if (showLegalToggle) ...[
                    const SizedBox(height: ParkRadarSpacing.sm),
                    Semantics(
                      selected: state.showLegalLayer,
                      child: ParkMapFab(
                        icon: AnimatedSwitcher(
                          duration: ParkRadarMotion.standard,
                          switchInCurve: ParkRadarMotion.enter,
                          switchOutCurve: ParkRadarMotion.exit,
                          transitionBuilder: (child, animation) =>
                              ScaleTransition(scale: animation, child: child),
                          child: Icon(
                            state.showLegalLayer
                                ? Icons.local_parking
                                : Icons.local_parking_outlined,
                            key: ValueKey<bool>(state.showLegalLayer),
                          ),
                        ),
                        tooltip: spotsAroundMe
                            ? tr('Voir les places autour de moi')
                            : state.showLegalLayer
                            ? tr('Revenir à la fiche')
                            : tr('Afficher les places une par une'),
                        active: state.showLegalLayer,
                        onPressed: spotsAroundMe
                            ? () => unawaited(_goAroundMe(showsSpots: true))
                            : _controller.toggleLegalLayer,
                      ),
                    ),
                  ],
                  if (state.parkedPosition != null &&
                      !guiding &&
                      !isWalking) ...[
                    const SizedBox(height: ParkRadarSpacing.sm),
                    ParkMapFab(
                      icon: const Icon(Icons.directions_car),
                      tooltip: tr('Voir ma voiture'),
                      onPressed: () => _showMyCar(state.parkedPosition!),
                    ),
                  ],
                  if (!guiding && !isWalking) ...[
                    const SizedBox(height: ParkRadarSpacing.sm),
                    ParkMapFab(
                      icon: const Icon(Icons.tune),
                      tooltip: tr('Réglages'),
                      onPressed: () => unawaited(_openSettings()),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Boussole : elle n'apparaît que lorsque la carte a été tournée.
  Widget _buildCompass() => ValueListenableBuilder(
    valueListenable: _bearing,
    builder: (context, bearing, _) {
      final isTurned = SceneCamera.turn(0, bearing).abs() > 1;
      return AnimatedSwitcher(
        duration: ParkRadarMotion.standard,
        transitionBuilder: (child, animation) => SizeTransition(
          sizeFactor: animation,
          // Sinon elle prendrait toute la largeur de l'écran.
          fixedCrossAxisSizeFactor: 1,
          child: ScaleTransition(scale: animation, child: child),
        ),
        child: !isTurned
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(bottom: ParkRadarSpacing.sm),
                child: ParkMapFab(
                  icon: ParkCompassNeedle(bearing: bearing),
                  tooltip: tr('Remettre le nord en haut'),
                  onPressed: _faceNorth,
                ),
              ),
      );
    },
  );

  void _faceNorth() {
    Haptics.selection();
    _resumeMap();
    _relief?.resetTilt();
    _camera.animateTo(rotation: 0);
  }

  /// Conduite : un seul bouton à la fois. Tant que la caméra suit le véhicule,
  /// « Vue d'ensemble » ; dès qu'elle l'a quitté, « Recentrer ».
  Widget _guidanceFab() => AnimatedSwitcher(
    key: _guidanceFabKey,
    duration: ParkRadarMotion.standard,
    transitionBuilder: (child, animation) =>
        ScaleTransition(scale: animation, child: child),
    child: _cameraFollowing && !_overview
        ? ParkMapFab(
            key: const ValueKey('overview'),
            icon: const Icon(Icons.zoom_out_map),
            tooltip: tr('Voir tout l’itinéraire'),
            opaque: true,
            onPressed: _showRouteOverview,
          )
        : ParkMapFab(
            key: const ValueKey('recentre'),
            icon: const Icon(Icons.navigation),
            tooltip: tr('Recentrer sur ma position'),
            active: true,
            opaque: true,
            onPressed: _recenterOnVehicle,
          ),
  );

  Widget _buildTopOverlay(ParkingMapState state, _MapLayerMode mode) {
    // À pied, il n'y a rien à chercher : la carte prend toute la place.
    if (_walk != null) return const SizedBox.shrink();
    // En grands caractères ou sur un petit écran, la légende est au niveau des
    // boutons de la carte : elle leur laisse la place.
    final isLegendBesideButtons =
        !_sidePanelLayout &&
        (ParkRadarBreakpoints.usesLargeText(context) || _viewportHeight < 700);
    final legendMargin = isLegendBesideButtons ? 46.0 : 0.0;
    final overlay = ParkMapOverlayShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.phase == ParkingMapPhase.guiding)
            KeyedSubtree(key: _bannerKey, child: _buildNavBanner(state))
          else
            ParkSearchShell(
              fieldKey: _searchFieldKey,
              controller: _searchController,
              focusNode: _searchFocusNode,
              onChanged: (text) {
                _typedQuery = text;
                _controller.search(text);
              },
              hint: switch (_definingPlace) {
                SavedPlaceKind.home => tr('Adresse de votre domicile'),
                SavedPlaceKind.work => tr('Adresse de votre travail'),
                _ => tr('Où allez-vous\u00A0?'),
              },
              onSubmitted: (_) {
                final (:places, :results) = _found(state);
                if (places.firstOrNull case final place?) {
                  _chooseSavedPlace(place);
                } else if (results.firstOrNull case final result?) {
                  _chooseSuggestion(result);
                }
              },
              onClose: _leaveSearch,
              onClear: _clearSearch,
              isLoading: state.searching,
              suggestions: _buildSearchList(state),
              // Jusqu'au clavier : c'est tout ce que l'on regarde.
              suggestionsMaxHeight: _isTyping
                  ? math.max(180, _viewportHeight - _searchFieldBottom - 20)
                  : 320,
            ),
          if (_visibleNotice(state) != null) ...[
            const SizedBox(height: ParkRadarSpacing.xs),
            ParkStatusBanner(
              key: _noticeKey,
              title: _noticeTitle(state),
              message: _visibleNotice(state),
              tone: _noticeTone(state),
              actionLabel:
                  state.destination != null &&
                      (state.phase == ParkingMapPhase.failure ||
                          state.streetStatus == DataLayerStatus.unavailable)
                  ? tr('Réessayer')
                  : null,
              onAction:
                  state.destination != null &&
                      (state.phase == ParkingMapPhase.failure ||
                          state.streetStatus == DataLayerStatus.unavailable)
                  ? () => unawaited(_controller.retryDestination())
                  : null,
              onDismiss: _controller.dismissNotice,
            ),
          ],
          if (_tileUnavailable) ...[
            const SizedBox(height: ParkRadarSpacing.xs),
            ParkStatusBanner(
              title: tr('Fond de carte partiellement indisponible'),
              message: tr('Les données ParkRadar restent visibles.'),
              tone: ParkStatusTone.warning,
              onDismiss: () => setState(() => _tileUnavailable = false),
            ),
          ],
          if (_buildLegend(state, mode) case final legend?) ...[
            const SizedBox(height: ParkRadarSpacing.xs),
            Padding(
              padding: EdgeInsets.only(right: legendMargin),
              child: Align(
                alignment: Alignment.center,
                child: KeyedSubtree(key: _legendKey, child: legend),
              ),
            ),
          ],
          if (state.phase == ParkingMapPhase.guiding &&
              !_sidePanelLayout &&
              _visibleNotice(state) == null) ...[
            const SizedBox(height: ParkRadarSpacing.xs),
            Row(
              key: _guidanceRowKey,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (state.choices case final choices? when _showsChoices)
                  Flexible(child: ParkRouteChoicesNote(choices: choices)),
                const SizedBox(width: ParkRadarSpacing.sm),
                _guidanceFab(),
              ],
            ),
          ],
          if (_searchHere != null && state.suggestions.isEmpty) ...[
            const SizedBox(height: ParkRadarSpacing.xs),
            Align(alignment: Alignment.center, child: _searchHereButton()),
          ],
        ],
      ),
    );
    if (!_sidePanelLayout) return overlay;
    // La fiche tient toute la droite : le reste se partage la gauche.
    return Padding(
      padding: EdgeInsets.only(right: _sidePanelExtent),
      child: MediaQuery.removePadding(
        context: context,
        removeRight: true,
        child: overlay,
      ),
    );
  }

  /// Propose de chercher là où la carte a été déplacée.
  Widget _searchHereButton() {
    final colors = context.parkRadarColors;
    return ParkGlass(
      borderRadius: ParkRadarRadii.pill,
      child: InkWell(
        key: const Key('search-here'),
        onTap: () {
          final here = _searchHere;
          if (here == null) return;
          Haptics.selection();
          _selectMapPoint(here);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.search, size: 18, color: colors.brand),
              const SizedBox(width: 6),
              Text(
                tr('Chercher ici'),
                style: TextStyle(
                  fontSize: 14,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: colors.brand,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Vrai quand une recherche tapée a répondu sans rien trouver.
  bool _foundNothing(ParkingMapState state) =>
      (_typedQuery?.trim().length ?? 0) >= 3 &&
      state.query == _typedQuery &&
      !state.searching &&
      state.suggestions.isEmpty &&
      state.notice == null;

  /// Vrai quand la liste de recherche prend la place de la fiche : clavier
  /// ouvert, l'écran n'a pas la place des deux.
  bool _isSearchOpen(ParkingMapState state) =>
      _isTyping &&
      !_sidePanelLayout &&
      _searchFocusNode.hasFocus &&
      state.phase != ParkingMapPhase.guiding;

  /// Lieux enregistrés et trouvés pour ce qui est écrit dans le champ.
  ({List<SavedPlace> places, List<GeocodingResult> results}) _found(
    ParkingMapState state,
  ) {
    final places = _definingPlace == null
        ? _savedPlaces.matching(_typedQuery ?? '')
        : const <SavedPlace>[];
    return (
      places: places,
      results: [
        for (final result in state.suggestions)
          if (!places.any((place) => place.isSameSpot(result.location))) result,
      ],
    );
  }

  /// Ce que la recherche montre sous son champ ; null s'il n'y a rien à dire.
  Widget? _buildSearchList(ParkingMapState state) {
    final defining = _definingPlace;
    final isDefining = defining != null;
    final hasQuestion = (_typedQuery ?? '').trim().isNotEmpty;
    final (:places, :results) = _found(state);
    if (hasQuestion && places.isEmpty && results.isEmpty) {
      return _foundNothing(state)
          ? _SearchNote(
              icon: Icons.search_off,
              text: tr(
                'Aucun lieu trouvé. Ajoutez le nom de la ville, ou appuyez '
                'longuement sur la carte.',
              ),
            )
          : null;
    }
    final isOpen = _isSearchOpen(state);
    if (!hasQuestion && !isOpen && !isDefining) return null;
    return ParkSearchList(
      header: isDefining && !hasQuestion
          ? _SearchNote(
              icon: Icons.touch_app_outlined,
              text: tr(
                'Cherchez l’adresse, puis touchez-la\u00A0: elle sera '
                'enregistrée sur cet appareil.',
              ),
            )
          : null,
      here: hasQuestion || !isOpen
          ? null
          : isDefining
          ? (
              title: tr('Là où je suis'),
              onTap: () => unawaited(_defineHere(defining)),
            )
          : (
              title: shownName(OwnNames.aroundMe),
              onTap: () => unawaited(_goAroundMe()),
            ),
      places: hasQuestion
          ? places
          : isDefining
          ? _savedPlaces.recents
          : _savedPlaces.all,
      results: hasQuestion ? results : const [],
      distanceTo: (place) => switch (state.userPosition) {
        final position? => switch (_distance(position, place)) {
          // D'un pays à l'autre, la distance n'aide plus à choisir.
          > 100000 => null,
          final meters => formatDistance(meters),
        },
        null => null,
      },
      onSelectPlace: _chooseSavedPlace,
      onSelectResult: _chooseSuggestion,
      onGo: isDefining ? null : (place) => unawaited(_leaveFor(place)),
      // La recherche mondiale est un service public, parfois saturé : ne pas
      // laisser croire que l'adresse n'existe pas.
      footer: hasQuestion && (_ownedGeocoding?.worldSearchUnavailable ?? false)
          ? _SearchNote(
              icon: Icons.cloud_off_outlined,
              text: tr(
                'Recherche mondiale momentanément indisponible\u00A0: il peut '
                'manquer des adresses.',
              ),
            )
          : null,
    );
  }

  /// Bandeau d'instruction du guidage (flèche, distance, voie).
  Widget _buildNavBanner(ParkingMapState state) {
    final route = state.route;
    final hasSteps = route != null && route.steps.isNotEmpty;
    final index = hasSteps
        ? _guidanceStepIndex.clamp(0, route.steps.length - 1)
        : 0;
    final step = hasSteps ? _legible(route.steps[index]) : null;
    final nextStep = hasSteps && index + 1 < route.steps.length
        ? route.steps[index + 1]
        : null;
    final snapshot = _guidanceSnapshot;
    // Distance le long de l'itinéraire (précise) plutôt qu'à vol d'oiseau.
    final meters =
        snapshot?.distanceToNextManeuverMeters ??
        (step == null || state.userPosition == null
            ? null
            : _distance(state.userPosition!, step.location));
    return NavCountdown(
      measure: snapshot,
      maneuver: hasSteps ? route.steps[index] : null,
      meters: meters,
      // Hors de l'itinéraire, on ne s'approche plus de rien.
      speedMetersPerSecond: _controller.isLeavingRoute
          ? 0
          : _lastSample?.speedMetersPerSecond ?? 0,
      labelOf: formatRoadDistance,
      builder: (context, meters, label) => ParkNavBanner(
        step: step,
        nextStep: nextStep,
        distanceLabel: label,
        metersToTurn: meters,
        arrivalLabel: state.isDirectGuidance ? _directTargetName(state) : null,
        hasArrived: _arrived,
        zoneLabel: _zoneLabel(state),
        isExploring: state.loop?.isExploration ?? false,
        rerouting: _rerouting,
        hasNewRoute: _hasNewRoute,
        gps: _gps,
        demo: _simulating,
        onRepeat: _voiceMuted ? null : _repeatInstruction,
      ),
    );
  }

  /// Où mène un trajet direct, tel qu'on le lit.
  static String _directTargetName(ParkingMapState state) =>
      switch (state.directTargetLabel) {
        final label? => shownName(label),
        null => tr('Votre destination'),
      };

  /// Montre le trajet là où on le suit sans ouvrir l'app, comme le bandeau.
  void _showLiveTrip() {
    final state = _controller.state;
    final route = state.route;
    final snapshot = _guidanceSnapshot;
    if (state.phase != ParkingMapPhase.guiding ||
        route == null ||
        route.steps.isEmpty ||
        snapshot == null ||
        _startingTrip ||
        _simulating) {
      return;
    }
    // L'app s'endort, plus rien ne changera.
    final isLast = !_isOnScreen && !(_hiddenTripTimer?.isActive ?? false);
    if (_isCarLeft) {
      final isSure = _parkingDetector.guess == ParkingGuess.certain;
      _live.showTrip(
        TripStatus(
          headline: isSure ? tr('Voiture garée') : tr('Garé\u00A0?'),
          detail: isSure
              ? tr('Sa place est notée')
              : tr('Touchez pour garder la place'),
          isDone: true,
          isLast: isLast,
        ),
      );
      return;
    }
    if (isLast && !_arrived) {
      _live.showTrip(null);
      return;
    }
    final step = _legible(
      route.steps[_guidanceStepIndex.clamp(0, route.steps.length - 1)],
    );
    final headline = ParkNavBanner.headline(
      step,
      arrival: state.isDirectGuidance ? _directTargetName(state) : null,
    );
    if (_arrived) {
      _live.showTrip(
        TripStatus(
          headline: headline,
          maneuver: step.kind,
          detail: state.isDirectGuidance
              ? tr('Vous êtes arrivé')
              : tr('Pas trouvé de place\u00A0?'),
          isDone: true,
          isLast: isLast,
        ),
      );
      return;
    }
    final next = _nextArrival(state)!;
    final eta = _formatEta(next.seconds);
    final remaining =
        '${_formatDuration(next.seconds)} · ${_formatFarDistance(next.meters)}';
    _live.showTrip(
      _rerouting
          ? TripStatus(
              headline: tr('Recalcul de l’itinéraire…'),
              eta: eta,
              remaining: remaining,
            )
          : TripStatus(
              headline: headline,
              maneuver: step.kind,
              roundaboutExit: step.roundaboutExit,
              exitAngleDegrees: step.roundaboutExitAngle,
              drivesOnLeft: step.drivesOnLeft,
              distance: _formatFarDistance(
                snapshot.distanceToNextManeuverMeters,
              ),
              detail: _gps == GpsSignal.lost
                  ? tr('Signal GPS perdu')
                  : _zoneLabel(state),
              eta: eta,
              remaining: remaining,
            ),
    );
  }

  /// Distance vue de loin : plus elle est grande, moins elle change souvent.
  String _formatFarDistance(double meters) => formatRoadDistance(
    meters >= 1000 || meters < 200 ? meters : (meters / 50).round() * 50,
  );

  void _repeatInstruction() {
    Haptics.selection();
    unawaited(_voiceGuidance.repeat());
  }

  /// Micro-célébration « place trouvée » : le moment banal devient une petite
  /// victoire (cœur du delight Waze). Brève, non bloquante, respecte les
  /// animations réduites.
  void _showParkedCelebration() {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    _celebrationTimer?.cancel();
    setState(() => _celebrating = true);
    _celebrationTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _celebrating = false);
    });
  }

  Widget _celebrationBadge() {
    final colors = context.parkRadarColors;
    return Container(
      width: 112,
      height: 112,
      decoration: BoxDecoration(
        color: colors.success.background,
        shape: BoxShape.circle,
        border: Border.all(color: colors.success.border, width: 2),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 18)],
      ),
      child: Icon(
        Icons.check_rounded,
        size: 64,
        color: colors.success.foreground,
      ),
    );
  }

  void _toggleVoiceMuted() {
    Haptics.selection();
    // Le choix est mémorisé : couper la voix vaut pour les trajets suivants.
    _applySettings(_settings.copyWith(voiceMuted: !_voiceMuted));
    if (_voiceMuted) return;
    // Rallumée, elle le fait entendre : elle dit la manœuvre en cours.
    _voiceGuidance.engine.prepare();
    unawaited(_voiceGuidance.repeat());
  }

  /// Heure d'arrivée estimée (« 18 h 42 ») à partir de la durée restante.
  String _formatEta(double remainingSeconds) => grammar.clock(
    DateTime.now().add(Duration(seconds: remainingSeconds.round())),
  );

  /// Légende de la carte, ou filtres de la carte « Places » ; null quand il
  /// n'y a rien à expliquer. En aperçu et en conduite, jamais : le trait, les
  /// numéros et la fiche portent déjà l'information.
  Widget? _buildLegend(ParkingMapState state, _MapLayerMode mode) {
    if (_tileUnavailable || state.suggestions.isNotEmpty) return null;
    if (mode == _MapLayerMode.spots) {
      return state.curbSpots.isEmpty ? null : _buildSpotFilterBar();
    }
    if (mode != _MapLayerMode.overview ||
        _isMapStrip ||
        _visibleNotice(state) != null ||
        // La carte se lit seule quand on la parcourt loin de la fiche.
        _searchHere != null) {
      return null;
    }
    final colors = context.parkRadarColors;
    final layers = _layersFor(state, mode, colors);
    if (layers.curbs.isEmpty) return null;
    final entries = [
      for (final (access, label) in [
        (CurbSpotAccess.free, tr('Gratuit')),
        (CurbSpotAccess.paid, tr('Payant')),
        (CurbSpotAccess.allowed, tr('Prix inconnu')),
        // Une seule entrée pour ce qui n'est pas ouvert à tous : la
        // légende tient sur une ligne, et toucher un trottoir dit tout.
        layers.accesses.contains(CurbSpotAccess.forbidden)
            ? (CurbSpotAccess.forbidden, tr('Interdit'))
            : (CurbSpotAccess.reserved, tr('Réservé')),
      ])
        if (layers.accesses.contains(access))
          _LegendEntry(
            label,
            curbSpotColor(CurbSpotKind.unknown, access, colors),
            isDashed: access == CurbSpotAccess.allowed,
            strokeWidth: access.isOpen ? 4 : 2,
          ),
    ];
    return ParkGlass(
      borderRadius: ParkRadarRadii.pill,
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ParkRadarSpacing.md,
          vertical: 6,
        ),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: ParkRadarSpacing.sm,
          runSpacing: ParkRadarSpacing.xxs,
          children: [for (final entry in entries) _LegendItem(entry: entry)],
        ),
      ),
    );
  }

  /// Phrase sous les filtres : ce que la sélection veut dire à [at].
  String _spotCaption(
    ParkingMapState state,
    CurbSpotFilter filter,
    Map<CurbSpotFilter, int> places,
    DateTime at,
  ) {
    final today = state.place?.localTime(DateTime.now());
    final wall = state.place?.localTime(at);
    // « À votre arrivée, demain 6 h » : l'heure pour laquelle on lit la carte.
    final arrival = state.isNow || today == null || wall == null
        ? null
        : tr('À votre arrivée, {when}', {'when': grammar.moment(wall, today)});
    if (!state.isParis) {
      return [
        ?arrival,
        filter == CurbSpotFilter.allowed
            ? tr('Prix non précisé par la source\u00A0: lisez le panneau')
            : tr('Touchez un trottoir pour lire sa règle'),
      ].join(' · ');
    }
    if (filter != CurbSpotFilter.free || _settings.hasPmrPermit) {
      return [?arrival, ParkSpotFilterBar.legend].join(' · ');
    }
    final paris = atParis(at);
    final change = ParisStreetParkingRules.nextChange(paris);
    final now = atParis(DateTime.now());
    return [
      ?arrival,
      if (!ParisStreetParkingRules.isPaidAt(paris))
        tr('Places payantes gratuites {until}', {
          'until': grammar.until(change, now),
        })
      else if ((places[filter] ?? 0) == 0)
        tr(
          'Aucune place gratuite ici à cette heure · les places payantes '
          'le deviennent {at}',
          {'at': grammar.at(change, now)},
        )
      else
        tr('Les places payantes deviennent gratuites {at}', {
          'at': grammar.at(change, now),
        }),
    ].join(' · ');
  }

  /// Nombre de places publiées par filtre, recalculé au plus une fois par
  /// quart d'heure (le statut d'une place ne change qu'à heure fixe).
  Map<CurbSpotFilter, int> _spotCounts(ParkingMapState state, DateTime at) {
    final key = (
      state.curbSpots,
      _tariffVehicle,
      _settings.hasPmrPermit,
      at.millisecondsSinceEpoch ~/ (15 * 60 * 1000),
    );
    if (_memoSpotCountsKey != key) {
      _memoSpotCounts = {
        for (final filter in CurbSpotFilter.values)
          filter: curbSpotPlaces(
            state.curbSpots.where(
              (spot) => curbSpotMatches(
                spot,
                filter,
                at,
                vehicle: _tariffVehicle,
                hasDisabledPermit: _settings.hasPmrPermit,
              ),
            ),
          ),
      };
      _memoSpotCountsKey = key;
    }
    return _memoSpotCounts!;
  }

  /// Filtres de la carte « Places », avec le nombre de places de chacun.
  Widget _buildSpotFilterBar() {
    final state = _controller.state;
    final at = _arrivalOf(state);
    final places = _spotCounts(state, at);
    final filters = [
      for (final filter in curbSpotFiltersFor(
        _tariffVehicle,
        spots: state.isParis ? null : state.curbSpots,
      ))
        // Aucun capteur ne connaît les places libres de tout à l'heure.
        if (state.isNow || filter != CurbSpotFilter.vacant) filter,
    ];
    final selected = filters.contains(_spotFilter)
        ? _spotFilter
        : CurbSpotFilter.all;
    return ParkSpotFilterBar(
      filters: filters,
      selected: selected,
      places: places,
      caption: _spotCaption(state, selected, places, at),
      onSelected: (filter) {
        Haptics.selection();
        setState(() => _spotFilter = filter);
      },
    );
  }

  Widget _buildResponsivePanel(ParkingMapState state) {
    final guiding = state.phase == ParkingMapPhase.guiding;
    final mode = _layerMode(state);
    final (panelKey, panel) = switch (state.phase) {
      ParkingMapPhase.guiding => ('guiding', _buildGuidingSheet(state)),
      _ when _walk != null => (
        'walk',
        ParkWalkPanel(
          walk: _walk!,
          note: _walk!.isToCar ? _timer.note : null,
          onDone: _stopWalk,
        ),
      ),
      // Carte « Places » : un résumé court, pour laisser la carte visible.
      _ when mode == _MapLayerMode.spots && state.curbSpots.isNotEmpty => (
        'spots',
        _buildSpotsPanel(state),
      ),
      _ when mode == _MapLayerMode.parked => (
        'parked',
        _buildParkedPanel(state),
      ),
      _ when state.destinationKind == GeocodingKind.car => (
        'shared car',
        _buildSharedCarPanel(state),
      ),
      // Une fiche neuve par destination : rien de l'ancienne ne reste déplié.
      _ when state.destination != null => (
        'destination ${state.destination}',
        _buildDestinationPanel(state),
      ),
      _ => ('welcome', _buildWelcomePanel()),
    };
    // Voiture garée : tout doit rester sous les yeux.
    final canLower = !{'parked', 'walk', 'shared car'}.contains(panelKey);
    final isFixed =
        _walk != null || (!canLower && _sheetExtent == ParkSheetExtent.low);
    final hasTrip = guiding && _hasTripDetails;
    return ParkResponsiveMapPanel(
      key: _panelKey,
      // Sur la route, elle est courte : en bas, elle laisse voir devant soi.
      sideAlignment: guiding || _walk != null
          ? Alignment.bottomRight
          : Alignment.centerRight,
      sheetKey: _sheetKey,
      extent: guiding
          ? (hasTrip ? _tripExtent : ParkSheetExtent.low)
          : isFixed
          ? ParkSheetExtent.half
          : _sheetExtent,
      canLower: canLower,
      onExtentChanged: hasTrip
          ? _openTrip
          : guiding || _walk != null
          ? null
          : (extent) => setState(() => _sheetExtent = extent),
      onSettled: _onSheetSettled,
      onResized: _onSheetResized,
      // Au ras de la feuille : le compteur de vitesse (en conduite) et
      // l'attribution, discrète mais toujours accessible.
      aboveSheet: Row(
        key: _aboveSheetKey,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (guiding) ...[
            _buildSpeedometer(),
            const SizedBox(width: ParkRadarSpacing.xs),
          ],
          Flexible(
            // Ne passe jamais sous les boutons de la carte. En conduite, il
            // n'y en a aucun de ce côté.
            child: Padding(
              padding: EdgeInsets.only(
                right: guiding
                    ? 0
                    : ParkRadarSizes.mapFab + ParkRadarSpacing.xs,
              ),
              child: _AttributionPill(
                pillKey: _attributionKey,
                label: _attributionLabel(state),
                onTap: _openMapAttribution,
              ),
            ),
          ),
        ],
      ),
      // Le changement d'état glisse et fond au lieu d'apparaître d'un coup ;
      // la clé ne change qu'entre types de panneau, pas à chaque rebuild.
      child: AnimatedSwitcher(
        duration: ParkRadarMotion.panel,
        switchInCurve: ParkRadarMotion.enter,
        switchOutCurve: ParkRadarMotion.exit,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.06),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: KeyedSubtree(key: ValueKey(panelKey), child: panel),
      ),
    );
  }

  /// La voiture d'un proche, reçue dans un lien.
  Widget _buildSharedCarPanel(ParkingMapState state) {
    final car = state.destination!;
    final me = state.userPosition;
    return ParkSharedCarPanel(
      street: addressLines(state.destinationLabel ?? OwnNames.sharedCar).detail,
      distanceLabel: me == null || _distance(me, car) < 25
          ? null
          : _carLabel(me, car),
      onWalk: () => unawaited(_startWalk(car, isToCar: false)),
      onParkNearby: () => _selectMapPoint(car),
      onKeep: () => unawaited(_parkHere(at: car)),
    );
  }

  /// Où se garer autour de la destination, et comment y aller.
  Widget _buildDestinationPanel(ParkingMapState state) {
    final colors = context.parkRadarColors;
    final destination = state.destination!;
    return ParkDestinationPanel(
      state: state,
      view: _viewFor(state),
      now: DateTime.now(),
      vehicle: _tariffVehicle,
      hasDisabledPermit: _settings.hasPmrPermit,
      streetColor: (street) => streetColor(street, colors),
      isFavorite: _savedPlaces.isFavorite(destination),
      onToggleFavorite: () => _toggleFavorite(state),
      onLensSelected: _selectLens,
      onOpenSection: (section) => unawaited(_openInsightSheet(section)),
      onOpenStreet: (street) => unawaited(_openStreet(street)),
      onOpenGarage: (summary) => unawaited(_openGarage(summary)),
      onGoToGarage: (summary) => unawaited(
        _startDirectGuidance(summary.garage.position, summary.garage.name),
      ),
      onOpenStation: (station) => unawaited(_openStation(station)),
      onGoToStation: _goToStation,
      onGoToDestination: () => unawaited(
        _startDirectGuidance(
          destination,
          addressLines(state.destinationLabel ?? OwnNames.destination).title,
        ),
      ),
      onStart: () => unawaited(_startGuidance()),
      onLeaveEarly: () => unawaited(_leaveEarly()),
      onPreview: () => unawaited(_previewRoute()),
      onClosePreview: _controller.stopGuidance,
      onRetry: () => unawaited(_controller.retryDestination()),
      onPickArrival:
          state.phase == ParkingMapPhase.preview ||
              state.place?.localTime(DateTime.now()) == null
          ? null
          : () => unawaited(_pickArrivalHour()),
      onPickStay: state.phase == ParkingMapPhase.preview || _isLeaving
          ? null
          : () => unawaited(_pickStay()),
      onDemo: AppConfig.simulationEnabled
          ? () => unawaited(_startDemo())
          : null,
      isLeaving: _isLeaving,
      onStay: _startingTrip ? null : _stay,
      // Une adresse se cherche ; un endroit montré du doigt peut être celui de
      // la voiture.
      onParkHere: state.destinationKind != GeocodingKind.mapPoint || _isLeaving
          ? null
          : () => unawaited(
              _parkHere(at: state.isAroundUser ? null : destination),
            ),
    );
  }

  static String _countLabel(
    CurbSpotFilter filter,
    int count,
  ) => switch (filter) {
    CurbSpotFilter.vacant => trCount(count, '{count} libre', '{count} libres'),
    CurbSpotFilter.paid => trCount(
      count,
      '{count} payante',
      '{count} payantes',
    ),
    CurbSpotFilter.free => trCount(
      count,
      '{count} gratuite',
      '{count} gratuites',
    ),
    CurbSpotFilter.allowed => tr('{count} à prix inconnu', {'count': count}),
    _ => tr('{count} PMR', {'count': count}),
  };

  /// Résumé de la carte « Places » : combien d'emplacements, ce qu'ils
  /// coûtent à cette heure, et le rappel que c'est un inventaire.
  Widget _buildSpotsPanel(ParkingMapState state) {
    final theme = Theme.of(context);
    final at = _arrivalOf(state);
    final places = _spotCounts(state, at);
    final counts = [
      for (final filter in const [
        CurbSpotFilter.vacant,
        CurbSpotFilter.paid,
        CurbSpotFilter.free,
        CurbSpotFilter.allowed,
        CurbSpotFilter.disabled,
      ])
        if (places[filter] ?? 0 case final count
            when count > 0 ||
                // À Paris, un zéro est une information : l'inventaire est
                // complet.
                (state.isParis &&
                    filter != CurbSpotFilter.vacant &&
                    filter != CurbSpotFilter.allowed))
          _countLabel(filter, count),
    ];
    return ParkSheetContent(
      key: const Key('spots-panel'),
      header: Row(
        children: [
          Expanded(
            child: Text(
              tr('Places à proximité'),
              style: theme.textTheme.titleLarge,
            ),
          ),
          TextButton(
            onPressed: _controller.toggleLegalLayer,
            child: Text(tr('Fermer')),
          ),
        ],
      ),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (counts.isNotEmpty)
            Text(
              counts.join(' · '),
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          if (state.isParis) ...[
            const SizedBox(height: 2),
            Text(_parisHours(at), style: theme.textTheme.bodyMedium),
          ],
          const SizedBox(height: ParkRadarSpacing.xs),
          Text(
            _spotsNote(state),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  /// « Stationnement payant jusqu'à 20 h » : règle commune à tout Paris.
  String _parisHours(DateTime at) {
    if (_settings.hasPmrPermit) {
      return tr('Gratuit avec votre carte de stationnement.');
    }
    final paris = atParis(at);
    final until = grammar.until(
      ParisStreetParkingRules.nextChange(paris),
      atParis(DateTime.now()),
    );
    return ParisStreetParkingRules.isPaidAt(paris)
        ? tr('Stationnement payant {until}.', {'until': until})
        : tr('Stationnement gratuit {until}.', {'until': until});
  }

  /// D'où viennent les places montrées, et ce qu'elles ne disent pas.
  String _spotsNote(ParkingMapState state) {
    if (state.isParis) {
      return tr(
        'Emplacements recensés par la Ville de Paris\u00A0: ils existent, mais '
        'rien ne dit s’ils sont libres. Touchez une pastille pour le '
        'détail.',
      );
    }
    if (state.sources.isEmpty) {
      return tr(
        'Règles relevées par les contributeurs d’OpenStreetMap\u00A0: rien ne '
        'dit si une place est libre, et le panneau sur place fait foi. '
        'Touchez un trottoir pour le détail.',
      );
    }
    final publisher = publishersOf(state.sources);
    return state.hasSensors
        ? tr(
            'Places publiées par {publisher}. Point vert\u00A0: libre d’après '
            'son capteur\u00A0; gris\u00A0: occupé\u00A0; bleu\u00A0: sans capteur. '
            'Une place libre peut être prise avant votre arrivée.',
            {'publisher': publisher},
          )
        : tr(
            'Règles publiées par {publisher}\u00A0: rien ne dit si une place '
            'est libre, et le panneau sur place fait foi. Touchez un trottoir '
            'pour le détail.',
            {'publisher': publisher},
          );
  }

  Widget _buildParkedPanel(ParkingMapState state) {
    final parked = state.parkedPosition;
    final user = state.userPosition;
    // Garé à distance de la destination : le dernier bout se fait à pied.
    final destination = state.destination;
    final walkMeters = parked == null || destination == null
        ? null
        : _distance(parked, destination);
    final walkToDestination =
        destination != null && walkMeters != null && walkMeters >= 60;
    final isParis = _isOnParisStreet;
    final isBeside = _isBesideCar(state);
    return ParkParkedCard(
      parkedAt: state.parkedAt,
      timer: _timer,
      clock: widget.clock,
      isParis: isParis,
      tariff: isParis ? _parkedTariff : null,
      vehicle: _tariffVehicle,
      hasDisabledPermit: _settings.hasPmrPermit,
      // À côté de la voiture, « à 0 m au nord » n'apprend rien : on se tait.
      distanceLabel: parked == null || user == null || isBeside
          ? null
          : _carLabel(user, parked),
      reminderSupported: _reminders.isSupported,
      busy: state.reporting,
      onWalkToCar: isBeside || parked == null
          ? null
          : () => unawaited(_startWalk(parked, isToCar: true)),
      onSetTimer: () => unawaited(_chooseTimer()),
      onStreetAlert: (at) {
        Haptics.selection();
        unawaited(_setTimerEnd(at));
      },
      onEditNote: () => unawaited(_editParkingNote()),
      // La page de paiement connue est celle de la Ville de Paris.
      onPay: isParis ? () => unawaited(_openPayment()) : null,
      destinationLabel: walkToDestination
          ? tr('Destination à\u00a0{distance}', {
              'distance': formatDistance(walkMeters),
            })
          : null,
      onWalkToDestination: walkToDestination
          ? () => unawaited(_startWalk(destination, isToCar: false))
          : null,
      onMarketAlert: (notice) => unawaited(_scheduleMarketAlert(notice)),
      onShare: _shareCar,
      onRelease: () => unawaited(_reportFreed()),
    );
  }

  Widget _buildWelcomePanel() {
    final trip = _tripToResume;
    return ParkWelcomePanel(
      // Le trajet à reprendre ne se répète pas parmi les destinations récentes.
      places: trip == null
          ? _savedPlaces
          : _savedPlaces.withoutRecentAt(trip.target),
      onAroundMe: () => unawaited(_goAroundMe()),
      onParkHere: () => unawaited(_parkHere()),
      interruptedTrip: trip == null
          ? null
          : shownName(addressLines(trip.name).title),
      onResume: () => unawaited(_resumeTrip(trip!)),
      onForgetTrip: _forgetTrip,
      onSelect: (place) => unawaited(_goToSavedPlace(place)),
      onGo: (place) => unawaited(_leaveFor(place)),
      onDefine: _startDefiningPlace,
      onRemove: _forgetPlace,
      onClearRecents: () => _updateSavedPlaces(_savedPlaces.clearRecents()),
      onSelectCity: (destination) {
        Haptics.selection();
        unawaited(_controller.selectDestination(destination));
      },
    );
  }

  /// La position actuelle devient la destination (arrondie avant tout envoi,
  /// comme toute destination). Rien n'est gardé dans les lieux récents.
  ///
  /// [showsSpots] ouvre ensuite la carte « Places ».
  Future<void> _goAroundMe({bool showsSpots = false}) async {
    final position = (await _locate(_LocationUse.look))?.position;
    if (position == null || !mounted) return;
    final area = WorldCityIndex.shared.areaOf(position);
    await _controller.selectDestination(
      GeocodingResult(
        displayName: [OwnNames.aroundMe, ?area?.displayName].join(', '),
        location: position,
        kind: GeocodingKind.mapPoint,
      ),
    );
    if (!mounted || !showsSpots) return;
    final state = _controller.state;
    // Sans emplacement connu, la fiche dit déjà quoi faire d'autre.
    if (state.curbSpots.isNotEmpty && !state.showLegalLayer) {
      _controller.toggleLegalLayer();
    }
  }

  // ── Lieux enregistrés ────────────────────────────────────────────────────

  Future<void> _loadSavedPlaces() async {
    final SavedPlaces places;
    try {
      places = await _savedPlacesStore.load();
    } catch (_) {
      return;
    }
    if (mounted) setState(() => _savedPlaces = places);
  }

  void _updateSavedPlaces(SavedPlaces places) {
    setState(() => _savedPlaces = places);
    _offerShortcuts();
    unawaited(_savedPlacesStore.save(places).catchError((Object _) {}));
  }

  void _forgetPlace(SavedPlace place) {
    final before = _savedPlaces;
    _updateSavedPlaces(before.remove(place));
    _showSnack(
      tr('{place}\u00A0: retiré.', {'place': place.title}),
      actionLabel: tr('Annuler'),
      onAction: () async => _updateSavedPlaces(before),
    );
  }

  /// Suggestion de recherche choisie : destination à rejoindre, ou adresse
  /// du Domicile / du Travail quand on est en train de la définir.
  void _chooseSuggestion(GeocodingResult suggestion) {
    _searchFocusNode.unfocus();
    final defining = _definingPlace;
    if (defining != null) {
      final place = SavedPlace.fromAddress(
        displayName: suggestion.displayName,
        position: suggestion.location,
        kind: defining,
      );
      _definingPlace = null;
      _updateSavedPlaces(
        defining == SavedPlaceKind.home
            ? _savedPlaces.withHome(place)
            : _savedPlaces.withWork(place),
      );
      _searchController.clear();
      _controller.clearDestination();
      _showSnack(
        defining == SavedPlaceKind.home
            ? tr('Domicile enregistré sur cet appareil.')
            : tr('Travail enregistré sur cet appareil.'),
      );
      return;
    }
    _rememberRecent(suggestion.displayName, suggestion.location);
    unawaited(_controller.selectDestination(suggestion));
  }

  void _chooseSavedPlace(SavedPlace place) {
    if (_definingPlace != null) {
      _chooseSuggestion(
        GeocodingResult(
          displayName: place.displayName,
          location: place.position,
        ),
      );
      return;
    }
    unawaited(_goToSavedPlace(place));
  }

  /// « Je suis chez moi » : l'endroit où l'on est devient le domicile ou le
  /// lieu de travail.
  Future<void> _defineHere(SavedPlaceKind kind) async {
    final before = _controller.state.destination;
    final position = (await _locate(_LocationUse.look))?.position;
    if (position == null ||
        !mounted ||
        _controller.state.destination != before) {
      return;
    }
    // Le clavier refermé, on ne savait plus ce qu'on définissait.
    _definingPlace = kind;
    final area = WorldCityIndex.shared.areaOf(position);
    _chooseSuggestion(
      GeocodingResult(
        displayName: [OwnNames.savedPoint, ?area?.displayName].join(', '),
        location: position,
        kind: GeocodingKind.mapPoint,
      ),
    );
  }

  void _rememberRecent(String displayName, LatLng position) {
    _updateSavedPlaces(
      _savedPlaces.recordRecent(
        SavedPlace.fromAddress(displayName: displayName, position: position),
        at: DateTime.now(),
      ),
    );
  }

  Future<void> _goToSavedPlace(SavedPlace place) {
    Haptics.selection();
    _rememberRecent(place.displayName, place.position);
    return _controller.selectDestination(
      GeocodingResult(displayName: place.displayName, location: place.position),
    );
  }

  /// Définir le Domicile ou le Travail : on passe par la recherche, la
  /// prochaine adresse choisie est enregistrée.
  void _startDefiningPlace(SavedPlaceKind kind) {
    Haptics.selection();
    setState(() => _definingPlace = kind);
    _searchController.clear();
    _searchFocusNode.requestFocus();
  }

  /// Le clavier refermé sans rien chercher : on renonce à définir le lieu.
  void _onSearchFocusChanged() {
    // On cherche autre chose : l'ancien message cacherait les réponses.
    if (_searchFocusNode.hasFocus) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
    }
    final question = _searchController.text;
    if (_searchFocusNode.hasFocus && _typedQuery == null) {
      if (_controller.state.destination != null) {
        // Le nom de la destination s'efface à la première lettre.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_searchFocusNode.hasFocus) return;
          _searchController.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _searchController.text.length,
          );
        });
      } else if (question.trim().length >= 3) {
        // De retour dans le champ : la question laissée en plan est reposée.
        _typedQuery = question;
        _controller.search(question);
      }
    }
    if (_definingPlace == null ||
        _searchFocusNode.hasFocus ||
        _searchController.text.isNotEmpty) {
      return;
    }
    setState(() => _definingPlace = null);
  }

  void _toggleFavorite(ParkingMapState state) {
    final destination = state.destination;
    final label = state.destinationLabel;
    if (destination == null || label == null) return;
    Haptics.selection();
    final place = SavedPlace.fromAddress(
      displayName: label,
      position: destination,
      kind: SavedPlaceKind.favorite,
    );
    final wasFavorite = _savedPlaces.isFavorite(destination);
    _updateSavedPlaces(
      wasFavorite
          ? _savedPlaces.removeFavorite(place)
          : _savedPlaces.addFavorite(place),
    );
    _showSnack(
      wasFavorite ? tr('Retiré des favoris.') : tr('Ajouté aux favoris.'),
    );
  }

  /// Vrai si la suite du trajet se déroule sous la barre de conduite.
  bool get _hasTripDetails => !_arrived && !_isCarLeft;

  /// Ouvre la fiche de conduite, ou la baisse.
  void _openTrip(ParkSheetExtent extent) {
    Haptics.selection();
    setState(() => _tripExtent = extent);
    _keepTripOpen();
  }

  void _toggleTrip() => _openTrip(
    _tripExtent == ParkSheetExtent.low
        ? ParkSheetExtent.half
        : ParkSheetExtent.low,
  );

  /// On la lit : elle reste encore un peu.
  void _keepTripOpen([Duration rest = const Duration(seconds: 15)]) {
    _tripRestTimer?.cancel();
    if (_tripExtent == ParkSheetExtent.low) return;
    _tripRestTimer = Timer(rest, () {
      // La route reprend sa place d'elle-même, sauf si l'on est arrêté.
      if ((_shownSpeed ?? 3) < 3) {
        _keepTripOpen(const Duration(seconds: 3));
      } else {
        setState(() => _tripExtent = ParkSheetExtent.low);
      }
    });
  }

  Widget _buildGuidingSheet(ParkingMapState state) => ParkSheetContent(
    header: _isCarLeft ? _buildParkedQuestion(state) : _buildTripBar(state),
    // De côté, rien ne se replie : la suite n'est là que demandée.
    body:
        !_hasTripDetails ||
            _sidePanelLayout && _tripExtent == ParkSheetExtent.low
        ? const SizedBox.shrink()
        : Listener(
            onPointerDown: (_) => _keepTripOpen(),
            child: ParkTripDetails(
              isOpen: _tripExtent != ParkSheetExtent.low,
              actions: [
                if (!_simulating)
                  ParkAction(
                    icon: Icons.ios_share,
                    label: tr('Partager mon arrivée'),
                    onTap: _nextArrival(state) == null ? null : _shareArrival,
                  ),
                ParkAction(
                  icon: Icons.alt_route,
                  label: _simulating
                      ? tr('Tout le trajet')
                      : tr('Autres itinéraires'),
                  onTap: () {
                    _openTrip(ParkSheetExtent.low);
                    _showRouteOverview();
                  },
                ),
              ],
              steps: _nextSteps(state),
            ),
          ),
  );

  List<TripStep> _memoSteps = const [];
  Object? _memoStepsKey;

  /// Étapes qui suivent celle qu'annonce le bandeau.
  List<TripStep> _nextSteps(ParkingMapState state) {
    final route = state.route;
    final offsets = _routeProgressTracker.stepOffsets;
    if (route == null || offsets.length != route.steps.length) return const [];
    final key = (route, _guidanceStepIndex, _tour.searched);
    if (_memoStepsKey == key) return _memoSteps;
    final arrival = state.isDirectGuidance ? _directTargetName(state) : null;
    final steps = <TripStep>[];
    var from = offsets.elementAtOrNull(_guidanceStepIndex) ?? 0;
    for (final (index, step) in route.steps.indexed) {
      if (index <= _guidanceStepIndex || step.leavesRoundabout) continue;
      final legible = _legible(step);
      steps.add(
        TripStep(
          step: legible,
          title: ParkNavBanner.headline(legible, arrival: arrival),
          distanceLabel: formatRoadDistance(offsets[index] - from),
          isSearched: _tour.searchesWithin(
            offsets[index],
            offsets.elementAtOrNull(index + 1) ?? double.infinity,
          ),
        ),
      );
      from = offsets[index];
    }
    _memoStepsKey = key;
    return _memoSteps = steps;
  }

  /// Heure d'arrivée, durée et distance restantes, arrêt et son à portée de
  /// pouce, puis l'action du moment.
  Widget _buildTripBar(ParkingMapState state) {
    final next = _nextArrival(state);
    final direct = state.isDirectGuidance;
    final endOfLoopGarage = _arrived && !direct ? _nearestGarage(state) : null;

    String? caption;
    if (_simulating) {
      caption = tr('Démo\u00A0: trajet simulé, rien n’est enregistré');
    } else if (_arrived) {
      // Tout est dit au-dessus.
    } else if (direct) {
      caption = _directTargetName(state);
    } else if (_searchedStreet(state) case final street?) {
      // Ce qu'il faut savoir avant de s'arrêter dans cette rue.
      caption = [
        ?street.ruleLabel,
        tr('{minutes}\u00A0min à pied', {
          'minutes': walkMinutes(street.distanceMeters),
        }),
      ].join(' · ');
    }

    return ParkNavBottomBar(
      arrivalLabel: !_arrived
          ? null
          : direct
          ? tr('Arrivé')
          : tr('Fin du tour'),
      etaLabel: next == null ? null : _formatEta(next.seconds),
      remainingLabel: _arrived
          ? (direct
                ? _directTargetName(state)
                : tr('Pas trouvé de place\u00A0?'))
          : next == null
          ? null
          : [
              ?next.label,
              _formatDuration(next.seconds),
              formatRoadDistance(next.meters),
            ].join(' · '),
      onStop: _stopGuidance,
      onToggleMute: _toggleVoiceMuted,
      muted: _voiceMuted,
      onDetails: _hasTripDetails ? _toggleTrip : null,
      isOpen: _tripExtent != ParkSheetExtent.low,
      caption: caption,
      primaryLabel: direct ? tr('Je suis garé') : tr('Place trouvée'),
      primaryIcon: Icons.local_parking,
      primaryBusy: state.reporting || _isLocating,
      onPrimary: _reportParked,
      secondaryLabel: _arrived && !direct ? tr('Refaire un tour') : null,
      onSecondary: _arrived && !direct ? _restartLoop : null,
      tertiaryLabel: endOfLoopGarage == null
          ? null
          : goToGarageButton(endOfLoopGarage),
      onTertiary: endOfLoopGarage == null
          ? null
          : () => unawaited(
              _startDirectGuidance(
                endOfLoopGarage.position,
                endOfLoopGarage.name,
                demo: _simulating,
              ),
            ),
    );
  }

  /// On est descendu de voiture sans rien toucher : un seul geste la note là où
  /// elle est restée.
  Widget _buildParkedQuestion(ParkingMapState state) {
    final car = _parkingDetector.car?.position;
    final me = state.userPosition;
    return ParkNavBottomBar(
      arrivalLabel: tr('Garé\u00A0?'),
      etaLabel: null,
      remainingLabel: car == null || me == null
          ? tr('La voiture s’est arrêtée')
          : tr('Voiture restée à {distance}', {
              'distance': formatRoadDistance(_distance(me, car)),
            }),
      onStop: _stopGuidance,
      onToggleMute: _toggleVoiceMuted,
      muted: _voiceMuted,
      primaryLabel: tr('Oui, garder la place'),
      primaryIcon: Icons.local_parking,
      primaryBusy: state.reporting || _isLocating,
      onPrimary: _reportParked,
      secondaryLabel: tr('Non, je continue'),
      onSecondary: _keepDriving,
    );
  }

  /// Relance la boucle de recherche depuis la position courante.
  Future<void> _restartLoop() async {
    final origin =
        _vehiclePose.value?.position ?? _controller.state.userPosition;
    if (origin == null) return;
    _voiceGuidance.engine.prepare();
    final simulating = _simulating;
    final started = await _startTrip(() => _controller.startGuidance(origin));
    if (!started || !mounted) return;
    _simulating = simulating;
    _enterGuidanceSideEffects();
    _placeVehicleAtStart(origin);
    await _startPositionTracking();
  }

  _MapLayerMode _layerMode(ParkingMapState state) {
    if (state.phase == ParkingMapPhase.guiding ||
        state.phase == ParkingMapPhase.preview) {
      return _MapLayerMode.route;
    }
    if (_walk != null) return _MapLayerMode.walk;
    if (state.showLegalLayer) return _MapLayerMode.spots;
    if (state.parkedPosition != null && !_destinationOverParked) {
      return _MapLayerMode.parked;
    }
    return _MapLayerMode.overview;
  }

  String _noticeTitle(ParkingMapState state) {
    if (state.phase == ParkingMapPhase.failure ||
        state.streetStatus == DataLayerStatus.unavailable) {
      return tr('Analyse indisponible');
    }
    if (state.legalStatus == DataLayerStatus.unavailable ||
        state.legalStatus == DataLayerStatus.unsupported) {
      return tr('Couverture réglementaire insuffisante');
    }
    return tr('Information ParkRadar');
  }

  ParkStatusTone _noticeTone(ParkingMapState state) {
    if (state.phase == ParkingMapPhase.failure ||
        state.streetStatus == DataLayerStatus.unavailable) {
      return ParkStatusTone.error;
    }
    if (state.legalStatus == DataLayerStatus.unavailable ||
        state.legalStatus == DataLayerStatus.unsupported) {
      return ParkStatusTone.warning;
    }
    return ParkStatusTone.info;
  }

  /// Message à afficher en bannière. Ce que la fiche dit déjà n'est pas répété
  /// en travers de la carte.
  String? _visibleNotice(ParkingMapState state) {
    final notice = state.notice;
    return ParkingMapController.sheetNotices.contains(notice) ? null : notice;
  }

  String _formatAge(Duration age) {
    final safeAge = age.isNegative ? Duration.zero : age;
    if (safeAge.inSeconds < 60) return '${safeAge.inSeconds}\u00A0s';
    return grammar.duration(
      safeAge.inHours > 0 ? safeAge.inHours * 60 : safeAge.inMinutes,
    );
  }

  String _formatDuration(double seconds) =>
      grammar.duration((seconds / 60).ceil());
}

/// Saisie du repère de la place. Le champ possède son contrôleur de texte :
/// il vit et meurt avec le dialogue (y compris pendant l'animation de
/// fermeture).
class _ParkingNoteDialog extends StatefulWidget {
  const _ParkingNoteDialog({required this.initial});

  final String initial;

  @override
  State<_ParkingNoteDialog> createState() => _ParkingNoteDialogState();
}

class _ParkingNoteDialogState extends State<_ParkingNoteDialog> {
  late final TextEditingController _field = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('Repère de la place')),
      content: TextField(
        controller: _field,
        autofocus: true,
        maxLength: ParkingTimer.maxNoteLength,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: tr('Étage, numéro de place…')),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Annuler')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _field.text),
          child: Text(tr('Enregistrer')),
        ),
      ],
    );
  }
}

/// À quoi servira la position demandée : ce qui décide de la précision voulue.
enum _LocationUse {
  /// Se voir sur la carte, chercher autour de soi.
  look(1000, Duration(minutes: 5)),

  /// Partir, même d'un parking ou d'un salon : l'itinéraire se refait dès que
  /// le GPS se précise.
  leave(1000, Duration(minutes: 5)),

  /// Noter où est la voiture, pour la retrouver à pied.
  park(150, Duration(seconds: 20));

  const _LocationUse(this.maxAccuracyMeters, this.maxAge);

  final double maxAccuracyMeters;
  final Duration maxAge;
}

/// Départ demandé d'un seul toucher.
class _Departure {
  _Departure(this.destination, this.origin);

  final LatLng destination;

  /// Position du conducteur, demandée au moment du toucher.
  final Future<LocationSample?> origin;

  /// Vrai une fois que toutes les sources ont répondu : le tour ne changera
  /// plus.
  bool isKnown = false;

  /// Vrai une fois que l'attente se fait sentir.
  bool isPressing = false;
}

/// Ce que la carte met en avant : la destination et ses rues ou parkings, les
/// places une par une, l'itinéraire, ou la voiture garée.
enum _MapLayerMode { overview, spots, route, parked, walk }

/// Couches calculées pour un état donné.
typedef _MapLayers = ({
  List<Polyline> bands,

  /// Chemin à pied.
  Polyline? path,

  /// Itinéraires qu'on pourrait prendre à la place.
  List<Polyline<RouteOption>> otherRoutes,
  List<Polyline<ParkingSpot>> curbs,
  Set<CurbSpotAccess> accesses,
  List<CircleMarker> spaces,
  List<Marker> markers,
});

enum _MapCalm { touched, resting, forgotten }

/// S'efface en fondu, et ne répond plus tant qu'il est caché.
class _FadeAway extends StatelessWidget {
  const _FadeAway({required this.isAway, required this.child});

  final bool isAway;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: isAway,
    child: ExcludeFocus(
      excluding: isAway,
      child: AnimatedOpacity(
        opacity: isAway ? 0 : 1,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : ParkRadarMotion.standard,
        child: child,
      ),
    ),
  );
}

/// Message sous le champ de recherche.
class _SearchNote extends StatelessWidget {
  const _SearchNote({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.all(ParkRadarSpacing.md),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: ParkRadarSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _MapAttribution extends StatelessWidget {
  const _MapAttribution({
    this.pillKey,
    required this.alignment,
    required this.label,
    required this.onTap,
  });

  final Key? pillKey;
  final Alignment alignment;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: alignment,
        child: Padding(
          padding: const EdgeInsets.all(ParkRadarSpacing.xs),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: _AttributionPill(
              pillKey: pillKey,
              label: label,
              onTap: onTap,
            ),
          ),
        ),
      ),
    );
  }
}

/// Pilule d'attribution : cible tactile de 48 pt garantie (obligation
/// OSM/CARTO), visuel réduit à une petite étiquette translucide. L'InkWell
/// déborde en zone transparente au-dessus de l'étiquette.
class _AttributionPill extends StatelessWidget {
  const _AttributionPill({
    this.pillKey,
    required this.label,
    required this.onTap,
  });

  /// Clé de ce qui se voit : la zone à toucher, elle, est plus haute.
  final Key? pillKey;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      type: MaterialType.transparency,
      child: Semantics(
        button: true,
        label: tr('Informations et licences cartographiques'),
        child: InkWell(
          onTap: onTap,
          borderRadius: ParkRadarRadii.pill,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: ParkRadarSizes.minimumTouchTarget,
            ),
            // Les deux facteurs sont OBLIGATOIRES : sans eux, la pilule
            // s'étire sur toute la place disponible et couvre la carte d'un
            // voile invisible qui prend les touchers.
            child: Align(
              alignment: Alignment.bottomLeft,
              widthFactor: 1,
              heightFactor: 1,
              child: DecoratedBox(
                key: pillKey,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface.withValues(alpha: 0.88),
                  borderRadius: ParkRadarRadii.pill,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: ParkRadarSpacing.xs,
                    vertical: 3,
                  ),
                  // Simple mention : la fiche qu'elle ouvre suit, elle, la
                  // taille de texte choisie.
                  child: Text(
                    label,
                    textScaler: MediaQuery.textScalerOf(
                      context,
                    ).clamp(maxScaleFactor: 1.4),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 10,
                      height: 1.2,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LegendEntry {
  const _LegendEntry(
    this.label,
    this.color, {
    this.isDashed = false,
    this.strokeWidth = 3,
  });

  final String label;
  final Color color;
  final bool isDashed;

  /// Épaisseur du témoin : la même hiérarchie que les traits de la carte,
  /// pour ne pas dépendre de la seule couleur.
  final double strokeWidth;
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.entry});

  final _LegendEntry entry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: entry.label,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 20,
              height: 12,
              child: CustomPaint(
                painter: _LineSwatchPainter(
                  color: entry.color,
                  isDashed: entry.isDashed,
                  strokeWidth: entry.strokeWidth,
                ),
              ),
            ),
            const SizedBox(width: ParkRadarSpacing.xxs),
            Flexible(
              child: Text(
                entry.label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: context.parkRadarColors.mapControlForeground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LineSwatchPainter extends CustomPainter {
  const _LineSwatchPainter({
    required this.color,
    required this.isDashed,
    required this.strokeWidth,
  });

  final Color color;
  final bool isDashed;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    if (!isDashed) {
      canvas.drawLine(Offset(2, y), Offset(size.width - 2, y), paint);
      return;
    }
    for (var x = 2.0; x < size.width; x += 9) {
      canvas.drawLine(
        Offset(x, y),
        Offset((x + 2).clamp(0, size.width), y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LineSwatchPainter oldDelegate) =>
      color != oldDelegate.color ||
      isDashed != oldDelegate.isDashed ||
      strokeWidth != oldDelegate.strokeWidth;
}
