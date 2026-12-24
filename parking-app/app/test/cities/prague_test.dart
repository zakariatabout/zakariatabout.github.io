import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/cities/prague.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';
import 'package:parking_app/services/local_plane.dart';

import '../support/cities.dart';
import '../support/osm.dart';

/// Náměstí Míru.
const _namestiMiru = LatLng(50.0755, 14.4378);

/// Vraies réponses de Prague aux demandes de l'app, enregistrées le
/// 24/12/2026 : les emplacements, puis les sections et leurs tarifs.
final String _bays = utf8.decode(gunzip('test/fixtures/cities/prague.json.gz'));
final String _sections = utf8.decode(
  gunzip('test/fixtures/cities/prague_tarifs.json.gz'),
);

List<CityFeature> _features(String recorded) =>
    CityReader.featuresOf(jsonDecode(recorded), Uri());

/// Heure de Prague (UTC+1 en décembre). Le 21 est un lundi.
DateTime _localTime(int day, int hour) => DateTime.utc(2026, 12, day, hour - 1);

/// Chaque tarif de l'échantillon, lu à l'œil : les heures payantes de lundi à
/// dimanche, et le prix. Le reste du temps, c'est gratuit pour tous.
///
/// « 08:00-05:59 » s'arrête à six heures du matin. La ville ne dit pas de quel
/// jour est cette nuit-là : celle d'avant le premier jour et celle d'après le
/// dernier sont toutes deux payantes.
typedef _Hours = List<(int, int)>;
const _day = [(0, 24)];
const _office = [(8, 20)];
const _night = [(0, 6), (8, 24)];
const _tariffs = <String, (List<_Hours>, int)>{
  'Po-Ne 08:00-05:59 60Kč/hod': (
    [_night, _night, _night, _night, _night, _night, _night],
    60,
  ),
  'Po-Pá 08:00-19:59 40Kč/hod': (
    [_office, _office, _office, _office, _office, [], []],
    40,
  ),
  'Po-Pá 08:00-19:59 30Kč/hod': (
    [_office, _office, _office, _office, _office, [], []],
    30,
  ),
  'Po-Pá 00:00-23:59 40Kč/hod': ([_day, _day, _day, _day, _day, [], []], 40),
  'Po-Pá 00:00-23:59 30Kč/hod': ([_day, _day, _day, _day, _day, [], []], 30),
  'Po-Pá 08:00-05:59 30Kč/hod': (
    [
      _night, _night, _night, _night, _night, [(0, 6)], [], //
    ],
    30,
  ),
  'Po-Pá 08:00-05:59 60Kč/hod': (
    [
      _night, _night, _night, _night, _night, [(0, 6)], [], //
    ],
    60,
  ),
  'Po-Čt 08:00-05:59 40Kč/hod<br/>Pá 08:00-16:59 40Kč/hod<br/>'
      'Ne 17:00-23:59 40Kč/hod': (
    [
      _night, _night, _night, _night, [(0, 6), (8, 17)], [], [(17, 24)], //
    ],
    40,
  ),
};

/// Ce que Prague répondrait lundi 21 (ou un autre jour) à cette heure-là d'un
/// emplacement de ce genre et de ce tarif.
CurbRules? _rulesOf(String kind, String? tariff, [String section = 'P5-1']) =>
    Prague.curbsOf(
      bays: [
        (
          fields: {
            'zps_id': '1',
            'typzony': kind,
            'tariftab': section,
            'ps_zps': '0',
          },
          lines: const [
            [_namestiMiru, LatLng(50.0757, 14.4378)],
          ],
        ),
      ],
      sections: [
        (fields: {'code': section, 'tariftext': tariff}, lines: const []),
      ],
    ).firstOrNull?.rules;

