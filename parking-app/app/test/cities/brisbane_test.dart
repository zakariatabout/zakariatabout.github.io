import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/cities/brisbane.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';

import '../support/cities.dart';
import '../support/osm.dart';

/// King George Square.
const _center = LatLng(-27.4685, 153.0236);

/// Vraie réponse de la ville, enregistrée le 24/12/2026, à la demande de l'app
/// élargie à 1,2 km : ses parcmètres sont peu nombreux.
String _recorded() =>
    utf8.decode(gunzip('test/fixtures/cities/brisbane.json.gz'));

final List<Json> _rows = (jsonDecode(_recorded()) as List).cast<Json>();

/// Heure de Brisbane (UTC+10 toute l'année). Le 21 est un lundi.
DateTime _localTime(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour - 10, minute);

/// Les heures payantes, lues à l'œil. W : du lundi au vendredi ; S, U :
/// samedi, dimanche ; E : les deux ; A : tous les jours. Null : illisible.
const Map<String, String?> _paid = {
  'MON-FRI|7AM-7PM': 'W7-19',
  '7 DAYS|7AM-7PM,7PM-10PM(MON-FRI),7AM-7PM(SAT,SUN)': 'W7-22 E7-19',
  'MON-FRI|8AM-5PM': 'W8-17',
  'MON-FRI|9AM-4PM': 'W9-16',
  '7 DAYS|7PM-10PM MON-FRI, 7AM-7PM SAT-SUN': 'W19-22 E7-19',
  '7 DAYS|9AM-4PM,7PM-10PM(MON-FRI),7AM-7PM(SAT,SUN)': 'W9-16 W19-22 E7-19',
  '7 DAYS|7AM-4PM,7PM-10PM(MON-FRI),7AM-7PM(SAT,SUN)': 'W7-16 W19-22 E7-19',
  'MON-FRI|8AM-4PM': 'W8-16',
  'MON-FRI|9AM-5:30PM': 'W9-17.5',
  '7 DAYS|9AM-3PM,7PM-10PM(MON-FRI),7AM-7PM(SAT,SUN)': 'W9-15 W19-22 E7-19',
  'MON-FRI|11AM-2PM,7PM-10PM(MON-FRI)': 'W11-14 W19-22',
  'MON-FRI|7AM-4PM': 'W7-16',
  '7 DAYS|11AM-2PM,7PM-10PM(MON-FRI),7AM-7PM(SAT,SUN)': 'W11-14 W19-22 E7-19',
  '7 DAYS|7AM-10PM MON-FRI, 7AM-7PM SAT-SUN': 'W7-22 E7-19',
  '7 DAYS|7PM-10PM(MON-FRI),7AM-7PM(SAT,SUN)': 'W19-22 E7-19',
  '7 DAYS|7PM-10PM (MON-FRI) & 7AM-7PM SAT-SUN': 'W19-22 E7-19',
  '7 DAYS|10AM-2PM, 7PM-10PM(MON-FRI),7AM-7PM(SAT,SUN)': 'W10-14 W19-22 E7-19',
  '7 DAYS|9AM-7PM,7PM-10PM(MON-FRI),7AM-7PM(SAT,SUN)': 'W9-22 E7-19',
  '7 DAYS|7AM-7PM MON-FRI 4P SAT-SUN 7AM-7PM 12P': null,
  'MON-FRI|9AM-2PM & 4PM-7PM': 'W9-14 W16-19',
  'MON-FRI|10AM-3PM': 'W10-15',
  'MON-FRI|9AM-7PM': 'W9-19',
  'MON-FRI|9AM-6PM': 'W9-18',
  'MON-FRI|8AM-5:30PM': 'W8-17.5',
  '7 DAYS|7AM-3PM,7PM-10PM(MON-FRI),7AM-7PM(SAT,SUN)': 'W7-15 W19-22 E7-19',
  '7 DAYS|9AM-2PM & 7PM-10PM MON-FRI, 7AM-7PM SAT-SUN': 'W9-14 W19-22 E7-19',
  'MON-SAT|7PM-10PM MON-FRI, 7AM-7PM SAT': 'W19-22 S7-19',
  '7 DAYS|7AM-7PM(MON-FRI),7AM-7PM(SAT,SUN)': 'A7-19',
  '7 DAYS|7AM-3PM, 7-10PM MON-FRI, 7AM-7PM SAT-SUN': 'W7-15 W19-22 E7-19',
  'MON-FRI|7PM-10PM MON-FRI': 'W19-22',
  '7 DAYS|11AM-2PM,7PM-10PM(MON-FRI) & 7AM-7PM SAT-SUN': 'W11-14 W19-22 E7-19',
  '7 DAYS|10AM-3PM & 7-10PM M-FRI, 7AM-7PM SAT-SUN': 'W10-15 W19-22 E7-19',
  '7 DAYS|7AM-4PM & 6PM-10PM MON-FRI, 7AM-7PM SAT-SUN': 'W7-16 W18-22 E7-19',
  '7 DAYS|9AM-3PM & 6PM-10PM MON-FRI, 7AM-7PM SAT-SUN': 'W9-15 W18-22 E7-19',
  '7 DAYS|4PM-10PM (MON-FRI) & 7AM-7PM SAT-SUN': 'W16-22 E7-19',
};

