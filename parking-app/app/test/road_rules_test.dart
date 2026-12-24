import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/navigation/road_rules.dart';
import 'package:parking_app/navigation/speed_unit.dart';
import 'package:parking_app/services/polyline_codec.dart';
import 'package:parking_app/services/road_rules_service.dart';
import 'package:parking_app/services/routing_service.dart';

/// Itinéraire plein nord, un point tous les [gap] mètres.
DrivingRoute _north(double meters, {double gap = 100}) {
  const start = LatLng(48.8566, 2.3522);
  return DrivingRoute(
    points: [
      for (var along = 0.0; along <= meters; along += gap)
        LatLng(start.latitude + along / 111195, start.longitude),
    ],
    durationSeconds: meters / 10,
    distanceMeters: meters,
  );
}

void main() {
  /// Service qui répond [edges] ; [asked] reçoit chaque demande.
  RoadRulesService serving(
    List<Map<String, Object?>> Function(int call) edges, {
    List<http.Request>? asked,
    int status = 200,
  }) {
    var calls = 0;
    return RoadRulesService(
      endpoint: 'https://road.example.test/trace_attributes',
      client: MockClient((request) async {
        asked?.add(request);
        return http.Response(jsonEncode({'edges': edges(calls++)}), status);
      }),
    );
  }

  group('règles de la route', () {
    const rules = RoadRules([
      RoadStretch(end: 300, speedLimit: 30),
      RoadStretch(end: 500, speedLimit: 50, isTunnel: true),
      RoadStretch(end: 900),
      RoadStretch(end: 1000, speedLimit: 20),
    ]);

    test('chaque endroit a la vitesse de sa rue', () {
      expect(rules.speedLimitAt(0), 30);
      expect(rules.speedLimitAt(299), 30);
      expect(rules.speedLimitAt(301), 50);
      expect(rules.speedLimitAt(700), isNull);
      expect(rules.speedLimitAt(1000), 20);
      expect(rules.isTunnelAt(400), isTrue);
      expect(rules.isTunnelAt(600), isFalse);
    });

    test('avant le départ ou au-delà de ce qui est lu, on ne sait rien', () {
      expect(rules.speedLimitAt(-1), isNull);
      expect(rules.speedLimitAt(1001), isNull);
      expect(rules.isTunnelAt(5000), isFalse);
      expect(const RoadRules([]).speedLimitAt(0), isNull);
    });
  });

  group('lecture', () {
    test('le tracé part compressé, sous le nom de l’app', () async {
      final asked = <http.Request>[];
      await serving(
        (_) => [
          {'length': 1.0, 'speed_limit': 30, 'tunnel': false},
        ],
        asked: asked,
      ).along(_north(1000));

      final request = asked.single;
      expect(request.method, 'POST');
      expect(request.headers['X-Client-Id'], isNotEmpty);
      expect(request.headers['Content-Type'], startsWith('application/json'));
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['encoded_polyline'], isA<String>());
      expect(body.containsKey('shape'), isFalse);
      expect((body['filters'] as Map)['attributes'], [
        'edge.length',
        'edge.speed_limit',
        'edge.tunnel',
      ]);
    });

    test('le format compressé est celui que le serveur attend', () {
      // Exemple publié avec le format, à six décimales.
      expect(
        encodePolyline(const [
          LatLng(38.5, -120.2),
          LatLng(40.7, -120.95),
          LatLng(43.252, -126.453),
        ]),
        r'_izlhA~rlgdF_{geC~ywl@_kwzCn`{nI',
      );
    });

    test('les rues de même règle n’en font qu’une, à la bonne place', () async {
      final rules = await serving(
        (_) => [
          {'length': 0.2, 'speed_limit': 30, 'tunnel': false},
          {'length': 0.1, 'speed_limit': 30, 'tunnel': false},
          {'length': 0.4, 'speed_limit': 50, 'tunnel': true},
          {'length': 0.3, 'tunnel': false},
        ],
      ).along(_north(1000));

      expect(rules!.stretches, hasLength(3));
      expect(rules.stretches.first.end, closeTo(300, 1));
      expect(rules.speedLimitAt(250), 30);
      expect(rules.speedLimitAt(500), 50);
      expect(rules.isTunnelAt(500), isTrue);
      expect(rules.speedLimitAt(900), isNull);
      expect(rules.knownUntil, closeTo(1000, 0.5));
    });

    test('une autoroute sans limite n’affiche rien', () async {
      final rules = await serving(
        (_) => [
          {'length': 1.0, 'speed_limit': 'unlimited', 'tunnel': false},
        ],
      ).along(_north(1000));

      expect(rules!.speedLimitAt(500), isNull);
    });

    test('un tracé retrouvé à côté ne sert pas', () async {
      final rules = await serving(
        (_) => [
          {'length': 1.4, 'speed_limit': 30, 'tunnel': false},
        ],
      ).along(_north(1000));

      expect(rules, isNull);
    });

    test('sans réponse, rien, et pas d’erreur', () async {
      expect(await serving((_) => [], status: 503).along(_north(500)), isNull);
      expect(await serving((_) => []).along(_north(500)), isNull);
      expect(
        await serving(
          (_) => [
            {'length': 'long'},
          ],
        ).along(_north(500)),
        isNull,
      );
    });

    test('un très long trajet se lit en plusieurs fois, bout à bout', () async {
      final route = _north(220000, gap: 1000);
      final asked = <http.Request>[];
      final service = serving(
        (call) => [
          {
            'length': call == 0 ? 150.0 : 70.0,
            'speed_limit': call == 0 ? 130 : 110,
            'tunnel': false,
          },
        ],
        asked: asked,
      );

      final first = (await service.along(route))!;
      expect(first.knownUntil, closeTo(150000, 1100));
      final second = (await service.along(route, from: first.knownUntil))!;
      final whole = first.followedBy(second);

      expect(whole.speedLimitAt(first.knownUntil - 10), 130);
      expect(whole.speedLimitAt(first.knownUntil + 10), 110);
      expect(whole.knownUntil, closeTo(220000, 1100));
      expect(asked, hasLength(2));
      // Tout est lu : plus rien à demander.
      expect(await service.along(route, from: whole.knownUntil), isNull);
      expect(asked, hasLength(2));
    });
  });

  group('panneaux', () {
    test('la vitesse s’écrit comme au bord de la route', () {
      const paris = LatLng(48.8566, 2.3522);
      const london = LatLng(51.5072, -0.1276);
      const losAngeles = LatLng(34.0522, -118.2437);
      const toronto = LatLng(43.6532, -79.3832);

      expect(speedSignsAt(paris), (unit: SpeedUnit.kilometers, isPlate: false));
      expect(speedSignsAt(london), (unit: SpeedUnit.miles, isPlate: false));
      expect(speedSignsAt(losAngeles), (unit: SpeedUnit.miles, isPlate: true));
      expect(speedSignsAt(toronto), (
        unit: SpeedUnit.kilometers,
        isPlate: true,
      ));
    });

    test('une limite en miles retrouve son nombre rond', () {
      // Ce que la carte renvoie, arrondi en km/h, pour 5, 10, 15… 85 mph.
      for (var miles = 5; miles <= 85; miles += 5) {
        final kilometers = (miles * 1.609344).round();
        expect(SpeedUnit.miles.fromKilometersPerHour(kilometers), miles);
      }
      expect(SpeedUnit.kilometers.fromKilometersPerHour(50), 50);
      expect(SpeedUnit.kilometers.fromMetersPerSecond(8.34), 30);
      expect(SpeedUnit.miles.fromMetersPerSecond(8.94), 20);
    });
  });
}
