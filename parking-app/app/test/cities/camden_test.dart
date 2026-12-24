import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/cities/camden.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';
import 'package:parking_app/services/local_plane.dart';

import '../support/cities.dart';
import '../support/osm.dart';

/// Station de métro Camden Town.
const _camdenTown = LatLng(51.5392, -0.1426);

/// Vraie réponse de la ville à la demande de l'app, enregistrée le 24/12/2026.
String _recorded() =>
    utf8.decode(gunzip('test/fixtures/cities/camden.json.gz'));

final List<Json> _rows = (jsonDecode(_recorded()) as List).cast<Json>();

/// Heure de Londres (UTC en décembre). Le 21 est un lundi.
DateTime _localTime(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour, minute);

/// Chaque texte de l'échantillon, lu à l'œil : ses jours (0 pour lundi) et ses
/// heures.
const _week = [0, 1, 2, 3, 4];
const _all = [..._week, 5, 6];
const _meanings = <String, List<(List<int>, List<(double, double)>)>>{
  'at any time': [
    (_all, [(0, 24)]),
  ],
  'mon-fri 08:30-18:00': [
    (_week, [(8.5, 18)]),
  ],
  'mon-fri 08:30-18:30': [
    (_week, [(8.5, 18.5)]),
  ],
  'mon-sat 08:30-18:30': [
    ([..._week, 5], [(8.5, 18.5)]),
  ],
  'mon-fri 08:30-18:30, sat 08:30-13:30': [
    (_week, [(8.5, 18.5)]),
    ([5], [(8.5, 13.5)]),
  ],
  'mon-fri 08:30-18:30, sat 09:30-17:30': [
    (_week, [(8.5, 18.5)]),
    ([5], [(9.5, 17.5)]),
  ],
  'mon-fri 08:30-18:30, sat-sun 09:30-17:30': [
    (_week, [(8.5, 18.5)]),
    ([5, 6], [(9.5, 17.5)]),
  ],
  'mon-fri 08:30-23:00, sat-sun 09:30-23:00': [
    (_week, [(8.5, 23)]),
    ([5, 6], [(9.5, 23)]),
  ],
  'mon-fri 08:30-23:00 & sat-sun at any time': [
    (_week, [(8.5, 23)]),
    ([5, 6], [(0, 24)]),
  ],
};

/// Places que la ville rend à tous, sans payer, hors de leurs heures.
const _open = {
  'paid-for': CurbPermission.paid,
  'paid-for / permit holders': CurbPermission.paid,
  'paid-for / resident permit holders': CurbPermission.paid,
  'paid-for (solo motorcycles only)': CurbPermission.paid,
  'permit holders only': CurbPermission.reserved,
  'resident permit holders only': CurbPermission.reserved,
};

/// Usages dont elle ne dit pas ce qu'ils deviennent ensuite.
const _closed = {
  'loading': CurbPermission.loadingOnly,
  'loading / parking': CurbPermission.loadingOnly,
  'electric vehicle recharging': CurbPermission.chargingOnly,
  'solo motorcycles': CurbPermission.allowed,
  'permit holders ev charging only': CurbPermission.reserved,
  'disabled (blue badge)': CurbPermission.reserved,
  'disabled (dedicated)': CurbPermission.reserved,
  'car club': CurbPermission.reserved,
  'cycle hire': CurbPermission.reserved,
  'dockless bike hire': CurbPermission.reserved,
  'free (bicycles)': CurbPermission.reserved,
  'free (buses)': CurbPermission.reserved,
  'taxi rank': CurbPermission.reserved,
  'ambulance': CurbPermission.reserved,
  'police': CurbPermission.reserved,
  'trader': CurbPermission.reserved,
  'trader / permit holders': CurbPermission.reserved,
};

/// Emplacement qui n'a qu'un usage et qu'un horaire : le premier de ce genre.
CityCurb _first(String type, String hours) {
  final row = _rows.firstWhere(
    (row) =>
        row['restriction_type'] == type && row['times_of_operation'] == hours,
  );
  return Camden.curbsOf([row]).single;
}

