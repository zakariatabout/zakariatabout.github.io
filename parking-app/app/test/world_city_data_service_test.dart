import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/services/live_parking_service.dart';
import 'package:parking_app/services/osm_area_service.dart';
import 'package:parking_app/services/world_city_data_service.dart';

import 'support/live.dart';
import 'support/osm.dart';

const nantes = LatLng(47.21394, -1.55731);

http.Response ok(String body) => http.Response.bytes(
  utf8.encode(body),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

({WorldCityDataService service, List<String> hosts}) fake({
  required FutureOr<http.Response> Function() osm,
  FutureOr<http.Response> Function()? live,
  Duration patience = const Duration(seconds: 6),
}) {
  final hosts = <String>[];
  final client = MockClient((request) async {
    hosts.add(request.url.host);
    return request.url.host == 'osm.test' ? osm() : live!();
  });
  return (
    service: WorldCityDataService(
      osmArea: OsmAreaService(
        client: client,
        postpassUrl: 'https://osm.test/api',
        backupUrl: '',
        overpassUrl: '',
        clock: () => recordedAt,
      ),
      liveParking: LiveParkingService(client: client, clock: () => recordedAt),
      clock: () => recordedAt,
      livePatience: patience,
    ),
    hosts: hosts,
  );
}

http.Response recordedOsm(String city) =>
    ok(utf8.decode(gunzip('test/fixtures/osm/$city.json.gz')));

/// Parking Les Machines tel qu'OpenStreetMap le décrit, à 20 m du point de
/// la ville : hauteur et nature en plus.
Map<String, Object?> get lesMachines => {
  'id': 1,
  'lat': 47.20605,
  'lon': -1.56280,
  'tags': {
    'amenity': 'parking',
    'name': 'Les Machines',
    'parking': 'underground',
    'access': 'yes',
    'maxheight': '1.9',
  },
};

Map<String, Object?> charger(int id, double latitude) => {
  'id': id,
  'lat': latitude,
  'lon': -1.55731,
  'tags': {
    'amenity': 'charging_station',
    'operator': 'Réseau $id',
    'capacity': '4',
  },
};

void main() {
  test('Tokyo : parkings et bornes, aucune source en direct appelée', () async {
    final api = fake(osm: () => recordedOsm('tokyo'));
    final insights = await api.service.fetchInsights(tokyo);

    expect(api.hosts, ['osm.test']);
    expect(insights.garages.length, greaterThan(20));
    expect(insights.garages.every((garage) => garage.live == null), isTrue);
    expect(insights.unavailableSources, isEmpty);
    expect(insights.attributions, isEmpty);
    expect(insights.tariff, isNull);
  });

  test('Nantes : le direct de la ville complète OpenStreetMap', () async {
    final api = fake(
      osm: () => ok(
        jsonEncode(
          postpassPayload([
            lesMachines,
            charger(2, 47.21700),
            charger(3, 47.21400),
          ]),
        ),
      ),
      live: () => ok(recorded('nantes')),
    );
    final insights = await api.service.fetchInsights(nantes);

    final merged = insights.garages.singleWhere(
      (garage) => garage.name == 'Les Machines',
    );
    expect(merged.live!.freeSpaces, 283, reason: 'dit par la ville');
    expect(merged.heightLimitCm, 190, reason: 'dit par OpenStreetMap');
    expect(merged.kind, GarageKind.underground);
    expect(insights.garages, hasLength(25));
    expect(insights.attributions, ['Nantes Métropole (ODbL)']);
    expect(
      insights.chargingStations.map((station) => station.address),
      ['Réseau 3', 'Réseau 2'],
      reason: 'la plus proche d’abord',
    );
  });

  test('le direct en panne se signale et laisse les parkings', () async {
    final insights = await fake(
      osm: () => ok(jsonEncode(postpassPayload([lesMachines]))),
      live: () => http.Response('non', 503),
    ).service.fetchInsights(nantes);
    expect(insights.garages.single.name, 'Les Machines');
    expect(insights.unavailableSources, {CityDataSource.liveOccupancy});
    expect(insights.attributions, isEmpty);
  });

  test('un direct trop lent n’est pas attendu', () async {
    final insights = await fake(
      osm: () => ok(jsonEncode(postpassPayload([lesMachines]))),
      live: () => Completer<http.Response>().future,
      patience: const Duration(milliseconds: 30),
    ).service.fetchInsights(nantes).timeout(const Duration(seconds: 2));
    expect(insights.garages, hasLength(1));
    expect(insights.unavailableSources, {CityDataSource.liveOccupancy});
  });

  test('OpenStreetMap en panne laisse le direct', () async {
    final insights = await fake(
      osm: () => http.Response('non', 503),
      live: () => ok(recorded('nantes')),
    ).service.fetchInsights(nantes);
    expect(insights.garages, hasLength(25));
    expect(insights.unavailableSources, {
      CityDataSource.osmGarages,
      CityDataSource.charging,
    });
  });
}