/// Les restrictions, lues à l'œil. n : interdit ; l : livraisons ; b : bus ;
/// t : taxis ; X : du lundi au samedi ; « * » : tout le reste du temps.
const Map<String, String?> _restricted = {
  'NONE': '',
  'NIL': '',
  'CLEARWAY 7AM-9AM,4PM-7PM MON-FRI TOWAWAY': 'nW7-9 nW16-19',
  'CLEARWAY 4PM-7PM MON-FRI TOWAWAY': 'nW16-19',
  'NO STOPPING 4PM-6PM MON-FRI': 'nW16-18',
  'CLEARWAY 7AM-9AM MON-FRI TOWAWAY': 'nW7-9',
  'LOADING ZONE 5AM-7PM MON-FRI': 'lW5-19',
  'BUS ZONE 4PM-7PM MON-FRI': 'bW16-19',
  'CLEARWAY 7AM-11AM,2PM-7PM MON-FRI TOWAWAY': 'nW7-11 nW14-19',
  'NO STOPPING 7AM-9AM MON-FRI': 'nW7-9',
  'NO STOPPING 7AM-9AM,BUS ZONE 3PM-7PM MON-FRI': 'nW7-9 bW15-19',
  'BUS ZONE 6AM-7PM MON-FRI TOWAWAY': 'bW6-19',
  'NO STOPPING 4PM-7PM MON-FRI': 'nW16-19',
  'TAXI ZONE ALL OTHER TIMES': 't*',
  'C/WAY 7AM-10AM,2PM-7PM MON-FRI, LZ ALL OTHER TIMES': 'nW7-10 nW14-19 l*',
  'BUS ZONE 6AM-9AM & 3PM-7PM MON-FRI': 'bW6-9 bW15-19',
  'C/W 7-11AM,2-7PM MON-SAT TOWAWAY': 'nX7-11 nX14-19',
  'CLEARWAY 7AM-11AM,2PM-7PM MON-SAT TOWAWAY': 'nX7-11 nX14-19',
  'C/WAY 7-9AM & 4-7PM M-F TOWAWAY': 'nW7-9 nW16-19',
  'N/S 7-9 AM, BUS ZONE 4-7 PM MON-FRI, LZ AOT': 'nW7-9 bW16-19 l*',
  'NONE/SPECIAL TMP - NO STOPPING - AUTH VEHICLE EXC': null,
  'CLEARWAY 7AM-9AM,4PM-6PM MON-FRI TOWAWAY': 'nW7-9 nW16-18',
  'LOADING ZONE 7AM-9AM & 2PM-4PM SCHOOL DAYS ONLY': null,
  '30MIN FREE PARKING 6AM-10AM,3PM-5PM MON-FRI': null,
  'NO STOPPING 7AM-9AM,4PM-6PM MON-FRI TOWAWAY': 'nW7-9 nW16-18',
  'JAZZ CLUB AUTHORISED VEHICLES EXCEPTED 5:30PM-12AM': null,
  'BUS ZONE 3PM-7PM MON-FRI': 'bW15-19',
  'CLEARWAY 7AM-9AM & 4PM-7PM MON-FRI TOWAWAY': 'nW7-9 nW16-19',
  'C/WAY 7-11AM & 2-7PM, LOAD ZONE 11AM-2PM MON-FRI': 'nW7-11 nW14-19 lW11-14',
  'C/WAY & N/S 7AM-7PM MON-FRI TOWAWAY': 'nW7-19',
  'C/WAY & LZ 7AM-7PM MON-FRI TOWAWAY': 'nW7-19',
  'C/WAY 7-9AM & 4-7PM M-F TOWAWAY, LZ 9AM-4PM M-F': 'nW7-9 nW16-19 lW9-16',
  'C/WAY 7AM-9AM, 4PM-7PM & LZ 9AM-4PM MON-FRI': 'nW7-9 nW16-19 lW9-16',
  'LOADING ZONE 7AM-7PM MON-FRI': 'lW7-19',
  'NO STOPPING 7AM-9AM, 2PM-7PM MON-FRI': 'nW7-9 nW14-19',
  'LOADING ZONE 5AM-7PM MON-FRI & SUN': 'lW5-19 lU5-19',
  'LZ 5AM-3PM M-F, BZ 3PM-7PM M-F & 12:30AM-6AM S-S': 'lW5-15 bW15-19 bE0.5-6',
  'NO STOPPING 3PM-7PM MON-FRI': 'nW15-19',
  'C/W 7-11AM,2-7PM & LZ 11AM-2PM MON-SAT TOWAWAY': 'nX7-11 nX14-19 lX11-14',
  'NO STOPPING 3PM-7PM MON-FRI, LZ AOT': 'nW15-19 l*',
  'BZ 6-10AM & 2:30-7PM M-FRI & LZ all other times': 'bW6-10 bW14.5-19 l*',
  'NO STOPPING 6-10AM & 3-7PM MON-FRI & TAXI AOT': 'nW6-10 nW15-19 t*',
  'C/WAY 7AM-11AM, 2PM-7PM MON-SAT TOWAWAY': 'nX7-11 nX14-19',
  'BUS ZONE 4PM-6PM MON-FRI TOWAWAY': 'bW16-18',
  'LOADING ZONE 7AM-9AM & 3PM-6PM MON-FRI': 'lW7-9 lW15-18',
  'LOADING ZONE 5AM-4PM MON-FRI': 'lW5-16',
  'NO STOPPING 7AM-9AM & LOADING ZONE 9AM-7PM MON-FRI': 'nW7-9 lW9-19',
};

