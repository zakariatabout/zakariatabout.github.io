import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/cities/calgary.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';

import '../support/cities.dart';
import '../support/osm.dart';

/// Hôtel de ville de Calgary.
const _cityHall = LatLng(51.0452, -114.0573);

/// Vraie réponse de la ville à la demande de l'app, autour de cette place,
/// enregistrée le 24/12/2026.
String _recorded() =>
    utf8.decode(gunzip('test/fixtures/cities/calgary.json.gz'));

final List<Json> _rows = (jsonDecode(_recorded()) as List).cast<Json>();

/// Début de l'identifiant que la ville donne à chaque zone.
String _short(Json row) => '${row['globalid_guid']}'.substring(1, 9);

/// Heure de Calgary (UTC−6 toute l'année depuis 2026). Le 21 est un lundi.
DateTime _localTime(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour + 6, minute);

/// Une zone payante du quartier, avec d'autres valeurs que les siennes.
CityCurb _curbOf(Json changes) => Calgary.curbsOf([
  {..._rows.firstWhere((row) => _short(row) == '25B3CFBF'), ...changes},
]).first;

/// Un tarif écrit comme la ville l'écrit.
String _html(Map<String, String> sections) => [
  for (final MapEntry(key: title, :value) in sections.entries)
    '<b>$title</b><br><br>$value<br><br>',
].join();

