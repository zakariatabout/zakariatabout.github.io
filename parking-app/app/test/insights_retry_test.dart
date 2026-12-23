import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/services/geocoding_service.dart';

const _paris = LatLng(48.8566, 2.3522);
const _elsewhere = LatLng(48.8700, 2.3300);
const _casablanca = LatLng(33.5903, -7.5912);

const _garage = ParkingGarage(
  id: 'osm-1',
  name: 'Q-Park Test',
  position: LatLng(48.8570, 2.3530),
  isPublic: true,
  isFree: false,
  isParkAndRide: false,
  notes: [],
  source: GarageSource.openStreetMap,
);

/// Une rue suffit : la recherche elle-même a réussi.
final _street = StreetSegment(
  id: 7,
  name: 'Rue de Test',
  highwayType: 'residential',
  points: const [_paris, LatLng(48.8568, 2.3526)],
);

ParkingMapController _controller(
  Future<CityInsights> Function(LatLng) fetchInsights, {
  Future<List<StreetSegment>> Function(LatLng)? fetchSegments,
  Future<List<ParkingSpot>> Function(LatLng)? fetchSpots,
}) => ParkingMapController(
  searchAddresses: (_) async => const [],
  fetchSegments: fetchSegments ?? (_) async => [_street],
  fetchSpots: fetchSpots ?? (_) async => const [],
  fetchEvents: (_) async => const [],
  fetchRoute: (_, {course}) async => null,
  reportEvent: (_, _) async => true,
  fetchInsights: fetchInsights,
  communityPollInterval: Duration.zero,
  insightsRetryDelay: const Duration(milliseconds: 30),
);

/// Laisse passer de quoi relire, à l'horloge du test.
Future<void> _wait(WidgetTester tester) =>
    tester.pump(const Duration(milliseconds: 120));

void main() {
  testWidgets('parkings privés arrivés en retard : une relecture les fait '
      'apparaître', (tester) async {
    var calls = 0;
    final controller = _controller((_) async {
      calls++;
      return calls == 1
          ? const CityInsights(unavailableSources: {CityDataSource.osmGarages})
          : const CityInsights(garages: [_garage]);
    });
    addTearDown(controller.dispose);

    await controller.selectDestination(
      GeocodingResult(displayName: 'Paris', location: _paris),
    );
    await tester.pump();
    expect(calls, 1);
    expect(controller.state.insights!.garages, isEmpty);

    await _wait(tester);
    expect(calls, 2);
    expect(controller.state.insights!.garages.single.name, 'Q-Park Test');

    // Une seule relecture, même si la source manque encore.
    await _wait(tester);
    expect(calls, 2);
  });

  testWidgets('tout est arrivé du premier coup : aucune relecture', (
    tester,
  ) async {
    var calls = 0;
    final controller = _controller((_) async {
      calls++;
      return const CityInsights(garages: [_garage]);
    });
    addTearDown(controller.dispose);
    await controller.selectDestination(
      GeocodingResult(displayName: 'Paris', location: _paris),
    );
    await _wait(tester);
    expect(calls, 1);
  });

  for (final isBackSoon in [true, false]) {
    testWidgets(
      'source en panne ${isBackSoon ? 'puis revenue : les rues arrivent '
                'aussi, sans rien toucher' : 'pour de bon : une relecture, pas '
                'davantage'}',
      (tester) async {
        var isUp = false;
        var insightCalls = 0;
        var streetCalls = 0;
        Future<List<T>> answer<T>() async =>
            isUp ? <T>[] : throw StateError('panne');
        final controller = _controller(
          (_) async {
            insightCalls++;
            return isUp
                ? const CityInsights(garages: [_garage])
                : const CityInsights(
                    unavailableSources: {CityDataSource.osmGarages},
                  );
          },
          fetchSegments: (_) {
            streetCalls++;
            return answer();
          },
          fetchSpots: (_) => answer(),
        );
        addTearDown(controller.dispose);

        await controller.selectDestination(
          GeocodingResult(displayName: 'Casablanca', location: _casablanca),
        );
        expect(controller.state.phase, ParkingMapPhase.failure);
        expect(streetCalls, 1);
        isUp = isBackSoon;

        await _wait(tester);
        await _wait(tester);
        expect(
          controller.state.phase,
          isBackSoon ? ParkingMapPhase.ready : ParkingMapPhase.failure,
        );
        expect(controller.state.destination, _casablanca);
        expect(
          controller.state.insights!.garages,
          isBackSoon ? hasLength(1) : isEmpty,
        );
        expect(streetCalls, isBackSoon ? 2 : 1);
        expect(insightCalls, isBackSoon ? 3 : 2);
      },
    );
  }

  testWidgets('relecture en échec : ce qui est affiché reste', (tester) async {
    var calls = 0;
    final controller = _controller((_) async {
      calls++;
      if (calls > 1) throw StateError('panne');
      return const CityInsights(
        chargingStations: [],
        unavailableSources: {CityDataSource.osmGarages},
      );
    });
    addTearDown(controller.dispose);
    await controller.selectDestination(
      GeocodingResult(displayName: 'Paris', location: _paris),
    );
    await _wait(tester);
    expect(calls, 2);
    expect(controller.state.insights, isNotNull);
    expect(controller.state.insightsStatus, DataLayerStatus.fresh);
  });

  testWidgets('destination changée ou effacée : la relecture est abandonnée', (
    tester,
  ) async {
    final centers = <LatLng>[];
    final controller = _controller((center) async {
      centers.add(center);
      return const CityInsights(
        unavailableSources: {CityDataSource.osmGarages},
      );
    });
    addTearDown(controller.dispose);
    await controller.selectDestination(
      GeocodingResult(displayName: 'Paris', location: _paris),
    );
    await tester.pump();
    controller.clearDestination();
    await _wait(tester);
    expect(centers, [_paris]);

    await controller.selectDestination(
      GeocodingResult(displayName: 'Ailleurs', location: _elsewhere),
    );
    await _wait(tester);
    // Première lecture puis unique relecture, pour la nouvelle destination.
    expect(centers, [_paris, _elsewhere, _elsewhere]);
  });
}
