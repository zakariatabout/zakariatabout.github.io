import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/config.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/cities/geo_box.dart';
import 'package:parking_app/services/cities/los_angeles.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/network_client.dart';

import '../support/cities.dart';
import '../support/live.dart';

const downtown = LatLng(34.0463, -118.2551);

enum Source { meters, sensors, latest }

Source sourceOf(http.Request request) =>
    request.url.path.endsWith('s49e-q6j2.json')
    ? Source.meters
    : request.url.queryParameters.containsKey(r'$select')
    ? Source.latest
    : Source.sensors;

String recordedFor(Source source) => recorded(switch (source) {
  Source.meters => 'los_angeles_meters',
  Source.sensors => 'los_angeles_sensors',
  Source.latest => 'los_angeles_latest',
});

({
  Future<List<ParkingSpot>> Function(LatLng center) fetchSpots,
  List<http.Request> requests,
})
fake({
  FutureOr<http.Response> Function(Source source)? respond,
  DateTime Function()? clock,
}) {
  final time = clock ?? () => recordedAt;
  return cityAlone(LosAngeles(clock: time), (request) {
    final source = sourceOf(request);
    return respond == null ? json(recordedFor(source)) : respond(source);
  }, clock: time);
}

String meter(
  String id,
  String block, {
  String latitude = '34.0463',
  String longitude = '-118.2551',
  String rateType = 'FLAT',
  String rate = r'$2.00',
  String limit = '2HR',
}) => jsonEncode({
  'spaceid': id,
  'blockface': block,
  'ratetype': rateType,
  'raterange': rate,
  'timelimit': limit,
  'latlng': {'latitude': latitude, 'longitude': longitude},
});