void main() {
  test('une seule demande : les zones en service', () async {
    final api = cityAlone(const Calgary(), (_) => json('[]'));
    await api.fetchSpots(_cityHall);
    final uri = api.requests.single.url;
    expect(uri.host, 'data.calgary.ca');
    expect(uri.path, '/resource/45az-7kh9.json');
    expect(
      uri.queryParameters[r'$where'],
      startsWith("status='Active' AND intersects(the_geom,'POLYGON((-114.06"),
    );
    expect(
      uri.queryParameters[r'$select']!.split(',').toSet(),
      _rows.expand((row) => row.keys).toSet(),
    );
  });

  // La même question posée autrement : à chaque demi-heure de la semaine, la
  // phrase du tarif de la ville qui vaut à cet instant.
  test('125 zones, heure par heure, disent ce que dit la ville', () {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    /// « 1:30 PM », « 15:30 ».
    int clock(String text) {
      final [hour, minute] = text.trim().split(' ').first.split(':');
      final isAfternoon = text.contains('PM') && hour != '12';
      return (int.parse(hour) + (isAfternoon ? 12 : 0)) * 60 +
          int.parse(minute);
    }

    bool isOn(String title, int day) {
      final name = title.split(' ').first;
      if (name == 'Weekdays:') return day < 5;
      final first = names.indexWhere(name.startsWith);
      final last = name.contains('-')
          ? names.indexOf(name.split('-').last)
          : first;
      return first >= 0 && first <= day && day <= last;
    }

    /// Vrai si la phrase vaut à cette minute-là. « Max 9 Hours » n'a pas
    /// d'heures : payant dès la fin de la gratuité, jusqu'à minuit.
    bool covers(String title, int day, int minute, int? opening) {
      if (!isOn(title, day)) return false;
      if (title == 'Sunday/Holidays:') return true;
      if (title.endsWith('Max 9 Hours')) return minute >= opening!;
      final times = title.split(' ').skip(1).join(' ').split(' to ');
      return times.length == 2 &&
          !title.startsWith('Free') &&
          clock(times.first) <= minute &&
          minute < clock(times.last);
    }

    final hourly = RegExp(r'^\$(\d+\.\d\d) per hour', caseSensitive: false);
    final freeHours = RegExp(r'^Free (\d) Hours, max:\1 Hours$');
    final curbs = {for (final curb in Calgary.curbsOf(_rows)) curb.id: curb};
    expect(curbs, hasLength(125));
    final said = <String, int>{};
    for (final row in _rows) {
      final rules = curbs[row['globalid_guid']]!.rules;
      final type = row['zone_type'];
      final isParking = type == 'Parking Zone' || type == 'Handicapped Zone';
      final sections = {
        for (final part
            in '${row['html_zone_rate'] ?? ''}'.split('<b>').skip(1))
          part.split('</b>').first: part
              .split('</b>')
              .last
              .replaceAll('<br>', '')
              .trim(),
      };
      // « Free parking to 9 AM ».
      final opening = sections.keys
          .where((title) => title.startsWith('Free parking to '))
          .map((title) => int.parse(title.substring(16, 17)) * 60)
          .firstOrNull;
      final isHourless = sections.keys.any(
        (title) => title.endsWith('Max 9 Hours'),
      );
      final ban = '${row['parking_restrict_time']}';
      final limit = double.parse('${row['max_time']}').round();
      for (var step = 0; step < 7 * 96; step++) {
        final day = step ~/ 96;
        final minute = step % 96 ~/ 2 * 30 + step % 2 * 29;
        final sentence = sections.entries
            .where((section) => covers(section.key, day, minute, opening))
            .firstOrNull;
        final value = sentence?.value ?? '';
        // Le samedi et le dimanche des places ont leur propre phrase.
        final isBanned =
            (day < 5 || !isParking || sentence == null) &&
            ban != 'none' &&
            ban.split(',').any((period) {
              final [from, to] = period.split('-').map(clock).toList();
              return from <= minute && minute < to;
            });
        final price = hourly.firstMatch(value)?[1];
        // « $1.75 per hour:Max $13.75 »
        final most = value.contains(':Max \$')
            ? '; max \$${value.split(r'$').last}'
            : '';
        final hours = freeHours.firstMatch(value)?[1];
        final expected = isBanned
            ? 'forbidden'
            : type == 'Loading Zone'
            ? 'loadingOnly'
            : type == 'Taxi Zone'
            ? 'reserved taxis'
            : !isParking
            ? 'reserved un usage particulier'
            : sections.isEmpty
            ? 'paid null null'
            : price != null
            ? 'paid $limit \$$price /h$most'
            : value.startsWith(r'$')
            ? 'paid $limit null'
            : hours != null
            // « Free 4 Hours » et « max_time » 120 : la plus courte.
            ? 'free ${math.min(int.parse(hours) * 60, limit)}'
            : value.toLowerCase().startsWith('free')
            ? 'free null'
            // « Loading zone » dans une zone de stationnement.
            : opening == null ||
                  day < 5 && opening <= minute && minute < 18 * 60
            ? 'reserved un usage particulier'
            : 'free null';
        final wall = DateTime(2026, 12, 21 + day, minute ~/ 60, minute % 60);
        final answer = rules.at(wall);
        final isPaid = answer.permission == CurbPermission.paid;
        final isFree = answer.permission == CurbPermission.free;
        final reason = '${_short(row)}, ${names[day]} $minute, $value';
        expect(
          [
            answer.permission.name,
            ?answer.reservedFor,
            if (isPaid || isFree) answer.maxStayMinutes,
            if (isPaid) rules.chargeAt(wall),
          ].join(' '),
          expected,
          reason: reason,
        );
        expect(
          answer.isCertain,
          !isParking ||
              sections.isEmpty ||
              !isHourless &&
                  opening != null &&
                  (ban != 'none' ||
                      !sections.containsKey('No Parking at this time')),
          reason: reason,
        );
        said.update(
          answer.permission.name,
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
    }
    expect(said.values.reduce((a, b) => a + b), 125 * 7 * 96);
    expect(said.keys, hasLength(5));
  });

  group('le statut d’une zone', () {
    late List<ParkingSpot> spots;

    setUp(() async {
      spots = await cityAlone(
        const Calgary(),
        (_) => json(_recorded()),
      ).fetchSpots(_cityHall);
    });

    ParkingSpot spotOf(String zone) => spots.firstWhere(
      (spot) => '${spot.sourceId}'.startsWith('calgary:{$zone'),
    );

    CurbSpotStatus status(
      String zone,
      DateTime time, {
      TariffVehicle vehicle = TariffVehicle.car,
    }) => curbSpotStatus(spotOf(zone), time, vehicle: vehicle);

    test('heures de pointe en semaine, tarif propre au samedi', () {
      expect(
        status('3D87D16D', _localTime(21, 8)).headline,
        'Stationnement interdit jusqu’à 8\u00A0h\u00A030',
      );
      expect(
        status('3D87D16D', _localTime(21, 12)).headline,
        'Payant jusqu’à 15\u00A0h\u00A030 · 4,25\u00A0\$/h',
      );
      expect(
        status('3D87D16D', _localTime(21, 16)).headline,
        'Stationnement interdit jusqu’à 18\u00A0h',
      );
      expect(
        status('3D87D16D', _localTime(26, 16)).headline,
        'Payant jusqu’à 18\u00A0h · 1\u00A0\$/h',
      );
      expect(
        status('3D87D16D', _localTime(27, 16)).headline,
        'Gratuit jusqu’à demain 7\u00A0h, sauf panneau contraire',
      );
    });

    test('le samedi, gratuit mais limité : la durée est dans le titre', () {
      final limited = status('9A20BB55', _localTime(26, 12));
      expect(
        limited.headline,
        'Gratuit · 3\u00A0h au plus, sauf panneau contraire',
      );
      expect(limited.detail, 'Payant dès lundi 9\u00A0h.');
      expect(
        status('9A20BB55', _localTime(26, 19)).headline,
        'Gratuit jusqu’à lundi 9\u00A0h, sauf panneau contraire',
      );
    });

    test('un tarif sans heures : payant, à lire sur place', () {
      final open = status('51040143', _localTime(21, 12));
      expect(open.headline, 'Payant · 1,75\u00A0\$/h');
      expect(open.detail, contains('Une condition est à lire sur place.'));
      expect(spotOf('51040143').rules!.rawRules, [
        r'Weekdays: Max 9 Hours · $1.75 per hour:Max $13.75',
        r'Saturday: Max 9 Hours · $0.50 per hour:Max $2.50',
      ]);
    });

    test('taxis, cartes de stationnement', () {
      expect(
        status('1967FF94', _localTime(21, 12)).headline,
        'Réservé\u00A0: taxis',
      );
      expect(
        status('291DCB66', _localTime(21, 12)).headline,
        'Réservé aux titulaires d’une carte de stationnement',
      );
    });
  });

  // Valeurs relevées dans toute la ville le 24/12/2026.
  group('ce que ce quartier n’a pas', () {
    CurbAnswer at(CityCurb curb, int day, int hour, [int minute = 0]) =>
        curb.rules.at(DateTime(2026, 12, day, hour, minute));
    String? charge(CityCurb curb, int day, int hour) =>
        curb.rules.chargeAt(DateTime(2026, 12, day, hour));
    CityCurb priced(Map<String, String> sections, [Json changes = const {}]) =>
        _curbOf({'html_zone_rate': _html(sections), ...changes});

    test('« 1.00 », « 1.005 », la demi-heure : payant, prix si l’heure', () {
      final curb = priced({
        'Weekdays: 09:00 to 15:00': '1.00 per Hour',
        'Mon-Fri 3:00 PM to 6:00 PM': r'$1.005 per Hour',
        'Saturday: 9:00 AM to 6:00 PM': r'$0.50 per 1/2 hour, max:$6.00',
      });
      expect(charge(curb, 21, 14), r'$1.00 /h');
      for (final (day, hour) in [(21, 16), (26, 12)]) {
        expect(at(curb, day, hour).permission, CurbPermission.paid);
        expect(charge(curb, day, hour), isNull);
        expect(at(curb, day, hour).maxStayMinutes, 120);
      }
    });

    test('la durée la plus courte que la ville écrive', () {
      final curb = priced({
        'Mon-Fri 9:00 AM to 11:00 AM': 'Free till 11am',
        'Mon-Fri 11:00 AM to 6:00 PM': r'$2.00 per Hour Max@:@ 30 Min',
        'Saturday: 9:00 AM to 6:00 PM': 'Free 2 Hour, max:3 Hours',
        'Sun 9:00 AM to 6:00 PM': 'Free 4 Hour',
      });
      expect(at(curb, 21, 10).permission, CurbPermission.free);
      expect(at(curb, 21, 10).maxStayMinutes, isNull);
      expect(at(curb, 21, 12).maxStayMinutes, 30);
      expect(at(curb, 26, 12).maxStayMinutes, 120);
      expect(at(curb, 27, 12).maxStayMinutes, 120);
    });

    test('une heure de semaine passée sous silence n’est pas gratuite', () {
      final curb = priced({
        'Mon-Fri 9:00 AM to 3:30 PM': r'$1.00 per Hour',
        'No Parking at this time': 'See Street Signs',
        'Free parking to 630 AM': 'See Signs /Parking Restrictions',
      });
      expect(at(curb, 21, 6, 29).permission, CurbPermission.free);
      expect(at(curb, 21, 6, 30).permission, CurbPermission.reserved);
      expect(at(curb, 21, 16).permission, CurbPermission.reserved);
      expect(at(curb, 21, 18).permission, CurbPermission.free);
      // L'interdiction n'a d'heures nulle part.
      expect(at(curb, 21, 18).isCertain, isFalse);
      expect(curb.rules.rawRules, [
        'No Parking at this time · See Street Signs',
      ]);
    });

    test('une interdiction sans jours vaut aussi le week-end', () {
      final sections = {'Mon-Fri 9:00 AM to 6:00 PM': r'$1.00 per Hour'};
      final curb = priced(sections, {'parking_restrict_time': '15:30 -18:00'});
      expect(at(curb, 21, 16).permission, CurbPermission.forbidden);
      expect(at(curb, 26, 16).permission, CurbPermission.forbidden);
      // « Mon-Sat » n'est pas une phrase propre au samedi.
      final shared = priced(
        {'Mon-Sat 9:00 AM to 6:00 PM': 'Free 2 Hours'},
        {'parking_restrict_time': '15:30 -18:00'},
      );
      expect(at(shared, 26, 16).permission, CurbPermission.forbidden);
      expect(at(shared, 26, 12).permission, CurbPermission.free);
    });

    test('ce que l’app ne sait pas lire reste écrit', () {
      final sections = {'Mon-Fri 9:00 AM to 6:00 PM': r'$1.00 per Hour'};
      final ban = priced(sections, {'parking_restrict_time': 'rush hours'});
      expect(at(ban, 21, 12).isCertain, isFalse);
      expect(ban.rules.rawRules, ['No parking · rush hours']);
      final value = priced({
        ...sections,
        'Saturday: 9:00 AM to 6:00 PM': 'Press ACCEPT for 1st 30 Min Free',
      });
      expect(at(value, 26, 12).permission, CurbPermission.reserved);
      expect(at(value, 26, 12).isCertain, isFalse);
      final title = priced({...sections, 'No Parking': 'School Buses Only'});
      expect(at(title, 21, 12).isCertain, isFalse);
      expect(title.rules.rawRules, ['No Parking · School Buses Only']);
    });

    test('aucun tarif publié : payant, sans heures ni prix', () {
      final curb = _curbOf({'html_zone_rate': null});
      for (final (day, hour) in [(21, 12), (21, 22), (27, 3)]) {
        expect(at(curb, day, hour).permission, CurbPermission.paid);
        expect(at(curb, day, hour).until, isNull);
        expect(charge(curb, day, hour), isNull);
      }
    });

    test('une durée manquante n’est pas une durée sans limite', () {
      final curb = _curbOf({'max_time': null});
      expect(at(curb, 21, 12).permission, CurbPermission.paid);
      expect(at(curb, 21, 12).isCertain, isFalse);
      expect(curb.rules.rawRules, ['max_time: null']);
    });

    test('un usage nouveau est réservé', () {
      final valet = _curbOf({'zone_type': 'Valet Parking Zone'});
      expect(at(valet, 27, 3).permission, CurbPermission.reserved);
      expect(valet.regime, ParkingRegime.resident);
    });

    test('une zone en deux morceaux ne compte pas ses places deux fois', () {
      final curbs = Calgary.curbsOf([
        {
          ..._rows.firstWhere((row) => _short(row) == '25B3CFBF'),
          'the_geom': {
            'type': 'MultiLineString',
            'coordinates': [
              [
                [-114.060, 51.045],
                [-114.061, 51.045],
              ],
              [
                [-114.062, 51.045],
                [-114.063, 51.045],
              ],
            ],
          },
        },
      ]);
      expect(curbs.map((curb) => curb.id).toSet(), hasLength(2));
      expect(curbs.map((curb) => curb.capacity), [null, null]);
    });
  });
}
