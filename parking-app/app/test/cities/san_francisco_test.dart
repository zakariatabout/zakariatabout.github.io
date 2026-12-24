import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/cities/san_francisco.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';

import '../support/cities.dart';
import '../support/osm.dart';

/// Divisadero Street et Grove Street.
const _divisadero = LatLng(37.7757, -122.4377);

/// Vraie réponse de la ville à la demande de l'app, autour de ce carrefour,
/// enregistrée le 24/12/2026.
String _recorded() =>
    utf8.decode(gunzip('test/fixtures/cities/san_francisco.json.gz'));

final List<Json> _rows = (jsonDecode(_recorded()) as List).cast<Json>();

/// Heure de San Francisco (UTC−8 en décembre). Le 21 est un lundi.
DateTime _localTime(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour + 8, minute);

void main() {
  test('une seule demande, pour le quartier', () async {
    final api = cityAlone(const SanFrancisco(), (_) => json('[]'));
    await api.fetchSpots(_divisadero);
    final uri = api.requests.single.url;
    expect(uri.host, 'data.sf.gov');
    expect(uri.path, '/resource/wntw-x37e.json');
    expect(
      uri.queryParameters[r'$where'],
      allOf(
        startsWith("intersects(shape,'POLYGON((-122.4425"),
        contains("'Residential Permit Parking'"),
      ),
    );
    expect(uri.queryParameters[r'$limit'], '20000');
  });

  // La même question posée autrement : à chaque demi-heure de la semaine, les
  // lignes de la ville qui s'appliquent, et la plus stricte d'entre elles.
  test('200 trottoirs, heure par heure, disent ce que dit la ville', () {
    final zones = <String, List<Json>>{};
    for (final row in _rows) {
      zones.putIfAbsent('${row['curb_zone_id']}', () => []).add(row);
    }
    final curbs = {
      for (final curb in SanFrancisco.curbsOf(_rows)) curb.id: curb,
    };
    expect(curbs.keys.toSet(), zones.keys.toSet());

    const names = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
    int minutes(Object? clock) {
      final [hour, minute] = '$clock'.split(':').map(int.parse).toList();
      return clock == '23:59' ? 24 * 60 : hour * 60 + minute;
    }

    CurbPermission permission(Json row) =>
        switch ('${row['policy_category']}') {
          'General Parking' || 'Motorcycle Parking' =>
            double.parse('${row['rate'] ?? 0}') > 0
                ? CurbPermission.paid
                : CurbPermission.free,
          final ban when ban.startsWith('No Parking') =>
            CurbPermission.forbidden,
          'Commercial Loading' ||
          'General Loading' ||
          'Six Wheeled Truck Loading' ||
          'Six Wheeled Truck Parking' => CurbPermission.loadingOnly,
          _ => CurbPermission.reserved,
        };
    const strictness = [
      CurbPermission.free,
      CurbPermission.paid,
      CurbPermission.loadingOnly,
      CurbPermission.reserved,
      CurbPermission.forbidden,
    ];

    final moments = [
      for (var day = 0; day < 7; day++)
        for (var half = 0; half < 48; half++) (day, half * 30 + 29),
    ]..shuffle(math.Random(7));
    var checked = 0;
    for (final MapEntry(key: id, value: rows) in zones.entries) {
      final rules = curbs[id]!.rules;
      for (final (day, minute) in moments) {
        final active = [
          for (final row in rows)
            if ('${row['days_of_week']}'.split(',').contains(names[day]) &&
                minutes(row['time_of_day_start']) <= minute &&
                minutes(row['time_of_day_end']) > minute)
              row,
        ];
        final expected = active.isEmpty
            ? CurbPermission.forbidden
            : active
                  .map(permission)
                  .reduce(
                    (a, b) =>
                        strictness.indexOf(a) > strictness.indexOf(b) ? a : b,
                  );
        final answer = rules.at(
          DateTime(2026, 12, 21 + day, minute ~/ 60, minute % 60),
        );
        expect(
          answer.permission,
          // Livraisons et réservé se valent : l'un des deux est dit.
          active.map(permission).toSet().length > 1
              ? isIn(active.map(permission))
              : expected,
          reason: '$id, ${names[day]} $minute',
        );
        if (expected == CurbPermission.forbidden) {
          expect(answer.permission, CurbPermission.forbidden);
        }
        expect(answer.isCertain, isTrue);
        checked++;
      }
    }
    expect(checked, 200 * 7 * 48);
  });

  group('le statut d’un trottoir', () {
    late List<ParkingSpot> spots;

    setUp(() async {
      spots = await cityAlone(
        const SanFrancisco(),
        (_) => json(_recorded()),
        area: recordedArea('san_francisco', sanFrancisco),
      ).fetchSpots(_divisadero);
    });

    ParkingSpot at(LatLng point, String street) {
      const distance = Distance(roundResult: false);
      return spots
          .where(
            (spot) =>
                spot.streetName == street &&
                spot.regime != ParkingRegime.interdit,
          )
          .reduce(
            (a, b) =>
                distance(a.anchor, point) <= distance(b.anchor, point) ? a : b,
          );
    }

    test('résidentiel : 2 h le jour, et le nettoyage du mardi', () {
      final spot = at(const LatLng(37.776158, -122.436657), 'Grove Street');
      String headline(DateTime time) => curbSpotStatus(spot, time).headline;

      expect(spot.sideLabel, 'Côté nord');
      expect(spot.source!.publisher, 'SFMTA');
      expect(
        headline(_localTime(22, 8, 30)),
        'Interdit jusqu’à 10\u00A0h · nettoyage de la rue',
      );
      expect(headline(_localTime(22, 10, 30)), 'Gratuit · 2\u00A0h au plus');
      expect(
        curbSpotStatus(spot, _localTime(22, 10, 30)).detail,
        'Interdit dès demain 8\u00A0h.',
      );
      // Lundi, le même créneau est interdit pour une autre raison.
      expect(
        headline(_localTime(21, 8, 30)),
        'Stationnement interdit jusqu’à 10\u00A0h',
      );
      // Vendredi soir : lundi matin vient avant les 72 heures de toute la
      // ville.
      expect(headline(_localTime(25, 21)), 'Gratuit jusqu’à lundi 8\u00A0h');
    });

    test('lignes contradictoires, tarif absurde : prudence', () {
      final curb = SanFrancisco.curbsOf(_rows).singleWhere(
        (curb) => curb.id == 'ae680359-d2b3-4d4b-955f-e2111ea7f311',
      );
      // Samedi 13 h : 2 h ou 4 h selon la ligne. Puis, dès 15 h, un tarif de
      // « 2.25 » cent de l'heure.
      final one = curb.rules.at(DateTime(2026, 12, 26, 13));
      expect(one.permission, CurbPermission.paid);
      expect(one.maxStayMinutes, 120);
      expect(curb.rules.chargeAt(DateTime(2026, 12, 26, 13)), r'$2.50 /h');
      expect(curb.rules.chargeAt(DateTime(2026, 12, 26, 16)), isNull);
      // 23 h 59 n'est pas un trou.
      expect(
        curb.rules.at(DateTime(2026, 12, 26, 23, 59)).permission,
        CurbPermission.free,
      );
    });

    test('des rangées, pas des miettes ; aucune place comptée deux fois', () {
      final zones = SanFrancisco.curbsOf(_rows);
      expect(spots.length, lessThan(zones.length));
      int places(Iterable<int?> counts) =>
          counts.nonNulls.fold(0, (sum, count) => sum + count);
      expect(
        places(spots.map((spot) => spot.capacity)),
        places(zones.map((zone) => zone.capacity)),
      );
      // Calculées par la ville d'après la longueur, pas comptées.
      expect(spots.map((spot) => spot.capacitySource).toSet(), {
        ParkingCapacitySource.calculated,
      });
      expect(
        spots.map((spot) => spot.sourceId).toSet(),
        hasLength(spots.length),
      );
    });

    test('les places réservées gardent leur usage', () {
      expect(
        spots.map((spot) => spot.regime).toSet(),
        containsAll([
          ParkingRegime.payant,
          ParkingRegime.gratuit,
          ParkingRegime.moto,
          ParkingRegime.handicap,
          ParkingRegime.velo,
          ParkingRegime.interdit,
        ]),
      );
    });
  });

  test('une période illisible reste écrite', () {
    final [curb] = SanFrancisco.curbsOf([
      {
        'curb_zone_id': 'z',
        'policy_category': 'No Parking Some Time',
        'days_of_week': 'school days',
        'time_of_day_start': '08:00',
        'time_of_day_end': '10:00',
        'shape': {
          'type': 'LineString',
          'coordinates': [
            [-122.4377, 37.7757],
            [-122.4377, 37.7758],
          ],
        },
      },
      {
        'curb_zone_id': 'z',
        'policy_category': 'General Parking',
        'days_of_week': 'mon,tue,wed,thu,fri,sat,sun',
        'time_of_day_start': '00:00',
        'time_of_day_end': '23:59',
        'rate': '0.0',
      },
    ]);
    expect(curb.rules.rawRules, [
      'No Parking Some Time · school days 08:00–10:00',
    ]);
    final answer = curb.rules.at(DateTime(2026, 12, 21, 9));
    expect(answer.isCertain, isFalse);
  });
}
