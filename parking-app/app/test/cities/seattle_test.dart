import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/cities/seattle.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';

import '../support/cities.dart';
import '../support/osm.dart';

/// Capitol Hill, au coin de Broadway et d'East Pine Street.
const _broadway = LatLng(47.6152, -122.3208);

/// Vraie réponse de la ville à la demande de l'app, autour de ce carrefour,
/// enregistrée le 24/12/2026.
String _recorded() =>
    utf8.decode(gunzip('test/fixtures/cities/seattle.json.gz'));

final List<CityFeature> _faces = CityReader.featuresOf(
  jsonDecode(_recorded()),
  Uri(),
);

/// Heure de Seattle (UTC−8 en décembre). Le 21 est un lundi.
DateTime _localTime(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour + 8, minute);

/// Un côté de rue du quartier, avec d'autres valeurs que les siennes.
CurbRules _rulesOf(Json changes) => Seattle.curbsOf([
  (
    fields: {
      ..._faces.firstWhere((face) => face.fields['ELMNTKEY'] == 1821).fields,
      ...changes,
    },
    lines: const [
      [_broadway, LatLng(47.6153, -122.3208)],
    ],
  ),
]).single.rules;

void main() {
  test('une seule demande, sans les côtés de rue inconnus', () async {
    final api = cityAlone(const Seattle(), (_) => json('{"features":[]}'));
    await api.fetchSpots(_broadway);
    final uri = api.requests.single.url;
    expect(uri.host, 'services.arcgis.com');
    expect(uri.path, endsWith('/Blockface/FeatureServer/1/query'));
    expect(uri.queryParameters['geometry'], startsWith('-122.32634,47.61140,'));
    expect(uri.queryParameters['where'], "PARKING_CATEGORY<>'None'");
    expect(
      uri.queryParameters['outFields']!.split(',').toSet(),
      _faces.first.fields.keys.toSet(),
    );
  });

  // La même question posée autrement : à chaque demi-heure de la semaine, et à
  // la minute d'avant, les cases de la ville qui valent à cet instant.
  test('290 côtés de rue, heure par heure, disent ce que dit la ville', () {
    final curbs = {for (final curb in Seattle.curbsOf(_faces)) curb.id: curb};
    expect(curbs, hasLength(290));
    final moments = [
      for (var day = 0; day < 7; day++)
        for (var half = 0; half < 48; half++)
          for (final minute in [0, 29]) (day, half * 30 + minute),
    ]..shuffle(math.Random(7));
    final said = <String, int>{};
    for (final (:fields, lines: _) in _faces) {
      final rules = curbs['${fields['ELMNTKEY']}']!.rules;
      final category = fields['PARKING_CATEGORY'];
      final hasMeter =
          category == 'Paid Parking' || (fields['PAID_SPACES'] ?? 0) as num > 0;
      final limit = fields['PARKING_TIME_LIMIT'] as num?;
      for (final (day, minute) in moments) {
        final prefix = day == 6
            ? 'SUN'
            : day == 5
            ? 'SAT'
            : 'WKD';
        num? rate;
        for (final slot in ['1', '2', '3']) {
          final start = (fields['${prefix}_START$slot'] ?? 0) as num;
          final end = (fields['${prefix}_END$slot'] ?? 0) as num;
          // La dernière minute payante est écrite, pas la première gratuite.
          if (end > 0 && start <= minute && minute <= end) {
            rate = fields['${prefix}_RATE$slot'] as num;
          }
        }
        final hour = minute ~/ 60;
        final isPeak = switch (fields['PEAK_HOUR']) {
          null => false,
          '7-9AM' => hour == 7 || hour == 8,
          '7-9AM 4-6PM' => const [7, 8, 16, 17].contains(hour),
          final other => fail('Heure de pointe nouvelle : $other'),
        };
        final expected = category == 'No Parking Allowed' || isPeak
            ? CurbPermission.forbidden
            : hasMeter && rate != null
            ? CurbPermission.paid
            : category == 'Restricted Parking Zone' && limit == null
            ? CurbPermission.reserved
            : CurbPermission.free;
        final wall = DateTime(2026, 12, 21 + day, hour, minute % 60);
        final answer = rules.at(wall);
        final reason = '${fields['ELMNTKEY']} $category, $prefix $minute';
        expect(answer.permission, expected, reason: reason);
        // Une durée dont la ville ne dit pas les heures, ou qu'elle ne dit pas.
        expect(answer.isCertain, switch (category) {
          'Restricted Parking Zone' => limit == null,
          'Time Limited Parking' || 'Paid Parking' => limit != null,
          _ => true,
        }, reason: reason);
        if (expected == CurbPermission.paid) {
          expect(
            rules.chargeAt(wall),
            '\$${rate!.toStringAsFixed(2)} /h',
            reason: reason,
          );
          expect(answer.maxStayMinutes, limit, reason: reason);
        }
        if (expected == CurbPermission.free && category != 'Paid Parking') {
          expect(answer.maxStayMinutes, limit, reason: reason);
        }
        said.update(
          '$category ${expected.name}',
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
    }
    expect(said.values.reduce((a, b) => a + b), 290 * 7 * 48 * 2);
    expect(
      said.keys,
      containsAll([
        'Paid Parking paid',
        'Paid Parking free',
        'Paid Parking forbidden',
        'Restricted Parking Zone paid',
        'Restricted Parking Zone free',
        'Restricted Parking Zone reserved',
        'Time Limited Parking free',
        'Unrestricted Parking free',
        'No Parking Allowed forbidden',
      ]),
    );
  });

  group('le statut d’un côté de rue', () {
    late List<ParkingSpot> spots;

    setUp(() async {
      spots = await cityAlone(
        const Seattle(),
        (_) => json(_recorded()),
      ).fetchSpots(_broadway);
    });

    CurbSpotStatus status(String key, DateTime time) => curbSpotStatus(
      spots.singleWhere((spot) => spot.sourceId == 'seattle:$key'),
      time,
    );

    test('payant : le tarif monte dans la journée', () {
      final morning = status('1821', _localTime(21, 8));
      expect(morning.headline, 'Payant jusqu’à 22\u00A0h · 1\u00A0\$/h');
      expect(morning.detail, contains('5\u00A0\$/h dès 11\u00A0h.'));
      expect(morning.detail, contains('2\u00A0h au plus.'));
      // 1019 et 1319 : la dernière minute payante, pas la première gratuite.
      expect(
        status('1821', _localTime(21, 16, 59)).headline,
        'Payant jusqu’à 22\u00A0h · 5\u00A0\$/h',
      );
      expect(
        status('1821', _localTime(21, 21, 59)).access,
        CurbSpotAccess.paid,
      );
      expect(
        status('1821', _localTime(27, 12)).headline,
        'Gratuit jusqu’à demain 8\u00A0h, sauf panneau contraire',
      );
    });

    test('à l’heure de pointe : interdit, même s’il a un tarif', () {
      expect(
        status('37181', _localTime(21, 8)).headline,
        'Stationnement interdit jusqu’à 9\u00A0h',
      );
      expect(
        status('37181', _localTime(21, 9)).headline,
        'Payant jusqu’à 22\u00A0h · 1\u00A0\$/h',
      );
    });

    test('zone de résidents : la durée des visiteurs, à lire sur place', () {
      final visitor = status('37077', _localTime(21, 12));
      expect(visitor.headline, 'Gratuit, sauf horaires affichés');
      expect(
        visitor.detail,
        '2\u00A0h au plus. Une condition est à lire sur place.',
      );
      // Sans durée publiée, elle n'est pas ouverte aux visiteurs.
      expect(
        status('12958', _localTime(21, 12)).headline,
        'Réservé\u00A0: résidents',
      );
    });

    test('gratuit à durée limitée, gratuit, interdit', () {
      expect(
        status('82478', _localTime(21, 3)).headline,
        'Gratuit · 2\u00A0h au plus',
      );
      expect(status('32665', _localTime(21, 3)).headline, 'Gratuit');
      expect(
        status('82786', _localTime(21, 3)).headline,
        'Stationnement interdit',
      );
    });
  });

  // Valeurs relevées dans toute la ville le 24/12/2026.
  group('ce que ce quartier n’a pas', () {
    CurbAnswer at(CurbRules rules, int day, int hour, [int minute = 0]) =>
        rules.at(DateTime(2026, 12, day, hour, minute));

    test('pointe du soir jusqu’à 19 h', () {
      final rules = _rulesOf({'PEAK_HOUR': '6-9AM 3-7PM'});
      for (final (hour, minute) in [(6, 0), (8, 59), (15, 0), (18, 59)]) {
        expect(
          at(rules, 21, hour, minute).permission,
          CurbPermission.forbidden,
        );
      }
      expect(at(rules, 21, 9).permission, CurbPermission.paid);
      expect(at(rules, 21, 19).permission, CurbPermission.paid);
    });

    test('une heure de pointe illisible reste écrite', () {
      final rules = _rulesOf({'PEAK_HOUR': '7-9AM school days'});
      expect(at(rules, 21, 8).permission, CurbPermission.forbidden);
      expect(at(rules, 21, 12).isCertain, isFalse);
      expect(rules.rawRules, ['7-9AM school days']);
    });

    test('657 au lieu de 659 : pas de trou gratuit de deux minutes', () {
      final rules = _rulesOf({'WKD_END1': 657});
      expect(at(rules, 21, 10, 59).permission, CurbPermission.paid);
    });

    test('payant sans heures : payant ; tarif nul : pas de prix', () {
      final silent = _rulesOf({
        for (final days in ['WKD', 'SAT'])
          for (final slot in [1, 2, 3])
            for (final part in ['RATE', 'START', 'END'])
              '${days}_$part$slot': 0,
      });
      expect(at(silent, 27, 3).permission, CurbPermission.paid);
      expect(at(silent, 27, 3).until, isNull);
      expect(silent.charge, isNull);
      expect(at(silent, 27, 3).isCertain, isTrue);
      final unknown = _rulesOf({'PARKING_TIME_LIMIT': null});
      expect(at(unknown, 21, 12).permission, CurbPermission.paid);
      expect(at(unknown, 21, 12).isCertain, isFalse);
      final free = _rulesOf({'WKD_RATE1': 0});
      expect(at(free, 21, 8).permission, CurbPermission.paid);
      expect(free.chargeAt(DateTime(2026, 12, 21, 8)), isNull);
    });

    test('un tarif sur un trottoir interdit ou limité est du quartier', () {
      final closed = _rulesOf({
        'PARKING_CATEGORY': 'No Parking Allowed',
        'PAID_SPACES': 0,
      });
      expect(at(closed, 21, 12).permission, CurbPermission.forbidden);
      expect(closed.charge, isNull);
      final limited = _rulesOf({
        'PARKING_CATEGORY': 'Time Limited Parking',
        'PAID_SPACES': 0,
      });
      expect(at(limited, 21, 12).permission, CurbPermission.free);
      expect(limited.charge, isNull);
    });

    test('durée limitée, mais non dite ; covoiturage', () {
      final limited = _rulesOf({
        'PARKING_CATEGORY': 'Time Limited Parking',
        'PARKING_TIME_LIMIT': null,
      });
      expect(at(limited, 21, 12).isCertain, isFalse);
      expect(limited.rawRules, ['Time Limited Parking']);
      final carpool = _rulesOf({'PARKING_CATEGORY': 'Carpool Parking'});
      expect(at(carpool, 21, 12).permission, CurbPermission.reserved);
    });
  });
}
