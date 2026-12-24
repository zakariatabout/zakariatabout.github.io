// The public dependency names intentionally differ from the private fields.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../l10n/l10n.dart';
import '../models/parking_spot.dart';
import '../models/availability_estimate.dart';
import '../models/city_insights.dart';
import '../models/course.dart';
import '../models/driving_times.dart';
import '../models/route_via.dart';
import '../models/street_segment.dart';
import '../models/street_source.dart';
import '../navigation/deviation_detector.dart';
import '../navigation/road_rules.dart';
import '../navigation/route_options.dart';
import '../services/community_adjuster.dart';
import '../services/community_service.dart';
import '../services/curb_spot_rules.dart';
import '../services/geocoding_service.dart';
import '../services/osm_curb_parser.dart';
import '../services/paris_time.dart';
import '../services/parking_eligibility_service.dart';
import '../services/place_context.dart';
import '../services/probability_engine.dart';
import '../services/route_options_finder.dart';
import '../services/route_options_service.dart';
import '../services/route_progress_tracker.dart';
import '../services/routing_service.dart';
import '../services/tour_router.dart';
import '../services/search_loop_planner.dart';
import '../services/street_exploration.dart';
import '../services/street_names.dart';
import '../services/text_fold.dart';

enum ParkingMapPhase { idle, loading, ready, preview, guiding, failure }

enum DataLayerStatus { idle, loading, fresh, stale, unavailable, unsupported }

/// Ce que valent les règles de rue chargées, pour conseiller une place.
enum StreetRulesTrust {
  /// Aucune règle chargée ou publiée ici.
  none,

  /// Quelques rues renseignées seulement : on les montre, sans conseiller de
  /// tour.
  partial,

  /// Quartier bien renseigné par les contributeurs d'OpenStreetMap.
  contributors,

  /// Inventaire publié par la ville.
  official,
}

typedef AddressSearch = Future<List<GeocodingResult>> Function(String query);

/// Suggestions connues sans réseau, affichées dès la frappe.
typedef InstantSearch = List<GeocodingResult> Function(String query);
typedef SegmentFetcher = Future<List<StreetSegment>> Function(LatLng center);
typedef SpotFetcher = Future<List<ParkingSpot>> Function(LatLng center);
typedef EventFetcher = Future<List<ParkingEvent>> Function(LatLng center);
typedef RouteFetcher =
    Future<DrivingRoute?> Function(List<LatLng> waypoints, {Course? course});

/// Règles de la route le long d'un itinéraire, à partir de tant de mètres de
/// son départ.
typedef RoadRulesFetcher =
    Future<RoadRules?> Function(DrivingRoute route, {double from});

/// Chemins possibles pour une voiture, sans le détail des manœuvres.
typedef PathsFetcher =
    Future<List<RoadPath>> Function(
      LatLng from,
      LatLng to, {
      double? headingDegrees,
      bool avoidsTolls,
    });

/// Itinéraire qui passe d'abord par des endroits choisis.
typedef RouteThroughFetcher =
    Future<DrivingRoute?> Function(
      List<LatLng> waypoints, {
      Course? course,
      List<RouteVia> through,
    });
typedef DrivingTimesFetcher =
    Future<DrivingTimes?> Function(List<LatLng> points);
typedef EventReporter = Future<bool> Function(String type, LatLng position);
typedef InsightsFetcher = Future<CityInsights> Function(LatLng center);

class ParkingMapState {
  const ParkingMapState({
    this.phase = ParkingMapPhase.idle,
    this.query = '',
    this.searching = false,
    this.suggestions = const [],
    this.destination,
    this.destinationLabel,
    this.destinationKind = GeocodingKind.place,
    this.isAroundUser = false,
    this.userPosition,
    this.parkedPosition,
    this.parkedAt,
    this.rawSegments = const [],
    this.scoredSegments = const [],
    this.availabilityEstimates = const {},
    this.eligibility = const {},
    this.loop,
    this.isTourPending = false,
    this.route,
    this.roadRules,
    this.choices,
    this.routeFirstStop = 0,
    this.place,
    this.curbSpots = const [],
    this.coverage = StreetRulesCoverage.none,
    this.legalDataAsOf,
    this.legalDatedSpotCount = 0,
    this.communityEvents = const [],
    this.communityUpdatedAt,
    this.plannedArrival,
    this.streetStatus = DataLayerStatus.idle,
    this.legalStatus = DataLayerStatus.idle,
    this.communityStatus = DataLayerStatus.idle,
    this.notice,
    this.showLegalLayer = false,
    this.reporting = false,
    this.routing = false,
    this.directTarget,
    this.directTargetLabel,
    this.insights,
    this.insightsStatus = DataLayerStatus.idle,
  });

  final ParkingMapPhase phase;
  final String query;
  final bool searching;
  final List<GeocodingResult> suggestions;
  final LatLng? destination;
  final String? destinationLabel;
  final GeocodingKind destinationKind;

  /// Vrai si la destination a été choisie là où l'on était déjà (« Autour de
  /// moi ») : y mener n'aiderait en rien.
  final bool isAroundUser;
  final LatLng? userPosition;
  final LatLng? parkedPosition;
  final DateTime? parkedAt;
  final List<StreetSegment> rawSegments;
  final List<ScoredSegment> scoredSegments;

  /// Estimation complète par identifiant de tronçon. [scoredSegments] reste
  /// exposé pour la compatibilité du rendu existant.
  final Map<int, AvailabilityEstimate> availabilityEstimates;
  final Map<int, SegmentEligibility> eligibility;
  final SearchLoop? loop;

  /// Vrai tant que [loop] ignore les temps de conduite réels : il va changer.
  final bool isTourPending;
  final DrivingRoute? route;

  /// Vitesse permise et tunnels le long de [route], une fois lus.
  final RoadRules? roadRules;

  /// Autres itinéraires que [route] ; `null` tant qu'on n'en a pas cherché.
  final RouteChoices? choices;

  /// Rang, dans [loop], de la première rue que [route] dessert : un recalcul
  /// en cours de tour ne repasse pas par les rues déjà faites.
  final int routeFirstStop;

  /// Ville de la destination : son heure, et la source de ses règles.
  final PlaceContext? place;

  /// Rangées de places de voirie autour de la destination.
  final List<ParkingSpot> curbSpots;

  /// Part des rues du quartier dont le stationnement est renseigné. Mesurée
  /// hors de Paris, où la source n'est pas un inventaire complet.
  final StreetRulesCoverage coverage;
  final DateTime? legalDataAsOf;
  final int legalDatedSpotCount;
  final List<ParkingEvent> communityEvents;
  final DateTime? communityUpdatedAt;
  final DateTime? plannedArrival;
  final DataLayerStatus streetStatus;
  final DataLayerStatus legalStatus;
  final DataLayerStatus communityStatus;
  final String? notice;
  final bool showLegalLayer;
  final bool reporting;
  final bool routing;

  /// Cible d'un guidage direct (parking couvert, adresse…). Non nul
  /// uniquement pendant un guidage « point à point », sans boucle de
  /// recherche.
  final LatLng? directTarget;
  final String? directTargetLabel;

  bool get isDirectGuidance => directTarget != null;

  /// Parking où mène le guidage direct ; null vers une rue ou une adresse.
  ParkingGarage? get targetGarage {
    final target = directTarget;
    return target == null
        ? null
        : insights?.garages
              .where((garage) => garage.position == target)
              .firstOrNull;
  }

  /// Données de quartier autour de la destination (parkings couverts,
  /// bornes, tarifs, chantiers, marchés…). Facultatives : leur absence ne
  /// bloque jamais la recherche de place.
  final CityInsights? insights;
  final DataLayerStatus insightsStatus;

  bool get isNow => plannedArrival == null;

  /// Vrai à Paris, et avant tout choix de destination.
  bool get isParis => place?.isParis ?? true;

  /// Villes qui publient les règles montrées, Paris mis à part.
  List<StreetSource> get sources =>
      {for (final spot in curbSpots) ?spot.source}.toList();

  /// Vrai si des capteurs disent quelles places sont libres.
  bool get hasSensors => curbSpots.any((spot) => spot.occupancyAsOf != null);

  StreetRulesTrust get trust {
    if (curbSpots.isEmpty ||
        (legalStatus != DataLayerStatus.fresh &&
            legalStatus != DataLayerStatus.stale)) {
      return StreetRulesTrust.none;
    }
    if (curbSpots.any(
      (spot) => spot.origin != StreetRulesOrigin.openStreetMap,
    )) {
      return StreetRulesTrust.official;
    }
    return coverage.isUsable
        ? StreetRulesTrust.contributors
        : StreetRulesTrust.partial;
  }

  /// Vrai si les règles viennent d'un inventaire publié par la ville.
  bool get hasVerifiedLegalCoverage => trust == StreetRulesTrust.official;

  /// Vrai si les règles sont assez complètes pour conseiller un tour de rues.
  bool get canSuggestLoop => switch (trust) {
    StreetRulesTrust.official || StreetRulesTrust.contributors => true,
    StreetRulesTrust.none || StreetRulesTrust.partial => false,
  };