const _days = {
  'W': [0, 1, 2, 3, 4],
  'X': [0, 1, 2, 3, 4, 5],
  'S': [5],
  'U': [6],
  'E': [5, 6],
  'A': [0, 1, 2, 3, 4, 5, 6],
};

/// Vrai si « W7-19 » vaut ce jour-là, à cette heure.
bool _isOn(String period, int day, double hour) {
  final [from, to] = period.substring(1).split('-').map(double.parse).toList();
  return _days[period[0]]!.contains(day) && hour >= from && hour < to;
}

void main() {
  test('une seule demande, pour le quartier', () async {
    final api = cityAlone(const Brisbane(), (_) => json('[]'));
    await api.fetchSpots(_center);
    final uri = api.requests.single.url;
    expect(uri.host, 'data.brisbane.qld.gov.au');
    expect(uri.path, contains('/brisbane-parking-meters/'));
    expect(
      uri.queryParameters['where'],
      'in_bbox(geo_point_2d,-27.47260,153.01995,-27.46540,153.02805) '
      'and veh_bays_int>0',
    );
  });

  // Les parcmètres lus à l'œil d'un côté, l'app de l'autre.
  test('310 parcmètres, heure par heure, disent ce qu’ils affichent', () {
    final curbs = {for (final curb in Brisbane.curbsOf(_rows)) curb.id: curb};
    expect(curbs, hasLength(310));
    var checked = 0;
    for (final row in _rows) {
      final time = '${row['operational_day']}|${row['operational_time']}';
      final restrictions = '${row['restrictions'] ?? 'NONE'}';
      expect(_paid, contains(time));
      expect(_restricted, contains(restrictions));
      final paid = _paid[time]?.split(' ');
      final uses = _restricted[restrictions]
          ?.split(' ')
          .where((use) => use.isNotEmpty);
      final rules = curbs['${row['meter_no']}']!.rules;
      for (var half = 0; half < 7 * 48; half++) {
        final (day, hour) = (half ~/ 48, half % 48 / 2);
        final wall = DateTime(2026, 12, 21 + day, 0, half % 48 * 30 + 29);
        final answer = rules.at(wall);
        final reason = '$time, $restrictions, jour $day, $hour h';
        if (paid == null || uses == null) {
          expect(answer.isCertain, isFalse, reason: reason);
          continue;
        }
        final now = [
          for (final use in uses)
            if (!use.endsWith('*') && _isOn(use.substring(1), day, hour))
              use[0],
        ];
        final isPaid = paid.any((period) => _isOn(period, day, hour));
        final else_ = [
          for (final use in uses)
            if (use.endsWith('*')) use[0],
        ];
        final expected = now.contains('n')
            ? 'n'
            : now.firstOrNull ?? (isPaid ? '\$' : else_.firstOrNull ?? '');
        expect(answer.permission, switch (expected) {
          'n' => CurbPermission.forbidden,
          'l' => CurbPermission.loadingOnly,
          'b' || 't' => CurbPermission.reserved,
          r'$' => CurbPermission.paid,
          _ => CurbPermission.free,
        }, reason: reason);
        expect(answer.isCertain, isTrue, reason: reason);
        if (expected == r'$') {
          final rate =
              row[day < 5 && hour < 19 ? 'tar_rate_weekday' : 'tar_rate_ah_we'];
          final isWeekday = day < 5 && hour < 19;
          final cap = switch (row['max_cap_chg']) {
            '18.25' when isWeekday => r'; max A$18.25',
            '18.25/14.25' => isWeekday ? r'; max A$18.25' : r'; max A$14.25',
            _ => '',
          };
          final free = '${row['tar_zone']}'.contains('15 min free')
              ? '; 15 minutes free'
              : '';
          expect(
            rules.chargeAt(wall),
            rate == null
                ? isNull
                : 'A\$${double.parse('$rate').toStringAsFixed(2)} /h$free$cap',
            reason: reason,
          );
          expect(
            answer.maxStayMinutes,
            int.parse('${row['max_stay_hrs']}'.split('P').first) * 60,
            reason: reason,
          );
        }
        checked++;
      }
    }
    expect(checked, 305 * 7 * 48);
  });

  test('les statuts se lisent en français', () async {
    final spots = await cityAlone(
      const Brisbane(),
      (_) => json(_recorded()),
    ).fetchSpots(_center);
    expect(spots, hasLength(310));
    final row = _rows.firstWhere(
      (row) =>
          row['operational_time'] == '9AM-4PM' &&
          row['restrictions'] == 'CLEARWAY 7AM-9AM,4PM-7PM MON-FRI TOWAWAY' &&
          row['tar_rate_weekday'] == 6.85,
    );
    final spot = spots.singleWhere(
      (spot) => spot.sourceId == 'bne:${row['meter_no']}',
    );
    expect(spot.capacity, row['veh_bays_int']);
    expect(spot.source!.notice, '© Brisbane City Council 2026');
    String headline(DateTime time) => curbSpotStatus(spot, time).headline;
    expect(
      headline(_localTime(22, 10)),
      'Payant jusqu’à 16\u00A0h · 6,85\u00A0A\$/h',
    );
    expect(
      curbSpotStatus(spot, _localTime(22, 10)).detail,
      contains('15\u00A0min gratuites.'),
    );
    expect(
      headline(_localTime(22, 17)),
      'Stationnement interdit jusqu’à 19\u00A0h',
    );
    expect(
      headline(_localTime(26, 12)),
      'Gratuit jusqu’à lundi 7\u00A0h, sauf panneau contraire',
    );
  });

  group('un parcmètre tordu', () {
    final sample = _rows.firstWhere(
      (row) =>
          row['operational_time'] == '7AM-7PM' &&
          row['restrictions'] == 'NONE' &&
          row['tar_rate_weekday'] == 6.85,
    );
    CurbRules rulesOf(Json changes) => Brisbane.curbsOf([
      {...sample, ...changes},
    ]).single.rules;
    final noon = DateTime(2026, 12, 22, 12);
    final night = DateTime(2026, 12, 22, 23);

    test('des heures illisibles : payant, à lire sur place', () {
      for (final changes in <Json>[
        {'operational_time': '7AM-7PM SCHOOL TERM'},
        {'operational_time': 'DAY AND NIGHT'},
        {'operational_time': '7PM-7AM'},
        {'operational_time': null},
        {'operational_time': 'MON-FRI'},
        {'operational_day': 'WEEKDAYS'},
        // Le samedi, un parcmètre du lundi au vendredi ?
        {'operational_time': '7AM-7PM MON-SAT'},
      ]) {
        for (final time in [noon, night]) {
          final answer = rulesOf(changes).at(time);
          expect(answer.permission, CurbPermission.paid, reason: '$changes');
          expect(answer.isCertain, isFalse, reason: '$changes');
        }
      }
    });

    test('une restriction illisible reste écrite', () {
      const text = 'MARKET DAYS 5AM-2PM';
      final rules = rulesOf({'restrictions': text});
      expect(rules.at(noon).isCertain, isFalse);
      expect(rules.rawRules, [text]);
    });

    test('deux jours séparés par une virgule : ces deux jours seulement', () {
      final rules = rulesOf({
        'operational_day': '7 DAYS',
        'operational_time': '7AM-7PM(MON,WED)',
      });
      CurbPermission on(int day) =>
          rules.at(DateTime(2026, 12, day, 12)).permission;
      expect(on(21), CurbPermission.paid);
      expect(on(22), CurbPermission.free);
      expect(on(23), CurbPermission.paid);
    });

    test('un tarif nul ou absent n’est pas montré', () {
      for (final rate in [0, null]) {
        final rules = rulesOf({'tar_rate_weekday': rate});
        expect(rules.at(noon).permission, CurbPermission.paid);
        expect(rules.chargeAt(noon), isNull);
      }
    });

    test('un parcmètre répété ne compte qu’une fois', () {
      expect(Brisbane.curbsOf([sample, sample]), hasLength(1));
    });
  });
}
