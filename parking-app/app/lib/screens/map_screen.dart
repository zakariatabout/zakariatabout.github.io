import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/parking_spot.dart';
import '../config.dart';
import '../controllers/parking_map_controller.dart';
import '../design_system/design_system.dart';
import '../map/vector_base_map.dart';
import '../models/availability_estimate.dart';
import '../models/city_insights.dart';
import '../models/saved_place.dart';
import '../models/street_segment.dart';
import '../navigation/nav_pose_animator.dart';
import '../navigation/route_simulator.dart';
import '../services/app_settings_store.dart';
import '../services/community_service.dart';
import '../services/curb_spot_rules.dart';
import '../services/flutter_test_environment.dart';
import '../services/geocoding_service.dart';
import '../services/haptics_service.dart';
import '../services/location_service.dart';
import '../services/map_camera_animator.dart';
import '../services/los_angeles_meters_service.dart';
import '../services/osm_area_service.dart';
import '../services/paris_city_data_service.dart';
import '../services/paris_parking_rules.dart';
import '../services/paris_parking_service.dart';
import '../services/paris_time.dart';
import '../services/parking_eligibility_service.dart';
import '../services/parking_reminder_service.dart';
import '../services/parking_session_store.dart';
import '../services/parking_timer_store.dart';
import '../services/probability_calibrator.dart';
import '../services/probability_engine.dart';
import '../services/route_progress_tracker.dart';
import '../services/routing_service.dart';
import '../services/saved_places_store.dart';
import '../services/place_context.dart';
import '../services/search_outcome_store.dart';
import '../services/street_names.dart';
import '../services/street_rules_service.dart';
import '../services/voice_guidance_service.dart';
import '../services/world_city_data_service.dart';
import '../widgets/park_curb_spots.dart';
import '../widgets/park_about_sheet.dart';
import '../widgets/park_insights.dart';
import '../widgets/park_nav_banner.dart';
import '../widgets/park_nav_bottom_bar.dart';
import '../widgets/park_onboarding_sheet.dart';
import '../widgets/park_parked_card.dart';
import '../widgets/park_saved_places.dart';
import '../widgets/park_settings_sheet.dart';
import '../widgets/park_speedometer.dart';
import '../widgets/park_vehicle_arrow.dart';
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
    this.timerStore,
    this.reminderScheduler,
    this.settingsStore,
    this.savedPlacesStore,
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

  /// Lieux enregistrés (défaut : stockage local de l'appareil).
  final SavedPlacesStore? savedPlacesStore;

  /// Moteur vocal injectable pour les tests (défaut : TTS de la plateforme).
  final SpeechEngine? speechEngine;

  /// Calibrateur de probabilité appliqué au moteur de prédiction quand
  /// l'écran construit son propre contrôleur (chargé par [CalibrationStore]
  /// au démarrage). Ignoré si un contrôleur est injecté.
  final ProbabilityCalibrator? calibrator;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with TickerProviderStateMixin {
  static const _parisCenter = LatLng(48.8566, 2.3522);
  static const _distance = Distance();

  final _mapController = MapController();
  late final MapCameraAnimator _camera;
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();

  /// Carte « Places » : filtre choisi et rendu compact quand on dézoome.
  CurbSpotFilter _spotFilter = CurbSpotFilter.all;
  bool _spotsCompact = false;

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

  /// Non nul pendant qu'on choisit l'adresse du Domicile ou du Travail : la
  /// prochaine suggestion touchée est enregistrée au lieu d'être rejointe.
  SavedPlaceKind? _definingPlace;

  /// Vrai quand une destination a été choisie APRÈS s'être garé : sa fiche
  /// prime alors sur la fiche « voiture garée » (on prépare le trajet
  /// suivant).
  bool _destinationOverParked = false;

  GeocodingService? _ownedGeocoding;
  OsmAreaService? _ownedOsmArea;
  RoutingService? _ownedRouting;
  CommunityService? _ownedCommunity;
  ParisParkingService? _ownedParisParking;
  LosAngelesMetersService? _ownedLosAngeles;
  ParisCityDataService? _ownedCityData;
  WorldCityDataService? _ownedWorldData;

  StreamSubscription<LocationSample>? _positionSubscription;
  int _trackingGeneration = 0;
  late ParkingMapState _lastState;
  final _routeProgressTracker = RouteProgressTracker();
  int _guidanceStepIndex = 0;
  RouteProgressSnapshot? _guidanceSnapshot;
  LocationSample? _lastSample;
  bool _celebrating = false;
  Timer? _celebrationTimer;
  late final VoiceGuidanceService _voiceGuidance;
  bool _voiceMuted = false;
  bool _cameraFollowing = true;
  bool _gpsLost = false;

  // ── Conduite ─────────────────────────────────────────────────────────────
  /// Lisse la pose du véhicule entre deux mesures GPS (flèche + caméra).
  late final NavPoseAnimator _poseAnimator;

  /// Pose lissée : seule la couche du véhicule l'écoute, la carte entière
  /// n'est pas reconstruite à chaque image.
  final ValueNotifier<NavPose?> _vehiclePose = ValueNotifier(null);

  /// Vrai pendant une démonstration : les positions viennent du simulateur,
  /// rien n'est mémorisé ni partagé.
  bool _simulating = false;

  /// Vue d'ensemble de l'itinéraire (la caméra ne suit plus le véhicule).
  bool _overview = false;

  /// Prochaine rue de la boucle à atteindre, et si on y roule déjà.
  int _zoneIndex = 0;
  bool _inZone = false;

  /// Fin d'itinéraire atteinte (boucle terminée ou cible directe rejointe).
  bool _arrived = false;

  /// Un recalcul d'itinéraire est en cours pendant le guidage.
  bool _rerouting = false;

  /// Hauteur utile de la carte : sert à placer le véhicule au tiers bas.
  double _viewportHeight = 800;

  /// Présentation en panneau latéral (tablette, téléphone en paysage) : la
  /// carte n'est alors pas recouverte par une feuille basse.
  bool _sidePanelLayout = false;

  /// Tant que cette échéance n'est pas passée, la caméra finit son
  /// recentrage animé avant de reprendre le suivi image par image.
  DateTime? _recenterUntil;
  Timer? _gpsRetryTimer;
  int _gpsRetryDelaySeconds = 3;
  final _outcomeStore = SearchOutcomeStore();
  PendingSearchContext? _pendingSearch;
  // Mémoïsation des couches carte : recalculées uniquement quand leurs
  // entrées changent, pas à chaque échantillon GPS (voir chantier A du plan
  // d'excellence).
  List<Polyline>? _memoAvailability;
  (Object?, Object?, ParkRadarColors, double)? _memoAvailabilityKey;
  List<Polyline>? _memoLoopOnly;
  (Object?, Object?, ParkRadarColors, double)? _memoLoopOnlyKey;

  /// Palier de largeur des traits selon le zoom (« la rue s'épaissit en
  /// approchant », façon Apple Plans). Initialisé pour initialZoom = 13.
  double _availabilityStrokeBase = 3.5;

  static double _strokeBaseForZoom(double zoom) => switch (zoom) {
    >= 17.0 => 8.0,
    >= 15.5 => 6.5,
    >= 14.0 => 5.0,
    _ => 3.5,
  };
  List<Marker>? _memoStaticMarkers;
  (Object?, Object?, Object?, Object?, _MapLayerMode, ParkRadarColors, Object?)?
  _memoStaticMarkersKey;
  Map<CurbSpotFilter, int>? _memoSpotCounts;
  (Object?, TariffVehicle, bool, int)? _memoSpotCountsKey;
  List<Marker>? _memoSpotMarkers;
  (Object?, CurbSpotFilter, bool, TariffVehicle, bool, Object?, int)?
  _memoSpotMarkersKey;
  bool _mapReady = false;
  bool _tileUnavailable = false;

  /// Section « Fiabilité des données » dépliée dans la fiche de destination.
  bool _showReliability = false;

  /// Vecteur actif : opt-in config, compilé pour la plateforme (jamais sur
  /// le web, cf. map/vector_base_map.dart), jamais sous `flutter test`
  /// (flutter_gpu indisponible + fetchs HTTP 400 => async errors non
  /// rattrapées dans MapTiles._start), et seulement une fois les styles
  /// parsés.
  bool get _vectorRendererActive =>
      AppConfig.useVectorRenderer &&
      vectorRendererCompiled &&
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
      final community = _ownedCommunity = CommunityService();
      final parisParking = _ownedParisParking = ParisParkingService();
      final losAngeles = _ownedLosAngeles = LosAngelesMetersService();
      final streetRules = StreetRulesService(
        osmArea: osmArea,
        paris: parisParking,
        losAngeles: losAngeles,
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
        searchAddresses: geocoding.search,
        fetchSegments: streetRules.fetchStreets,
        fetchSpots: streetRules.fetchSpots,
        fetchEvents: (center) => community.recentEventsNearOrThrow(center),
        fetchRoute: routing.route,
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

    _camera = MapCameraAnimator(vsync: this, controller: _mapController);
    _poseAnimator = NavPoseAnimator(vsync: this, onPose: _onVehiclePose);
    _voiceGuidance = VoiceGuidanceService(
      engine: widget.speechEngine ?? FlutterTtsSpeechEngine(),
    );
    _lastState = _controller.state;
    _searchController.text = _lastState.query;
    _controller.addListener(_handleControllerChanged);
    unawaited(_restoreParkingSession());
    unawaited(_loadSettings());
    unawaited(_loadSavedPlaces());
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
    _trackingGeneration++;
    _gpsRetryTimer?.cancel();
    _celebrationTimer?.cancel();
    _camera.dispose();
    _poseAnimator.dispose();
    _vehiclePose.dispose();
    unawaited(WakelockPlus.disable());
    unawaited(_voiceGuidance.dispose());
    final positionSubscription = _positionSubscription;
    _positionSubscription = null;
    unawaited(positionSubscription?.cancel());
    if (_ownsController) {
      _controller.dispose();
      _ownedGeocoding?.close();
      _ownedOsmArea?.close();
      _ownedRouting?.close();
      _ownedCommunity?.close();
      _ownedParisParking?.close();
      _ownedLosAngeles?.close();
      _ownedCityData?.close();
      _ownedWorldData?.close();
    }
    _mapController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _handleControllerChanged() {
    final previous = _lastState;
    final next = _controller.state;
    _lastState = next;

    if (!_searchFocusNode.hasFocus && _searchController.text != next.query) {
      _searchController.value = TextEditingValue(
        text: next.query,
        selection: TextSelection.collapsed(offset: next.query.length),
      );
    }

    if (previous.destination != next.destination) {
      // Une destination choisie alors qu'on est garé prend la main sur la
      // fiche « voiture garée » ; l'effacer la lui rend.
      _destinationOverParked =
          next.destination != null && next.parkedPosition != null;
    }
    if (previous.parkedPosition != next.parkedPosition) {
      // Nouvelle place, ou place libérée : la fiche de stationnement repart
      // de zéro.
      _destinationOverParked = false;
    }
    if (previous.destination != next.destination && next.destination != null) {
      _afterMapReady(
        () => _camera.animateTo(
          center: _centerShowing(next.destination!, 16),
          zoom: 16,
          rotation: 0,
        ),
      );
    }
    if (!previous.showLegalLayer && next.showLegalLayer) {
      // Carte « Places » : on s'approche assez pour lire chaque pastille,
      // autour de la destination. Un zoom déjà plus serré est respecté.
      final destination = next.destination;
      if (destination != null) {
        _afterMapReady(() {
          if (_mapController.camera.zoom >= _spotBadgeMinZoom) return;
          _camera.animateTo(
            center: _centerShowing(destination, _spotOpeningZoom),
            zoom: _spotOpeningZoom,
            rotation: 0,
          );
        });
      }
    }
    // Recalcul en cours de guidage : on le dit (voix + bandeau) puis on
    // repart sur le nouvel itinéraire.
    final guidingBefore = previous.phase == ParkingMapPhase.guiding;
    final guidingNow = next.phase == ParkingMapPhase.guiding;
    if (guidingBefore && guidingNow && !previous.routing && next.routing) {
      _rerouting = true;
      unawaited(_voiceGuidance.announceRerouting());
    }
    if (!next.routing) _rerouting = false;

    if (!identical(previous.route, next.route) && next.route != null) {
      if (guidingBefore && guidingNow) {
        // Nouvel itinéraire : la fin n'est plus atteinte.
        _arrived = false;
      }
      _syncGuidanceStep(next);
      if (next.phase == ParkingMapPhase.preview) {
        _afterMapReady(() => _fitCameraTo(next.route!.points));
      }
    } else if (next.phase == ParkingMapPhase.guiding) {
      _syncGuidanceStep(next);
    }

    if (previous.phase == ParkingMapPhase.guiding &&
        next.phase != ParkingMapPhase.guiding) {
      unawaited(_stopPositionTracking());
      _exitGuidanceSideEffects();
    }
    if (mounted) setState(() {});
  }

  /// Effets de bord d'entrée en conduite : écran maintenu allumé, caméra
  /// asservie, annonce vocale de départ.
  void _enterGuidanceSideEffects() {
    _cameraFollowing = true;
    _overview = false;
    _gpsLost = false;
    _gpsRetryDelaySeconds = 3;
    _zoneIndex = 0;
    _inZone = false;
    _arrived = false;
    _rerouting = false;
    unawaited(WakelockPlus.enable());
    _voiceGuidance.muted = _voiceMuted;
    unawaited(_voiceGuidance.announceStart());
  }

  void _exitGuidanceSideEffects() {
    _gpsRetryTimer?.cancel();
    _gpsLost = false;
    _simulating = false;
    _overview = false;
    _arrived = false;
    _rerouting = false;
    _poseAnimator.stop();
    _vehiclePose.value = null;
    unawaited(WakelockPlus.disable());
    unawaited(_voiceGuidance.stop());
    _finalizePendingSearch(SearchOutcome.abandoned);
    // La carte de conduite est orientée selon le cap : on la remet au nord.
    if (_mapReady && _mapController.camera.rotation != 0) {
      _camera.animateTo(rotation: 0);
    }
  }

  void _afterMapReady(VoidCallback action) {
    if (_mapReady) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _mapReady) action();
      });
    }
  }

  void _onMapReady() {
    _mapReady = true;
    final state = _controller.state;
    if (state.route != null && state.phase == ParkingMapPhase.preview) {
      _fitCameraTo(state.route!.points);
    } else if (state.destination != null) {
      _mapController.move(_centerShowing(state.destination!, 16), 16);
    }
  }

  /// Centre de caméra qui place [target] au milieu de la carte VISIBLE. Sur
  /// téléphone, la fiche basse recouvre la moitié inférieure de l'écran :
  /// centrer bêtement cacherait l'épingle dessous. On vise donc plus au sud,
  /// pour que la cible apparaisse au tiers haut.
  LatLng _centerShowing(LatLng target, double zoom) {
    if (_sidePanelLayout) return target;
    final latitude = target.latitude * math.pi / 180;
    final metersPerPixel =
        156543.03392 * math.cos(latitude) / math.pow(2, zoom);
    return _distance.offset(
      target,
      _viewportHeight * 0.20 * metersPerPixel,
      180,
    );
  }

  void _syncGuidanceStep(ParkingMapState state) {
    final route = state.route;
    if (route == null || route.steps.isEmpty || state.userPosition == null) {
      return;
    }
    final snapshot = _routeProgressTracker.update(route, state.userPosition!);
    _guidanceSnapshot = snapshot;
    _guidanceStepIndex = snapshot.stepIndex;
    if (state.phase != ParkingMapPhase.guiding) return;
    final index = snapshot.stepIndex.clamp(0, route.steps.length - 1);
    final nextStep = index + 1 < route.steps.length
        ? route.steps[index + 1]
        : null;
    unawaited(
      _voiceGuidance.onProgress(
        snapshot,
        route.steps[index],
        nextStep: nextStep,
      ),
    );
    _trackSearchZone(state, snapshot);
    _detectArrival(state, snapshot);
  }

  /// Suit la progression dans la boucle de recherche : annonce l'entrée dans
  /// chaque rue retenue (c'est là qu'il faut chercher), puis passe à la
  /// suivante une fois la rue quittée.
  void _trackSearchZone(ParkingMapState state, RouteProgressSnapshot snapshot) {
    final loop = state.loop;
    if (loop == null || state.isDirectGuidance) return;
    final zones = loop.orderedSegments;
    if (_zoneIndex >= zones.length) return;
    final position = snapshot.snappedPosition ?? state.userPosition!;
    final zone = zones[_zoneIndex].segment;
    final distance = zone.distanceTo(position);
    if (!_inZone && distance < 35) {
      _inZone = true;
      Haptics.light();
      unawaited(
        _voiceGuidance.announceSearchZone(
          prettyStreetName(zone.name),
          index: _zoneIndex,
          total: zones.length,
        ),
      );
    } else if (_inZone && distance > 70) {
      _inZone = false;
      _zoneIndex++;
    }
  }

  void _detectArrival(ParkingMapState state, RouteProgressSnapshot snapshot) {
    if (_arrived || snapshot.remainingRouteMeters > 25) return;
    _arrived = true;
    Haptics.medium();
    final label = state.directTargetLabel;
    unawaited(
      _voiceGuidance.announceArrival(
        state.isDirectGuidance
            ? 'Vous êtes arrivé${label == null ? '' : ' : $label'}.'
            : 'Fin de la boucle. Si vous n’avez pas trouvé de place, '
                  'relancez un tour ou choisissez un parking couvert.',
      ),
    );
  }

  /// Repère de boucle affiché sous le bandeau (« Zone 2/6 · Rue X »).
  String? _zoneLabel(ParkingMapState state) {
    final loop = state.loop;
    if (loop == null || state.isDirectGuidance || _arrived) return null;
    final zones = loop.orderedSegments;
    if (_zoneIndex >= zones.length) return null;
    final name = prettyStreetName(zones[_zoneIndex].segment.name);
    return _inZone
        ? 'Cherchez ici · $name'
        : 'Zone ${_zoneIndex + 1}/${zones.length} · $name';
  }

  void _fitCameraTo(List<LatLng> points) {
    if (!_mapReady || points.isEmpty) return;
    final size = MediaQuery.sizeOf(context);
    final sidePanel = ParkRadarBreakpoints.usesSidePanel(size);
    _camera.animateFit(
      CameraFit.coordinates(
        coordinates: points,
        padding: sidePanel
            ? const EdgeInsets.fromLTRB(72, 120, 472, 72)
            : const EdgeInsets.fromLTRB(40, 120, 40, 300),
      ),
    );
  }

  Future<LatLng?> _requestCurrentLocation({bool moveCamera = false}) async {
    late final LocationResult result;
    try {
      result = await _locationService.current();
    } catch (_) {
      if (mounted) _showSnack('Position indisponible pour le moment.');
      return null;
    }
    if (!mounted) return null;
    final sample = result.sample;
    if (sample != null) {
      if (!sample.isUsable(DateTime.now())) {
        _showSnack(
          'Précision GPS insuffisante (±${sample.accuracyMeters.round()} m). '
          'Réessayez à ciel ouvert.',
        );
        return null;
      }
      _controller.updateUserPosition(sample.position);
      if (moveCamera && _mapReady) {
        _camera.animateTo(center: sample.position, zoom: 17);
      }
      return sample.position;
    }

    final canOpenSettings =
        result.failure == LocationFailure.servicesDisabled ||
        result.failure == LocationFailure.permissionDeniedForever;
    _showSnack(
      result.userMessage,
      actionLabel: canOpenSettings ? 'Réglages' : null,
      onAction: canOpenSettings ? _locationService.openSettings : null,
    );
    return null;
  }

  Future<void> _previewRoute() async {
    final state = _controller.state;
    await _controller.previewRoute(origin: state.userPosition);
  }

  Future<void> _startGuidance() async {
    // Une vraie navigation part toujours d'une mesure GPS fraîche. La
    // destination n'est jamais utilisée comme origine de secours.
    final origin = await _requestCurrentLocation();
    if (origin == null || !mounted) return;
    final started = await _controller.startGuidance(origin);
    if (!started || !mounted) return;
    Haptics.medium();
    _releaseForNewTrip();
    _enterGuidanceSideEffects();
    _capturePendingSearch();
    _placeVehicleAtStart(origin);
    await _startPositionTracking();
  }

  /// Repartir en guidage, c'est quitter sa place : la session garée se
  /// termine (et le signal « libérée » part si la zone avait été partagée).
  void _releaseForNewTrip() {
    if (_controller.state.parkedPosition == null) return;
    unawaited(
      _reportFreed(silent: true).then((_) {
        // « Session terminée » n'a rien à faire en travers du guidage.
        if (mounted) _controller.dismissNotice();
      }),
    );
  }

  /// Démonstration du guidage : le trajet est rejoué par un simulateur, pour
  /// voir l'app conduire sans rouler. Rien n'est mémorisé ni partagé.
  Future<void> _startDemo() async {
    final state = _controller.state;
    final destination = state.destination;
    if (destination == null || state.routing) return;
    // Sans position connue, on part d'un point fictif à ~1 km au sud-ouest.
    final origin =
        state.userPosition ??
        LatLng(destination.latitude - 0.0062, destination.longitude - 0.0084);
    _simulating = true;
    final started = await _controller.startGuidance(origin);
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
  }) async {
    final LatLng? origin;
    if (demo) {
      final state = _controller.state;
      origin =
          state.userPosition ??
          LatLng(target.latitude - 0.0062, target.longitude - 0.0084);
    } else {
      origin = await _requestCurrentLocation();
    }
    if (origin == null || !mounted) return;
    final wasGuiding = _controller.state.phase == ParkingMapPhase.guiding;
    final wasSimulating = _simulating;
    _simulating = demo;
    final started = await _controller.startDirectGuidance(
      origin,
      target,
      label: label,
    );
    if (!mounted) return;
    if (!started) {
      _simulating = wasGuiding && wasSimulating;
      return;
    }
    Haptics.medium();
    _enterGuidanceSideEffects();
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
    if (_mapReady) {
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
      plannedHour: (state.plannedArrival ?? DateTime.now()).hour,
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
        if (_gpsLost) {
          _gpsLost = false;
          _gpsRetryDelaySeconds = 3;
        }
        final measured = _withUsableSpeed(sample, _lastSample);
        _lastSample = measured;
        _controller.updateUserPosition(
          measured.position,
          accuracyMeters: measured.accuracyMeters,
        );
        _updateVehiclePose(measured);
      }, onError: (Object _) => _handleGpsLoss(generation));
      if (!mounted ||
          generation != _trackingGeneration ||
          _controller.state.phase != ParkingMapPhase.guiding) {
        await subscription.cancel();
        return;
      }
      _positionSubscription = subscription;
    } catch (_) {
      _handleGpsLoss(generation);
    }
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

  /// Certains GPS ne donnent pas la vitesse (valeur nulle ou négative : à
  /// l'arrêt, en intérieur, sur simulateur). Plutôt qu'un compteur figé à 0
  /// pendant qu'on roule, on la déduit alors des deux dernières positions.
  LocationSample _withUsableSpeed(
    LocationSample sample,
    LocationSample? previous,
  ) {
    final reported = sample.speedMetersPerSecond;
    if (reported.isFinite && reported > 0) return sample;
    if (previous == null) return sample;
    final seconds =
        sample.timestamp.difference(previous.timestamp).inMilliseconds / 1000;
    // Hors de cette fenêtre, la différence ne mesure plus une vitesse
    // (doublon, ou reprise après une coupure).
    if (seconds < 0.3 || seconds > 6) return sample;
    final meters = _distance(previous.position, sample.position);
    final derived = (meters / seconds).clamp(0.0, 55.0);
    // Sous le bruit GPS (~1 m/s), on considère le véhicule à l'arrêt.
    return LocationSample(
      position: sample.position,
      timestamp: sample.timestamp,
      accuracyMeters: sample.accuracyMeters,
      speedMetersPerSecond: derived < 1 ? 0 : derived,
      headingDegrees: sample.headingDegrees,
    );
  }

  /// Cible de pose pour une nouvelle mesure GPS.
  ///
  /// Tant que la mesure reste dans le couloir de l'itinéraire, le véhicule
  /// est dessiné SUR la route et regarde dans le sens de la route : pas de
  /// flèche qui flotte sur les trottoirs ni de carte qui tournoie à l'arrêt.
  /// Hors itinéraire, on montre la mesure brute (c'est l'information vraie
  /// pendant un recalcul).
  void _updateVehiclePose(LocationSample sample) {
    final snapshot = _guidanceSnapshot;
    final snapped = snapshot?.snappedPosition;
    final onRoute = snapshot != null && snapshot.isOnRoute && snapped != null;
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
    _poseAnimator.setTarget(
      NavPose(
        position: onRoute ? snapped : sample.position,
        bearingDegrees: bearing,
        zoom: zoom,
      ),
    );
  }

  /// Nouvelle pose lissée : déplace la flèche et, si elle suit, la caméra.
  void _onVehiclePose(NavPose pose) {
    _vehiclePose.value = pose;
    if (!_mapReady || !_cameraFollowing || _overview) return;
    if (_controller.state.phase != ParkingMapPhase.guiding) return;
    final recenterUntil = _recenterUntil;
    if (recenterUntil != null) {
      if (DateTime.now().isBefore(recenterUntil)) return;
      _recenterUntil = null;
    }
    final camera = _navCameraFor(pose);
    _camera.stop();
    _mapController.moveAndRotate(camera.center, pose.zoom, camera.rotation);
  }

  /// Caméra de conduite pour [pose] : carte orientée selon le cap, véhicule
  /// placé au tiers bas de l'écran pour voir loin devant.
  ({LatLng center, double rotation}) _navCameraFor(NavPose pose) {
    final latitude = pose.position.latitude * math.pi / 180;
    final metersPerPixel =
        156543.03392 * math.cos(latitude) / math.pow(2, pose.zoom);
    final aheadMeters = _viewportHeight * 0.17 * metersPerPixel;
    return (
      center: _distance.offset(pose.position, aheadMeters, pose.bearingDegrees),
      rotation: -pose.bearingDegrees,
    );
  }

  /// Reprend le suivi du véhicule après un déplacement manuel de la carte ou
  /// une vue d'ensemble.
  void _recenterOnVehicle() {
    Haptics.selection();
    setState(() {
      _cameraFollowing = true;
      _overview = false;
    });
    final pose = _vehiclePose.value;
    if (pose == null || !_mapReady) return;
    _recenterUntil = DateTime.now().add(MapCameraAnimator.defaultDuration);
    final camera = _navCameraFor(pose);
    _camera.animateTo(
      center: camera.center,
      zoom: pose.zoom,
      rotation: camera.rotation,
    );
  }

  /// Vue d'ensemble : tout l'itinéraire restant, nord en haut.
  void _showRouteOverview() {
    final route = _controller.state.route;
    if (route == null) return;
    Haptics.selection();
    setState(() {
      _overview = true;
      _cameraFollowing = false;
    });
    final snapshot = _guidanceSnapshot;
    _fitCameraTo(
      snapshot == null
          ? route.points
          : _routeProgressTracker.remainingPoints(route, snapshot),
    );
  }

  /// Une coupure GPS (tunnel, parking couvert) n'arrête plus le guidage :
  /// bannière + reprise automatique avec backoff, tant que la phase dure.
  void _handleGpsLoss(int generation) {
    if (!mounted || generation != _trackingGeneration) return;
    if (_controller.state.phase != ParkingMapPhase.guiding) return;
    if (!_gpsLost) {
      _gpsLost = true;
      unawaited(_voiceGuidance.announceGpsLost());
      if (mounted) setState(() {});
    }
    _gpsRetryTimer?.cancel();
    _gpsRetryTimer = Timer(Duration(seconds: _gpsRetryDelaySeconds), () {
      if (!mounted || _controller.state.phase != ParkingMapPhase.guiding) {
        return;
      }
      _gpsRetryDelaySeconds = math.min(30, _gpsRetryDelaySeconds * 2);
      unawaited(_startPositionTracking());
    });
  }

  Future<void> _stopPositionTracking() async {
    _trackingGeneration++;
    final subscription = _positionSubscription;
    _positionSubscription = null;
    await subscription?.cancel();
  }

  void _stopGuidance() {
    unawaited(_stopPositionTracking());
    _controller.stopGuidance();
  }

  Future<void> _reportParked() async {
    if (_controller.state.phase != ParkingMapPhase.guiding) return;
    if (_simulating) {
      // Démonstration : on montre la célébration, on n'enregistre rien.
      Haptics.medium();
      _showParkedCelebration();
      unawaited(_stopPositionTracking());
      _controller.stopGuidance();
      if (mounted) {
        _showSnack('Démonstration terminée. Aucune place n’a été enregistrée.');
      }
      return;
    }
    final direct = _controller.state.isDirectGuidance;
    final position = await _requestCurrentLocation();
    if (position == null || !mounted) return;
    // Parking couvert ou adresse choisie : rien à partager avec la
    // communauté de la voirie, on mémorise seulement où est la voiture.
    final saveMode = direct
        ? _ParkingSaveMode.deviceOnly
        : await _chooseParkingSaveMode();
    if (saveMode == null || !mounted) return;
    // Issue positive : la place a été trouvée pendant ce guidage. À
    // enregistrer avant le changement de phase (qui clôturerait la recherche
    // en « abandonnée »).
    _finalizePendingSearch(SearchOutcome.found);
    Haptics.medium();
    _showParkedCelebration();
    final parkedAt = DateTime.now();
    final share = saveMode == _ParkingSaveMode.shareZone;
    final sessionGeneration = ++_parkingSessionGeneration;
    // `sharedWithCommunity` décrit un fait confirmé par le backend, pas une
    // intention de partage. La session reste donc locale jusqu'au succès du
    // POST `parked`.
    _parkedSharedWithCommunity = false;
    // Nouvelle place : l'ancien minuteur ne la concerne plus. La grille de
    // la zone et les marchés proches sont mémorisés avec le nouveau, pour la
    // fiche « voiture garée » (sans avoir à renvoyer la position de la
    // voiture pour les retrouver). Les marchés viennent des données déjà
    // chargées autour de la destination : la distance est mesurée ici.
    final insights = _controller.state.insights;
    _timer = ParkingTimer(
      tariff: insights?.tariff,
      markets: ParkedMarket.near(position, insights?.markets ?? const []),
    );
    unawaited(_timerStore.save(_timer).catchError((Object _) {}));
    unawaited(_reminders.cancel().catchError((Object _) {}));
    unawaited(_reminders.cancelMarketAlert().catchError((Object _) {}));
    _controller.rememberParkedLocally(position, parkedAt: parkedAt);
    try {
      await _enqueueSessionStore(
        () => _parkingSessionStore.save(
          position,
          parkedAt,
          sharedWithCommunity: false,
        ),
      );
    } catch (_) {
      if (mounted) {
        _showSnack(
          'Stationnement mémorisé pour cette session, mais la sauvegarde locale a échoué.',
        );
      }
    }
    // Le suivi est arrêté de façon synchrone (génération + abonnement
    // détaché) : pas besoin d'attendre l'annulation du flux pour quitter.
    unawaited(_stopPositionTracking());
    _controller.stopGuidance();
    final state = _controller.state;
    final isStillActive =
        sessionGeneration == _parkingSessionGeneration &&
        state.parkedPosition == position &&
        state.parkedAt == parkedAt;
    if (share && isStillActive) {
      unawaited(_shareParkedAndConfirm(position, parkedAt, sessionGeneration));
    }
  }

  Future<void> _reportFreed({bool silent = false}) async {
    final position = _controller.state.parkedPosition;
    if (position == null) return;
    if (!silent) Haptics.light();
    final share = _parkedSharedWithCommunity;
    _parkingSessionGeneration++;
    _parkedSharedWithCommunity = false;
    _resetParkingTimer();
    _controller.clearParkedLocally();
    try {
      await _enqueueSessionStore(_parkingSessionStore.clear);
    } catch (_) {
      if (mounted) {
        _showSnack('Place libérée, mais le nettoyage local a échoué.');
      }
    }
    if (share) {
      unawaited(_shareCommunityEvent('freed', position));
    }
  }

  Future<void> _shareParkedAndConfirm(
    LatLng position,
    DateTime parkedAt,
    int sessionGeneration,
  ) async {
    final success = await _shareCommunityEvent('parked', position);
    if (!success) return;

    final state = _controller.state;
    final isStillActive =
        sessionGeneration == _parkingSessionGeneration &&
        state.parkedPosition == position &&
        state.parkedAt == parkedAt;
    if (!isStillActive) {
      // La personne a pu libérer la place pendant le POST. Puisque `parked`
      // vient seulement d'être confirmé, compenser sans ressusciter la session.
      unawaited(_shareCommunityEvent('freed', position));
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
          'Partage confirmé, mais son état n’a pas pu être sauvegardé localement.',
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

  Future<bool> _shareCommunityEvent(String type, LatLng position) async {
    final success = await _controller.shareCommunityEvent(type, position);
    if (!success && mounted) {
      _showSnack(
        type == 'parked'
            ? 'Stationnement mémorisé localement ; partage communautaire indisponible.'
            : 'Session terminée localement ; signal de libération non transmis.',
      );
    }
    return success;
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
        title: const Text('Mémoriser votre stationnement'),
        content: const Text(
          'ParkRadar peut transmettre une zone arrondie d’environ 70 à 110 m. '
          'Le flux public ne montre pas votre GPS exact et tronque '
          'l’horodatage à la minute ; la ligne privée est supprimée après '
          'environ 24 heures. Vous pouvez aussi tout conserver uniquement sur cet '
          'appareil.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(context, _ParkingSaveMode.deviceOnly),
            child: const Text('Sur cet appareil'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, _ParkingSaveMode.shareZone),
            child: const Text('Partager la zone'),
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
      if (mounted) setState(() => _timer = timer);
    } catch (_) {
      // Une préférence locale corrompue ne doit jamais bloquer la carte.
    }
  }

  void _resetParkingTimer() {
    _timer = ParkingTimer.empty;
    unawaited(_timerStore.clear().catchError((Object _) {}));
    unawaited(_reminders.cancel().catchError((Object _) {}));
    unawaited(_reminders.cancelMarketAlert().catchError((Object _) {}));
  }

  void _saveTimer(ParkingTimer timer) {
    setState(() => _timer = timer);
    unawaited(_timerStore.save(timer).catchError((Object _) {}));
  }

  /// Choix de la fin du ticket, puis programmation des rappels.
  Future<void> _chooseTimer() async {
    final now = DateTime.now();
    final choice = await showModalBottomSheet<ParkTimerChoice>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => ParkTimerSheet(
        now: now,
        hasTimer: _timer.endsAt != null,
        reminderSupported: _reminders.isSupported,
        tariff: _controller.state.insights?.tariff ?? _timer.tariff,
        vehicle: _settings.vehicle.tariffVehicle,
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
    final endsAt = now.add(duration);
    _saveTimer(_timer.withEnd(endsAt));
    if (!_reminders.isSupported) return;
    final granted = await _reminders.schedule(
      endsAt: endsAt,
      placeNote: _timer.note,
    );
    if (!granted && mounted) {
      _showSnack(
        'Notifications non autorisées : le compte à rebours reste visible '
        'dans l’app.',
      );
    }
  }

  /// Rappel la veille d'un marché proche de la voiture, sur demande.
  Future<void> _scheduleMarketAlert(ParkedMarketNotice notice) async {
    final planned = notice.alertAt;
    if (planned == null) return;
    Haptics.selection();
    // En test manuel, le rappel part une minute plus tard.
    final at = AppConfig.debugShortTimer
        ? DateTime.now().add(const Duration(minutes: 1))
        : planned;
    final start = atParis(notice.sessionStart);
    final hour = start.minute == 0
        ? '${start.hour} h'
        : '${start.hour} h ${start.minute.toString().padLeft(2, '0')}';
    final granted = await _reminders.scheduleMarketAlert(
      at: at,
      title: 'Marché demain près de votre voiture',
      body:
          '${notice.marketName} dès $hour. Le stationnement peut y être '
          'interdit : vérifiez les panneaux.',
    );
    if (!mounted) return;
    if (!granted) {
      _showSnack(
        'Notifications non autorisées : l’avertissement reste visible dans '
        'l’app.',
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
      unawaited(_reminders.schedule(endsAt: endsAt, placeNote: _timer.note));
    }
  }

  /// Itinéraire à pied vers la voiture, dans l'app de cartes du téléphone.
  Future<void> _walkToCar() async {
    final parked = _controller.state.parkedPosition;
    if (parked != null) await _walkTo(parked);
  }

  /// Ouvre l'itinéraire à pied vers [target] dans l'app de cartes du
  /// téléphone. C'est une action explicite : la position visée est transmise
  /// à cette app.
  Future<void> _walkTo(LatLng target) async {
    final point =
        '${target.latitude.toStringAsFixed(6)},'
        '${target.longitude.toStringAsFixed(6)}';
    final uri = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
        ? Uri.https('maps.apple.com', '/', {'daddr': point, 'dirflg': 'w'})
        : Uri.https('www.google.com', '/maps/dir/', {
            'api': '1',
            'destination': point,
            'travelmode': 'walking',
          });
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      _showSnack('Impossible d’ouvrir l’itinéraire à pied.');
    }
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
        if (mounted) unawaited(_showOnboarding());
      });
    }
  }

  /// Bienvenue, une seule fois : dès qu'elle a été affichée, on le retient,
  /// qu'elle soit fermée par « Commencer » ou balayée.
  Future<void> _showOnboarding() async {
    var openAbout = false;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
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
    _voiceGuidance.muted = settings.voiceMuted;
    if (settings.voiceMuted) unawaited(_voiceGuidance.stop());
    _controller.setProfile(settings.parkingProfile);
    if (persist) {
      unawaited(_settingsStore.save(settings).catchError((Object _) {}));
    }
  }

  Future<void> _openSettings() async {
    Haptics.selection();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => ParkSettingsSheet(
        settings: _settings,
        version: AppConfig.appVersion,
        onChanged: _applySettings,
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
        title: const Text('Effacer mes données locales ?'),
        content: const Text(
          'Lieux enregistrés, voiture garée, minuteur, réglages et '
          'historique seront supprimés de cet appareil. Cette action est '
          'définitive.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Effacer'),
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
    if (mounted) _showSnack('Données locales effacées.');
  }

  void _showSnack(
    String message, {
    String? actionLabel,
    Future<bool> Function()? onAction,
  }) {
    if (!mounted) return;
    // Le dernier message remplace le précédent : une confirmation ne doit
    // pas attendre derrière une consigne déjà périmée.
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: actionLabel == null || onAction == null
              ? null
              : SnackBarAction(
                  label: actionLabel,
                  onPressed: () => unawaited(onAction()),
                ),
        ),
      );
  }

  /// La pastille d'attribution ouvre « À propos » : c'est là que figurent
  /// les mentions complètes et les liens exigés par chaque source
  /// (OpenStreetMap, OpenMapTiles, Ville de Paris, IGN, itinéraire).
  Future<void> _openMapAttribution() => _openAbout();

  Future<void> _openAbout() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => ParkAboutSheet(
        version: AppConfig.appVersion,
        onOpenLink: (url) => unawaited(_openExternalLink(url)),
      ),
    );
  }

  Future<void> _pickArrivalHour() async {
    final state = _controller.state;
    final initial =
        state.plannedArrival ??
        atParis(DateTime.now()).add(const Duration(hours: 1));
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: 0),
      helpText: 'Heure d’arrivée (heure pleine)',
      confirmText: 'Planifier',
      cancelText: 'Annuler',
    );
    if (picked != null && mounted) {
      _controller.setArrivalHour(picked.hour);
    }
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
                height: 120,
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
                        colors:
                            (state.phase == ParkingMapPhase.guiding ||
                                Theme.of(context).brightness == Brightness.dark)
                            ? const [Color(0xD9000000), Color(0x00000000)]
                            : const [Color(0xBFFFFFFF), Color(0x00FFFFFF)],
                      ),
                    ),
                  ),
                ),
              ),
              _buildMapControls(state, sidePanel),
              _buildTopOverlay(state, mode),
              if (state.phase == ParkingMapPhase.loading)
                const _MapLoadingCard(),
              if (state.phase != ParkingMapPhase.loading)
                _buildResponsivePanel(state),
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
    if (state.phase == ParkingMapPhase.guiding) {
      // Carte sombre => icônes de barre d'état claires (heure, batterie).
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Theme(data: ParkRadarTheme.dark, child: scaffold),
      );
    }
    return scaffold;
  }

  Widget _buildMap(ParkingMapState state, _MapLayerMode mode, bool sidePanel) {
    // Le thème conduite force ParkRadarTheme.dark AUTOUR du scaffold, mais ce
    // wrapper est SOUS le contexte du State : Theme.of(context) ne le voit
    // pas. On inclut donc la phase guiding pour ne jamais rendre un HUD
    // sombre sur une carte claire — et on prend la palette de couches
    // correspondante.
    final guiding = state.phase == ParkingMapPhase.guiding;
    final isDark = guiding || Theme.of(context).brightness == Brightness.dark;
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
      maxNativeZoom: 19,
      evictErrorTileStrategy: EvictErrorTileStrategy.notVisible,
      errorTileCallback: (_, _, _) => _onTileError(),
      // Apparition soyeuse des tuiles, alignée sur ParkRadarMotion.standard.
      tileDisplay: const TileDisplay.fadeIn(
        duration: Duration(milliseconds: 200),
      ),
    );
    final Widget baseLayer;
    if (vectorLayer != null) {
      baseLayer = vectorLayer;
    } else if (tileFilter == null) {
      baseLayer = tileLayer;
    } else {
      baseLayer = ColorFiltered(colorFilter: tileFilter, child: tileLayer);
    }
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: _parisCenter,
        initialZoom: 13,
        minZoom: 11,
        maxZoom: 20,
        // Peint par FlutterMap SOUS les children : il transparaît pendant le
        // chargement et en cas d'erreur de tuile (pas de fade-in en GPU).
        // Vectoriel : EXACTEMENT le background-color du style actif.
        backgroundColor:
            (vectorLayer == null
                ? null
                : vectorBackgroundColor(dark: isDark)) ??
            (isDark
                ? (hasNativeDarkTiles
                      // Fond CARTO Dark Matter RASTER (dark_all) :
                      // @landmass_fill #090909 — achromatique.
                      ? const Color(0xFF090909)
                      : ParkRadarMapFilters.darkBackdrop)
                : (osmStandardLight
                      ? ParkRadarMapFilters.lightBackdrop
                      // Fond CARTO Positron (@landmass_fill #fafaf8).
                      : const Color(0xFFFAFAF8))),
        onMapReady: _onMapReady,
        onTap: (_, _) {
          _searchFocusNode.unfocus();
          _controller.dismissSuggestions();
        },
        // Un pan manuel pendant le guidage rend la main à l'utilisateur ;
        // le bouton « Recentrer » réactive le suivi caméra.
        onPositionChanged: (camera, hasGesture) {
          // Palier de largeur des traits selon le zoom : setState uniquement
          // au franchissement d'un palier (4 valeurs possibles).
          final base = _strokeBaseForZoom(camera.zoom);
          final compact = camera.zoom < _spotBadgeMinZoom;
          if (base != _availabilityStrokeBase || compact != _spotsCompact) {
            setState(() {
              _availabilityStrokeBase = base;
              _spotsCompact = compact;
            });
          }
          if (hasGesture &&
              (_cameraFollowing || _overview) &&
              _controller.state.phase == ParkingMapPhase.guiding) {
            setState(() {
              _cameraFollowing = false;
              _overview = false;
            });
          }
        },
      ),
      children: [
        baseLayer,
        if (mode == _MapLayerMode.availability)
          PolylineLayer(polylines: _availabilityPolylinesMemo(state, colors)),
        if (mode == _MapLayerMode.legal)
          MarkerLayer(rotate: true, markers: _spotMarkersMemo(state)),
        if (mode == _MapLayerMode.route) ...[
          PolylineLayer(polylines: _loopPolylinesMemo(state, colors)),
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
                final routeColor = guiding ? ParkRadarNav.route : colors.route;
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
                      color: routeColor.withValues(alpha: 0.25 + 0.75 * t),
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
        ],
        // rotate: true => les pastilles et l'épingle restent droites quand
        // la carte tourne selon le cap (sinon les numéros se lisent penchés).
        MarkerLayer(
          rotate: true,
          markers: _staticMarkersMemo(state, mode, colors),
        ),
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
                      label: 'Votre véhicule',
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
        else if (state.userPosition != null) ...[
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
        // Téléphone : l'attribution vit au-dessus de la feuille basse
        // (aboveSheet). Ici : panneau latéral uniquement, plus un repli en
        // bas à gauche pendant le chargement (pas encore de feuille, mais
        // l'obligation OSM/CARTO demeure).
        if (sidePanel || state.phase == ParkingMapPhase.loading)
          _MapAttribution(
            alignment: Alignment.bottomLeft,
            label: _attributionLabel,
            onTap: _openMapAttribution,
          ),
      ],
    );
  }

  String get _attributionLabel => _vectorRendererActive
      ? '${AppConfig.vectorTileAttribution} · Ville de Paris'
      : '${AppConfig.mapTileAttribution} · Ville de Paris';

  // ── Mémoïsation des couches carte ────────────────────────────────────────
  // L'état du contrôleur est immuable : une comparaison d'identité suffit à
  // savoir si une couche doit être reconstruite. Un échantillon GPS ne
  // reconstruit ainsi plus que le marqueur véhicule.

  List<Polyline> _availabilityPolylinesMemo(
    ParkingMapState state,
    ParkRadarColors colors,
  ) {
    final fresh =
        _memoAvailabilityKey == null ||
        !identical(_memoAvailabilityKey!.$1, state.scoredSegments) ||
        !identical(_memoAvailabilityKey!.$2, state.loop) ||
        !identical(_memoAvailabilityKey!.$3, colors) ||
        _memoAvailabilityKey!.$4 != _availabilityStrokeBase;
    if (fresh) {
      _memoAvailability = _availabilityPolylines(state, colors);
      _memoAvailabilityKey = (
        state.scoredSegments,
        state.loop,
        colors,
        _availabilityStrokeBase,
      );
    }
    return _memoAvailability!;
  }

  List<Polyline> _loopPolylinesMemo(
    ParkingMapState state,
    ParkRadarColors colors,
  ) {
    final fresh =
        _memoLoopOnlyKey == null ||
        !identical(_memoLoopOnlyKey!.$1, state.scoredSegments) ||
        !identical(_memoLoopOnlyKey!.$2, state.loop) ||
        !identical(_memoLoopOnlyKey!.$3, colors) ||
        _memoLoopOnlyKey!.$4 != _availabilityStrokeBase;
    if (fresh) {
      _memoLoopOnly = _availabilityPolylines(state, colors, loopOnly: true);
      _memoLoopOnlyKey = (
        state.scoredSegments,
        state.loop,
        colors,
        _availabilityStrokeBase,
      );
    }
    return _memoLoopOnly!;
  }

  /// En deçà de ce zoom, les pastilles deviennent de simples points : à
  /// l'échelle d'un quartier, des centaines d'étiquettes se chevaucheraient.
  static const double _spotBadgeMinZoom = 17.2;

  /// Zoom d'ouverture de la carte « Places ».
  static const double _spotOpeningZoom = 17.6;

  TariffVehicle get _tariffVehicle => _settings.vehicle.tariffVehicle;

  /// Emplacements à montrer sous le filtre courant.
  List<ParkingSpot> _visibleSpots(ParkingMapState state, DateTime now) => [
    for (final spot in state.curbSpots)
      if (curbSpotMatches(
        spot,
        _spotFilter,
        now,
        vehicle: _tariffVehicle,
        hasDisabledPermit: _settings.hasPmrPermit,
      ))
        spot,
  ];

  List<Marker> _spotMarkersMemo(ParkingMapState state) {
    final now = DateTime.now();
    // Le statut d'une place change à heure fixe (7 h, 9 h, 20 h) : un
    // recalcul par quart d'heure suffit.
    final slot = now.millisecondsSinceEpoch ~/ (15 * 60 * 1000);
    final tariff = state.insights?.tariff;
    final key = (
      state.curbSpots,
      _spotFilter,
      _spotsCompact,
      _tariffVehicle,
      _settings.hasPmrPermit,
      tariff,
      slot,
    );
    final previous = _memoSpotMarkersKey;
    final fresh =
        previous == null ||
        !identical(previous.$1, key.$1) ||
        previous.$2 != key.$2 ||
        previous.$3 != key.$3 ||
        previous.$4 != key.$4 ||
        previous.$5 != key.$5 ||
        !identical(previous.$6, key.$6) ||
        previous.$7 != key.$7;
    if (fresh) {
      _memoSpotMarkers = _spotMarkers(state, now);
      _memoSpotMarkersKey = key;
    }
    return _memoSpotMarkers!;
  }

  List<Marker> _spotMarkers(ParkingMapState state, DateTime now) {
    final compact = _spotsCompact;
    return [
      for (final spot in _visibleSpots(state, now))
        _spotMarker(spot, now, compact: compact),
    ];
  }

  Marker _spotMarker(ParkingSpot spot, DateTime now, {required bool compact}) {
    final kind = curbSpotKind(spot);
    final status = curbSpotStatus(
      spot,
      now,
      vehicle: _tariffVehicle,
      hasDisabledPermit: _settings.hasPmrPermit,
      tariff: _controller.state.insights?.tariff,
    );
    final places = spot.capacity;
    return Marker(
      point: spot.anchor,
      width: compact ? 28 : 84,
      height: compact ? 28 : 36,
      child: Center(
        child: Semantics(
          button: true,
          label: [
            if (places != null) '$places place${places > 1 ? 's' : ''}',
            kind.label,
            status.headline,
          ].join(', '),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => unawaited(_openSpot(spot)),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: ExcludeSemantics(
                child: ParkSpotBadge(
                  kind: kind,
                  access: status.access,
                  places: places,
                  compact: compact,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Fiche d'un emplacement touché sur la carte « Places ».
  Future<void> _openSpot(ParkingSpot spot) {
    final street = spot.streetName;
    final label = street == null ? 'Place' : prettyStreetName(street);
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => ParkSpotSheet(
        spot: spot,
        now: DateTime.now(),
        vehicle: _tariffVehicle,
        hasDisabledPermit: _settings.hasPmrPermit,
        tariff: _controller.state.insights?.tariff,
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

  List<Marker> _staticMarkersMemo(
    ParkingMapState state,
    _MapLayerMode mode,
    ParkRadarColors colors,
  ) {
    final key = (
      state.communityEvents,
      state.destination,
      state.parkedPosition,
      state.loop,
      mode,
      colors,
      state.insights,
    );
    final previous = _memoStaticMarkersKey;
    final fresh =
        previous == null ||
        !identical(previous.$1, key.$1) ||
        previous.$2 != key.$2 ||
        previous.$3 != key.$3 ||
        !identical(previous.$4, key.$4) ||
        previous.$5 != key.$5 ||
        !identical(previous.$6, key.$6) ||
        !identical(previous.$7, key.$7);
    if (fresh) {
      _memoStaticMarkers = _markers(state, mode, colors);
      _memoStaticMarkersKey = key;
    }
    return _memoStaticMarkers!;
  }

  /// Position hors guidage : pastille pulsante, sans cap (le cap n'est
  /// montré qu'en conduite, par la flèche du véhicule).
  Marker _userMarker(ParkingMapState state) {
    return Marker(
      point: state.userPosition!,
      width: 56,
      height: 56,
      child: Semantics(
        label: 'Votre position',
        child: const ExcludeSemantics(child: ParkUserMarker()),
      ),
    );
  }

  List<Polyline> _availabilityPolylines(
    ParkingMapState state,
    ParkRadarColors colors, {
    bool loopOnly = false,
  }) {
    final loopIds = {
      for (final segment
          in state.loop?.orderedSegments ?? const <ScoredSegment>[])
        segment.segment.id,
    };
    return [
      for (final scored in state.scoredSegments)
        if (_isDrawnAvailability(state, scored) &&
            (!loopOnly || loopIds.contains(scored.segment.id)))
          _availabilityPolyline(
            scored,
            colors,
            emphasized: loopIds.contains(scored.segment.id),
          ),
    ];
  }

  Polyline _availabilityPolyline(
    ScoredSegment scored,
    ParkRadarColors colors, {
    required bool emphasized,
  }) {
    final level = _availabilityLevel(scored.probabilityFree);
    final stroke = switch (level) {
      _AvailabilityLevel.low => colors.availabilityLow,
      _AvailabilityLevel.medium => colors.availabilityMedium,
      _AvailabilityLevel.high => colors.availabilityHigh,
    };
    // Traits PLEINS à bouts ronds (StrokeCap.round est le défaut) : fini les
    // tirets qui scintillent de près. L'information est portée par LARGEUR +
    // teinte + légende — jamais par la couleur seule (daltonisme) :
    // « Favorable » domine nettement, « Faible » s'efface, comme les rues
    // chaudes/froides de Waze.
    final width = switch (level) {
      _AvailabilityLevel.low => _availabilityStrokeBase * 0.55,
      _AvailabilityLevel.medium => _availabilityStrokeBase * 0.85,
      _AvailabilityLevel.high => _availabilityStrokeBase * 1.25,
    };
    // Fill OPAQUE obligatoire : color.a < 1 force un saveLayer PAR polyline
    // bordée et casse le batching. Le pré-mélange vers routeCasing (opaque)
    // estompe les niveaux faibles dans le fond au lieu de les griser.
    final mutedAlpha = switch (level) {
      _AvailabilityLevel.low => 0.60,
      _AvailabilityLevel.medium => 0.78,
      _AvailabilityLevel.high => 0.92,
    };
    final fill = emphasized
        ? stroke
        : Color.alphaBlend(
            stroke.withValues(alpha: mutedAlpha),
            colors.routeCasing,
          );
    return Polyline(
      points: scored.segment.points,
      strokeWidth: emphasized ? width + 1.5 : width,
      // borderStrokeWidth s'AJOUTE à strokeWidth, réparti moitié par côté.
      borderStrokeWidth: emphasized ? 3.0 : 2.0,
      borderColor: colors.mapCasing,
      color: fill,
    );
  }

  List<Marker> _markers(
    ParkingMapState state,
    _MapLayerMode mode,
    ParkRadarColors colors,
  ) {
    final markers = <Marker>[];
    // Aperçu & conduite : la carte se vide comme Waze en navigation — seuls
    // l'itinéraire triple-trait, la boucle et les pastilles d'étapes restent.
    // Les signaux communauté sont déjà intégrés aux probabilités affichées ;
    // les re-montrer au volant est du bruit non actionnable.
    if (mode != _MapLayerMode.route) {
      for (final event in state.communityEvents.take(24)) {
        final elapsed = DateTime.now().difference(event.createdAt);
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
                  ? 'Signal de place libérée dans cette zone il y a $age'
                  : 'Signal de place prise dans cette zone il y a $age',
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

    // Données de quartier : parkings couverts, bornes, chantiers. Masquées
    // en aperçu et en conduite (carte épurée), touchables hors guidage.
    if (mode != _MapLayerMode.route) {
      if (state.insights case final insights?) {
        _addInsightMarkers(markers, insights, colors);
      }
    }

    if (state.destination case final destination?) {
      markers.add(
        Marker(
          point: destination,
          width: 40,
          height: 52,
          alignment: Alignment.topCenter,
          child: Semantics(
            label: 'Destination',
            child: const ExcludeSemantics(child: ParkDestinationPin()),
          ),
        ),
      );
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
            label: 'Votre voiture est garée ici',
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

    if (mode != _MapLayerMode.legal && state.loop != null) {
      for (final (index, scored) in state.loop!.orderedSegments.indexed) {
        final level = _availabilityLevel(scored.probabilityFree);
        final stroke = switch (level) {
          _AvailabilityLevel.low => colors.availabilityLow,
          _AvailabilityLevel.medium => colors.availabilityMedium,
          _AvailabilityLevel.high => colors.availabilityHigh,
        };
        // Étape 1 = prochaine action : légèrement grossie.
        final size = index == 0 ? 34.0 : 28.0;
        markers.add(
          Marker(
            point: scored.segment.midpoint,
            width: size,
            height: size,
            child: Semantics(
              label:
                  'Étape ${index + 1}, '
                  '${prettyStreetName(scored.segment.name)}',
              child: ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: stroke,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.mapCasing, width: 2.5),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x66000000),
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      '${index + 1}',
                      style: TextStyle(
                        color: const Color(0xFF0D0E0F),
                        fontSize: index == 0 ? 15 : 13,
                        fontWeight: FontWeight.w800,
                        height: 1,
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
    return markers;
  }

  void _addInsightMarkers(
    List<Marker> markers,
    CityInsights insights,
    ParkRadarColors colors,
  ) {
    Marker badge({
      required LatLng point,
      required String label,
      required IconData icon,
      required Color background,
      required Color foreground,
      required InsightSection section,
      double size = 30,
      BoxShape shape = BoxShape.circle,
    }) {
      return Marker(
        point: point,
        // Cible tactile de 44 pt autour d'une pastille plus petite.
        width: 44,
        height: 44,
        child: Semantics(
          button: true,
          label: label,
          child: ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(_openInsightSheet(section)),
              child: Center(
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    color: background,
                    shape: shape,
                    borderRadius: shape == BoxShape.rectangle
                        ? const BorderRadius.all(Radius.circular(8))
                        : null,
                    border: Border.all(color: colors.mapCasing, width: 2),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x40000000),
                        blurRadius: 5,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Icon(icon, size: size * 0.6, color: foreground),
                ),
              ),
            ),
          ),
        ),
      );
    }

    for (final work in insights.roadworks.take(8)) {
      markers.add(
        badge(
          point: work.position,
          label: 'Chantier : ${work.streets}',
          icon: Icons.construction,
          background: work.isRoadClosed
              ? const Color(0xFFDC2626)
              : const Color(0xFFF59E0B),
          foreground: work.isRoadClosed
              ? Colors.white
              : const Color(0xFF1F1300),
          section: InsightSection.roadworks,
          size: 26,
        ),
      );
    }
    for (final station in insights.chargingStations.take(12)) {
      markers.add(
        badge(
          point: station.position,
          label:
              'Borne de recharge, ${station.availablePoints} libre'
              '${station.availablePoints > 1 ? 's' : ''} sur '
              '${station.totalPoints}',
          icon: Icons.bolt,
          background: station.hasAvailablePoint
              ? const Color(0xFF16A34A)
              : const Color(0xFF64748B),
          foreground: Colors.white,
          section: InsightSection.charging,
          size: 24,
        ),
      );
    }
    // Parkings couverts ouverts au public de passage : le prix publié de la
    // première heure (grille moto en deux-roues) se lit sur la carte, sans
    // ouvrir la fiche. Un parking sans prix publié n'affiche que « P ».
    final moto = _tariffVehicle == TariffVehicle.motorbike;
    for (final garage in insights.publicGarages.take(16)) {
      final price = garage.isFree
          ? null
          : garage.priceAt(const Duration(hours: 1), moto: moto);
      final priceLabel = garage.isFree
          ? 'gratuit'
          : price == null
          ? null
          : formatEuros(price);
      markers.add(
        Marker(
          point: garage.position,
          width: 104,
          height: 44,
          child: Semantics(
            button: true,
            label: [
              'Parking couvert ${garage.name}',
              ?garage.operatorLabel,
              if (garage.isFree)
                'gratuit'
              else if (price != null)
                '${formatEuros(price)} la première heure',
            ].join(', '),
            child: ExcludeSemantics(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () =>
                    unawaited(_openInsightSheet(InsightSection.garages)),
                child: Center(
                  child: _GaragePill(
                    priceLabel: priceLabel,
                    casing: colors.mapCasing,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
  }

  /// Ouvre le détail d'une rubrique de données de quartier.
  Future<void> _openInsightSheet(InsightSection section) async {
    final state = _controller.state;
    final insights = state.insights;
    final destination = state.destination;
    if (insights == null || destination == null) return;
    Haptics.selection();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => ParkInsightSheet(
        section: section,
        insights: insights,
        destination: destination,
        nowParis: atParis(DateTime.now()),
        vehicle: _settings.vehicle.tariffVehicle,
        hasDisabledPermit: _settings.hasPmrPermit,
        onNavigateToGarage: (garage) {
          Navigator.pop(sheetContext);
          unawaited(_startDirectGuidance(garage.position, garage.name));
        },
        onDemoToGarage: AppConfig.simulationEnabled
            ? (garage) {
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

  Future<void> _openExternalLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) {
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) _showSnack('Impossible d’ouvrir ce lien.');
  }

  /// Rangée « infos quartier » de la fiche de destination.
  Widget _insightChips(ParkingMapState state) {
    final destination = state.destination;
    if (destination == null) return const SizedBox.shrink();
    return ParkInsightChips(
      insights: state.insights,
      loading: state.insightsStatus == DataLayerStatus.loading,
      destination: destination,
      nowParis: atParis(DateTime.now()),
      vehicle: _settings.vehicle.tariffVehicle,
      hasDisabledPermit: _settings.hasPmrPermit,
      onOpen: (section) => unawaited(_openInsightSheet(section)),
    );
  }

  /// Parking couvert public le plus proche de la position courante, proposé
  /// en fin de boucle quand la voirie n'a rien donné.
  ParkingGarage? _nearestGarage(ParkingMapState state) {
    final origin = _vehiclePose.value?.position ?? state.userPosition;
    if (origin == null) return null;
    return state.insights?.nearestPublicGarage(origin);
  }

  /// Recentre la carte sur la place mémorisée et annonce la distance et la
  /// direction à pied depuis la position courante. Réutilise la « session
  /// garée » déjà persistée par [_reportParked].
  void _findMyCar() {
    final state = _controller.state;
    final parked = state.parkedPosition;
    if (parked == null) return;
    if (_mapReady) _camera.animateTo(center: parked, zoom: 17);
    final user = state.userPosition;
    if (user == null) {
      _showSnack(
        'Voiture garée ici. Activez votre position pour connaître la distance.',
      );
      return;
    }
    final meters = _distance(user, parked);
    _showSnack(
      'Voiture à ${_formatDistance(meters)} ${_bearingLabel(user, parked)} (à pied).',
    );
  }

  /// Direction cardinale approximative de [from] vers [to] (8 secteurs).
  String _bearingLabel(LatLng from, LatLng to) {
    final dLon = (to.longitude - from.longitude) * math.pi / 180;
    final lat1 = from.latitude * math.pi / 180;
    final lat2 = to.latitude * math.pi / 180;
    final y = math.sin(dLon) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    final degrees = (math.atan2(y, x) * 180 / math.pi + 360) % 360;
    const labels = [
      'au nord',
      'au nord-est',
      'à l’est',
      'au sud-est',
      'au sud',
      'au sud-ouest',
      'à l’ouest',
      'au nord-ouest',
    ];
    return labels[(((degrees + 22.5) ~/ 45) % 8).toInt()];
  }

  Widget _buildMapControls(ParkingMapState state, bool sidePanel) {
    if (state.suggestions.isNotEmpty ||
        (!sidePanel && _visibleNotice(state) != null)) {
      return const SizedBox.shrink();
    }
    // Pinch et double-tap zoom sont actifs par défaut dans flutter_map :
    // aucun bouton de zoom nécessaire, comme Waze/Apple Plans.
    final guiding = state.phase == ParkingMapPhase.guiding;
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
        state.phase != ParkingMapPhase.preview &&
        !guiding;
    return Align(
      alignment: sidePanel ? Alignment.centerLeft : const Alignment(1, -0.48),
      child: SafeArea(
        minimum: const EdgeInsets.all(ParkRadarSpacing.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // Conduite façon Waze : zéro FAB tant que la caméra suit ; seul
            // « Recentrer » apparaît après un pan manuel.
            if (!guiding)
              ParkMapFab(
                icon: const Icon(Icons.my_location),
                tooltip: 'Afficher ma position',
                onPressed: () =>
                    unawaited(_requestCurrentLocation(moveCamera: true)),
              ),
            // Conduite : un seul bouton à la fois. Tant que la caméra suit,
            // « Vue d'ensemble » ; dès qu'on a quitté le suivi, « Recentrer ».
            if (guiding && (!_cameraFollowing || _overview))
              ParkMapFab(
                icon: const Icon(Icons.navigation),
                tooltip: 'Recentrer sur ma position',
                active: true,
                opaque: true,
                onPressed: _recenterOnVehicle,
              ),
            if (guiding && _cameraFollowing && !_overview)
              ParkMapFab(
                icon: const Icon(Icons.zoom_out_map),
                tooltip: 'Voir tout l’itinéraire',
                opaque: true,
                onPressed: _showRouteOverview,
              ),
            if (guiding && sidePanel) ...[
              const SizedBox(height: ParkRadarSpacing.sm),
              ParkSpeedometer(
                speedMetersPerSecond: _lastSample?.speedMetersPerSecond ?? 0,
              ),
            ],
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
                      ? 'Voir les places autour de moi'
                      : state.showLegalLayer
                      ? 'Afficher les estimations'
                      : 'Afficher les places une par une',
                  active: state.showLegalLayer,
                  onPressed: spotsAroundMe
                      ? () => unawaited(_showSpotsAroundMe())
                      : _controller.toggleLegalLayer,
                ),
              ),
            ],
            if (state.parkedPosition != null && !guiding) ...[
              const SizedBox(height: ParkRadarSpacing.sm),
              ParkMapFab(
                icon: const Icon(Icons.directions_car),
                tooltip: 'Retrouver ma voiture',
                onPressed: _findMyCar,
              ),
            ],
            if (!guiding) ...[
              const SizedBox(height: ParkRadarSpacing.sm),
              ParkMapFab(
                icon: const Icon(Icons.tune),
                tooltip: 'Réglages',
                onPressed: () => unawaited(_openSettings()),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTopOverlay(ParkingMapState state, _MapLayerMode mode) {
    return ParkMapOverlayShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.phase == ParkingMapPhase.guiding)
            _buildNavBanner(state)
          else
            ParkSearchShell(
              controller: _searchController,
              focusNode: _searchFocusNode,
              onChanged: _controller.search,
              hint: switch (_definingPlace) {
                SavedPlaceKind.home => 'Adresse de votre domicile',
                SavedPlaceKind.work => 'Adresse de votre travail',
                _ => 'Où allez-vous ?',
              },
              onSubmitted: (_) {
                if (state.suggestions.isNotEmpty) {
                  _chooseSuggestion(state.suggestions.first);
                }
              },
              onClear: () {
                unawaited(_stopPositionTracking());
                if (_definingPlace != null) {
                  setState(() => _definingPlace = null);
                }
                _controller.clearDestination();
              },
              isLoading: state.searching,
              suggestions: state.suggestions.isEmpty
                  ? null
                  : _buildSuggestions(state.suggestions),
            ),
          if (_visibleNotice(state) != null) ...[
            const SizedBox(height: ParkRadarSpacing.xs),
            ParkStatusBanner(
              title: _noticeTitle(state),
              message: _visibleNotice(state),
              tone: _noticeTone(state),
              actionLabel:
                  state.destination != null &&
                      (state.phase == ParkingMapPhase.failure ||
                          state.streetStatus == DataLayerStatus.unavailable)
                  ? 'Réessayer'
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
              title: 'Fond de carte partiellement indisponible',
              message: 'Les données ParkRadar restent visibles.',
              tone: ParkStatusTone.warning,
              onDismiss: () => setState(() => _tileUnavailable = false),
            ),
          ],
          if (_legendVisible(state, mode)) ...[
            const SizedBox(height: ParkRadarSpacing.xs),
            Align(alignment: Alignment.center, child: _buildLegend(mode)),
          ],
        ],
      ),
    );
  }

  Widget _buildSuggestions(List<GeocodingResult> suggestions) {
    final scheme = Theme.of(context).colorScheme;
    final colors = context.parkRadarColors;
    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: ParkRadarSpacing.xxs),
      itemCount: suggestions.length,
      separatorBuilder: (_, _) => Divider(
        height: 1,
        indent: 56, // aligné sur le texte, pas sur la pastille
        color: scheme.outlineVariant.withValues(alpha: 0.45),
      ),
      itemBuilder: (context, index) {
        final suggestion = suggestions[index];
        final label = _structuredAddress(suggestion.displayName);
        return ListTile(
          minTileHeight: ParkRadarSizes.minimumTouchTarget,
          horizontalTitleGap: ParkRadarSpacing.sm,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: ParkRadarSpacing.sm,
          ),
          leading: Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.brand.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.place_outlined,
              size: ParkRadarSizes.compactIcon,
              color: colors.brand,
            ),
          ),
          title: Text(
            label.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.1,
              color: scheme.onSurface,
            ),
          ),
          subtitle: label.subtitle.isEmpty
              ? null
              : Text(
                  label.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
          onTap: () => _chooseSuggestion(suggestion),
        );
      },
    );
  }

  ({String title, String subtitle}) _structuredAddress(String displayName) {
    final parts = displayName
        .split(',')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return (title: displayName, subtitle: '');
    if (parts.length >= 2 && int.tryParse(parts.first) != null) {
      return (
        title: '${parts.first} ${parts[1]}',
        subtitle: parts.skip(2).join(', '),
      );
    }
    return (title: parts.first, subtitle: parts.skip(1).join(', '));
  }

  /// Bandeau d'instruction du guidage (flèche, distance, voie).
  Widget _buildNavBanner(ParkingMapState state) {
    final route = state.route;
    final hasSteps = route != null && route.steps.isNotEmpty;
    final index = hasSteps
        ? _guidanceStepIndex.clamp(0, route.steps.length - 1)
        : 0;
    final step = hasSteps ? route.steps[index] : null;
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
    return ParkNavBanner(
      step: step,
      nextStep: nextStep,
      distanceLabel: meters == null ? null : _formatNavDistance(meters),
      zoneLabel: _zoneLabel(state),
      rerouting: _rerouting,
      gpsLost: _gpsLost,
      demo: _simulating,
    );
  }

  /// Distance de manœuvre : arrondie comme on la lit au volant (aux 10 m
  /// près sous 500 m, aux 50 m au-delà), jamais « 347 m ».
  String _formatNavDistance(double meters) {
    if (meters >= 1000) return _formatDistance(meters);
    if (meters >= 500) return '${(meters / 50).round() * 50} m';
    if (meters >= 30) return '${(meters / 10).round() * 10} m';
    return '${math.max(0, (meters / 5).round() * 5)} m';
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
  }

  /// Heure d'arrivée estimée (« 18h42 ») à partir de la durée restante.
  String _formatEta(double remainingSeconds) {
    final eta = DateTime.now().add(Duration(seconds: remainingSeconds.round()));
    final h = eta.hour.toString();
    final m = eta.minute.toString().padLeft(2, '0');
    return '${h}h$m';
  }

  Widget _buildLegend(_MapLayerMode mode) {
    if (mode == _MapLayerMode.legal) return _buildSpotFilterBar();
    final colors = context.parkRadarColors;
    final entries = switch (mode) {
      // La légende reflète la hiérarchie réelle : même couleur ET même
      // rapport de largeur que les traits dessinés (info jamais couleur
      // seule).
      _MapLayerMode.availability || _MapLayerMode.route => [
        _LegendEntry(
          'Faible',
          colors.availabilityLow,
          _LineKind.solid,
          strokeWidth: 2,
        ),
        _LegendEntry(
          'Modéré',
          colors.availabilityMedium,
          _LineKind.solid,
          strokeWidth: 3.5,
        ),
        _LegendEntry(
          'Favorable',
          colors.availabilityHigh,
          _LineKind.solid,
          strokeWidth: 5,
        ),
      ],
      _MapLayerMode.legal => const <_LegendEntry>[],
    };
    return ParkGlass(
      borderRadius: ParkRadarRadii.pill,
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ParkRadarSpacing.md,
          vertical: 6,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.center,
              spacing: ParkRadarSpacing.sm,
              runSpacing: ParkRadarSpacing.xxs,
              children: [
                for (final entry in entries) _LegendItem(entry: entry),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Phrase sous les filtres : ce que la sélection veut dire à cette heure.
  String? _spotCaption(
    CurbSpotFilter filter,
    Map<CurbSpotFilter, int> places,
    DateTime now,
  ) {
    if (filter != CurbSpotFilter.free || _settings.hasPmrPermit) return null;
    final paris = atParis(now);
    final change = ParisStreetParkingRules.nextChange(paris);
    final when = formatRelativeHour(change, paris);
    if (ParisStreetParkingRules.isPaidAt(paris)) {
      return (places[filter] ?? 0) == 0
          ? 'Aucune place gratuite ici à cette heure · les places payantes '
                'le deviennent à $when'
          : 'Les places payantes deviennent gratuites à $when';
    }
    return 'Places payantes gratuites jusqu’à $when';
  }

  /// Nombre de places publiées par filtre, recalculé au plus une fois par
  /// quart d'heure (le statut d'une place ne change qu'à heure fixe).
  Map<CurbSpotFilter, int> _spotCounts(ParkingMapState state, DateTime now) {
    final slot = now.millisecondsSinceEpoch ~/ (15 * 60 * 1000);
    final key = (state.curbSpots, _tariffVehicle, _settings.hasPmrPermit, slot);
    final previous = _memoSpotCountsKey;
    if (previous == null ||
        !identical(previous.$1, key.$1) ||
        previous.$2 != key.$2 ||
        previous.$3 != key.$3 ||
        previous.$4 != key.$4) {
      _memoSpotCounts = {
        for (final filter in CurbSpotFilter.values)
          filter: curbSpotPlaces(
            state.curbSpots.where(
              (spot) => curbSpotMatches(
                spot,
                filter,
                now,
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
    final now = DateTime.now();
    final places = _spotCounts(state, now);
    final filters = curbSpotFiltersFor(_tariffVehicle);
    final selected = filters.contains(_spotFilter)
        ? _spotFilter
        : CurbSpotFilter.all;
    return ParkSpotFilterBar(
      filters: filters,
      selected: selected,
      places: places,
      caption: _spotCaption(selected, places, now),
      onSelected: (filter) {
        Haptics.selection();
        setState(() => _spotFilter = filter);
      },
    );
  }

  Widget _buildResponsivePanel(ParkingMapState state) {
    final guiding = state.phase == ParkingMapPhase.guiding;
    final (panelKey, panel) = switch (state.phase) {
      ParkingMapPhase.guiding => ('guiding', _buildGuidingSheet(state)),
      // Carte « Places » : un résumé court, pour laisser la carte visible.
      _
          when _layerMode(state) == _MapLayerMode.legal &&
              state.curbSpots.isNotEmpty =>
        ('spots', _buildSpotsPanel(state)),
      _ when state.parkedPosition != null && !_destinationOverParked => (
        'parked',
        _buildParkedPanel(state),
      ),
      ParkingMapPhase.idle => ('welcome', _buildWelcomePanel()),
      ParkingMapPhase.failure => ('failure', _buildFailurePanel(state)),
      _ when state.destination != null && state.loop == null => (
        'no-loop',
        _buildNoLoopPanel(state),
      ),
      _ when state.loop != null => ('loop', _buildLoopPanel(state)),
      _ => ('welcome', _buildWelcomePanel()),
    };
    return ParkResponsiveMapPanel(
      sideAlignment: Alignment.centerRight,
      // Au ras de la feuille : le compteur de vitesse (en conduite) et
      // l'attribution, discrète mais toujours accessible.
      aboveSheet: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (guiding) ...[
            ParkSpeedometer(
              speedMetersPerSecond: _lastSample?.speedMetersPerSecond ?? 0,
            ),
            const SizedBox(width: ParkRadarSpacing.xs),
          ],
          Flexible(
            child: _AttributionPill(
              label: _attributionLabel,
              onTap: _openMapAttribution,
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

  /// Résumé de la carte « Places » : combien d'emplacements, ce qu'ils
  /// coûtent à cette heure, et le rappel que c'est un inventaire.
  Widget _buildSpotsPanel(ParkingMapState state) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final paris = atParis(now);
    final places = _spotCounts(state, now);
    final paid = places[CurbSpotFilter.paid] ?? 0;
    final free = places[CurbSpotFilter.free] ?? 0;
    final disabled = places[CurbSpotFilter.disabled] ?? 0;
    final change = formatRelativeHour(
      ParisStreetParkingRules.nextChange(paris),
      paris,
    );
    final hours = _settings.hasPmrPermit
        ? 'Gratuit avec votre carte de stationnement.'
        : ParisStreetParkingRules.isPaidAt(paris)
        ? 'Stationnement payant jusqu’à $change.'
        : 'Stationnement gratuit jusqu’à $change.';
    String count(int value, String one, String many) =>
        '$value ${value > 1 ? many : one}';
    return Column(
      key: const Key('spots-panel'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Places à proximité',
                style: theme.textTheme.titleMedium,
              ),
            ),
            TextButton(
              onPressed: _controller.toggleLegalLayer,
              child: const Text('Estimations'),
            ),
          ],
        ),
        Text(
          [
            count(paid, 'payante', 'payantes'),
            count(free, 'gratuite', 'gratuites'),
            count(disabled, 'PMR', 'PMR'),
          ].join(' · '),
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(hours, style: theme.textTheme.bodyMedium),
        const SizedBox(height: ParkRadarSpacing.xs),
        Text(
          'Emplacements recensés par la Ville de Paris : ils existent, mais '
          'rien ne dit s’ils sont libres. Touchez une pastille pour le '
          'détail.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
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
    return ParkParkedCard(
      parkedAt: state.parkedAt,
      timer: _timer,
      tariff: state.insights?.tariff ?? _timer.tariff,
      vehicle: _settings.vehicle.tariffVehicle,
      hasDisabledPermit: _settings.hasPmrPermit,
      // À côté de la voiture, « à 0 m au nord » n'apprend rien : on se tait.
      distanceLabel:
          parked == null || user == null || _distance(user, parked) < 25
          ? null
          : 'à ${_formatDistance(_distance(user, parked))} '
                '${_bearingLabel(user, parked)}',
      reminderSupported: _reminders.isSupported,
      busy: state.reporting,
      onWalkToCar: () => unawaited(_walkToCar()),
      onSetTimer: () => unawaited(_chooseTimer()),
      onEditNote: () => unawaited(_editParkingNote()),
      onPay: () => unawaited(_openPayment()),
      destinationLabel: walkToDestination
          ? 'Destination à ${_formatDistance(walkMeters)}'
          : null,
      onWalkToDestination: walkToDestination
          ? () => unawaited(_walkTo(destination))
          : null,
      onMarketAlert: (notice) => unawaited(_scheduleMarketAlert(notice)),
      onRelease: () => unawaited(_reportFreed()),
    );
  }

  Widget _buildWelcomePanel() {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final isDark = theme.brightness == Brightness.dark;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.brand.withValues(alpha: isDark ? 0.18 : 0.10),
                borderRadius: ParkRadarRadii.control,
              ),
              child: Icon(Icons.local_parking, color: colors.brand, size: 22),
            ),
            const SizedBox(width: ParkRadarSpacing.sm),
            Expanded(
              child: Text(
                'Trouvez une rue, pas une promesse',
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        // La phrase d'accueil ne sert qu'à la découverte : dès qu'un lieu
        // est enregistré, elle laisse la place aux raccourcis.
        if (_savedPlaces.isEmpty) ...[
          const SizedBox(height: ParkRadarSpacing.xs),
          Padding(
            padding: const EdgeInsets.only(left: 40 + ParkRadarSpacing.sm),
            child: Text(
              'Cherchez une adresse : ParkRadar trace une boucle de rues où '
              'une place est probable.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
        const SizedBox(height: ParkRadarSpacing.sm),
        ParkSavedPlacesPanel(
          places: _savedPlaces,
          onSelect: _goToSavedPlace,
          onDefine: _startDefiningPlace,
          onRemove: (place) => _updateSavedPlaces(_savedPlaces.remove(place)),
          onClearRecents: () => _updateSavedPlaces(_savedPlaces.clearRecents()),
        ),
      ],
    );
  }

  /// Places autour de la position actuelle : elle devient la destination
  /// (arrondie avant tout envoi, comme toute destination), puis la carte
  /// « Places » s'ouvre. Rien n'est gardé dans les lieux récents.
  Future<void> _showSpotsAroundMe() async {
    final position = await _requestCurrentLocation();
    if (position == null || !mounted) return;
    if (!ParisParkingService.isInParis(position)) {
      _showSnack('La carte des places couvre Paris intra-muros.');
      return;
    }
    await _controller.selectDestination(
      GeocodingResult(displayName: 'Autour de moi', location: position),
    );
    if (!mounted) return;
    final state = _controller.state;
    if (state.curbSpots.isEmpty) {
      _showSnack('Aucun emplacement publié autour de vous pour le moment.');
      return;
    }
    if (!state.showLegalLayer) _controller.toggleLegalLayer();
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
    unawaited(_savedPlacesStore.save(places).catchError((Object _) {}));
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
            ? 'Domicile enregistré sur cet appareil.'
            : 'Travail enregistré sur cet appareil.',
      );
      return;
    }
    _rememberRecent(suggestion.displayName, suggestion.location);
    unawaited(_controller.selectDestination(suggestion));
  }

  void _rememberRecent(String displayName, LatLng position) {
    _updateSavedPlaces(
      _savedPlaces.recordRecent(
        SavedPlace.fromAddress(displayName: displayName, position: position),
        at: DateTime.now(),
      ),
    );
  }

  void _goToSavedPlace(SavedPlace place) {
    Haptics.selection();
    _rememberRecent(place.displayName, place.position);
    unawaited(
      _controller.selectDestination(
        GeocodingResult(
          displayName: place.displayName,
          location: place.position,
        ),
      ),
    );
  }

  /// Définir le Domicile ou le Travail : on passe par la recherche, la
  /// prochaine adresse choisie est enregistrée.
  void _startDefiningPlace(SavedPlaceKind kind) {
    Haptics.selection();
    setState(() => _definingPlace = kind);
    _searchController.clear();
    _searchFocusNode.requestFocus();
    _showSnack(
      kind == SavedPlaceKind.home
          ? 'Cherchez l’adresse de votre domicile, puis touchez-la.'
          : 'Cherchez l’adresse de votre travail, puis touchez-la.',
    );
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
    _showSnack(wasFavorite ? 'Retiré des favoris.' : 'Ajouté aux favoris.');
  }

  Widget _buildFailurePanel(ParkingMapState state) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.danger.background,
                borderRadius: ParkRadarRadii.control,
              ),
              child: Icon(
                Icons.cloud_off_outlined,
                color: colors.danger.foreground,
                size: 22,
              ),
            ),
            const SizedBox(width: ParkRadarSpacing.sm),
            Expanded(
              child: Text(
                'Analyse indisponible',
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
        const SizedBox(height: ParkRadarSpacing.xs),
        Text(
          'Les données de stationnement n’ont pas pu être chargées. '
          'Vérifiez la connexion, puis relancez.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: ParkRadarSpacing.md),
        FilledButton.icon(
          onPressed: state.destination == null
              ? null
              : () => unawaited(_controller.retryDestination()),
          icon: const Icon(Icons.refresh),
          label: const Text('Réessayer l’analyse'),
        ),
      ],
    );
  }

  Widget _buildNoLoopPanel(ParkingMapState state) {
    final legalUnavailable = !state.hasVerifiedLegalCoverage;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          legalUnavailable
              ? 'Inventaire des régimes indisponible'
              : 'Aucune boucle recommandable trouvée',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: ParkRadarSpacing.xs),
        Text(
          legalUnavailable
              ? 'Sans l’inventaire officiel Paris Data, aucune rue n’est '
                    'recommandée. Réessayez dans un instant.'
              : 'Pas de signal suffisant autour d’ici. Élargissez la zone '
                    'ou réessayez plus tard.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: ParkRadarSpacing.sm),
        _insightChips(state),
        _legalSummary(state),
        const SizedBox(height: ParkRadarSpacing.md),
        FilledButton.icon(
          onPressed: () => unawaited(_controller.retryDestination()),
          icon: const Icon(Icons.refresh),
          label: const Text('Actualiser les données'),
        ),
      ],
    );
  }

  /// Feuille de conduite : heure d'arrivée, durée et distance restantes,
  /// arrêt et son à portée de pouce, puis l'action reine.
  Widget _buildGuidingSheet(ParkingMapState state) {
    final snapshot = _guidanceSnapshot;
    final route = state.route;
    final remainingSeconds =
        snapshot?.remainingDurationSeconds ?? route?.durationSeconds;
    final remainingMeters =
        snapshot?.remainingRouteMeters ?? route?.distanceMeters;
    final direct = state.isDirectGuidance;
    final loop = state.loop;
    final endOfLoopGarage = _arrived && !direct ? _nearestGarage(state) : null;

    // La fin d'itinéraire prime sur tout : c'est le moment de décider.
    String? caption;
    if (_arrived && !direct) {
      caption = 'Fin de la boucle';
    } else if (_simulating) {
      caption = 'Démo : trajet simulé, rien n’est enregistré';
    } else if (direct) {
      caption = state.directTargetLabel;
    } else if (loop != null && loop.orderedSegments.isNotEmpty) {
      final ranked = [...loop.orderedSegments]
        ..sort((a, b) => b.probabilityFree.compareTo(a.probabilityFree));
      caption = 'Visez ${prettyStreetName(ranked.first.segment.name)}';
    }

    return ParkNavBottomBar(
      etaLabel: remainingSeconds == null ? null : _formatEta(remainingSeconds),
      remainingLabel: remainingSeconds == null || remainingMeters == null
          ? null
          : '${_formatDuration(remainingSeconds)} · '
                '${_formatDistance(remainingMeters)}',
      onStop: _stopGuidance,
      onToggleMute: _toggleVoiceMuted,
      muted: _voiceMuted,
      caption: caption,
      primaryLabel: direct ? 'Je suis garé' : 'Place trouvée',
      primaryIcon: Icons.local_parking,
      primaryBusy: state.reporting,
      onPrimary: _reportParked,
      secondaryLabel: _arrived && !direct ? 'Refaire un tour' : null,
      onSecondary: _arrived && !direct ? _restartLoop : null,
      tertiaryLabel: endOfLoopGarage == null
          ? null
          : 'Parking couvert ${endOfLoopGarage.name}',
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

  /// Relance la boucle de recherche depuis la position courante.
  Future<void> _restartLoop() async {
    final origin =
        _vehiclePose.value?.position ?? _controller.state.userPosition;
    if (origin == null) return;
    final simulating = _simulating;
    final started = await _controller.startGuidance(origin);
    if (!started || !mounted) return;
    _simulating = simulating;
    _enterGuidanceSideEffects();
    _placeVehicleAtStart(origin);
    await _startPositionTracking();
  }

  Widget _buildLoopPanel(ParkingMapState state) {
    final loop = state.loop!;
    final ranked = [...loop.orderedSegments]
      ..sort((a, b) => b.probabilityFree.compareTo(a.probabilityFree));
    final best = ranked.first;
    final route = state.route;
    final routeMinutes = route == null
        ? null
        : (route.durationSeconds / 60).ceil().clamp(1, 999);
    final zoneCount = loop.orderedSegments.length;
    final loopSummary = routeMinutes == null
        ? '$zoneCount zone${zoneCount > 1 ? 's' : ''} à parcourir'
        : 'boucle routée d’environ $routeMinutes min';
    final difficulty = loop.difficulty;
    final preview = state.phase == ParkingMapPhase.preview;
    final canRoute = state.canStartGuidance;
    final busy = state.routing;
    final spinner = SizedBox.square(
      dimension: 18,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: Theme.of(context).colorScheme.onPrimary,
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    difficulty == null
                        ? '${loop.places} places permises'
                        : '${difficulty.label} · '
                              '${difficulty.expectedTimeLabel}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: ParkRadarSpacing.xxs),
                  Text(
                    'Visez ${prettyStreetName(best.segment.name)} · $loopSummary',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            if (state.destination case final destination?)
              IconButton(
                onPressed: () => _toggleFavorite(state),
                tooltip: _savedPlaces.isFavorite(destination)
                    ? 'Retirer des favoris'
                    : 'Ajouter aux favoris',
                icon: Icon(
                  _savedPlaces.isFavorite(destination)
                      ? Icons.star
                      : Icons.star_border,
                ),
              ),
            IconButton(
              onPressed: _pickArrivalHour,
              tooltip: 'Changer l’heure d’arrivée',
              icon: const Icon(Icons.schedule),
            ),
          ],
        ),
        const SizedBox(height: ParkRadarSpacing.sm),
        _insightChips(state),
        if (preview) ...[
          FilledButton.icon(
            onPressed: canRoute && !busy ? _startGuidance : null,
            icon: busy ? spinner : const Icon(Icons.gps_fixed),
            label: const Text('Démarrer avec le GPS'),
          ),
          TextButton(
            onPressed: _controller.stopGuidance,
            child: const Text('Fermer l’aperçu'),
          ),
        ] else ...[
          // « Y aller » lance directement le guidage depuis la position GPS ;
          // l'aperçu reste disponible pour qui veut voir la boucle d'abord.
          FilledButton.icon(
            onPressed: canRoute && !busy ? _startGuidance : null,
            icon: busy ? spinner : const Icon(Icons.navigation),
            label: const Text('Y aller'),
          ),
          const SizedBox(height: ParkRadarSpacing.xs),
          OutlinedButton.icon(
            onPressed: canRoute && !busy ? _previewRoute : null,
            icon: const Icon(Icons.alt_route),
            label: const Text('Prévisualiser la boucle'),
          ),
        ],
        if (AppConfig.simulationEnabled && canRoute)
          TextButton.icon(
            onPressed: busy ? null : _startDemo,
            icon: const Icon(Icons.play_circle_outline),
            label: const Text('Voir une démo du guidage'),
          ),
        if (!state.hasVerifiedLegalCoverage) ...[
          const SizedBox(height: ParkRadarSpacing.xs),
          Text(
            'Guidage désactivé tant que l’inventaire des régimes n’est pas disponible.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: ParkRadarSpacing.xs),
        _reliabilitySection(state, route: route, preview: preview),
      ],
    );
  }

  /// Fiabilité des données, repliée par défaut : l'information honnête
  /// (confiance, fraîcheur, inventaire, heure d'arrivée) reste à un geste,
  /// sans noyer la décision « j'y vais ou pas ». Le niveau de confiance est
  /// rappelé sur la ligne de titre, toujours visible.
  Widget _reliabilitySection(
    ParkingMapState state, {
    required DrivingRoute? route,
    required bool preview,
  }) {
    final theme = Theme.of(context);
    final confidence = switch (state.predictionConfidence) {
      AvailabilityConfidence.veryLow ||
      AvailabilityConfidence.low => 'confiance faible',
      AvailabilityConfidence.medium => 'confiance moyenne',
      AvailabilityConfidence.high => 'confiance élevée',
      null => 'confiance inconnue',
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _showReliability,
          child: InkWell(
            key: const Key('reliability-toggle'),
            borderRadius: ParkRadarRadii.control,
            onTap: () => setState(() => _showReliability = !_showReliability),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: ParkRadarSizes.minimumTouchTarget,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.verified_outlined,
                    size: ParkRadarSizes.compactIcon,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: ParkRadarSpacing.xs),
                  Expanded(
                    child: Text(
                      'Fiabilité des données · $confidence',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Icon(
                    _showReliability ? Icons.expand_less : Icons.expand_more,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: ParkRadarMotion.standard,
          curve: ParkRadarMotion.enter,
          alignment: Alignment.topCenter,
          child: !_showReliability
              ? const SizedBox(width: double.infinity)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: ParkRadarSpacing.xs,
                      runSpacing: ParkRadarSpacing.xs,
                      children: [
                        _predictionConfidenceChip(state),
                        _predictionFreshnessChip(state),
                      ],
                    ),
                    if (_communityNoteworthy(state)) ...[
                      const SizedBox(height: ParkRadarSpacing.xs),
                      Text(
                        _communityFreshnessLabel(state),
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                    const SizedBox(height: ParkRadarSpacing.sm),
                    _legalSummary(state, compact: true),
                    const SizedBox(height: ParkRadarSpacing.xs),
                    Text(
                      '${ParkingMapController.officialFallbackNotice} '
                      'Ce sont des estimations, pas des places garanties : '
                      'la signalisation sur place prévaut.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: ParkRadarSpacing.sm),
                    _arrivalControl(state),
                    if (route != null) ...[
                      const SizedBox(height: ParkRadarSpacing.sm),
                      _routeSummary(route, preview: preview, guiding: false),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _predictionConfidenceChip(ParkingMapState state) {
    final confidence = state.predictionConfidence;
    final level = switch (confidence) {
      AvailabilityConfidence.veryLow ||
      AvailabilityConfidence.low => ParkConfidenceLevel.low,
      AvailabilityConfidence.medium => ParkConfidenceLevel.medium,
      AvailabilityConfidence.high => ParkConfidenceLevel.high,
      null => ParkConfidenceLevel.unknown,
    };
    final estimates = state.availabilityEstimates.values;
    final supervisedCount = estimates.isEmpty
        ? 0
        : estimates
              .map((estimate) => estimate.supervisedObservationCount)
              .reduce((a, b) => a < b ? a : b);
    final calibration = state.predictionVersions?.calibration ?? '';
    final calibrationLabel = calibration.toLowerCase().contains('uncalibrated')
        ? 'non calibré'
        : calibration.isEmpty
        ? 'calibration inconnue'
        : 'calibré';
    return ParkConfidenceChip(
      level: level,
      detail:
          '$calibrationLabel · $supervisedCount observation${supervisedCount > 1 ? 's' : ''} terrain',
    );
  }

  Widget _predictionFreshnessChip(ParkingMapState state) {
    final freshness = state.predictionFreshnessAt(DateTime.now());
    final level = switch (freshness) {
      AvailabilityFreshness.live => ParkFreshnessLevel.live,
      AvailabilityFreshness.recent => ParkFreshnessLevel.fresh,
      AvailabilityFreshness.stale ||
      AvailabilityFreshness.expired => ParkFreshnessLevel.stale,
      null => ParkFreshnessLevel.unavailable,
    };
    final age = state.legalDataAgeAt(DateTime.now());
    final coverage = (state.legalDataTimestampCoverage * 100).round();
    final detail = age == null
        ? state.curbSpots.isEmpty
              ? 'source métier absente'
              : 'date source incomplète · $coverage % horodaté'
        : 'source métier ${_formatDataAge(age)}';
    return ParkFreshnessChip(level: level, detail: detail);
  }

  /// La ligne communauté n'est affichée que quand elle change la lecture :
  /// signal ignoré (mise à jour échouée) ou arrivée future (non appliquée).
  /// Le cas nominal est déjà porté par le chip de fraîcheur.
  bool _communityNoteworthy(ParkingMapState state) =>
      !state.isNow || state.communityStatus == DataLayerStatus.stale;

  String _communityFreshnessLabel(ParkingMapState state) {
    if (!state.isNow) {
      return 'Communauté : non appliquée à une arrivée future.';
    }
    final updatedAt = state.communityUpdatedAt;
    return switch (state.communityStatus) {
      DataLayerStatus.fresh when updatedAt != null =>
        'Communauté : relevée il y a '
            '${_formatAge(DateTime.now().difference(updatedAt))}.',
      DataLayerStatus.loading => 'Communauté : mise à jour en cours.',
      DataLayerStatus.stale =>
        'Communauté : dernière mise à jour échouée, ancien signal ignoré.',
      _ => 'Communauté : aucun signal récent disponible.',
    };
  }

  Widget _legalSummary(ParkingMapState state, {bool compact = false}) {
    final colors = context.parkRadarColors;
    final available = state.hasVerifiedLegalCoverage;
    final stale = available && state.legalStatus == DataLayerStatus.stale;
    final eligible = state.eligibility.values
        .where((item) => item.status == EligibilityStatus.eligible)
        .length;
    final regimes = state.curbSpots.map((spot) => spot.regime.label).toSet();
    final regimeText = regimes.take(5).join(', ');
    final age = state.legalDataAgeAt(DateTime.now());
    final timestampCoverage = (state.legalDataTimestampCoverage * 100).round();
    final tone = !available
        ? colors.danger
        : stale
        ? colors.warning
        : colors.success;
    final statusText = !available
        ? 'Inventaire des régimes indisponible : recommandations bloquées'
        : stale
        ? 'Inventaire Paris chargé mais ancien'
              '${age == null ? ' · date source incomplète ($timestampCoverage % horodaté)' : ' · source ${_formatDataAge(age)}'}'
              ' · $eligible zone${eligible > 1 ? 's' : ''} compatible${eligible > 1 ? 's' : ''}'
              '${regimeText.isEmpty ? '' : '\nRégimes présents : $regimeText'}'
              '\nLa signalisation sur place prévaut.'
        : 'Inventaire Paris chargé · $eligible zone${eligible > 1 ? 's' : ''} '
              'jugée${eligible > 1 ? 's' : ''} compatible${eligible > 1 ? 's' : ''}'
              '${age == null ? '' : ' · source ${_formatDataAge(age)}'}'
              '${compact || regimeText.isEmpty ? '' : '\nRégimes présents : $regimeText'}';
    return Semantics(
      label: !available
          ? 'Inventaire des régimes Paris indisponible'
          : stale
          ? 'Inventaire des régimes Paris chargé mais ancien, $eligible zones compatibles, la signalisation sur place prévaut'
          : 'Inventaire des régimes Paris chargé, $eligible zones jugées compatibles',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tone.background,
          border: Border.all(color: tone.border),
          borderRadius: ParkRadarRadii.control,
        ),
        child: Padding(
          padding: const EdgeInsets.all(ParkRadarSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                !available
                    ? Icons.gpp_bad_outlined
                    : stale
                    ? Icons.history_toggle_off
                    : Icons.verified_outlined,
                color: tone.foreground,
                size: ParkRadarSizes.compactIcon,
              ),
              const SizedBox(width: ParkRadarSpacing.xs),
              Expanded(
                child: Text(
                  statusText,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: tone.foreground),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _arrivalControl(ParkingMapState state) {
    return Row(
      children: [
        const Icon(Icons.schedule, size: ParkRadarSizes.compactIcon),
        const SizedBox(width: ParkRadarSpacing.xs),
        Expanded(
          child: Text(
            state.plannedArrival == null
                ? 'Arrivée : maintenant'
                : 'Arrivée : ${_formatArrival(state.plannedArrival!)}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        TextButton(onPressed: _pickArrivalHour, child: const Text('Modifier')),
        if (state.plannedArrival != null)
          IconButton(
            onPressed: () => _controller.setArrivalHour(null),
            tooltip: 'Revenir à maintenant',
            icon: const Icon(Icons.restart_alt),
          ),
      ],
    );
  }

  Widget _routeSummary(
    DrivingRoute route, {
    required bool preview,
    required bool guiding,
  }) {
    final firstInstruction = route.steps.isEmpty
        ? null
        : route.steps.first.instruction;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          guiding ? Icons.navigation : Icons.route_outlined,
          size: ParkRadarSizes.compactIcon,
          color: context.parkRadarColors.route,
        ),
        const SizedBox(width: ParkRadarSpacing.xs),
        Expanded(
          child: Text(
            '${preview ? 'Aperçu' : 'Itinéraire'} · '
            '${_formatDistance(route.distanceMeters)} · '
            '${_formatDuration(route.durationSeconds)}'
            '${firstInstruction == null ? '' : '\n$firstInstruction'}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }

  _MapLayerMode _layerMode(ParkingMapState state) {
    if (state.phase == ParkingMapPhase.guiding ||
        state.phase == ParkingMapPhase.preview) {
      return _MapLayerMode.route;
    }
    if (state.showLegalLayer) return _MapLayerMode.legal;
    return _MapLayerMode.availability;
  }

  /// Un tronçon de disponibilité n'est dessiné que s'il est recommandable et
  /// porte un signal. Même prédicat pour la couche ET pour la légende.
  static bool _isDrawnAvailability(
    ParkingMapState state,
    ScoredSegment scored,
  ) =>
      state.eligibility[scored.segment.id]?.canRecommend == true &&
      scored.probabilityFree > 0.01;

  /// La légende n'apparaît que quand elle décode réellement l'écran :
  /// - réglementation : dès qu'il existe des tronçons officiels (la couche
  ///   dessinée lit curbSpots, pas scoredSegments) ;
  /// - disponibilité : seulement si au moins un trait est dessiné ;
  /// - aperçu/guidage (mode route) : jamais — choix produit façon Waze,
  ///   pastilles numérotées, triple trait et feuille basse portent déjà
  ///   l'information.
  bool _legendVisible(ParkingMapState state, _MapLayerMode mode) {
    if (_tileUnavailable || state.suggestions.isNotEmpty) return false;
    return switch (mode) {
      _MapLayerMode.legal => state.curbSpots.isNotEmpty,
      _MapLayerMode.availability =>
        _visibleNotice(state) == null &&
            state.scoredSegments.any(
              (scored) => _isDrawnAvailability(state, scored),
            ),
      _MapLayerMode.route => false,
    };
  }

  _AvailabilityLevel _availabilityLevel(double value) {
    if (value < 0.33) return _AvailabilityLevel.low;
    if (value < 0.66) return _AvailabilityLevel.medium;
    return _AvailabilityLevel.high;
  }

  String _noticeTitle(ParkingMapState state) {
    if (state.phase == ParkingMapPhase.failure ||
        state.streetStatus == DataLayerStatus.unavailable) {
      return 'Analyse indisponible';
    }
    if (state.legalStatus == DataLayerStatus.unavailable ||
        state.legalStatus == DataLayerStatus.unsupported) {
      return 'Couverture réglementaire insuffisante';
    }
    return 'Information ParkRadar';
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

  /// Message à afficher en bannière. La note « zones dérivées de
  /// l'inventaire de la Ville » est une précision de méthode, pas une
  /// alerte : elle vit dans la section « Fiabilité des données », pas en
  /// travers de la carte à chaque recherche.
  String? _visibleNotice(ParkingMapState state) {
    final notice = state.notice;
    if (notice == ParkingMapController.officialFallbackNotice) return null;
    return notice;
  }

  String _formatArrival(DateTime arrival) {
    final now = atParis(DateTime.now());
    final parisArrival = atParis(arrival);
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(
      parisArrival.year,
      parisArrival.month,
      parisArrival.day,
    );
    final prefix = day == today
        ? 'aujourd’hui'
        : day == today.add(const Duration(days: 1))
        ? 'demain'
        : '${parisArrival.day.toString().padLeft(2, '0')}/'
              '${parisArrival.month.toString().padLeft(2, '0')}';
    return '$prefix à ${parisArrival.hour.toString().padLeft(2, '0')} h';
  }

  String _formatDataAge(Duration age) {
    final safeAge = age.isNegative ? Duration.zero : age;
    if (safeAge.inDays >= 730) return 'il y a ${safeAge.inDays ~/ 365} ans';
    if (safeAge.inDays >= 365) return 'il y a 1 an';
    if (safeAge.inDays >= 2) return 'il y a ${safeAge.inDays} jours';
    return 'il y a ${_formatAge(safeAge)}';
  }

  String _formatAge(Duration age) {
    final safeAge = age.isNegative ? Duration.zero : age;
    if (safeAge.inSeconds < 60) return '${safeAge.inSeconds} s';
    if (safeAge.inMinutes < 60) return '${safeAge.inMinutes} min';
    return '${safeAge.inHours} h';
  }

  String _formatDistance(num meters) {
    if (meters < 1000) return '${meters.round()} m';
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }

  String _formatDuration(double seconds) {
    final minutes = (seconds / 60).ceil();
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0 ? '$hours h' : '$hours h $rest';
  }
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
      title: const Text('Repère de la place'),
      content: TextField(
        controller: _field,
        autofocus: true,
        maxLength: ParkingTimer.maxNoteLength,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          hintText: 'Étage, numéro, côté de la rue…',
        ),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _field.text),
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

enum _MapLayerMode { availability, legal, route }

/// Repère d'un parking couvert : « P » et, s'il est publié, le prix de la
/// première heure.
class _GaragePill extends StatelessWidget {
  const _GaragePill({required this.priceLabel, required this.casing});

  /// « 5,20 € », « gratuit », ou null si aucun prix n'est publié.
  final String? priceLabel;
  final Color casing;

  @override
  Widget build(BuildContext context) {
    const fill = Color(0xFF1D63ED);
    return Container(
      height: 28,
      padding: EdgeInsets.symmetric(horizontal: priceLabel == null ? 8 : 7),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        border: Border.all(color: casing, width: 2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x40000000),
            blurRadius: 5,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'P',
              style: TextStyle(
                fontSize: 15,
                height: 1,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
            if (priceLabel != null) ...[
              const SizedBox(width: 5),
              Text(
                priceLabel!,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum _AvailabilityLevel { low, medium, high }

enum _LineKind { solid, dashed, dotted }

class _MapLoadingCard extends StatelessWidget {
  const _MapLoadingCard();

  @override
  Widget build(BuildContext context) {
    // Plein écran via Center (enfant non positionné du Stack) mais
    // strictement informatif : IgnorePointer garantit que ni le Center
    // étiré ni la Card ne volent les gestes de la carte pendant le
    // chargement (famille « voile », variante hit-test).
    return IgnorePointer(
      child: Center(
        child: Semantics(
          container: true,
          liveRegion: true,
          label: 'Analyse des rues et de l’inventaire des régimes en cours',
          child: ExcludeSemantics(
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(ParkRadarSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: ParkRadarSpacing.sm),
                    Text(
                      'Analyse des rues et des régimes…',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MapAttribution extends StatelessWidget {
  const _MapAttribution({
    required this.alignment,
    required this.label,
    required this.onTap,
  });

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
            child: _AttributionPill(label: label, onTap: onTap),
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
  const _AttributionPill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      type: MaterialType.transparency,
      child: Semantics(
        button: true,
        label: 'Informations et licences cartographiques',
        child: InkWell(
          onTap: onTap,
          borderRadius: ParkRadarRadii.pill,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: ParkRadarSizes.minimumTouchTarget,
            ),
            // widthFactor OBLIGATOIRE : sans lui la pilule s'étirerait sur
            // toute la largeur disponible (leçon du « voile » corrigé).
            child: Align(
              alignment: Alignment.bottomLeft,
              widthFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface.withValues(alpha: 0.88),
                  borderRadius: ParkRadarRadii.pill,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: ParkRadarSpacing.xs,
                    vertical: 3,
                  ),
                  child: Text(
                    label,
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
  const _LegendEntry(this.label, this.color, this.kind, {this.strokeWidth = 3});

  final String label;
  final Color color;
  final _LineKind kind;

  /// Épaisseur du témoin : reproduit la hiérarchie par largeur des traits
  /// de disponibilité (compensation accessibilité, pas de couleur seule).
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
                  kind: entry.kind,
                  strokeWidth: entry.strokeWidth,
                ),
              ),
            ),
            const SizedBox(width: ParkRadarSpacing.xxs),
            Text(
              entry.label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: context.parkRadarColors.mapControlForeground,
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
    required this.kind,
    this.strokeWidth = 3,
  });

  final Color color;
  final _LineKind kind;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    switch (kind) {
      case _LineKind.solid:
        canvas.drawLine(Offset(2, y), Offset(size.width - 2, y), paint);
      case _LineKind.dashed:
        for (var x = 1.0; x < size.width; x += 8) {
          canvas.drawLine(
            Offset(x, y),
            Offset((x + 4).clamp(0, size.width), y),
            paint,
          );
        }
      case _LineKind.dotted:
        for (var x = 2.0; x < size.width; x += 5) {
          canvas.drawCircle(Offset(x, y), 1.5, paint);
        }
    }
  }

  @override
  bool shouldRepaint(covariant _LineSwatchPainter oldDelegate) {
    return color != oldDelegate.color ||
        kind != oldDelegate.kind ||
        strokeWidth != oldDelegate.strokeWidth;
  }
}