  /// Vrai si les rues ont répondu, mais trop peu de leurs règles : on peut
  /// encore proposer d'aller lire les panneaux.
  bool get canExplore =>
      !isParis &&
      !canSuggestLoop &&
      streetStatus == DataLayerStatus.fresh &&
      switch (legalStatus) {
        DataLayerStatus.fresh ||
        DataLayerStatus.stale ||
        DataLayerStatus.unsupported => true,
        _ => false,
      };

  /// Vrai si le tour affiché peut se suivre.
  bool get canFollowLoop => switch (loop) {
    null => false,
    final loop => loop.isExploration ? canExplore : canSuggestLoop,
  };
  bool get hasKnownLegalDataAsOf =>
      legalDataAsOf != null &&
      curbSpots.isNotEmpty &&
      legalDatedSpotCount == curbSpots.length;
  double get legalDataTimestampCoverage =>
      curbSpots.isEmpty ? 0 : legalDatedSpotCount / curbSpots.length;
  DateTime? get predictionGeneratedAt => availabilityEstimates.isEmpty
      ? null
      : availabilityEstimates.values.first.generatedAt;
  DateTime? get predictionDataAsOf =>
      hasKnownLegalDataAsOf ? legalDataAsOf : null;
  PredictionVersions? get predictionVersions => availabilityEstimates.isEmpty
      ? null
      : availabilityEstimates.values.first.versions;
  AvailabilityConfidence? get predictionConfidence {
    AvailabilityConfidence? result;
    for (final estimate in availabilityEstimates.values) {
      if (result == null || estimate.confidence.index < result.index) {
        result = estimate.confidence;
      }
    }
    return result;
  }

  Duration? legalDataAgeAt(DateTime now) {
    final asOf = predictionDataAsOf;
    if (asOf == null) return null;
    final age = now.toUtc().difference(asOf);
    return age.isNegative ? Duration.zero : age;
  }

  AvailabilityFreshness? predictionFreshnessAt(DateTime now) {
    if (!hasKnownLegalDataAsOf || availabilityEstimates.isEmpty) return null;
    AvailabilityFreshness? result;
    for (final estimate in availabilityEstimates.values) {
      final freshness = estimate.freshnessAt(now);
      if (result == null || freshness.index > result.index) result = freshness;
    }
    return result;
  }

  AvailabilityEstimate? estimateForSegment(int segmentId) =>
      availabilityEstimates[segmentId];
  bool get canStartGuidance => canFollowLoop && !routing;

  ParkingMapState copyWith({
    ParkingMapPhase? phase,
    String? query,
    bool? searching,
    List<GeocodingResult>? suggestions,
    Object? destination = _unset,
    Object? destinationLabel = _unset,
    GeocodingKind? destinationKind,
    Object? userPosition = _unset,
    Object? parkedPosition = _unset,
    Object? parkedAt = _unset,
    List<StreetSegment>? rawSegments,
    List<ScoredSegment>? scoredSegments,
    Map<int, AvailabilityEstimate>? availabilityEstimates,
    Map<int, SegmentEligibility>? eligibility,
    Object? loop = _unset,
    bool? isTourPending,
    Object? route = _unset,
    RoadRules? roadRules,
    RouteChoices? choices,
    int? routeFirstStop,
    List<ParkingSpot>? curbSpots,
    StreetRulesCoverage? coverage,
    Object? legalDataAsOf = _unset,
    int? legalDatedSpotCount,
    List<ParkingEvent>? communityEvents,
    Object? communityUpdatedAt = _unset,
    Object? plannedArrival = _unset,
    DataLayerStatus? streetStatus,
    DataLayerStatus? legalStatus,
    DataLayerStatus? communityStatus,
    Object? notice = _unset,
    bool? showLegalLayer,
    bool? reporting,
    bool? routing,
    Object? directTarget = _unset,
    Object? directTargetLabel = _unset,
    Object? insights = _unset,
    DataLayerStatus? insightsStatus,
  }) {
    final keepsRoute = route == _unset || identical(route, this.route);
    return ParkingMapState(
      phase: phase ?? this.phase,
      query: query ?? this.query,
      searching: searching ?? this.searching,
      suggestions: suggestions ?? this.suggestions,
      destination: destination == _unset
          ? this.destination
          : destination as LatLng?,
      destinationLabel: destinationLabel == _unset
          ? this.destinationLabel
          : destinationLabel as String?,
      destinationKind: destinationKind ?? this.destinationKind,
      isAroundUser: isAroundUser,
      userPosition: userPosition == _unset
          ? this.userPosition
          : userPosition as LatLng?,
      parkedPosition: parkedPosition == _unset
          ? this.parkedPosition
          : parkedPosition as LatLng?,
      parkedAt: parkedAt == _unset ? this.parkedAt : parkedAt as DateTime?,
      rawSegments: rawSegments ?? this.rawSegments,
      scoredSegments: scoredSegments ?? this.scoredSegments,
      availabilityEstimates:
          availabilityEstimates ?? this.availabilityEstimates,
      eligibility: eligibility ?? this.eligibility,
      loop: loop == _unset ? this.loop : loop as SearchLoop?,
      route: route == _unset ? this.route : route as DrivingRoute?,
      // Ceux d'un autre itinéraire ne tomberaient plus au bon endroit.
      roadRules: roadRules ?? (keepsRoute ? this.roadRules : null),
      choices: choices ?? (keepsRoute ? this.choices : null),
      routeFirstStop: routeFirstStop ?? this.routeFirstStop,
      place: place,
      curbSpots: curbSpots ?? this.curbSpots,
      coverage: coverage ?? this.coverage,
      legalDataAsOf: legalDataAsOf == _unset
          ? this.legalDataAsOf
          : legalDataAsOf as DateTime?,
      legalDatedSpotCount: legalDatedSpotCount ?? this.legalDatedSpotCount,
      communityEvents: communityEvents ?? this.communityEvents,
      communityUpdatedAt: communityUpdatedAt == _unset
          ? this.communityUpdatedAt
          : communityUpdatedAt as DateTime?,
      plannedArrival: plannedArrival == _unset
          ? this.plannedArrival
          : plannedArrival as DateTime?,
      streetStatus: streetStatus ?? this.streetStatus,
      legalStatus: legalStatus ?? this.legalStatus,
      communityStatus: communityStatus ?? this.communityStatus,
      notice: notice == _unset ? this.notice : notice as String?,
      showLegalLayer: showLegalLayer ?? this.showLegalLayer,
      reporting: reporting ?? this.reporting,
      routing: routing ?? this.routing,
      isTourPending: isTourPending ?? this.isTourPending,
      directTarget: directTarget == _unset
          ? this.directTarget
          : directTarget as LatLng?,
      directTargetLabel: directTargetLabel == _unset
          ? this.directTargetLabel
          : directTargetLabel as String?,
      insights: insights == _unset ? this.insights : insights as CityInsights?,
      insightsStatus: insightsStatus ?? this.insightsStatus,
    );
  }
}

const Object _unset = Object();

class ParkingMapController extends ChangeNotifier {
  static String get officialFallbackNotice => tr(
    'Les zones sont dérivées de l’inventaire de stationnement de la Ville de '
    'Paris.',
  );
  static String get streetsFailedNotice =>
      tr('Impossible de charger les rues. Réessayez.');
  static String get rulesFailedNotice =>
      tr('Inventaire des régimes indisponible\u00A0: guidage désactivé.');

  /// Messages que la fiche de destination dit déjà, avec quoi faire à la
  /// place : inutile de les répéter en travers de la carte.
  static Set<String> get sheetNotices => {
    officialFallbackNotice,
    streetsFailedNotice,
    rulesFailedNotice,
  };

  ParkingMapController({
    required AddressSearch searchAddresses,
    InstantSearch? suggestInstantly,
    required SegmentFetcher fetchSegments,
    required SpotFetcher fetchSpots,
    required EventFetcher fetchEvents,
    required RouteFetcher fetchRoute,
    DrivingTimesFetcher? fetchDrivingTimes,
    RoadRulesFetcher? fetchRoadRules,
    PathsFetcher? fetchPaths,
    RouteThroughFetcher? fetchRouteThrough,
    required EventReporter reportEvent,
    InsightsFetcher? fetchInsights,
    ProbabilityEngine engine = const ProbabilityEngine(),
    SearchLoopPlanner planner = const SearchLoopPlanner(),
    ParkingEligibilityService eligibilityService =
        const ParkingEligibilityService(),
    CommunityAdjuster communityAdjuster = const CommunityAdjuster(),
    ParkingUserProfile profile = const ParkingUserProfile(),
    DateTime Function()? clock,
    this.searchDebounce = const Duration(milliseconds: 220),
    this.communityPollInterval = const Duration(seconds: 20),
    this.streetLoadBudget = const Duration(seconds: 6),
    this.worldLoadBudget = const Duration(seconds: 26),
    this.liveRefreshInterval = const Duration(minutes: 2),
    this.legalDataFreshnessWindow = const Duration(days: 30),
    this.insightsRetryDelay = const Duration(seconds: 15),
  }) : _searchAddresses = searchAddresses,
       _suggestInstantly = suggestInstantly,
       _fetchSegments = fetchSegments,
       _fetchSpots = fetchSpots,
       _fetchEvents = fetchEvents,
       _fetchRoute = fetchRoute,
       _fetchDrivingTimes = fetchDrivingTimes,
       _fetchRoadRules = fetchRoadRules,
       _fetchPaths = fetchPaths,
       _fetchRouteThrough = fetchRouteThrough,
       _reportEvent = reportEvent,
       _fetchInsights = fetchInsights,
       _engine = engine,
       _planner = planner,
       _eligibilityService = eligibilityService,
       _communityAdjuster = communityAdjuster,
       _profile = profile,
       _clock = clock ?? DateTime.now;