void main() {
  test('une seule demande, pour le quartier', () async {
    final api = cityAlone(const Camden(), (_) => json('[]'));
    await api.fetchSpots(_camdenTown);
    final uri = api.requests.single.url;
    expect(uri.host, 'opendata.camden.gov.uk');
    expect(uri.path, '/resource/7hiv-3r9k.json');
    expect(
      uri.queryParameters[r'$where'],
      'within_box(location,51.54260,-0.14878,51.53540,-0.13722)',
    );
    // Le prix change avec le véhicule : il n'est pas demandé.
    expect(uri.queryParameters[r'$select'], isNot(contains('tariff')));
  });

  test('chaque emplacement, heure par heure, dit ce que dit la ville', () {
    final curbs = Camden.curbsOf(_rows);
    expect(curbs.map((curb) => curb.id), [
      for (final row in _rows) row['unique_identifier'],
    ]);

    var checked = 0;
    for (final (index, curb) in curbs.indexed) {
      final row = _rows[index];
      final type = '${row['restriction_type']}';
      final text = '${row['times_of_operation']}';
      for (var half = 0; half < 7 * 48; half++) {
        final day = half ~/ 48;
        final hour = (half % 48) / 2;
        final answer = curb.rules.at(
          DateTime(2026, 12, 21 + day, hour.floor(), half.isOdd ? 59 : 29),
        );
        final isInHours = _meanings[text]?.any(
          (period) =>
              period.$1.contains(day) &&
              period.$2.any((span) => hour >= span.$1 && hour < span.$2),
        );
        expect(
          answer.permission,
          _closed[type] ?? (isInHours! ? _open[type]! : CurbPermission.free),
          reason: '${curb.id}, $type, $text, jour $day, $hour h',
        );
        expect(
          answer.isCertain,
          _open.containsKey(type) || text == 'at any time',
        );
        expect(answer.maxStay, switch (row['maximum_stay']) {
          '2 hours' when answer.permission == CurbPermission.paid => '2\u00A0h',
          '4 hours' when answer.permission == CurbPermission.paid => '4\u00A0h',
          _ => null,
        });
        checked++;
      }
    }
    expect(checked, 279 * 336);
  });

  test('le bord d’un emplacement, sans le contour que la ville dessine', () {
    for (final (index, curb) in Camden.curbsOf(_rows).indexed) {
      final outline = linesOf(
        jsonDecode('${_rows[index]['epsg_4326_geojson_geometry']}'),
      ).expand((line) => line);
      // Une place en épi, ou en bataille, a cinq mètres de profondeur.
      for (final point in outline) {
        expect(
          LocalPlane(point).footOn(curb.points).distance,
          lessThan(6),
          reason: curb.id,
        );
      }
      expect(curb.points.length, greaterThan(1));
    }
    // Dix places à la suite : cinquante mètres, sans les deux bouts du contour.
    final row = _rows.firstWhere(
      (row) => row['unique_identifier'] == '46048140',
    );
    final [arlington] = Camden.curbsOf([row]);
    expect(arlington.capacity, 10);
    expect(
      LocalPlane(arlington.points.first).length(arlington.points),
      closeTo(50.5, 0.5),
    );
    expect(
      Camden.curbsOf([
        {...row, 'epsg_4326_geojson_geometry': '{"type":'},
      ]),
      isEmpty,
    );
  });

  group('le statut d’une place', () {
    late List<ParkingSpot> spots;

    setUp(() async {
      spots = await cityAlone(
        const Camden(),
        (_) => json(_recorded()),
      ).fetchSpots(_camdenTown);
    });

    ParkingSpot spotOf(String type, String hours) {
      final curb = _first(type, hours);
      return spots.singleWhere((spot) => spot.sourceId == 'camden:${curb.id}');
    }

    test('payante aux heures dites, puis ouverte à tous', () {
      final spot = spotOf('paid-for', 'mon-fri 08:30-18:30, sat 08:30-13:30');
      final monday = curbSpotStatus(spot, _localTime(21, 10));
      expect(monday.headline, 'Payant jusqu’à 18\u00A0h\u00A030');
      expect(monday.detail, 'Ensuite, gratuit. 2\u00A0h au plus.');
      expect(
        curbSpotStatus(spot, _localTime(26, 14)).headline,
        'Gratuit jusqu’à lundi 8\u00A0h\u00A030, sauf panneau contraire',
      );
      expect(spot.rules!.charge, isNull);
      expect(spot.rules!.mentionsHolidays, isTrue);
    });

    test('à résidents : fermée aux visiteurs le temps dit', () {
      final spot = spotOf(
        'resident permit holders only',
        'mon-fri 08:30-23:00 & sat-sun at any time',
      );
      expect(
        curbSpotStatus(spot, _localTime(21, 10)).headline,
        'Réservé\u00A0: résidents jusqu’à 23\u00A0h',
      );
      // Du samedi au dimanche, sans interruption.
      expect(
        curbSpotStatus(spot, _localTime(26, 12)).headline,
        'Réservé\u00A0: résidents jusqu’à demain minuit',
      );
    });

    test('livraisons : la ville ne dit pas ce qui suit leurs heures', () {
      final spot = spotOf('loading', 'mon-fri 08:30-18:00');
      final evening = curbSpotStatus(spot, _localTime(21, 20));
      expect(evening.headline, 'Livraisons uniquement');
      expect(evening.detail, 'Une condition est à lire sur place.');
      expect(spot.rules!.rawRules, ['mon-fri 08:30-18:00']);
    });

    test('la place d’une seule personne handicapée n’est pas à toutes', () {
      final spot = spotOf('disabled (dedicated)', 'at any time');
      expect(spot.regime, isNot(ParkingRegime.handicap));
      expect(
        curbSpotStatus(
          spot,
          _localTime(21, 10),
          hasDisabledPermit: true,
        ).access,
        CurbSpotAccess.reserved,
      );
    });
  });

  test('les textes de tout l’arrondissement', () {
    const texts = {
      'mon - fri 08:30-18:30 & sat 08:30-11:00':
          'Mo-Fr 08:30-18:30,Sa 08:30-11:00',
      'mon-fri 08:00-09:00 & 15:00-17:00': 'Mo-Fr 08:00-09:00,15:00-17:00',
      'mon, tue, wed, fri 08:30-18:30': 'Mo,Tu,We,Fr 08:30-18:30',
      'mon & tues 08:30-18:30, wed-fri 15:00-18:30':
          'Mo,Tu 08:30-18:30,We-Fr 15:00-18:30',
      'mon-fri 10:00 - 16:00 & 19:00 - 23:00, sat & sun 09:30-23:00':
          'Mo-Fr 10:00-16:00,19:00-23:00,Sa,Su 09:30-23:00',
      'Mon-Wed, Fri & Sun at any time and Thur & Sat 18:00-07:00':
          'Mo-We,Fr,Su 00:00-24:00,Th,Sa 18:00-07:00',
      'mon-sun 19:00- 11:00': 'Mo-Su 19:00-11:00',
      'mon-fri 08:30-18:30 except match days': null,
      'N/A': null,
      null: null,
    };
    expect({for (final text in texts.keys) text: Camden.hoursIn(text)}, texts);
  });

  test('horaire illisible, usage nouveau : jamais « gratuit »', () {
    CurbAnswer sunday(Json changes) => Camden.curbsOf([
      {
        ..._rows.firstWhere((row) => row['restriction_type'] == 'paid-for'),
        'times_of_operation': 'mon-fri 08:30-18:30',
        ...changes,
      },
    ]).single.rules.at(DateTime(2026, 12, 27, 10));

    expect(sunday({}).permission, CurbPermission.free);
    const match = 'mon-fri 08:30-18:30 & match days';
    expect(
      sunday({'times_of_operation': match}).permission,
      CurbPermission.paid,
    );
    expect(sunday({'times_of_operation': match}).isCertain, isFalse);
    expect(
      sunday({'times_of_operation': null}).permission,
      CurbPermission.paid,
    );
    expect(
      sunday({'restriction_type': 'paid-for / new use'}).permission,
      CurbPermission.reserved,
    );
    // Livraisons et visiteurs payants se partagent la journée, sans que la
    // ville dise laquelle des deux listes d'heures est à qui.
    expect(
      sunday({'restriction_type': 'loading / paid-for'}).permission,
      CurbPermission.loadingOnly,
    );
  });
}