void main() {
  test('la requête ne porte que la zone', () async {
    final api = fake();
    await api.fetchSpots(const LatLng(34.0463123, -118.2551987));
    final request = api.requests.first;
    expect(request.headers['User-Agent'], kUserAgent);
    expect(request.url.queryParameters, {
      r'$where': 'within_box(latlng,34.04960,-118.25934,34.04240,-118.25066)',
      r'$limit': '3000',
    });
  });

  test('279 parcmètres deviennent des rangées, sans en perdre un', () async {
    final spots = await fake().fetchSpots(downtown);

    expect(spots.fold(0, (sum, spot) => sum + spot.capacity!), 279);
    expect(spots.length, lessThan(80));
    for (final spot in spots) {
      expect(spot.origin, StreetRulesOrigin.city);
      expect(spot.source!.publisher, 'LADOT');
      expect(spot.spaces, hasLength(spot.capacity!));
      expect(spot.capacitySource, ParkingCapacitySource.actual);
      expect(spot.timeZoneId, 'America/Los_Angeles');
      expect(spot.rules!.at(null).permission, CurbPermission.paid);
    }
    final hill = spots.firstWhere(
      (spot) => spot.streetName == 'Hill St' && spot.houseNumber == '700',
    );
    expect(hill.rules!.charge, r'$4.00 - $7.00 /h');
    expect(hill.rules!.at(null).maxStay, '2\u00A0h');
  });

  test(
    'l’état d’une place vient de son capteur, sinon il est inconnu',
    () async {
      final spots = await fake().fetchSpots(downtown);
      final spaces = {
        for (final spot in spots)
          for (final space in spot.spaces) space.id: space,
      };
      final sensors = (jsonDecode(recorded('los_angeles_sensors')) as List)
          .cast<Map<String, dynamic>>();

      var vacant = 0;
      var ignored = 0;
      for (final sensor in sensors) {
        final changedAt = DateTime.parse('${sensor['eventtime']}Z');
        final space = spaces[sensor['spaceid']]!;
        if (recordedAt.difference(changedAt) > const Duration(hours: 36)) {
          ignored++;
          expect(space.isVacant, isNull, reason: 'capteur figé ${space.id}');
        } else {
          expect(space.isVacant, sensor['occupancystate'] == 'VACANT');
          expect(space.changedAt, changedAt);
          if (space.isVacant!) vacant++;
        }
      }
      expect(vacant, greaterThan(0));
      expect(ignored, greaterThan(0));
      expect(
        spots.fold(0, (sum, spot) => sum + spot.monitoredSpaces),
        sensors.length - ignored,
      );
      expect(spots.fold(0, (sum, spot) => sum + spot.vacantSpaces), vacant);
      expect(spots.first.occupancyAsOf, DateTime.utc(2026, 12, 22, 14, 58, 38));
    },
  );

  test(
    'un service muet depuis 15\u00A0min ne dit plus rien des places',
    () async {
      final spots = await fake(
        clock: () => recordedAt.add(const Duration(minutes: 16)),
      ).fetchSpots(downtown);
      expect(spots, isNotEmpty);
      expect(spots.every((spot) => spot.monitoredSpaces == 0), isTrue);
      expect(spots.every((spot) => spot.occupancyAsOf == null), isTrue);
    },
  );

  test('des capteurs en panne laissent les tarifs', () async {
    final spots = await fake(
      respond: (source) => source == Source.meters
          ? json(recordedFor(source))
          : http.Response('non', 503),
    ).fetchSpots(downtown);
    expect(spots, isNotEmpty);
    expect(spots.every((spot) => spot.monitoredSpaces == 0), isTrue);
  });

  test('un inventaire en panne se signale', () async {
    final network = NetworkClient(
      client: MockClient((_) async => http.Response('non', 503)),
      retryBaseDelay: Duration.zero,
    );
    addTearDown(network.close);
    await expectLater(
      LosAngeles().curbsIn(GeoBox.around(downtown, 400), CityReader(network)),
      throwsA(isA<NetworkException>()),
    );
  });

  test('l’inventaire est gardé un jour, les capteurs 45 secondes', () async {
    var now = recordedAt;
    final api = fake(clock: () => now);
    await api.fetchSpots(downtown);
    expect(api.requests.map(sourceOf), hasLength(3));
    await api.fetchSpots(downtown);
    expect(api.requests, hasLength(3));
    now = now.add(const Duration(seconds: 46));
    await api.fetchSpots(downtown);
    expect(api.requests.skip(3).map(sourceOf).toSet(), {
      Source.sensors,
      Source.latest,
    });
  });

  test('un identifiant suspect n’entre pas dans une requête', () async {
    final api = fake(
      respond: (source) => json(switch (source) {
        Source.meters =>
          "[${meter('AB12', '700 HILL ST')},"
              "${meter("X') OR 1=1 --", '700 HILL ST')}]",
        _ => '[]',
      }),
    );
    final spots = await api.fetchSpots(downtown);
    expect(spots.single.capacity, 1);
    final sensors = api.requests.singleWhere(
      (request) => sourceOf(request) == Source.sensors,
    );
    expect(sensors.url.queryParameters[r'$where'], "spaceid in('AB12')");
  });

  test('les deux trottoirs partagent un bloc, pas les tarifs', () async {
    final api = fake(
      respond: (source) => json(switch (source) {
        Source.meters =>
          '[${meter('A1', '700 HILL ST')},'
              '${meter('A2', '701 HILL ST')},'
              '${meter('A3', '701 HILL ST', limit: '15MIN')},'
              '${meter('A4', '800 HILL ST')},'
              '${meter('A5', '701 HILL ST', rateType: 'SEASONAL', rate: r'$1/hr-$5/max')}]',
        _ => '[]',
      }),
    );
    final spots = await api.fetchSpots(downtown);
    expect(spots, hasLength(5));
    expect(spots.map((spot) => spot.block!.id).toSet(), {
      'la:7:HILL ST',
      'la:8:HILL ST',
    });
    expect(spots.map((spot) => spot.rules!.charge).toSet(), {
      r'$2.00 /h',
      r'$1/hr-$5/max',
    });
  });
}
