import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/cities/vancouver.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';

import '../support/cities.dart';
import '../support/osm.dart';

/// Vancouver City Centre, au coin de Granville et de West Georgia Street.
const _granville = LatLng(49.2827, -123.1187);

/// Vraie réponse de la ville à la demande de l'app, autour de ce carrefour,
/// enregistrée le 24/12/2026.
String _recorded() =>
    utf8.decode(gunzip('test/fixtures/cities/vancouver.json.gz'));

final List<Json> _rows = (jsonDecode(_recorded()) as List).cast<Json>();

/// Heure de Vancouver (UTC−7 toute l'année depuis 2026). Le 21 est un lundi.
DateTime _localTime(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour + 7, minute);

/// Un parcmètre du quartier, avec d'autres valeurs que les siennes.
CurbRules _rulesOf(Json changes) => Vancouver.curbsOf([
  {
    ..._rows.firstWhere((row) => row['meter_id'] == '201001'),
    'vehicle_type': 'Any Vehicle',
    ...changes,
  },
]).single.rules;

void main() {
  test('une seule demande : les parcmètres en service', () async {
    final api = cityAlone(const Vancouver(), (_) => json('[]'));
    await api.fetchSpots(_granville);
    final uri = api.requests.single.url;
    expect(uri.host, 'opendata.vancouver.ca');
    expect(uri.path, endsWith('/datasets/parking-meters/exports/json'));
    expect(
      uri.queryParameters['where'],
      allOf(
        startsWith('service_status="In Service" and '),
        contains(
          'in_bbox(geo_point_2d,49.27940,-123.12451,49.28660,-123.11349)',
        ),
      ),
    );
    expect(
      uri.queryParameters['select']!.split(',').toSet(),
      _rows.first.keys.toSet(),
    );
  });

  // La même question posée autrement : à chaque demi-heure de la semaine, les
  // colonnes de la ville qui valent à cet instant, et la plus stricte.
  test('151 parcmètres, heure par heure, disent ce que dit la ville', () {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    double clock(String text) {
      if (text == 'Noon') return 12;
      if (text == 'Midnight') return 24;
      final [hour, minute] = text.substring(0, text.length - 2).split(':');
      final isAfternoon = text.endsWith('pm') && hour != '12';
      return int.parse(hour) + (isAfternoon ? 12 : 0) + int.parse(minute) / 60;
    }

    bool isOn(String days, int day) {
      if (days == '7 Days a Week') return true;
      final [first, last] = days.split('-').map(names.indexOf).toList();
      return first <= day && day <= last;
    }

    /// Vrai si la période vaut, le jour même ou depuis la veille au soir.
    bool covers(Object? days, Object? time, int day, double hour) {
      if (time == null) return false;
      final [from, to] = '$time'.split(' to ').map(clock).toList();
      if (from < to) return isOn('$days', day) && from <= hour && hour < to;
      return isOn('$days', day) && from <= hour ||
          isOn('$days', (day + 6) % 7) && hour < to;
    }

    final curbs = {for (final curb in Vancouver.curbsOf(_rows)) curb.id: curb};
    expect(curbs, hasLength(151));
    final moments = [
      for (var day = 0; day < 7; day++)
        for (var half = 0; half < 48; half++)
          for (final minute in [0, 29]) (day, half * 30 + minute),
    ]..shuffle(math.Random(7));
    final said = <CurbPermission, int>{};
    for (final row in _rows) {
      final rules = curbs['${row['meter_id']}']!.rules;
      for (final (day, minute) in moments) {
        final hour = minute / 60;
        final slot = hour >= 9 && hour < 18
            ? '9am_6pm'
            : hour >= 18 && hour < 22
            ? '6pm_10pm'
            : null;
        final isRush = [
          'am_rush_hours',
          'pm_rush_hours',
        ].any((column) => covers('7 Days a Week', row[column], day, hour));
        final zone =
            covers(
              row['prohibition_1_days'],
              row['prohibition_1_time'],
              day,
              hour,
            )
            ? row['prohibition_1_zone']
            : null;
        final expected = isRush || zone == 'NO STOPPING'
            ? CurbPermission.forbidden
            : zone == 'CVLZ' || zone == 'LOADING ZONE'
            ? CurbPermission.loadingOnly
            : zone != null
            ? CurbPermission.reserved
            : slot != null
            ? CurbPermission.paid
            : CurbPermission.free;
        final wall = DateTime(2026, 12, 21 + day, minute ~/ 60, minute % 60);
        final answer = rules.at(wall);
        final reason = '${row['meter_id']}, ${names[day]} $minute';
        expect(answer.permission, expected, reason: reason);
        expect(
          answer.isCertain,
          row['time_limit_override'] == 'No' &&
              row['prohibition_override'] == 'No',
          reason: reason,
        );
        if (expected == CurbPermission.paid) {
          expect(rules.chargeAt(wall), '${row['rate_$slot']} /h');
          final limit = day > 4
              ? row['time_limit_weekend_$slot']
              : row['time_limit_$slot'];
          expect(answer.maxStayMinutes, switch (limit) {
            '2 Hr' => 120,
            '3 Hr' => 180,
            '4 Hr' => 240,
            'No Time Limit' => null,
            final other => fail('Durée nouvelle : $other'),
          }, reason: reason);
        }
        said.update(expected, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    expect(said.values.reduce((a, b) => a + b), 151 * 7 * 48 * 2);
    expect(said.keys, hasLength(5));
  });

  group('le statut d’un parcmètre', () {
    late List<ParkingSpot> spots;

    setUp(() async {
      spots = await cityAlone(
        const Vancouver(),
        (_) => json(_recorded()),
      ).fetchSpots(_granville);
    });

    CurbSpotStatus status(
      String meter,
      DateTime time, {
      TariffVehicle vehicle = TariffVehicle.car,
    }) => curbSpotStatus(
      spots.singleWhere((spot) => spot.sourceId == 'vancouver:$meter'),
      time,
      vehicle: vehicle,
    );

    test('deux heures de pointe, et les livraisons entre les deux', () {
      expect(
        status('600540', _localTime(21, 9, 10)).headline,
        'Stationnement interdit jusqu’à 9\u00A0h\u00A030',
      );
      expect(
        status('600540', _localTime(21, 10)).headline,
        'Livraisons jusqu’à 15\u00A0h',
      );
      expect(
        status('600540', _localTime(21, 17)).headline,
        'Stationnement interdit jusqu’à 18\u00A0h',
      );
      expect(
        status('600540', _localTime(21, 19)).headline,
        'Payant jusqu’à 22\u00A0h · 4\u00A0\$/h',
      );
      // Dimanche, la zone de livraison redevient payante.
      expect(
        status('600540', _localTime(27, 10)).headline,
        'Payant jusqu’à 15\u00A0h · 6,50\u00A0\$/h',
      );
      expect(
        status('600540', _localTime(21, 23)).headline,
        'Gratuit jusqu’à demain 7\u00A0h, sauf panneau contraire',
      );
    });

    test('le soir, la dépose de passagers dure jusqu’au lendemain', () {
      expect(
        status('6507EPZ', _localTime(22, 1)).headline,
        'Réservé\u00A0: dépose de passagers jusqu’à 2\u00A0h',
      );
      expect(
        status('6507EPZ', _localTime(22, 2)).headline,
        'Gratuit jusqu’à 9\u00A0h, sauf panneau contraire',
      );
    });

    test('motos, cartes de stationnement', () {
      final time = _localTime(21, 12);
      expect(
        status('620996', time).headline,
        'Réservé aux deux-roues motorisés',
      );
      expect(
        status('620996', time, vehicle: TariffVehicle.motorbike).headline,
        'Payant jusqu’à 15\u00A0h · 2,50\u00A0\$/h',
      );
      expect(
        status('201001', time).headline,
        'Réservé aux titulaires d’une carte de stationnement',
      );
    });

    test('une dérogation que la ville ne décrit pas : à lire sur place', () {
      final open = status('580630', _localTime(21, 12));
      expect(open.headline, 'Payant · 2,50\u00A0\$/h');
      expect(open.detail, contains('Une condition est à lire sur place.'));
    });
  });

  // Valeurs relevées dans toute la ville le 24/12/2026.
  group('ce que ce quartier n’a pas', () {
    CurbAnswer at(CurbRules rules, int day, int hour, [int minute = 0]) =>
        rules.at(DateTime(2026, 12, day, hour, minute));

    test(
      '« Anytime », « Wednesdays », « to Midnight », jusqu’au lendemain',
      () {
        Json ban(String days, String time, [String zone = 'NO STOPPING']) => {
          'prohibition_1_days': days,
          'prohibition_1_time': time,
          'prohibition_1_zone': zone,
        };
        final always = _rulesOf(ban('7 Days a Week', 'Anytime', 'TAXI ZONE'));
        expect(at(always, 27, 3).permission, CurbPermission.reserved);
        expect(at(always, 21, 12).reservedFor, 'taxis');
        final wednesday = _rulesOf(ban('Wednesdays', '9:00am to Noon'));
        expect(at(wednesday, 23, 11, 59).permission, CurbPermission.forbidden);
        expect(at(wednesday, 23, 12).permission, CurbPermission.paid);
        expect(at(wednesday, 24, 10).permission, CurbPermission.paid);
        final noon = _rulesOf(ban('Tuesdays', '12:30pm to 3:00pm'));
        expect(at(noon, 22, 12, 29).permission, CurbPermission.paid);
        expect(at(noon, 22, 12, 30).permission, CurbPermission.forbidden);
        expect(at(noon, 22, 15).permission, CurbPermission.paid);
        final evening = _rulesOf(ban('Mon-Sat', '5:00pm to Midnight'));
        expect(at(evening, 21, 23, 59).permission, CurbPermission.forbidden);
        expect(at(evening, 22, 0).permission, CurbPermission.free);
        final night = _rulesOf(ban('Mon-Fri', '3:00pm to 9:30am'));
        expect(at(night, 26, 9, 15).permission, CurbPermission.forbidden);
        expect(at(night, 26, 16).permission, CurbPermission.paid);
      },
    );

    test('une seconde interdiction', () {
      final rules = _rulesOf({
        'prohibition_1_days': 'Mon-Sat',
        'prohibition_1_time': '9:00am to 6:00pm',
        'prohibition_1_zone': 'CVLZ',
        'prohibition_2_days': '7 Days a Week',
        'prohibition_2_time': '6:00pm to 2:00am',
        'prohibition_2_zone': 'TAXI ZONE',
      });
      expect(at(rules, 21, 12).permission, CurbPermission.loadingOnly);
      expect(at(rules, 21, 19).permission, CurbPermission.reserved);
    });

    test('un usage inconnu est réservé ; un jour manquant reste écrit', () {
      final police = _rulesOf({
        'prohibition_1_days': '7 Days a Week',
        'prohibition_1_time': 'Anytime',
        'prohibition_1_zone': 'POLICE ZONE',
      });
      expect(at(police, 21, 12).permission, CurbPermission.reserved);
      final undated = _rulesOf({
        'prohibition_1_time': '7:00am to 11:00am',
        'prohibition_1_zone': 'CVLZ',
      });
      expect(at(undated, 21, 10).isCertain, isFalse);
      expect(undated.rawRules, ['CVLZ · 7:00am to 11:00am']);
    });

    test('une borne de recharge n’est ouverte qu’à la recharge', () {
      final rules = _rulesOf({'vehicle_type': 'Electric Vehicle'});
      expect(at(rules, 21, 12).permission, CurbPermission.chargingOnly);
      expect(at(rules, 27, 3).permission, CurbPermission.chargingOnly);
    });

    test('une durée manquante n’est pas une durée sans limite', () {
      final missing = _rulesOf({'time_limit_9am_6pm': null});
      expect(at(missing, 21, 12).permission, CurbPermission.paid);
      expect(at(missing, 21, 12).isCertain, isFalse);
      expect(missing.rawRules, ['time_limit_9am_6pm: null']);
      final unlimited = _rulesOf({'time_limit_9am_6pm': 'No Time Limit'});
      expect(at(unlimited, 21, 12).isCertain, isTrue);
      expect(at(unlimited, 21, 12).maxStayMinutes, isNull);
    });

    test('la durée du week-end n’est pas celle de la semaine', () {
      final rules = _rulesOf({'time_limit_weekend_9am_6pm': '4 Hr'});
      expect(at(rules, 25, 12).maxStayMinutes, 120);
      expect(at(rules, 26, 12).maxStayMinutes, 240);
    });
  });
}
