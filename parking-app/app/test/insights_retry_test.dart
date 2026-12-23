import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/services/geocoding_service.dart';

const _paris = LatLng(48.8566, 2.3522);
const _elsewhere = LatLng(48.8700, 2.3300);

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

ParkingMapController _controller(
  Future<CityInsights> Function(LatLng) fetchInsights,
) => ParkingMapController(
  searchAddresses: (_) async => const [],
  fetchSegments: (_) async => const [],
  fetchSpots: (_) async => const [],
  fetchEvents: (_) async => const [],
  fetchRoute: (_, {course}) async => null,
  reportEvent: (_, _) async => true,
  fetchInsights: fetchInsights,
  communityPollInterval: Duration.zero,
  insightsRetryDelay: const Duration(milliseconds: 30),
);

Future<void> _wait() => Future<void>.delayed(const Duration(milliseconds: 120));

void main() {
  test('parkings privés arrivés en retard : une relecture les fait '
      'apparaître', () async {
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
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
    expect(controller.state.insights!.garages, isEmpty);

    await _wait();
    expect(calls, 2);
    expect(controller.state.insights!.garages.single.name, 'Q-Park Test');

    // Une seule relecture, même si la source manque encore.
    await _wait();
    expect(calls, 2);
  });

  test('tout est arrivé du premier coup : aucune relecture', () async {
    var calls = 0;
    final controller = _controller((_) async {
      calls++;
      return const CityInsights(garages: [_garage]);
    });
    addTearDown(controller.dispose);
    await controller.selectDestination(
      GeocodingResult(displayName: 'Paris', location: _paris),
    );
    await _wait();
    expect(calls, 1);
  });

  test('relecture en échec : ce qui est affiché reste', () async {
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
    await _wait();
    expect(calls, 2);
    expect(controller.state.insights, isNotNull);
    expect(controller.state.insightsStatus, DataLayerStatus.fresh);
  });

  test(
    'destination changée ou effacée : la relecture est abandonnée',
    () async {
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
      await Future<void>.delayed(Duration.zero);
      controller.clearDestination();
      await _wait();
      expect(centers, [_paris]);

      await controller.selectDestination(
        GeocodingResult(displayName: 'Ailleurs', location: _elsewhere),
      );
      await _wait();
      // Première lecture puis unique relecture, pour la nouvelle destination.
      expect(centers, [_paris, _elsewhere, _elsewhere]);
    },
  );
}
