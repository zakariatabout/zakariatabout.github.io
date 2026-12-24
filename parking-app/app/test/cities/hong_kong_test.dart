import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/config.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/cities/hong_kong.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';
import 'package:parking_app/services/local_plane.dart';

import '../support/cities.dart';
import '../support/osm.dart';

/// L'hippodrome de Happy Valley, et Tung Yuen Street près de Yau Tong.
const _happyValley = LatLng(22.274, 114.186);
const _yauTong = LatLng(22.295, 114.237);

/// Vraies réponses à la demande de l'app, enregistrées le 24/12/2026.
String _recorded(String name) =>
    utf8.decode(gunzip('test/fixtures/cities/$name.gz'));

/// État des 180 places de ces deux quartiers, extrait du fichier de tout Hong
/// Kong écrit le 25/12 à 3 h 47 : les parcmètres dorment depuis minuit.
final String _nightStates = _recorded('hong_kong_states.csv');

/// Minuit moins une seconde, le 24 : les dernières heures payantes.
final _beforeMidnight = _localTime(24, 23, 59, 59);

/// Heure de Hong Kong (UTC+8) en décembre 2026. Le 21 est un lundi.
DateTime _localTime(int day, int hour, [int minute = 0, int second = 0]) =>
    DateTime.utc(2026, 12, day, hour - 8, minute, second);

({
  Future<List<ParkingSpot>> Function(LatLng center) fetchSpots,
  List<http.Request> requests,
  List<http.Request> downloads,
})
_hongKong({
  String fixture = 'hong_kong.json',
  Object? places,
  FutureOr<http.Response> Function()? states,
  DateTime Function()? clock,
}) {
  final time = clock ?? () => _beforeMidnight;
  final downloads = <http.Request>[];
  final feed = HongKong(
    clock: time,
    client: MockClient((request) async {
      downloads.add(request);
      return states == null ? http.Response(_nightStates, 200) : states();
    }),
  );
  final api = cityAlone(
    feed,
    (_) => json(places ?? _recorded(fixture)),
    clock: time,
  );
  return (
    fetchSpots: api.fetchSpots,
    requests: api.requests,
    downloads: downloads,
  );
}

Map<String, CurbSpace> _spacesOf(List<ParkingSpot> spots) => {
  for (final spot in spots)
    for (final space in spot.spaces) space.id: space,
};

/// Colonnes des places de [fixture].
Map<String, Map<String, dynamic>> _placesOf(String fixture) => {
  for (final feature
      in (jsonDecode(_recorded(fixture)) as Map)['features'] as List)
    if ((feature as Map)['properties'] case final Map<String, dynamic> fields)
      fields['ParkingSpaceId'] as String: fields,
};

/// Une collection d'une place par jeu de colonnes, tous les cinq mètres.
Map<String, Object?> _collection(List<Map<String, Object?>> places) => {
  'type': 'FeatureCollection',
  'features': [
    for (final (index, fields) in places.indexed)
      {
        'type': 'Feature',
        'geometry': {
          'type': 'Point',
          'coordinates': [114.186, 22.274 + index * 0.000045],
        },
        'properties': {
          'PoleId': 100 + index,
          'ParkingSpaceId': '${100 + index}A',
          'Street': 'QUEEN STREET',
          'Street_tc': '皇后街',
          'SectionOfStreet': 'KING STREET',
          'LPP': 120,
          'OperatingPeriod': 'D',
          'TimeUnit': 15,
          'PaymentUnit': 4,
          ...fields,
        },
      },
  ],
};

/// Jours (1 pour lundi), de telle heure à telle heure.
typedef _Span = (String days, double from, double to);