void main() {
  test('une couche en panne : la ville se tait, sans erreur', () async {
    // Sans elle, une interdiction ou un prix manquerait sans qu'on le sache.
    final city = cityAlone(
      const Prague(),
      (request) => '${request.url}'.contains('PARKUSEKY')
          ? http.Response('', 404)
          : json({'type': 'FeatureCollection', 'features': <Object>[]}),
    );
    expect(await city.fetchSpots(const LatLng(50.0755, 14.4378)), isEmpty);
  });

  test('deux demandes pour le quartier : emplacements et tarifs', () async {
    final api = cityAlone(
      const Prague(),
      (_) => json({'type': 'FeatureCollection', 'features': <Object>[]}),
    );
    await api.fetchSpots(_namestiMiru);
    final [bays, sections] = [for (final request in api.requests) request.url]
      ..sort((a, b) => b.path.compareTo(a.path));
    expect(bays.host, 'mp.iprpraha.cz');
    expect(
      bays.path,
      endsWith('/DOP_CUR_DOP_ZPS_USEKY_P/FeatureServer/0/query'),
    );
    expect(
      sections.path,
      endsWith('/DOP_CUR_DOP_ZPS_PARKUSEKY_P/FeatureServer/0/query'),
    );
    for (final uri in [bays, sections]) {
      expect(
        uri.queryParameters['geometry'],
        '14.43239,50.07240,14.44361,50.07960',
      );
    }
    expect(bays.queryParameters['outFields'], 'zps_id,typzony,tariftab,ps_zps');
    expect(sections.queryParameters['outFields'], 'code,tariftext');
  });

  test('chaque emplacement, heure par heure, dit ce que dit la ville', () {
    final bays = {
      for (final bay in _features(_bays)) '${bay.fields['zps_id']}': bay.fields,
    };
    final tariffs = {
      for (final section in _features(_sections))
        section.fields['code']: section.fields['tariftext'],
    };
    final curbs = Prague.curbsOf(
      bays: _features(_bays),
      sections: _features(_sections),
    );
    // Deux emplacements suivent une « autre règle », que la ville ne dit pas.
    expect([
      for (final row in bays.values)
        if (row['typzony'] == '7') row,
    ], hasLength(2));
    expect(curbs, hasLength(bays.length - 2));
    expect(curbs.map((curb) => curb.id).toSet(), hasLength(curbs.length));

    var checked = 0;
    for (final curb in curbs) {
      final row = bays[curb.id.split('-').first]!;
      final isForResidents = row['typzony'] == '1';
      final tariff = tariffs[row['tariftab']] as String?;
      expect(tariff != null || isForResidents, isTrue);
      for (var half = 0; half < 7 * 48; half++) {
        final day = half ~/ 48;
        final hour = (half % 48) / 2;
        final wall = DateTime(
          2026,
          12,
          21 + day,
          hour.floor(),
          half.isOdd ? 59 : 29, //
        );
        final answer = curb.rules.at(wall);
        final (hours, price) = _tariffs[tariff] ?? const ([], 0);
        final isPaid =
            tariff != null &&
            hours[day].any((span) => hour >= span.$1 && hour < span.$2);
        expect(answer.permission, switch (tariff) {
          null => CurbPermission.reserved,
          _ when isPaid => CurbPermission.paid,
          _ => CurbPermission.free,
        }, reason: '${curb.id}, $tariff, jour $day, $hour h');
        if (isPaid) expect(curb.rules.chargeAt(wall), '$price CZK /h');
        expect(answer.maxStayMinutes, switch (row['typzony']) {
          _ when !isPaid => null,
          '1' => 3 * 60,
          _ => 24 * 60,
        });
        expect(answer.isCertain, tariff != null);
        checked++;
      }
    }
    expect(checked, 248 * 336);
  });

  test('un emplacement se dessine le long du trottoir', () {
    final curbs = {
      for (final curb in Prague.curbsOf(
        bays: _features(_bays),
        sections: _features(_sections),
      ))
        curb.id: curb,
    };
    var rectangles = 0;
    for (final (fields: row, :lines) in _features(_bays)) {
      final curb = curbs['${row['zps_id']}-0'];
      if (curb == null) continue;
      final corners = lines.single.sublist(1);
      final plane = LocalPlane(corners.first);
      final widest = [
        for (final a in corners)
          for (final b in corners) plane.length([a, b]),
      ].reduce(math.max);
      expect(plane.length(curb.points), closeTo(widest, 3));
      if (corners.length != 4) continue;
      rectangles++;
      final center = LatLng(
        corners.fold(0.0, (sum, corner) => sum + corner.latitude) / 4,
        corners.fold(0.0, (sum, corner) => sum + corner.longitude) / 4,
      );
      expect(plane.length([curb.points[2], center]), lessThan(0.6));
    }
    expect(rectangles, greaterThan(130));
    expect(curbs['2861-0']!.capacity, 8);
    expect(curbs['2861-0']!.isCounted, isTrue);
    final (:fields, :lines) = _features(_bays).first;
    final [empty] = Prague.curbsOf(
      bays: [
        (fields: {...fields, 'ps_zps': '0'}, lines: lines),
      ],
      sections: const [],
    );
    expect(empty.capacity, isNull);
  });

  test('les tarifs du reste de la ville', () {
    CurbAnswer at(CurbRules rules, int day, int hour, [int minute = 0]) =>
        rules.at(DateTime(2026, 12, day, hour, minute));

    // Le plafond de la journée, puis celui de la nuit.
    final capped = _rulesOf(
      '2',
      'Po-Pá 08:00-19:59 50Kč/hod (max. 650 Kč)<br/>'
          'Po-Pá 20:00-05:59 50Kč/hod (max. 50 Kč)',
    )!;
    String? priceAt(CurbRules rules, int day, int hour) =>
        rules.chargeAt(DateTime(2026, 12, day, hour));
    expect(priceAt(capped, 21, 10), '50 CZK /h; max 650 CZK');
    expect(priceAt(capped, 21, 22), '50 CZK /h; max 50 CZK');
    expect(at(capped, 26, 3).permission, CurbPermission.paid);
    expect(at(capped, 26, 7).permission, CurbPermission.free);

    // Le week-end n'est pas gratuit partout.
    final weekend = _rulesOf(
      '2',
      'Po-Čt 00:00-23:59 30Kč/hod<br/>Pá 00:00-16:59 30Kč/hod<br/>'
          'Pá 17:00-23:59 5Kč/hod (max. 720 Kč)<br/>'
          'So 00:00-23:59 5Kč/hod (max. 720 Kč)<br/>'
          'Ne 00:00-16:59 5Kč/hod (max. 720 Kč)<br/>'
          'Ne 17:00-23:59 30Kč/hod',
    )!;
    expect(priceAt(weekend, 25, 16), '30 CZK /h');
    expect(priceAt(weekend, 25, 17), '5 CZK /h; max 720 CZK');
    expect(priceAt(weekend, 27, 16), '5 CZK /h; max 720 CZK');
    expect(priceAt(weekend, 27, 17), '30 CZK /h');

    final morning = _rulesOf(
      '1',
      'Po-Čt 08:00-07:29 40Kč/hod<br/>Pá 08:00-19:59 40Kč/hod<br/>'
          'Ne 20:00-23:59 40Kč/hod',
    )!;
    expect(at(morning, 22, 7, 29).permission, CurbPermission.paid);
    expect(at(morning, 22, 7, 30).permission, CurbPermission.free);

    // Un visiteur reste une heure chez les résidents du centre, trois
    // ailleurs ; un plafond de quatre heures et demie dit autre chose.
    const daily = 'Po-Ne 08:00-05:59 80Kč/hod';
    expect(at(_rulesOf('1', daily, 'P1-0101')!, 21, 10).maxStayMinutes, 60);
    expect(at(_rulesOf('1', daily, 'P10-0101')!, 21, 10).maxStayMinutes, 180);
    final longer = at(
      _rulesOf('1', 'Po-Pá 08:00-05:59 40Kč/hod (max. 180 Kč)')!,
      21,
      10,
    );
    expect(longer.permission, CurbPermission.paid);
    expect(longer.maxStayMinutes, isNull);
    expect(longer.isCertain, isFalse);

    // Quinze minutes au plus : ce prix-là n'est pas celui d'une heure.
    final quick = _rulesOf('3', 'Po-Ne 08:00-19:59 200Kč/hod (max. 50 Kč)')!;
    expect(at(quick, 21, 10).permission, CurbPermission.paid);
    expect(at(quick, 21, 10).isCertain, isFalse);
    expect(priceAt(quick, 21, 10), isNull);
    expect(quick.rawRules, [
      'návštěvnický úsek · Po-Ne 08:00-19:59 200Kč/hod (max. 50 Kč)',
    ]);

    // Un tarif absent ou illisible n'ouvre rien.
    for (final tariff in [null, 'Po-Pá dle značení']) {
      final residents = at(_rulesOf('1', tariff)!, 27, 10);
      expect(residents.permission, CurbPermission.reserved);
      expect(residents.isCertain, isFalse);
      final visitors = at(_rulesOf('3', tariff)!, 27, 10);
      expect(visitors.permission, CurbPermission.paid);
      expect(visitors.isCertain, isFalse);
    }
    expect(_rulesOf('7', daily), isNull);
  });

  group('le statut d’une place', () {
    late List<ParkingSpot> spots;

    setUp(() async {
      spots = await cityAlone(
        const Prague(),
        (request) =>
            json(request.url.path.contains('PARKUSEKY') ? _sections : _bays),
      ).fetchSpots(_namestiMiru);
    });

    ParkingSpot spotOf(String kind, String? tariff) {
      final codes = {
        for (final (fields: row, lines: _) in _features(_sections))
          if (row['tariftext'] == tariff) row['code'],
      };
      final bay = _features(_bays).firstWhere(
        (bay) =>
            bay.fields['typzony'] == kind &&
            codes.contains(bay.fields['tariftab']),
      );
      return spots.singleWhere(
        (spot) => spot.sourceId == 'prg:${bay.fields['zps_id']}-0',
      );
    }

    test('zone bleue : un visiteur paie, trois heures au plus', () {
      final spot = spotOf('1', 'Po-Ne 08:00-05:59 60Kč/hod');
      final evening = curbSpotStatus(spot, _localTime(21, 23));
      expect(
        evening.headline,
        'Payant jusqu’à demain 6\u00A0h · 60\u00A0CZK/h',
      );
      expect(evening.detail, 'Ensuite, gratuit. 3\u00A0h au plus.');
      expect(
        curbSpotStatus(spot, _localTime(27, 7)).headline,
        'Gratuit jusqu’à 8\u00A0h, sauf panneau contraire',
      );
      expect(spot.regime, ParkingRegime.payant);
    });

    test('zone mixte : gratuite pour tous hors de ses heures', () {
      final spot = spotOf('2', 'Po-Pá 08:00-19:59 40Kč/hod');
      expect(
        curbSpotStatus(spot, _localTime(21, 10)).headline,
        'Payant jusqu’à 20\u00A0h · 40\u00A0CZK/h',
      );
      expect(
        curbSpotStatus(spot, _localTime(27, 10)).headline,
        'Gratuit jusqu’à demain 8\u00A0h, sauf panneau contraire',
      );
    });

    test('sans tarif : réservé aux résidents', () {
      final spot = spotOf('1', null);
      final status = curbSpotStatus(spot, _localTime(27, 10));
      expect(status.headline, 'Réservé\u00A0: résidents');
      expect(status.detail, 'Une condition est à lire sur place.');
      expect(spot.regime, ParkingRegime.resident);
    });
  });
}
