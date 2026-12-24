import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/driving_times.dart';
import 'package:parking_app/models/osm_area.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/services/cities/los_angeles.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/geocoding_service.dart';
import 'package:parking_app/services/osm_curb_parser.dart';
import 'package:parking_app/services/place_context.dart';

const losAngeles = LatLng(34.0463, -118.2551);

/// Mardi 22 décembre 2026, 15 h UTC : 16 h à Berlin, 7 h à Los Angeles.
final now = DateTime.utc(2026, 12, 22, 15);

GeocodingResult at(String name, LatLng location) =>
    GeocodingResult(displayName: name, location: location);

ParkingMapController controller({
  required Future<List<StreetSegment>> Function(LatLng) streets,
  required Future<List<ParkingSpot>> Function(LatLng) spots,
  Future<CityInsights> Function(LatLng)? insights,
  RouteFetcher? route,
  PathsFetcher? paths,
  RouteThroughFetcher? routeThrough,
  Future<DrivingTimes?> Function(List<LatLng>)? drivingTimes,
  Duration liveRefreshInterval = const Duration(minutes: 2),
  DateTime Function()? clock,
}) => ParkingMapController(
  searchAddresses: (_) async => const [],
  fetchSegments: streets,
  fetchSpots: spots,
  fetchEvents: (_) async => const [],
  fetchRoute: route ?? (_, {course}) async => null,
  fetchPaths: paths,
  fetchRouteThrough: routeThrough,
  fetchDrivingTimes: drivingTimes,
  reportEvent: (_, _) async => true,
  fetchInsights: insights,
  clock: clock ?? () => now,
  searchDebounce: Duration.zero,
  communityPollInterval: Duration.zero,
  liveRefreshInterval: liveRefreshInterval,
);

/// Contrôleur branché sur la vraie réponse enregistrée d'une ville.
ParkingMapController recordedCity(
  OsmArea area, {
  Future<CityInsights> Function(LatLng)? insights,
}) => controller(
  streets: (_) async => OsmCurbParser.streets(area),
  spots: (center) async =>
      OsmCurbParser(timeZoneId: PlaceContext.of(center).timeZoneId).spots(area),
  insights: insights,
);

/// Parcmètres d'un pâté de maisons de Los Angeles, [block] rues au nord.
ParkingSpot meters(int block, {List<bool?> states = const [null, null]}) {
  final latitude = losAngeles.latitude + block * 0.0008;
  final points = [
    LatLng(latitude, losAngeles.longitude - 0.0005),
    LatLng(latitude, losAngeles.longitude + 0.0005),
  ];
  return ParkingSpot(
    origin: StreetRulesOrigin.city,
    source: LosAngeles().source,
    regime: ParkingRegime.payant,
    points: points,
    streetName: 'Block $block',
    capacity: states.length,
    sourceId: 'la:$block',
    timeZoneId: 'America/Los_Angeles',
    rules: const CurbRules(fee: TimedValue(base: 'yes')),
    occupancyAsOf: states.any((state) => state != null) ? now : null,
    block: CurbBlock(id: 'la:$block', points: points),
    spaces: [
      for (final (index, state) in states.indexed)
        CurbSpace(id: '$block-$index', position: points.first, isVacant: state),
    ],
  );
}