/// Le dictionnaire officiel (« Operating Period Table »), relu ligne à ligne :
/// heures payantes, heures interdites, et si la ligne parle des jours fériés.
const Map<String, ({List<_Span> paid, List<_Span> banned, bool holidays})>
_official = {
  'A 3A': (paid: [('123456', 8, 24)], banned: [], holidays: true),
  'B 3B': (paid: [('123456', 8, 20)], banned: [], holidays: true),
  'D 3D': (
    paid: [('123456', 8, 24), ('7', 10, 22)],
    banned: [],
    holidays: true,
  ),
  'E 3E': (paid: [('1234567', 7, 20)], banned: [], holidays: false),
  'F 3F': (paid: [('1234567', 8, 21)], banned: [], holidays: false),
  'G 3G': (paid: [('1234567', 7, 19)], banned: [], holidays: false),
  'H 3H': (paid: [('1234567', 8, 20)], banned: [], holidays: false),
  'J 4J 7J': (paid: [('1234567', 8, 24)], banned: [], holidays: false),
  'P 4P': (paid: [('123456', 8, 20)], banned: [('7', 0, 24)], holidays: false),
  'Q 4Q': (
    paid: [('123456', 8, 20), ('7', 10, 22)],
    banned: [],
    holidays: true,
  ),
  'S 4S': (
    paid: [('12345', 17, 24), ('6', 8, 24), ('7', 10, 22)],
    banned: [('12345', 8, 17)],
    holidays: true,
  ),
};

/// Codes dont le jour, ou tout, reste à lire sur le panneau.
const _onSign = ['N', '4N', 'T', '5T', 'Z', '?'];

void _expectWeek(CurbRules rules, String code) {
  final week = _official.entries
      .where((entry) => entry.key.split(' ').contains(code))
      .firstOrNull
      ?.value;
  expect(rules.mentionsHolidays, week?.holidays ?? false, reason: code);
  for (var day = 1; day <= 7; day++) {
    for (var minute = 0; minute < 24 * 60; minute += 30) {
      final hour = minute / 60;
      bool covers(_Span span) =>
          span.$1.contains('$day') && span.$2 <= hour && hour < span.$3;
      final expected = week == null
          ? CurbPermission.paid
          : week.banned.any(covers)
          ? CurbPermission.forbidden
          : week.paid.any(covers)
          ? CurbPermission.paid
          : CurbPermission.free;
      // Deux instants de la même demi-heure : son début et sa fin.
      for (final offset in const [0, 29]) {
        final answer = rules.at(
          DateTime(2026, 12, 20 + day, minute ~/ 60, minute % 60 + offset),
        );
        expect(answer.permission, expected, reason: '$code, $day, $hour h');
        expect(answer.isCertain, week != null, reason: code);
      }
    }
  }
}

