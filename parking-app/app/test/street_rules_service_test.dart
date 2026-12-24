import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/cities/city_rules_service.dart';
import 'package:parking_app/services/local_plane.dart';
import 'package:parking_app/services/network_client.dart';
import 'package:parking_app/services/osm_area_service.dart';
import 'package:parking_app/services/paris_parking_service.dart';
import 'package:parking_app/services/street_rules_service.dart';

import 'support/live.dart';
import 'support/osm.dart';

const downtown = LatLng(34.0463, -118.2551);
const paris = LatLng(48.8566, 2.3522);

http.Response ok(String body) => http.Response.bytes(
  utf8.encode(body),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response recordedOsm(String city) =>
    ok(utf8.decode(gunzip('test/fixtures/osm/$city.json.gz')));

typedef Hosts = Map<String, http.Response Function(http.Request request)>;

({StreetRulesService service, List<String> hosts}) fake(Hosts answers) {
  final hosts = <String>[];
  final client = MockClient((request) async {
    hosts.add(request.url.host);
    final answer = answers[request.url.host];
    if (answer == null) throw StateError('Hôte inattendu : ${request.url}');
    return answer(request);
  });
  final service = StreetRulesService(
    osmArea: OsmAreaService(
      client: client,
      postpassUrl: 'https://osm.test/api',
      backupUrl: '',
      overpassUrl: '',
      clock: () => recordedAt,
    ),
    paris: ParisParkingService(client: client),
    cities: CityRulesService(client: client, clock: () => recordedAt),
  );
  return (service: service, hosts: hosts);
}

http.Response down(http.Request _) => http.Response('non', 503);

http.Response losAngeles(http.Request request) => ok(
  recorded(
    request.url.path.endsWith('s49e-q6j2.json')
        ? 'los_angeles_meters'
        : request.url.queryParameters.containsKey(r'$select')
        ? 'los_angeles_latest'
        : 'los_angeles_sensors',
  ),
);

/// Une rue nord-sud renseignée des deux côtés, centrée sur [center].
http.Response street(LatLng center) => streetFrom(
  LatLng(center.latitude - 0.0005, center.longitude),
  LatLng(center.latitude + 0.0005, center.longitude),
);

http.Response streetFrom(LatLng start, LatLng end) => ok(
  jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            [start.longitude, start.latitude],
            [end.longitude, end.latitude],
          ],
        },
        'properties': {
          'osm_type': 'W',
          'osm_id': 7,
          'tags': {
            'highway': 'residential',
            'name': 'Test Street',
            'parking:both': 'lane',
            'parking:both:fee': 'no',
          },
        },
      },
    ],
  }),
);

void main() {
  test('Paris n’interroge que l’inventaire de la Ville', () async {
    final api = fake({
      'opendata.paris.fr': (_) => ok('{"total_count":0,"results":[]}'),
    });
    expect(await api.service.fetchSpots(paris), isEmpty);
    expect(api.hosts.toSet(), {'opendata.paris.fr'});
  });

  test('Berlin : rues et rangées viennent de la même réponse', () async {
    final api = fake({'osm.test': (_) => recordedOsm('berlin')});
    final streets = await api.service.fetchStreets(berlin);
    final spots = await api.service.fetchSpots(berlin);

    expect(api.hosts, ['osm.test'], reason: 'une seule requête');
    expect(streets, isNotEmpty);
    expect(spots, isNotEmpty);
    const distance = Distance(roundResult: false);
    for (final spot in spots) {
      expect(spot.origin, StreetRulesOrigin.openStreetMap);
      expect(spot.timeZoneId, 'Europe/Berlin');
      expect(
        distance(berlin, spot.anchor),
        lessThanOrEqualTo(StreetRulesService.maxWalkMeters),
      );
    }
  });

  group('Los Angeles', () {
    test('parcmètres officiels, puis les rues sans parcmètre', () async {
      final api = fake({
        'data.lacity.org': losAngeles,
        // À 250 m de la première place équipée.
        'osm.test': (_) => street(const LatLng(34.0436, -118.2585)),
      });
      final spots = await api.service.fetchSpots(downtown);
      expect(
        spots.where((s) => s.origin == StreetRulesOrigin.city),
        isNotEmpty,
      );
      expect(
        spots
            .where((s) => s.origin == StreetRulesOrigin.openStreetMap)
            .map((s) => s.streetName)
            .toSet(),
        {'Test Street'},
      );
    });

    test(
      'une bordure déjà décrite par un parcmètre n’est pas doublée',
      () async {
        final metered = await fake({
          'data.lacity.org': losAngeles,
          'osm.test': down,
        }).service.fetchSpots(downtown);
        final row = metered.firstWhere((spot) => spot.capacity! > 2);
        final along = LocalPlane(row.anchor).bearing(row.points);
        // La rue passe à 6 m, à l'est ou au nord des parcmètres.
        LatLng street(LatLng meter, double ahead) => const Distance().offset(
          const Distance().offset(meter, 6, (along + 90) % 360),
          ahead,
          along,
        );
        final api = fake({
          'data.lacity.org': losAngeles,
          'osm.test': (_) => streetFrom(
            street(row.points.first, -30),
            street(row.points.last, 30),
          ),
        });
        final spots = await api.service.fetchSpots(downtown);
        final mapped = spots.where(
          (s) => s.origin == StreetRulesOrigin.openStreetMap,
        );
        // Le trottoir d'en face n'a pas de parcmètre : lui reste.
        expect(mapped, hasLength(1));
        final beside = spots.firstWhere((s) => s.sourceId == row.sourceId);
        expect(beside.block!.id, startsWith('way/7'));
        expect(mapped.single.sideLabel, isNot(beside.sideLabel));
      },
    );

    test('une source en panne ne retire pas l’autre', () async {
      final onlyMeters = await fake({
        'data.lacity.org': losAngeles,
        'osm.test': down,
      }).service.fetchSpots(downtown);
      expect(onlyMeters, isNotEmpty);
      final onlyStreets = await fake({
        'data.lacity.org': down,
        'osm.test': (_) => street(downtown),
      }).service.fetchSpots(downtown);
      expect(onlyStreets.map((s) => s.origin).toSet(), {
        StreetRulesOrigin.openStreetMap,
      });
    });

    test('les deux en panne : l’erreur remonte', () async {
      await expectLater(
        fake({
          'data.lacity.org': down,
          'osm.test': down,
        }).service.fetchSpots(downtown),
        throwsA(isA<NetworkException>()),
      );
    });
  });

  test('ailleurs, une panne n’est pas « aucune place »', () async {
    final api = fake({'osm.test': down});
    await expectLater(
      api.service.fetchSpots(tokyo),
      throwsA(isA<NetworkException>()),
    );
    await expectLater(
      api.service.fetchStreets(tokyo),
      throwsA(isA<NetworkException>()),
    );
  });
}