  final AddressSearch _searchAddresses;
  final InstantSearch? _suggestInstantly;
  final SegmentFetcher _fetchSegments;
  final SpotFetcher _fetchSpots;
  final EventFetcher _fetchEvents;
  final RouteFetcher _fetchRoute;
  final DrivingTimesFetcher? _fetchDrivingTimes;
  final RoadRulesFetcher? _fetchRoadRules;
  final PathsFetcher? _fetchPaths;
  final RouteThroughFetcher? _fetchRouteThrough;
  final EventReporter _reportEvent;
  final InsightsFetcher? _fetchInsights;
  final ProbabilityEngine _engine;
  final SearchLoopPlanner _planner;
  final ParkingEligibilityService _eligibilityService;
  final CommunityAdjuster _communityAdjuster;
  ParkingUserProfile _profile;
  final DateTime Function() _clock;
  final Duration searchDebounce;
  final Duration communityPollInterval;

  /// Patience pour le réseau de rues à Paris, où il ne sert que de repli.
  final Duration streetLoadBudget;

  /// Patience ailleurs, où les règles viennent de la même réponse.
  final Duration worldLoadBudget;

  /// Rythme de relecture des places libres publiées en direct.
  final Duration liveRefreshInterval;
  final Duration legalDataFreshnessWindow;

  /// Délai avant l'unique relecture des données de quartier, quand les
  /// parkings privés (OpenStreetMap) n'étaient pas arrivés à temps.
  final Duration insightsRetryDelay;

  ParkingMapState _state = const ParkingMapState();
  ParkingMapState get state => _state;

  Timer? _searchTimer;
  Timer? _communityTimer;
  Timer? _insightsRetryTimer;
  Timer? _liveTimer;
  var _liveRefreshes = 0;

  /// Rues autour de la destination hors de Paris, pour mesurer la couverture.
  List<StreetSegment> _streets = const [];
  var _searchGeneration = 0;
  var _destinationGeneration = 0;
  var _routeGeneration = 0;
  var _planGeneration = 0;
  DateTime? _lastRouteAt;
  bool _communityRefreshInFlight = false;
  bool _disposed = false;