void main() {
  test('la ville apprend le quartier, le fichier des états rien', () async {
    final api = _hongKong();
    await api.fetchSpots(const LatLng(22.2741123, 114.1859987));
    final uri = api.requests.single.url;
    expect(uri.host, 'portal.csdi.gov.hk');
    expect(uri.path, endsWith('/MapServer/0/query'));
    expect(uri.queryParameters, {
      'f': 'geojson',
      'where': "VehicleType='A' AND PoleId<90000",
      'geometry': '114.18211,22.27040,114.18989,22.27760',
      'geometryType': 'esriGeometryEnvelope',
      'spatialRel': 'esriSpatialRelIntersects',
      'inSR': '4326',
      'outSR': '4326',
      'outFields':
          'PoleId,ParkingSpaceId,Street,Street_tc,SectionOfStreet,LPP,'
          'OperatingPeriod,TimeUnit,PaymentUnit',
      'geometryPrecision': '6',
    });
    final download = api.downloads.single;
    expect(download.url.host, 'resource.data.one.gov.hk');
    expect(download.url.path, endsWith('/occupancystatus.csv'));
    expect(download.url.hasQuery, isFalse);
    expect(download.headers['User-Agent'], kUserAgent);
  });

  group('les heures payantes', () {
    test('180 places, heure par heure, disent ce que dit la ville', () async {
      final codes = <String>{};
      var checked = 0;
      for (final (fixture, center) in const [
        ('hong_kong.json', _happyValley),
        ('hong_kong_east.json', _yauTong),
      ]) {
        final places = _placesOf(fixture);
        for (final spot in await _hongKong(
          fixture: fixture,
        ).fetchSpots(center)) {
          for (final space in spot.spaces) {
            final place = places[space.id]!;
            final code = place['OperatingPeriod'] as String;
            _expectWeek(spot.rules!, code);
            // Le prix de l'unité, tel que la ville le dit.
            expect(
              spot.rules!.charge,
              'HK\$${place['PaymentUnit']}.00 /${place['TimeUnit']} minutes',
            );
            expect(
              spot.rules!.at(DateTime(2026, 12, 21, 17, 30)).maxStayMinutes,
              place['LPP'],
            );
            codes.add(code);
            checked++;
          }
        }
      }
      expect(checked, 180);
      expect(codes, {'D', 'J', 'S', 'G', 'H', 'T'});
    });

    // Les codes que ces deux quartiers n'ont pas, sur des places inventées.
    test('chaque code du dictionnaire', () async {
      final codes = [
        for (final names in _official.keys) ...names.split(' '),
        ..._onSign,
      ];
      final spots = await _hongKong(
        places: _collection([
          for (final code in codes) {'OperatingPeriod': code},
        ]),
      ).fetchSpots(_happyValley);
      final rules = {
        for (final spot in spots)
          for (final space in spot.spaces) space.id: spot.rules!,
      };
      expect(rules, hasLength(codes.length));
      for (final (index, code) in codes.indexed) {
        _expectWeek(rules['${100 + index}A']!, code);
      }
    });

    test('un code que la ville n’explique pas reste écrit', () async {
      final [spot] = await _hongKong(
        places: _collection([
          {'OperatingPeriod': 'Z'},
        ]),
      ).fetchSpots(_happyValley);
      expect(spot.rules!.rawRules, ['Operating period Z']);
      final status = curbSpotStatus(spot, _localTime(27, 3));
      expect(status.headline, 'Payant · 4\u00A0HK\$ les 15\u00A0min');
      expect(status.detail, contains('à lire sur place'));
    });

    test('un prix ou une durée absents ne sont pas inventés', () async {
      final [spot] = await _hongKong(
        places: _collection([
          {'PaymentUnit': 0, 'LPP': null},
        ]),
      ).fetchSpots(_happyValley);
      final noon = DateTime(2026, 12, 21, 12);
      expect(spot.rules!.at(noon).permission, CurbPermission.paid);
      expect(spot.rules!.at(noon).maxStay, isNull);
      expect(spot.rules!.chargeAt(noon), isNull);
    });
  });

  group('le statut', () {
    test('payant le jour, gratuit la nuit sauf panneau contraire', () async {
      final spot = (await _hongKong().fetchSpots(
        _happyValley,
      )).firstWhere((spot) => spot.spaces.first.id == '2728B');
      expect(spot.streetName, '黃泥涌道 Wong Nai Chung Road');
      CurbSpotStatus at(DateTime time) => curbSpotStatus(spot, time);
      expect(
        at(_localTime(21, 14)).headline,
        'Payant jusqu’à minuit · 4\u00A0HK\$ les 15\u00A0min',
      );
      expect(
        at(_localTime(21, 14)).detail,
        'Ensuite, gratuit. 2\u00A0h au plus.',
      );
      expect(
        at(_localTime(27, 9)).headline,
        'Gratuit jusqu’à 10\u00A0h, sauf panneau contraire',
      );
      // Le 25 et le 26 décembre sont fériés à Hong Kong : la fiche prévient.
      expect(spot.rules!.mentionsHolidays, isTrue);
    });

    test('une place interdite en journée le dit', () async {
      final spot = (await _hongKong().fetchSpots(
        _happyValley,
      )).firstWhere((spot) => spot.spaces.first.id.startsWith('912'));
      expect(
        curbSpotStatus(spot, _localTime(21, 10)).headline,
        'Stationnement interdit jusqu’à 17\u00A0h',
      );
      expect(
        curbSpotStatus(spot, _localTime(26, 10)).headline,
        'Payant jusqu’à minuit · 4\u00A0HK\$ les 15\u00A0min',
      );
    });
  });

  group('les places libres', () {
    /// Ce que dit le fichier, relu à part.
    final file = {
      for (final line in const LineSplitter().convert(_nightStates).skip(1))
        if (line.split(',') case [final id, final meter, final place, final at])
          id: (meter: meter, place: place, at: at),
    };

    test('libre ou prise d’après son parcmètre, sinon inconnue', () async {
      final spots = await _hongKong().fetchSpots(_happyValley);
      final spaces = _spacesOf(spots);
      expect(spaces, hasLength(101));
      var vacant = 0;
      for (final MapEntry(key: id, value: space) in spaces.entries) {
        final (:meter, :place, at: _) = file[id]!;
        expect(space.isVacant, meter == 'N' ? place == 'V' : null, reason: id);
        if (space.isVacant ?? false) vacant++;
      }
      expect(vacant, 25);
      expect(spots.fold(0, (sum, spot) => sum + spot.vacantSpaces), 25);
      expect(spots.fold(0, (sum, spot) => sum + spot.monitoredSpaces), 99);
      // « 903B,N,V,12/24/2026 11:59:57 PM ».
      expect(spaces['903B']!.changedAt, _localTime(24, 23, 59, 57));
    });

    test('un parcmètre hors service ne dit jamais « libre »', () async {
      // Trois places de Yau Tong : « NU,V » depuis juillet.
      final broken = [
        for (final MapEntry(key: id, value: line) in file.entries)
          if (line.meter == 'NU' && line.place == 'V') id,
      ];
      expect(broken, hasLength(4));
      // Le fichier du soir, où ces pannes dateraient d'il y a une minute.
      final spots = await _hongKong(
        fixture: 'hong_kong_east.json',
        states: () => http.Response(
          _nightStates.replaceAllMapped(
            RegExp('NU,V,.*'),
            (_) => 'NU,V,12/24/2026 06:49:00 PM',
          ),
          200,
        ),
        clock: () => _localTime(24, 18, 50),
      ).fetchSpots(_yauTong);
      final spaces = _spacesOf(spots);
      expect(
        [for (final id in broken) spaces[id]!.isVacant],
        [null, null, null, null],
      );
    });

    test('hors des heures payantes, les parcmètres dorment', () async {
      // Code G, de 7 h à 19 h : le dernier a parlé à 18 h 45.
      Future<int> known(DateTime time) async {
        final spots = await _hongKong(
          fixture: 'hong_kong_east.json',
          clock: () => time,
        ).fetchSpots(_yauTong);
        final places = _placesOf('hong_kong_east.json');
        return _spacesOf(spots).values
            .where((space) => places[space.id]!['OperatingPeriod'] == 'G')
            .where((space) => space.isVacant != null)
            .length;
      }

      expect(await known(_localTime(24, 18, 50)), 29);
      expect(await known(_localTime(24, 19)), 0);
    });

    test('la nuit, un fichier tout frais ne réveille personne', () async {
      final spots = await _hongKong(
        clock: () => _localTime(25, 3, 48),
      ).fetchSpots(_happyValley);
      expect(spots, isNotEmpty);
      expect(spots.every((spot) => spot.monitoredSpaces == 0), isTrue);
      expect(spots.every((spot) => spot.occupancyAsOf == null), isTrue);
    });

    // Vendredi 25 décembre : pour l'app, un vendredi ; pour les parcmètres, un
    // jour férié, où ils ouvrent à 10 h.
    test('un jour férié que l’app ignore, le silence l’emporte', () async {
      final spots = await _hongKong(
        clock: () => _localTime(25, 8, 30),
      ).fetchSpots(_happyValley);
      expect(
        spots.first.rules!.at(DateTime(2026, 12, 25, 8, 30)).permission,
        CurbPermission.paid,
      );
      expect(spots.every((spot) => spot.monitoredSpaces == 0), isTrue);
      expect(spots.every((spot) => spot.occupancyAsOf == null), isTrue);
    });

    test('un relevé porte l’heure du dernier parcmètre qui a parlé', () async {
      var now = _beforeMidnight;
      final spots = await _hongKong(
        states: () => http.Response(
          '100A,N,V,12/24/2026 03:10:00 PM\n'
          '101A,N,O,12/24/2026 09:00:00 AM\n'
          // Une heure d'avance, et un parcmètre bloqué depuis deux jours.
          '102A,N,V,12/24/2026 04:15:00 PM\n'
          '103A,N,V,12/22/2026 03:00:00 PM\n'
          '104A,N,X,12/24/2026 03:12:00 PM\n'
          '105A,N,V,hier\n',
          200,
        ),
        places: _collection([for (var i = 0; i < 7; i++) const {}]),
        clock: () => now = _localTime(24, 15, 15),
      ).fetchSpots(_happyValley);
      final [spot] = spots;
      expect(spot.occupancyAsOf, _localTime(24, 15, 10));
      expect(
        [for (final space in spot.spaces) space.isVacant],
        [true, false, null, null, null, null, null],
      );
      expect(curbOccupancy(spot, now), (vacant: 1, monitored: 2));
      expect(curbOccupancy(spot, now.add(const Duration(minutes: 11))), isNull);
    });

    test('midi et minuit s’écrivent 12', () async {
      Future<DateTime?> changedAt(String stamp, DateTime now) async {
        final [spot] = await _hongKong(
          states: () => http.Response('100A,N,V,$stamp', 200),
          places: _collection([
            {'OperatingPeriod': 'D'},
          ]),
          clock: () => now,
        ).fetchSpots(_happyValley);
        return spot.spaces.single.changedAt;
      }

      final noon = _localTime(24, 12, 5);
      expect(
        await changedAt('12/24/2026 12:01:02 PM', noon),
        _localTime(24, 12, 1, 2),
      );
      // Minuit passé d'une minute : douze heures plus tôt, trop vieux.
      expect(await changedAt('12/24/2026 12:01:02 AM', noon), isNull);
    });

    test('un fichier en panne laisse les tarifs', () async {
      final spots = await _hongKong(
        states: () => http.Response('non', 503),
      ).fetchSpots(_happyValley);
      expect(spots.fold(0, (sum, spot) => sum + spot.capacity!), 101);
      expect(spots.every((spot) => spot.monitoredSpaces == 0), isTrue);
    });

    test('l’inventaire est gardé un jour, les états une minute', () async {
      var now = _beforeMidnight.subtract(const Duration(hours: 1));
      final api = _hongKong(clock: () => now);
      await api.fetchSpots(_happyValley);
      await api.fetchSpots(_happyValley);
      expect(api.requests, hasLength(1));
      expect(api.downloads, hasLength(1));
      // Un autre quartier, dans la même minute : le fichier est déjà là.
      await api.fetchSpots(_yauTong);
      expect(api.requests, hasLength(2));
      expect(api.downloads, hasLength(1));
      now = now.add(const Duration(seconds: 61));
      await api.fetchSpots(_happyValley);
      expect(api.requests, hasLength(2));
      expect(api.downloads, hasLength(2));
    });
  });

  test('des rangées droites, d’un seul côté, sans perdre une place', () async {
    for (final (fixture, center, places, rows) in const [
      ('hong_kong.json', _happyValley, 101, 19),
      ('hong_kong_east.json', _yauTong, 79, 17),
    ]) {
      final spots = await _hongKong(fixture: fixture).fetchSpots(center);
      expect(_spacesOf(spots), hasLength(places));
      expect(spots.fold(0, (sum, spot) => sum + spot.capacity!), places);
      expect(spots, hasLength(rows));
      expect(spots.map((spot) => spot.sourceId).toSet(), hasLength(rows));
      for (final spot in spots) {
        final points = [for (final space in spot.spaces) space.position];
        for (var i = 1; i < points.length - 1; i++) {
          // Chaque place est entre ses voisines, au bord du même trottoir.
          final foot = LocalPlane(
            points[i],
          ).footOn([points[i - 1], points[i + 1]]);
          expect(foot.distance, lessThan(2), reason: spot.spaces[i].id);
        }
      }
    }
  });

  test('une place publiée deux fois ne compte qu’une fois', () async {
    final [spot] = await _hongKong(
      places: _collection([
        {'ParkingSpaceId': '100A'},
        {'ParkingSpaceId': '100A'},
      ]),
    ).fetchSpots(_happyValley);
    expect(spot.capacity, 1);
  });
}