  void _emit(ParkingMapState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  void search(String rawQuery) {
    final query = rawQuery.trim();
    _searchTimer?.cancel();
    final generation = ++_searchGeneration;
    // Les grandes villes sont connues sans réseau : elles s'affichent dès la
    // frappe, puis la recherche complète la liste. En attendant, ce qui répond
    // encore reste : la liste ne clignote pas à chaque lettre.
    final cities = query.length < 2
        ? const <GeocodingResult>[]
        : _suggestInstantly?.call(query) ?? const <GeocodingResult>[];
    final words = foldedWords(query);
    final instant = [
      ...cities,
      if (query.length >= 2)
        for (final result in _state.suggestions)
          if (containsAllWords(words, foldedWords(result.displayName)) &&
              cities.every((city) => city.displayName != result.displayName))
            result,
    ];
    if (query.length < 3) {
      _emit(
        _state.copyWith(
          query: rawQuery,
          searching: false,
          suggestions: instant,
        ),
      );
      return;
    }
    _emit(
      _state.copyWith(
        query: rawQuery,
        searching: true,
        suggestions: instant,
        notice: null,
      ),
    );
    _searchTimer = Timer(searchDebounce, () async {
      final result = await _capture(() => _searchAddresses(query));
      if (_disposed || generation != _searchGeneration) return;
      if (result.error != null) {
        _emit(
          _state.copyWith(
            searching: false,
            suggestions: instant,
            notice: tr('Recherche indisponible. Vérifiez votre connexion.'),
          ),
        );
        return;
      }
      _emit(
        _state.copyWith(
          searching: false,
          suggestions: result.value ?? const [],
        ),
      );
    });
  }

  void dismissSuggestions() {
    _searchGeneration++;
    _searchTimer?.cancel();
    final destinationLabel = _state.destinationLabel;
    _emit(
      _state.copyWith(
        query: destinationLabel == null
            ? _state.query
            : _primaryAddressLabel(destinationLabel),
        searching: false,
        suggestions: const [],
      ),
    );
  }

  /// Revient à l'état initial et invalide toutes les réponses réseau en vol.
  void clearDestination() {
    _searchGeneration++;
    _destinationGeneration++;
    _routeGeneration++;
    _insightsRetryTimer?.cancel();
    _stopLiveRefresh();
    _streets = const [];
    _searchTimer?.cancel();
    _communityTimer?.cancel();
    _emit(
      ParkingMapState(
        userPosition: _state.userPosition,
        parkedPosition: _state.parkedPosition,
        parkedAt: _state.parkedAt,
      ),
    );
  }

  /// Relance le chargement de la destination courante après une panne.
  Future<void> retryDestination() async {
    final destination = _state.destination;
    final label = _state.destinationLabel;
    if (destination == null || label == null) return;
    await selectDestination(
      GeocodingResult(
        displayName: label,
        location: destination,
        kind: _state.destinationKind,
      ),
    );
  }

  void dismissNotice() {
    _emit(_state.copyWith(notice: null));
  }

  Future<void> _settled = Future.value();

  /// Fini quand toutes les sources de la destination en cours ont répondu.
  Future<void> get destinationSettled => _settled;

  Future<void> selectDestination(GeocodingResult result) =>
      _settled = _loadDestination(result);

  Future<void> _loadDestination(GeocodingResult result) async {
    final generation = ++_destinationGeneration;
    _routeGeneration++;
    _communityTimer?.cancel();
    _insightsRetryTimer?.cancel();
    _stopLiveRefresh();
    _streets = const [];
    // La même adresse, choisie de nouveau après une panne, redemande tout.
    _drivingTimesPoints = const [];
    final place = PlaceContext.of(result.location);
    final planned = _state.plannedArrival;
    final user = _state.userPosition;
    _emit(
      ParkingMapState(
        phase: ParkingMapPhase.loading,
        query: _primaryAddressLabel(result.displayName),
        destination: result.location,
        destinationLabel: result.displayName,
        destinationKind: result.kind,
        isAroundUser:
            user != null && const Distance()(user, result.location) < 150,
        place: place,
        streetStatus: DataLayerStatus.loading,
        legalStatus: DataLayerStatus.loading,
        communityStatus: DataLayerStatus.loading,
        // « 18 h » reste 18 h, à l'heure de la nouvelle ville.
        plannedArrival: planned == null
            ? null
            : place.nextHour(_clock(), planned.hour),
        userPosition: user,
        parkedPosition: _state.parkedPosition,
        parkedAt: _state.parkedAt,
        insightsStatus: _fetchInsights != null
            ? DataLayerStatus.loading
            : DataLayerStatus.idle,
      ),
    );
    // Données de quartier : chargées en parallèle, jamais attendues. Elles
    // enrichissent la fiche quand elles arrivent ; en panne, la recherche de
    // place fonctionne exactement comme avant.
    unawaited(_loadInsights(result.location, generation));

    final streetsFuture = _capture(
      () => _fetchSegments(
        result.location,
      ).timeout(place.isParis ? streetLoadBudget : worldLoadBudget),
    );
    final spotsFuture = _capture(() => _fetchSpots(result.location));
    final eventsFuture = _capture(() => _fetchEvents(result.location));

    // Chaque couche publie son résultat dès qu'elle arrive. Paris Data peut
    // ainsi rendre la recherche utilisable sans attendre un OpenStreetMap
    // lent, et la communauté optionnelle ne bloque jamais la réglementation.
    await Future.wait<void>([
      streetsFuture.then(
        (value) => _applyStreetLayer(value, generation: generation),
      ),
      spotsFuture.then(
        (value) => _applyLegalLayer(value, generation: generation),
      ),
      eventsFuture.then(
        (value) => _applyCommunityLayer(value, generation: generation),
      ),
    ]);
    if (_disposed || generation != _destinationGeneration) return;

    // Hors de Paris, un lieu sans rue ni règle est une réponse valable : les
    // parkings alentour restent à montrer. Seule une panne est un échec.
    final failed = place.isParis
        ? _state.rawSegments.isEmpty
        : _state.phase == ParkingMapPhase.loading;
    if (failed) {
      _emit(
        _isOnTrip
            ? _state.copyWith(streetStatus: DataLayerStatus.unavailable)
            : _state.copyWith(
                phase: ParkingMapPhase.failure,
                streetStatus: DataLayerStatus.unavailable,
                notice: streetsFailedNotice,
              ),
      );
      return;
    }
    _nameMapPoint();
    _startCommunityPolling(generation);
  }

  /// Rue connue la plus proche de [place] ; `null` si elle est trop loin pour
  /// dire où l'on est.
  String? streetNear(LatLng place) {
    String? nearest;
    var best = 80.0;
    for (final segment in _state.rawSegments) {
      final name = segment.name.trim();
      if (name.isEmpty || name == StreetSegment.unnamed) continue;
      final meters = segment.distanceTo(place);
      if (meters < best) {
        best = meters;
        nearest = name;
      }
    }
    return nearest == null
        ? null
        : prettyStreetName(nearest).replaceAll(',', ' ');
  }

  /// Un point désigné sur la carte prend le nom de la rue la plus proche ;
  /// une voiture reçue dans un lien reste une voiture, dans cette rue.
  void _nameMapPoint() {
    final destination = _state.destination;
    final label = _state.destinationLabel;
    final isCar = _state.destinationKind == GeocodingKind.car;
    if (!isCar && _state.destinationKind != GeocodingKind.mapPoint ||
        destination == null ||
        label == null) {
      return;
    }
    final name = streetNear(destination);
    if (name == null) return;
    final [title, ...area] = label.split(',');
    if (isCar && area.firstOrNull?.trim() == name) return;
    _emit(
      _state.copyWith(
        query: isCar ? null : name,
        destinationLabel: isCar
            ? [title, ' $name', ...area].join(',')
            // Le titre change, le secteur (« Berlin, Allemagne ») reste.
            : [name, ...area].join(','),
      ),
    );
  }

  Future<void> _loadInsights(
    LatLng center,
    int generation, {
    bool isRetry = false,
  }) async {
    final fetch = _fetchInsights;
    if (fetch == null) return;
    final result = await _capture(() => fetch(center));
    if (_disposed || generation != _destinationGeneration) return;
    final insights = result.value;
    if (result.error != null || insights == null) {
      // Une relecture ratée ne retire pas ce qui est déjà affiché.
      if (!isRetry) {
        _emit(_state.copyWith(insightsStatus: DataLayerStatus.unavailable));
      }
      return;
    }
    _emit(
      _state.copyWith(
        insights: insights,
        insightsStatus: DataLayerStatus.fresh,
      ),
    );
    _scheduleLiveRefresh(generation);
    // Les parkings privés d'OpenStreetMap arrivent parfois après le délai
    // de patience du service : leur réponse est alors en cache. Une seule
    // relecture, plus tard, les fait apparaître sans rien changer d'autre.
    if (!isRetry && !insights.isAvailable(CityDataSource.osmGarages)) {
      _insightsRetryTimer?.cancel();
      _insightsRetryTimer = Timer(insightsRetryDelay, () async {
        if (_disposed || generation != _destinationGeneration) return;
        await _loadInsights(center, generation, isRetry: true);
        if (_disposed || generation != _destinationGeneration) return;
        // La source est revenue : les rues qui manquaient aussi, puisqu'elle
        // donne tout en une fois.
        if (_state.phase == ParkingMapPhase.failure &&
            _state.insights!.isAvailable(CityDataSource.osmGarages)) {
          await retryDestination();
        }
      });
    }
  }

  /// Vrai si quelque chose, à l'écran, est mesuré en direct.
  bool get _showsLiveData =>
      (_state.insights?.garages.any((garage) => garage.live != null) ??
          false) ||
      _state.curbSpots.any((spot) => spot.occupancyAsOf != null);

  /// Une heure de relecture au plus : au-delà, plus personne ne regarde.
  static const int _maxLiveRefreshes = 30;

  void _scheduleLiveRefresh(int generation) {
    if (_liveTimer != null ||
        liveRefreshInterval <= Duration.zero ||
        _liveRefreshes >= _maxLiveRefreshes ||
        !_showsLiveData) {
      return;
    }
    _liveTimer = Timer(liveRefreshInterval, () async {
      _liveRefreshes++;
      await refreshLiveData();
      _liveTimer = null;
      if (_disposed || generation != _destinationGeneration) return;
      _scheduleLiveRefresh(generation);
    });
  }

  void _stopLiveRefresh() {
    _liveTimer?.cancel();
    _liveTimer = null;
    _liveRefreshes = 0;
  }

  /// Relit les places libres. Une relecture ratée laisse l'affichage tel
  /// quel : chaque relevé porte sa date, et cesse seul d'être montré comme
  /// actuel.
  Future<void> refreshLiveData() async {
    final destination = _state.destination;
    if (destination == null) return;
    final generation = _destinationGeneration;
    final hasSensors = _state.curbSpots.any(
      (spot) => spot.occupancyAsOf != null,
    );
    final results = await Future.wait([
      _loadInsights(destination, generation, isRetry: true).then((_) => null),
      if (hasSensors) _capture(() => _fetchSpots(destination)),
    ]);
    if (_disposed || generation != _destinationGeneration || !hasSensors) {
      return;
    }
    final spots = results.last?.value;
    if (spots == null || spots.isEmpty) return;
    _emit(_state.copyWith(curbSpots: spots));
    _recompute();
  }

  void _applyStreetLayer(
    _Captured<List<StreetSegment>> result, {
    required int generation,
  }) {
    if (_disposed || generation != _destinationGeneration) return;
    final segments = result.value ?? const <StreetSegment>[];
    if (!_state.isParis) {
      if (result.error != null) {
        _emit(_state.copyWith(streetStatus: DataLayerStatus.unavailable));
        return;
      }
      _streets = segments;
      _emit(
        _state.copyWith(
          phase: _phaseOnceKnown,
          rawSegments: segments,
          streetStatus: DataLayerStatus.fresh,
        ),
      );
      _recompute();
      return;
    }
    if (result.error != null || segments.isEmpty) {
      if (_state.rawSegments.isEmpty) {
        _emit(_state.copyWith(streetStatus: DataLayerStatus.unavailable));
      }
      return;
    }
    // À Paris, les unités dérivées de l'inventaire Paris Data restent les
    // unités de décision conservatrices. Un way OSM parfois très long ne doit
    // jamais transformer un seul emplacement proche en autorisation pour
    // toute une rue.
    if (_state.hasVerifiedLegalCoverage &&
        _state.rawSegments.any((segment) => segment.id.isNegative)) {
      return;
    }
    final fallbackNotice = _state.notice == officialFallbackNotice;
    _emit(
      _state.copyWith(
        phase: _phaseOnceKnown,
        rawSegments: segments,
        streetStatus: DataLayerStatus.fresh,
        notice: fallbackNotice ? null : _state.notice,
      ),
    );
    _recompute();
  }

  bool get _isOnTrip =>
      _state.phase == ParkingMapPhase.guiding ||
      _state.phase == ParkingMapPhase.preview;

  /// Les rues arrivent parfois une fois parti vers un parking : le trajet
  /// continue.
  ParkingMapPhase get _phaseOnceKnown =>
      _isOnTrip ? _state.phase : ParkingMapPhase.ready;

  void _applyLegalLayer(
    _Captured<List<ParkingSpot>> result, {
    required int generation,
  }) {
    if (_disposed || generation != _destinationGeneration) return;
    final spots = result.value ?? const <ParkingSpot>[];
    if (!_state.isParis) {
      if (result.error != null) {
        _emit(_state.copyWith(legalStatus: DataLayerStatus.unavailable));
        return;
      }
      _emit(
        _state.copyWith(
          phase: _phaseOnceKnown,
          curbSpots: spots,
          // La source ne date pas ses règles : jamais présentées comme
          // fraîches. Une liste vide n'est pas une panne, elle dit que
          // personne n'a encore renseigné ces rues.
          legalStatus: spots.isEmpty
              ? DataLayerStatus.unsupported
              : DataLayerStatus.stale,
        ),
      );
      _recompute();
      _scheduleLiveRefresh(generation);
      return;
    }
    if (result.error != null || spots.isEmpty) {
      _emit(
        _state.copyWith(
          legalStatus: DataLayerStatus.unavailable,
          notice: rulesFailedNotice,
        ),
      );
      if (_state.rawSegments.isNotEmpty) _recompute();
      return;
    }

    final segments = _eligibilityService.segmentsFromSpots(spots);
    if (segments.isEmpty) {
      _emit(
        _state.copyWith(
          legalStatus: DataLayerStatus.unavailable,
          notice: rulesFailedNotice,
        ),
      );
      return;
    }
    final now = _clock().toUtc();
    final datedSpots = spots
        .where(
          (spot) =>
              spot.sourceUpdatedAt != null &&
              !spot.sourceUpdatedAt!.toUtc().isAfter(now),
        )
        .toList();
    DateTime? legalDataAsOf;
    if (datedSpots.length == spots.length) {
      legalDataAsOf = datedSpots
          .map((spot) => spot.sourceUpdatedAt!.toUtc())
          .reduce((oldest, date) => date.isBefore(oldest) ? date : oldest);
    }
    final legalDataAge = legalDataAsOf == null
        ? null
        : now.difference(legalDataAsOf);
    final legalDataStatus =
        legalDataAge != null && legalDataAge <= legalDataFreshnessWindow
        ? DataLayerStatus.fresh
        : DataLayerStatus.stale;
    _emit(
      _state.copyWith(
        phase: _phaseOnceKnown,
        rawSegments: segments,
        curbSpots: spots,
        legalDataAsOf: legalDataAsOf,
        legalDatedSpotCount: datedSpots.length,
        streetStatus: DataLayerStatus.fresh,
        legalStatus: legalDataStatus,
        notice: officialFallbackNotice,
      ),
    );
    _recompute();
  }

  void _applyCommunityLayer(
    _Captured<List<ParkingEvent>> result, {
    required int generation,
  }) {
    if (_disposed || generation != _destinationGeneration) return;
    if (result.error != null) {
      // Le premier échec compte : deux autres, et l'interrogation s'arrête.
      _communityFailures = 1;
      _emit(_state.copyWith(communityStatus: DataLayerStatus.unavailable));
      return;
    }
    _communityFailures = 0;
    _emit(
      _state.copyWith(
        communityEvents: result.value ?? const [],
        communityStatus: DataLayerStatus.fresh,
        communityUpdatedAt: _clock(),
      ),
    );
    if (_state.rawSegments.isNotEmpty) _recompute();
  }

  void setArrivalHour(int? hour) {
    DateTime? planned;
    if (hour != null) {
      final place = _state.place;
      planned = place == null
          ? nextParisHour(_clock(), hour)
          : place.nextHour(_clock(), hour);
    }
    _emit(_state.copyWith(plannedArrival: planned, route: null));
    _recompute();
  }

  /// Une session garée plus ancienne n'est plus restaurée.
  static const parkedSessionMaxAge = Duration(days: 7);

  ParkingUserProfile get profile => _profile;

  /// Change le profil (type de véhicule, carte PMR) : les emplacements
  /// compatibles et la boucle sont recalculés.
  void setProfile(ParkingUserProfile profile) {
    if (profile.vehicleKind == _profile.vehicleKind &&
        profile.hasResidentPermit == _profile.hasResidentPermit &&
        profile.hasPmrPermit == _profile.hasPmrPermit) {
      return;
    }
    _profile = profile;
    _recompute();
  }

  void toggleLegalLayer() {
    _emit(_state.copyWith(showLegalLayer: !_state.showLegalLayer));
  }

  /// [course] : cap et allure de la voiture, s'ils sont sûrs.
  /// [isOnFoot] : on semble être descendu de voiture, et un piéton qui
  /// s'éloigne n'a manqué aucun virage.
  void updateUserPosition(
    LatLng position, {
    double? accuracyMeters,
    Course? course,
    bool isOnFoot = false,
  }) {
    _emit(_state.copyWith(userPosition: position));
    if (_state.phase != ParkingMapPhase.guiding) return;
    if (isOnFoot) {
      _forgetDeviation();
    } else {
      _watchRoute(position, accuracyMeters: accuracyMeters, course: course);
    }
  }

  /// Remet le point bleu où il était avant une démonstration.
  void restoreUserPosition(LatLng? position) =>
      _emit(_state.copyWith(userPosition: position));

  /// Restaure une session locale après redémarrage, sans créer de signalement.
  void restoreParkedSession(LatLng position, DateTime parkedAt) {
    final age = _clock().difference(parkedAt);
    if (!position.latitude.isFinite ||
        !position.longitude.isFinite ||
        position.latitude < -90 ||
        position.latitude > 90 ||
        position.longitude < -180 ||
        position.longitude > 180 ||
        age < const Duration(minutes: -5) ||
        age > parkedSessionMaxAge) {
      return;
    }
    _emit(_state.copyWith(parkedPosition: position, parkedAt: parkedAt));
  }

  /// Vrai si noter la voiture à [position] corrige seulement l'endroit où elle
  /// est garée ; faux si l'on s'est garé de nouveau sans l'avoir dit en
  /// repartant.
  bool isSameStay(LatLng position) {
    final parked = _state.parkedPosition;
    final since = _state.parkedAt;
    return parked != null &&
        since != null &&
        const Distance()(parked, position) < 300 &&
        _clock().difference(since) < const Duration(hours: 12);
  }

  /// Mémorise d'abord la session sur l'appareil. Le partage communautaire est
  /// une opération distincte et ne peut donc jamais bloquer la fin du guidage.
  void rememberParkedLocally(LatLng position, {DateTime? parkedAt}) {
    if (!_isValidPosition(position)) return;
    _emit(
      _state.copyWith(
        parkedPosition: position,
        parkedAt: parkedAt ?? _clock(),
        // La fiche de la voiture le dit déjà.
        notice: null,
      ),
    );
  }

  void clearParkedLocally() {
    _emit(_state.copyWith(parkedPosition: null, parkedAt: null, notice: null));
  }

  /// Au-delà de ce nombre d'échecs consécutifs, l'interrogation périodique
  /// de la communauté s'arrête pour la destination courante : inutile de
  /// redemander toutes les 20 s à un service qui ne répond pas.
  static const communityFailureLimit = 3;
  int _communityFailures = 0;

  Future<void> refreshCommunity() async {
    if (_communityRefreshInFlight) return;
    final destination = _state.destination;
    final generation = _destinationGeneration;
    if (destination == null) return;
    _communityRefreshInFlight = true;
    try {
      final result = await _capture(() => _fetchEvents(destination));
      if (_disposed || generation != _destinationGeneration) return;
      if (result.error != null) {
        _communityFailures++;
        if (_communityFailures >= communityFailureLimit) {
          _communityTimer?.cancel();
        }
        _emit(
          _state.copyWith(
            communityEvents: const [],
            communityStatus: DataLayerStatus.stale,
            communityUpdatedAt: null,
          ),
        );
        _recompute();
        return;
      }
      _communityFailures = 0;
      _emit(
        _state.copyWith(
          communityEvents: result.value ?? const [],
          communityStatus: DataLayerStatus.fresh,
          communityUpdatedAt: _clock(),
        ),
      );
      _recompute();
    } finally {
      _communityRefreshInFlight = false;
    }
  }

  Future<bool> report(String type, LatLng position) async {
    if (type != 'parked' && type != 'freed') return false;
    if (type == 'freed' && _state.parkedPosition == null) {
      _emit(
        _state.copyWith(
          notice: tr('Aucun stationnement ParkRadar actif à libérer.'),
        ),
      );
      return false;
    }
    final success = await shareCommunityEvent(type, position);
    if (!success) return false;
    _emit(
      _state.copyWith(
        parkedPosition: type == 'parked' ? position : null,
        parkedAt: type == 'parked' ? _clock() : null,
      ),
    );
    return true;
  }

  /// Partage un événement sans créer ni supprimer la session locale. Cette
  /// séparation permet un mode « sur cet appareil » et une UX résiliente aux
  /// pannes Supabase.
  Future<bool> shareCommunityEvent(String type, LatLng position) async {
    if ((type != 'parked' && type != 'freed') || !_isValidPosition(position)) {
      return false;
    }
    _emit(_state.copyWith(reporting: true));
    final result = await _capture(() => _reportEvent(type, position));
    final success = result.error == null && result.value == true;
    _emit(_state.copyWith(reporting: false));
    if (success) unawaited(refreshCommunity());
    return success;
  }

  bool _isValidPosition(LatLng position) =>
      position.latitude.isFinite &&
      position.longitude.isFinite &&
      position.latitude >= -90 &&
      position.latitude <= 90 &&
      position.longitude >= -180 &&
      position.longitude <= 180;

  Future<bool> previewRoute({LatLng? origin}) {
    return _loadRoute(
      origin: origin ?? _state.destination,
      targetPhase: ParkingMapPhase.preview,
    );
  }

  /// [course] : cap et allure de la voiture si elle roule déjà.
  Future<bool> startGuidance(LatLng origin, {Course? course}) {
    searchedStops = 0;
    return _loadRoute(
      origin: origin,
      course: course,
      targetPhase: ParkingMapPhase.guiding,
    );
  }

  /// Guidage direct vers [target] (parking couvert, adresse précise…), sans
  /// boucle de recherche. Indépendant de l'inventaire des régimes : on ne
  /// recommande ici aucune place en voirie, on conduit à un point choisi par
  /// l'utilisateur.
  Future<bool> startDirectGuidance(
    LatLng origin,
    LatLng target, {
    required String label,
    Course? course,
  }) async {
    if (!_isValidPosition(origin) || !_isValidPosition(target)) return false;
    final generation = ++_routeGeneration;
    _emit(_state.copyWith(routing: true, notice: null));
    final result = await _capture(
      () => _fetchRoute([origin, target], course: course),
    );
    if (_disposed || generation != _routeGeneration) return false;
    if (result.error != null || result.value == null) {
      _emit(
        _state.copyWith(
          routing: false,
          notice: tr('Itinéraire indisponible. Réessayez.'),
        ),
      );
      return false;
    }
    _startWatching(from: origin);
    _emit(
      _state.copyWith(
        phase: ParkingMapPhase.guiding,
        route: result.value,
        routing: false,
        directTarget: target,
        directTargetLabel: label,
      ),
    );
    unawaited(_readRoadAhead());
    return true;
  }

  void stopGuidance() {
    _routeGeneration++;
    _startOver();
    _emit(
      _state.copyWith(
        phase: _state.destination == null
            ? ParkingMapPhase.idle
            : ParkingMapPhase.ready,
        route: null,
        routing: false,
        directTarget: null,
        directTargetLabel: null,
      ),
    );
  }

  /// Nombre de rues du tour où le conducteur a déjà cherché : un recalcul ne
  /// l'y renvoie pas.
  int searchedStops = 0;

  Future<bool> _loadRoute({
    required LatLng? origin,
    required ParkingMapPhase targetPhase,
    Course? course,
    int retries = 2,
  }) async {
    final loop = _state.loop;
    final destination = _state.destination;
    if (origin == null || destination == null || loop == null) return false;
    if (!_state.canFollowLoop) {
      _emit(
        _state.copyWith(
          notice: tr(
            'Guidage bloqué\u00A0: l’inventaire des régimes n’est pas disponible.',
          ),
        ),
      );
      return false;
    }
    final generation = ++_routeGeneration;
    _emit(_state.copyWith(routing: true, notice: null));
    final planGeneration = _planGeneration;
    final result = await _capture(
      () => _fetchTour(loop, origin, destination, course: course),
    );
    if (_disposed || generation != _routeGeneration) return false;
    if (planGeneration != _planGeneration) {
      // Les rues conseillées ont changé pendant le calcul : on le refait vers
      // les nouvelles, sans rien demander au conducteur.
      if (retries > 0 && _state.canFollowLoop) {
        return _loadRoute(
          origin: origin,
          targetPhase: targetPhase,
          course: course,
          retries: retries - 1,
        );
      }
      _emit(
        _state.copyWith(
          routing: false,
          notice: tr('Les rues conseillées viennent de changer. Réessayez.'),
        ),
      );
      return false;
    }
    if (result.error != null || result.value == null) {
      _emit(
        _state.copyWith(
          routing: false,
          notice: tr('Itinéraire indisponible. Réessayez.'),
        ),
      );
      return false;
    }
    _startWatching(from: origin);
    _emit(
      _state.copyWith(
        phase: targetPhase,
        route: result.value,
        routeFirstStop: 0,
        routing: false,
        directTarget: null,
        directTargetLabel: null,
      ),
    );
    unawaited(_readRoadAhead());
    return true;
  }

  Future<DrivingRoute?> _fetchTour(
    SearchLoop loop,
    LatLng origin,
    LatLng destination, {
    Course? course,
    int firstStop = 0,
  }) => routeThroughTour(
    (waypoints) => _fetchRoute(waypoints, course: course),
    origin: origin,
    streets: [
      for (final stop in loop.orderedSegments.skip(firstStop)) stop.segment,
    ],
    destination: destination,
  );

  // ── Recalcul ────────────────────────────────────────────────────────────

  /// Attentes entre deux recalculs, en secondes. Courtes d'abord : on tourne
  /// souvent deux fois de suite. Puis de plus en plus longues, tant que le
  /// conducteur reste loin de toute route (parking, cour) : répéter la demande
  /// n'y changerait rien.
  static const _rerouteDelays = [4, 4, 4, 8, 16, 32, 64, 120];
  int _reroutes = 0;

  /// Mesures de suite sur l'itinéraire avant de se croire tiré d'affaire.
  static const _settledSamples = 8;
  int _samplesOnRoute = 0;

  /// Dit si l'on suit l'itinéraire, à l'endroit où l'on en est : un tour
  /// repasse près de lui-même, et y rouler à contresens n'est pas le suivre.
  final RouteProgressTracker _followed = RouteProgressTracker();
  final DeviationDetector _deviations = DeviationDetector();

  /// Vrai dès que la voiture semble avoir quitté l'itinéraire : l'écran la
  /// montre alors où elle est, plus sur le tracé.
  bool get isLeavingRoute => _deviation != Deviation.none;

  /// Vrai quand elle l'a quitté pour de bon, et qu'aucun autre n'est encore là.
  bool get isOffRoute => _deviation == Deviation.confirmed;
  Deviation _deviation = Deviation.none;

  /// Itinéraire de rechange, demandé au premier doute : le temps d'en être
  /// sûr, il est là.
  _Detour? _detour;

  /// Dernière mesure, où elle tombe sur l'itinéraire suivi, et à quel point il
  /// s'en écarte.
  ({LatLng position, Course? course, double along, double gap})? _lastFix;

  /// D'où l'on a demandé l'itinéraire suivi.
  LatLng? _askedFrom;

  /// Vrai si la voiture attend là d'où part l'itinéraire : une cour, un
  /// parking, le milieu d'une place. Elle n'a rien quitté, elle doit encore le
  /// rejoindre ; un autre commencerait dans la même rue.
  bool _isWaiting(LatLng? from, LatLng position, double accuracyMeters) =>
      from != null &&
      const Distance()(from, position) <= math.max(20, accuracyMeters);

  void _startWatching({LatLng? from}) {
    _lastRouteAt = _clock();
    _reroutes = 0;
    _startOver(from: from);
  }

  void _startOver({LatLng? from}) {
    _askedFrom = from;
    _detour = null;
    _lastFix = null;
    _samplesOnRoute = 0;
    _deviation = Deviation.none;
    _deviations.reset();
    _endChoicesSearch();
  }

  void _forgetDeviation() {
    _detour = null;
    _deviation = Deviation.none;
    _deviations.reset();
  }

  void _watchRoute(LatLng position, {double? accuracyMeters, Course? course}) {
    final route = _state.route;
    if (route == null || route.points.length < 2) return;
    final progress = _followed.update(
      route,
      position,
      headingDegrees: course?.headingDegrees,
    );
    _lastFix = (
      position: position,
      course: course,
      along: progress.alongRouteMeters,
      gap: progress.distanceToRouteMeters + progress.againstRouteMeters,
    );
    _dropPassedChoices();
    if (_state.routing || _lastRouteAt == null) return;
    unawaited(_readRoadAhead(progress.alongRouteMeters));
    if (course == null &&
        _isWaiting(_askedFrom, position, accuracyMeters ?? 0)) {
      _forgetDeviation();
      return;
    }
    _deviation = _deviations.read(
      progress,
      accuracyMeters: accuracyMeters,
      course: course,
    );
    switch (_deviation) {
      case Deviation.none:
        _detour = null;
        if (++_samplesOnRoute >= _settledSamples) _reroutes = 0;
      case Deviation.suspected:
        _samplesOnRoute = 0;
        _prepareDetour(position, course);
      case Deviation.confirmed:
        _samplesOnRoute = 0;
        if (_detour case final detour? when detour.isDone && !_helps(detour)) {
          _detour = null;
        }
        _prepareDetour(position, course);
        if (_detour case final detour?) unawaited(_take(detour));
    }
  }

  /// Vrai si [detour] passe par ici, ou au moins plus près que l'itinéraire
  /// quitté : le temps qu'il arrive, on a pu tourner encore. À l'arrêt là où on
  /// l'a demandé, rien ne vaut mieux.
  bool _helps(_Detour detour) {
    final route = detour.route;
    final fix = _lastFix;
    if (route == null || fix == null) return false;
    if (fix.course == null && _isWaiting(detour.from, fix.position, 0)) {
      return true;
    }
    final start = RouteProgressTracker().update(
      route,
      fix.position,
      headingDegrees: fix.course?.headingDegrees,
    );
    return start.isOnRoute ||
        start.distanceToRouteMeters + start.againstRouteMeters < fix.gap;
  }

  void _prepareDetour(LatLng position, Course? course) {
    if (_detour != null) return;
    final now = _clock();
    final delay =
        _rerouteDelays[math.min(_reroutes, _rerouteDelays.length - 1)];
    if (now.difference(_lastRouteAt!) < Duration(seconds: delay)) return;
    _lastRouteAt = now;
    _reroutes++;
    final target = _state.directTarget;
    final loop = _state.loop;
    final destination = _state.destination;
    if (target != null) {
      _detour = _Detour(
        _capture(() => _fetchRoute([position, target], course: course)),
        from: position,
      );
    } else if (loop != null && destination != null) {
      final firstStop = _nextStop(loop, position);
      _detour = _Detour(
        _capture(
          () => _fetchTour(
            loop,
            position,
            destination,
            course: course,
            firstStop: firstStop,
          ),
        ),
        from: position,
        firstStop: firstStop,
      );
    }
  }

  /// À cette distance d'une rue du tour, en mètres, on y est presque.
  static const _besideStop = 150.0;

  /// Rue du tour par où reprendre : celle qui venait ou, si l'on est déjà au
  /// bord de la suivante, celle-ci. On n'en saute jamais plus d'une à la fois,
  /// et aucune tant qu'on roule encore vers le quartier.
  int _nextStop(SearchLoop loop, LatLng position) {
    final stops = loop.orderedSegments;
    final next = searchedStops.clamp(0, stops.length);
    if (next + 1 >= stops.length) return next;
    double gapTo(int index) => stops[index].segment.distanceTo(position);
    final gap = gapTo(next + 1);
    return gap < _besideStop && gap < gapTo(next) ? next + 1 : next;
  }

  /// Passe sur [detour] dès qu'il est là.
  Future<void> _take(_Detour detour) async {
    if (!detour.isDone) {
      final generation = ++_routeGeneration;
      _emit(_state.copyWith(routing: true, notice: null));
      await detour.done;
      if (_disposed || generation != _routeGeneration) return;
      if (!_helps(detour)) {
        // On garde l'ancien, et on redemandera de là où l'on sera.
        _detour = null;
        _emit(_state.copyWith(routing: false));
        return;
      }
    }
    _startOver(from: detour.from);
    _emit(
      _state.copyWith(
        route: detour.route,
        routeFirstStop: detour.firstStop,
        routing: false,
        notice: null,
      ),
    );
    unawaited(_readRoadAhead());
  }

  // ── Autres itinéraires ──────────────────────────────────────────────────

  StreamSubscription<RouteOption>? _choicesSearch;

  /// Plus près du but, il n'y a pas deux façons d'y aller.
  static const _leastReach = 1000.0;

  /// Abscisse où l'on a cherché : plus loin, il peut y en avoir d'autres.
  double _choicesAskedAt = 0;

  /// Cherche d'autres itinéraires vers le même but, montrés dès qu'ils sont
  /// trouvés. Ne redemande pas ceux qu'on a déjà.
  void searchChoices() {
    final fetchPaths = _fetchPaths;
    final fetchThrough = _fetchRouteThrough;
    final route = _state.route;
    if (fetchPaths == null ||
        fetchThrough == null ||
        route == null ||
        _state.phase != ParkingMapPhase.guiding ||
        _state.routing ||
        isLeavingRoute) {
      return;
    }
    final fix = _lastFix;
    final along = fix?.along ?? 0;
    if (_state.choices case final known?
        when !known.isComplete ||
            known.options.isNotEmpty ||
            !known.hasFailed && along - _choicesAskedAt < _leastReach) {
      return;
    }
    final position = fix?.position ?? route.points.first;
    final course = fix?.course;
    final loop = _state.directTarget == null ? _state.loop : null;
    final destination = _state.directTarget ?? _state.destination;
    if (destination == null) return;
    final firstStop = loop == null ? 0 : _nextStop(loop, position);
    final streets = [
      if (loop != null)
        for (final stop in loop.orderedSegments.skip(firstStop)) stop.segment,
    ];
    final towards = streets.firstOrNull?.midpoint ?? destination;
    _choicesAskedAt = along;
    if (const Distance()(position, towards) < _leastReach) {
      _emit(_state.copyWith(choices: const RouteChoices(isComplete: true)));
      return;
    }
    _emit(_state.copyWith(choices: RouteChoices(firstStop: firstStop)));
    bool isWanted() =>
        !_disposed && _state.choices != null && identical(_state.route, route);
    void update(RouteChoices Function(RouteChoices choices) change) {
      if (isWanted()) _emit(_state.copyWith(choices: change(_state.choices!)));
    }

    _choicesSearch =
        findRouteOptions(
          current: (_followed..follow(route)).remainderFrom(along) ?? route,
          startsAt: along,
          towards: towards,
          fetchPaths: ({avoidsTolls = false}) async => !isWanted()
              ? const []
              : fetchPaths(
                  position,
                  towards,
                  headingDegrees: course?.headingDegrees,
                  avoidsTolls: avoidsTolls,
                ),
          fetchRoute: (through) async => !isWanted()
              ? null
              : routeThroughTour(
                  (waypoints) =>
                      fetchThrough(waypoints, course: course, through: through),
                  origin: position,
                  streets: streets,
                  destination: destination,
                ),
        ).listen(
          (option) => update((choices) => choices.plus(option)),
          // Un service qui se tait n'empêche pas de rouler.
          onError: (Object _) => update((choices) => choices.failed),
          onDone: () => update((choices) => choices.complete),
        );
  }

  /// Une recherche qu'on abandonne peut encore échouer : on n'en veut rien
  /// savoir.
  void _endChoicesSearch() {
    _choicesSearch?.cancel().ignore();
    _choicesSearch = null;
  }

  /// Un itinéraire dont on a passé l'embranchement ne se prend plus.
  void _dropPassedChoices() {
    final choices = _state.choices;
    final fix = _lastFix;
    if (choices == null || fix == null) return;
    // Le temps de le voir, de le toucher et de mettre son clignotant.
    final notice = 7 * (fix.course?.speedMetersPerSecond ?? 0);
    final left = choices.beyond(fix.along + notice);
    if (!identical(left, choices)) _emit(_state.copyWith(choices: left));
  }

  /// Passe sur [option], de là où l'on en est.
  void choose(RouteOption option) {
    final choices = _state.choices;
    if (choices == null || !choices.options.contains(option)) return;
    final done = math.max(0.0, (_lastFix?.along ?? 0) - option.startsAt);
    final tracker = RouteProgressTracker()..follow(option.route);
    _routeGeneration++;
    _startWatching();
    _emit(
      _state.copyWith(
        route: tracker.remainderFrom(done),
        routeFirstStop: choices.firstStop,
        routing: false,
        notice: null,
      ),
    );
    unawaited(_readRoadAhead());
  }

  // ── Règles de la route ──────────────────────────────────────────────────

  /// Longueur de route qu'on veut toujours connaître devant soi : trois
  /// minutes d'autoroute.
  static const _roadMargin = 6000.0;

  /// Attente avant de redemander à un service qui n'a pas répondu.
  static const _roadRetry = Duration(seconds: 30);

  DrivingRoute? _roadAsked;
  DateTime? _roadRetryAt;

  /// Lit la vitesse permise et les tunnels devant la voiture, à [along] mètres
  /// du départ. Le guidage ne les attend pas.
  Future<void> _readRoadAhead([double along = 0]) async {
    final fetch = _fetchRoadRules;
    final route = _state.route;
    if (fetch == null ||
        route == null ||
        _state.phase != ParkingMapPhase.guiding) {
      return;
    }
    final known = _state.roadRules?.knownUntil ?? 0;
    if (known >= math.min(along + _roadMargin, route.distanceMeters * 0.99)) {
      return;
    }
    if (identical(_roadAsked, route) &&
        (_roadRetryAt == null || _clock().isBefore(_roadRetryAt!))) {
      return;
    }
    _roadAsked = route;
    _roadRetryAt = null;
    final rules = (await _capture(() => fetch(route, from: known))).value;
    if (_disposed || !identical(_state.route, route)) return;
    _roadRetryAt = _clock().add(rules == null ? _roadRetry : Duration.zero);
    if (rules == null) return;
    _emit(
      _state.copyWith(roadRules: _state.roadRules?.followedBy(rules) ?? rules),
    );
  }

  /// Vrai tant qu'un itinéraire est affiché ou suivi : le tour en cours ne
  /// change pas sous les roues du conducteur.
  bool get _keepsActivePlan =>
      _state.route != null &&
      (_state.phase == ParkingMapPhase.preview ||
          _state.phase == ParkingMapPhase.guiding);

  /// Hors de Paris : couverture mesurée sur place, et tour construit sur les
  /// seules règles ; là où elles manquent, tour des rues à explorer. Aucune
  /// estimation de disponibilité, faute de modèle pour ces villes.
  void _recomputeFromRules(PlaceContext place, LatLng destination) {
    final spots = _state.curbSpots;
    final coverage = StreetRulesCoverage.of(_streets, spots);
    _emit(_state.copyWith(coverage: coverage));
    if (_keepsActivePlan) return;
    _planGeneration++;
    _emit(
      _state.copyWith(
        loop: _state.canSuggestLoop || _state.canExplore
            ? _planner.planByPlaces(
                _state.canExplore
                    ? _explorationCandidates(place, spots, destination)
                    : _loopCandidates(place, spots),
                destination,
                times: _drivingTimes,
                current: _settledLoop,
                isExploration: _state.canExplore,
              )
            : null,
      ),
    );
    _shortenLoop();
  }

  /// Le peu de rues où l'on sait pouvoir se garer, et celles dont personne n'a
  /// publié la règle.
  List<LoopCandidate> _explorationCandidates(
    PlaceContext place,
    List<ParkingSpot> spots,
    LatLng destination,
  ) {
    final known = _loopCandidates(place, spots);
    return [
      ...known,
      ...streetsToExplore(
        _streets,
        destination: destination,
        settled: {
          for (final candidate in known)
            ?_wayId(candidate.segment.parkingSourceKey),
          // Décrite des deux côtés, et rien n'y convient à l'arrivée.
          for (final street in _streets)
            if (street.describedSides == 2) street.id,
        },
      ),
    ];
  }

  /// Rue d'OpenStreetMap dont vient la portion [key] (« way/123:0 »).
  static int? _wayId(String? key) => key == null
      ? null
      : int.tryParse(key.split(':').first.replaceFirst('way/', ''));

  /// Temps de conduite entre les rues en lice, et celles qu'on a demandées.
  DrivingTimes? _drivingTimes;
  List<LatLng> _drivingTimesPoints = const [];

  /// Dernier tour montré, calculé sur des temps de conduite réels.
  SearchLoop? _settledLoop;

  /// Au-delà, le tour s'affiche sans les temps de conduite.
  static const _drivingTimesPatience = Duration(seconds: 3);

  /// Demande les temps de conduite entre les rues en lice, puis refait le
  /// tour avec eux. À vol d'oiseau, deux rues voisines paraissent proches
  /// quand un sens unique en éloigne une de plusieurs minutes.
  void _shortenLoop() {
    final fetch = _fetchDrivingTimes;
    final destination = _state.destination;
    final loop = _state.loop;
    if (fetch == null || destination == null || loop == null) return;
    if (loop.tourDuration != null) _settledLoop = loop;
    if (loop.tourDuration != null || loop.contenders.isEmpty) return;
    final points = [destination, ...loop.contenders];
    // Déjà demandés, ou refusés : on n'insiste pas.
    if (listEquals(points, _drivingTimesPoints)) return;
    _drivingTimesPoints = points;
    _emit(_state.copyWith(isTourPending: true));
    unawaited(
      _capture(() => fetch(points).timeout(_drivingTimesPatience)).then((
        result,
      ) {
        if (_disposed || !identical(points, _drivingTimesPoints)) return;
        _emit(_state.copyWith(isTourPending: false));
        if (result.value == null) return;
        _drivingTimes = result.value;
        if (!_keepsActivePlan) _recompute();
      }),
    );
  }

  /// Portions de rue où l'on peut se garer à l'arrivée, les deux trottoirs
  /// réunis.
  List<LoopCandidate> _loopCandidates(
    PlaceContext place,
    List<ParkingSpot> spots,
  ) {
    // Un inventaire officiel se suffit : les étiquettes de contributeurs ne le
    // complètent que là où le quartier est assez renseigné.
    final isOfficial = _state.trust == StreetRulesTrust.official;
    final now = _clock();
    final arrival = _state.plannedArrival ?? place.localTime(now);
    final groups = <String, List<ParkingSpot>>{};
    for (final (index, spot) in spots.indexed) {
      if (isOfficial &&
          spot.origin == StreetRulesOrigin.openStreetMap &&
          !_state.coverage.isUsable) {
        continue;
      }
      if (!_eligibilityService
          .assessRules(spot, _profile, arrival)
          .canRecommend) {
        continue;
      }
      groups.putIfAbsent(spot.stretchKey ?? '$index', () => []).add(spot);
    }
    LoopCandidate candidate(int index, String key, List<ParkingSpot> group) {
      // Un capteur ne dit rien d'une arrivée plus tard dans la journée.
      final live = [
        if (_state.isNow)
          for (final spot in group) ?curbOccupancy(spot, now),
      ];
      final vacant = live.fold(0, (sum, row) => sum + row.vacant);
      final monitored = live.fold(0, (sum, row) => sum + row.monitored);
      return LoopCandidate(
        segment: StreetSegment(
          id: -1 - index,
          name: group.first.streetName ?? StreetSegment.unnamed,
          highwayType: 'residential',
          points: group.first.block?.points ?? group.first.points,
          isOneWay: group.first.block?.isOneWay ?? false,
          parkingSourceKey: key,
        ),
        places: group.fold(0, (sum, spot) => sum + (spot.capacity ?? 1)),
        vacantPlaces: vacant,
        occupiedPlaces: monitored - vacant,
      );
    }

    return [
      for (final (index, MapEntry(:key, value: group))
          in groups.entries.indexed)
        candidate(index, key, group),
    ];
  }

  void _recompute() {
    final destination = _state.destination;
    if (destination == null) return;
    final place = _state.place;
    if (place != null && !place.isParis) {
      _recomputeFromRules(place, destination);
      return;
    }
    if (_state.rawSegments.isEmpty) return;
    final arrival = _state.plannedArrival ?? atParis(_clock());
    final generatedAt = _clock().toUtc();
    final sourceDataAsOf = _state.predictionDataAsOf;
    final dataVersion = sourceDataAsOf == null
        ? '${ProbabilityEngine.defaultDataVersion}-source-date-unknown'
        : '${ProbabilityEngine.defaultDataVersion}-source-dated';
    final estimates = <int, AvailabilityEstimate>{};
    var scores = <ScoredSegment>[];
    for (final segment in _state.rawSegments) {
      final estimate = _engine.estimateAvailability(
        segment,
        arrival,
        generatedAt: generatedAt,
        dataAsOf: sourceDataAsOf,
        dataVersion: dataVersion,
      );
      estimates[segment.id] = estimate;
      scores.add(
        ScoredSegment(
          segment: segment,
          capacity: _engine.estimateCapacity(segment),
          occupancy: _engine.estimateOccupancy(segment, arrival),
          probabilityFree: estimate.probability,
        ),
      );
    }
    var assessments = const <int, SegmentEligibility>{};

    if (_state.hasVerifiedLegalCoverage) {
      assessments = _eligibilityService.assessAll(
        _state.rawSegments,
        _state.curbSpots,
        _profile,
      );
      scores = _eligibilityService.applyToScores(scores, assessments);
    } else {
      scores = [
        for (final score in scores)
          ScoredSegment(
            segment: score.segment,
            capacity: 0,
            occupancy: score.occupancy,
            probabilityFree: 0,
          ),
      ];
    }

    if (_state.isNow &&
        _state.communityStatus == DataLayerStatus.fresh &&
        _state.communityEvents.isNotEmpty) {
      scores = _communityAdjuster.adjust(
        scores,
        _state.communityEvents,
        _clock(),
      );
    }

    final adjustedEstimates = <int, AvailabilityEstimate>{
      for (final score in scores)
        score.segment.id: estimates[score.segment.id]!.withProbability(
          score.probabilityFree,
          interval: score.capacity == 0
              ? ProbabilityInterval(lower: 0, upper: 0)
              : null,
        ),
    };
    final recomputedLoop = scores.any((score) => score.probabilityFree > 0.01)
        ? _planner.plan(
            scores,
            destination,
            times: _drivingTimes,
            current: _settledLoop,
          )
        : null;
    final keepActivePlan = _keepsActivePlan;
    final loop = keepActivePlan ? _state.loop : recomputedLoop;
    if (!keepActivePlan) _planGeneration++;
    _emit(
      _state.copyWith(
        scoredSegments: scores,
        availabilityEstimates: adjustedEstimates,
        eligibility: assessments,
        loop: loop,
        phase: _state.phase == ParkingMapPhase.loading
            ? ParkingMapPhase.ready
            : _state.phase,
      ),
    );
    if (!keepActivePlan) _shortenLoop();
  }

  void _startCommunityPolling(int generation) {
    _communityTimer?.cancel();
    if (communityPollInterval <= Duration.zero) return;
    _communityTimer = Timer.periodic(communityPollInterval, (_) {
      if (generation == _destinationGeneration) unawaited(refreshCommunity());
    });
  }

  String _primaryAddressLabel(String displayName) {
    final parts = displayName
        .split(',')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.length >= 2 && int.tryParse(parts.first) != null) {
      return '${parts.first} ${parts[1]}';
    }
    return parts.isEmpty ? displayName : parts.first;
  }

  Future<_Captured<T>> _capture<T>(Future<T> Function() operation) async {
    try {
      return _Captured(value: await operation());
    } catch (error) {
      return _Captured(error: error);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _searchTimer?.cancel();
    _communityTimer?.cancel();
    _insightsRetryTimer?.cancel();
    _liveTimer?.cancel();
    _endChoicesSearch();
    super.dispose();
  }
}

/// Itinéraire demandé avant d'en avoir besoin.
class _Detour {
  _Detour(
    Future<_Captured<DrivingRoute?>> request, {
    required this.from,
    this.firstStop = 0,
  }) {
    done = request.then((result) {
      route = result.value;
      isDone = true;
    });
  }

  late final Future<void> done;
  bool isDone = false;
  DrivingRoute? route;

  /// D'où on l'a demandé.
  final LatLng from;

  /// Rang de la première rue du tour où il passe.
  final int firstStop;
}

class _Captured<T> {
  const _Captured({this.value, this.error});

  final T? value;
  final Object? error;
}
