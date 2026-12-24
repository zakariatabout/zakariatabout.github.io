import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/cities/perth.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';

import '../support/cities.dart';
import '../support/osm.dart';

/// James Street, à Northbridge.
const _northbridge = LatLng(-31.947, 115.859);

/// Vraies réponses de la ville, enregistrées le 24/12/2026 : Northbridge, puis
/// (`_hay`) autour de Hay Street ; `_signs` : tous ses panneaux, comptés.
Json _recorded(String name) =>
    jsonDecode(utf8.decode(gunzip('test/fixtures/cities/perth$name.json.gz')))
        as Json;

List<CityFeature> _features(String name) =>
    CityReader.featuresOf(_recorded(name), Uri());

/// Heure de Perth (UTC+8 toute l'année). Le 21 est un lundi.
DateTime _localTime(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour - 8, minute);

String _text(Object? raw) => '$raw'.replaceAll(RegExp(r'\s+'), ' ').trim();

typedef _Period = (int first, int last, double from, double to, bool isFree);

const _always = [(0, 6, 0.0, 24.0, false)];

/// Les panneaux des deux quartiers, lus à l'œil : jours, heures, « NO FEE ».
/// Vide : « OTHER TIMES » ; null : une nuit à cheval sur deux jours.
const Map<String, List<_Period>?> _signs = {
  'ACROD 2 HOUR MON-SAT 8AM-6PM, SUN 12-6PM': _always,
  'ACROD 30 MIN MON-SAT 8AM-6PM, SUN 12PM-6PM': _always,
  'AUTHORISED VEHICLES ONLY NO STANDING': _always,
  'BUS ZONE TRANSPERTH AT ALL TIMES': _always,
  'CHARTER VEHICLE 15 MIN AT ALL TIMES 12 SEATS OR MORE': _always,
  'CHARTER VEHICLE 15 MIN OTHER TIMES 12 SEATS OR MORE': [],
  'CHARTER VEHICLE 5 MIN AT ALL TIMES LESS THAN 12 SEATS': _always,
  'CHARTER VEHICLE 5 MIN OTHER TIMES LESS THAN 12 SEATS': [],
  'CLEARWAY MON-FRI 7.30AM-9AM, 4.15PM-6PM': [
    (0, 4, 7.5, 9, false),
    (0, 4, 16.25, 18, false),
  ],
  'LOADING ZONE 30 MIN AT ALL TIMES': _always,
  'LOADING ZONE 30 MIN MON-FRI 9AM-4.15PM, SAT 7AM-6PM, SUN 12-6PM': [
    (0, 4, 9, 16.25, false),
    (5, 5, 7, 18, false),
    (6, 6, 12, 18, false),
  ],
  'LOADING ZONE 30 MIN MON-SAT 7AM-6PM, SUN 12-6PM': [
    (0, 5, 7, 18, false),
    (6, 6, 12, 18, false),
  ],
  'LOADING ZONE 30 MIN MON-SAT 8AM-6PM': [(0, 5, 8, 18, false)],
  'LOADING ZONE 30 MIN MON-SAT 8AM-6PM, SUN 12PM-6PM': [
    (0, 5, 8, 18, false),
    (6, 6, 12, 18, false),
  ],
  'LOADING ZONE 30 MIN MON-SUN 8AM-6PM': [(0, 6, 8, 18, false)],
  'MOTOR VEHICLE 1 HOUR MON-FRI 9AM-4.15PM, SAT 8AM-6PM, SUN 12PM-6PM NO FEE': [
    (0, 4, 9, 16.25, true),
    (5, 5, 8, 18, true),
    (6, 6, 12, 18, true),
  ],
  'MOTOR VEHICLE 1 HOUR FEE PAYABLE, MON-SAT 8AM-6PM, SUN 12PM-6PM NO FEE': [
    (0, 5, 8, 18, false),
    (6, 6, 12, 18, true),
  ],
  'MOTOR VEHICLE 2 HOUR MON-SAT 8AM-6PM, NO FEE SUN 12PM-6PM': [
    (0, 5, 8, 18, false),
    (6, 6, 12, 18, true),
  ],
  'MOTOR VEHICLE 2 HOUR MON-SAT 8AM-6PM, NO FEE SUN 8AM-6PM': [
    (0, 5, 8, 18, false),
    (6, 6, 8, 18, true),
  ],
  'MOTOR VEHICLE 2 HOUR MON-SAT 8AM-6PM, SUN 12-6PM': [
    (0, 5, 8, 18, false),
    (6, 6, 12, 18, false),
  ],
  'MOTORCYCLE 1 HOUR MON-SAT 8AM-6PM, SUN 12PM-6PM NO FEE': [
    (0, 5, 8, 18, true),
    (6, 6, 12, 18, true),
  ],
  'MOTORCYCLE 2 HOUR MON-SAT 8AM-6PM, SUN 12PM-6PM': [
    (0, 5, 8, 18, true),
    (6, 6, 12, 18, true),
  ],
  'MOTORCYCLE 1 HOUR MON-FRI 9AM-4.15PM, SAT 8AM-6PM, SUN 12PM-6PM': [
    (0, 4, 9, 16.25, false),
    (5, 5, 8, 18, false),
    (6, 6, 12, 18, false),
  ],
  'NO STANDING FRI-SAT 6PM-8AM, SAT-SUN 6PM-8AM': null,
  'PICK UP/ SET DOWN 15 MIN AT ALL TIMES': _always,
  'PICK UP/ SET DOWN 15 MIN OTHER TIMES': [],
  'PICK UP/ SET DOWN 5 MIN AT ALL TIMES': _always,
  'PICK UP/ SET DOWN 5 MIN OTHER TIMES': [],
  'TAXI ZONE AT ALL TIMES': _always,
  'TAXI ZONE MON-SUN 6PM-8AM': null,
  'TAXI ZONE OTHER TIMES': [],
};

/// 0 : toute voiture ; 1 : payant ; 2 : gardée à d'autres ; 3 : interdit.
int _strictness(String text, {required bool isFree}) => text.startsWith('MOTOR')
    ? (isFree ? 0 : 1)
    : text.startsWith('CLEARWAY') || text.startsWith('NO STANDING')
    ? 3
    : 2;

int _rank(CurbPermission permission) => switch (permission) {
  CurbPermission.free => 0,
  CurbPermission.paid => 1,
  CurbPermission.forbidden => 3,
  _ => 2,
};

List<CityCurb> _curbsOf(List<(String, String, String)> signs) => Perth.curbsOf([
  for (final (type, fee, text) in signs)
    (
      fields: {'RESTRICT_TYPE': type, 'FEE': fee, 'RESTRICT_DESC': text},
      lines: const [
        [
          LatLng(-31.95, 115.85),
          LatLng(-31.95, 115.85006),
          LatLng(-31.95002, 115.85006),
          LatLng(-31.95002, 115.85),
          LatLng(-31.95, 115.85),
        ],
      ],
    ),
]);

void main() {
  test('une seule demande, pour le quartier', () async {
    final api = cityAlone(
      const Perth(),
      (_) => json('{"type":"FeatureCollection","features":[]}'),
    );
    await api.fetchSpots(_northbridge);
    final uri = api.requests.single.url;
    expect(uri.host, 'services7.arcgis.com');
    expect(
      uri.path,
      endsWith('/PS_AST_PARKINGBAYSEXPLODED_PV/FeatureServer/0/query'),
    );
    expect(uri.queryParameters['geometry'], startsWith('115.85476,-31.95060'));
    expect(uri.queryParameters['outFields'], 'RESTRICT_TYPE,FEE,RESTRICT_DESC');
  });

  // Chaque place, heure par heure : les panneaux lus à l'œil d'un côté, l'app
  // de l'autre.
  test('chaque place, heure par heure, dit ce que disent ses panneaux', () {
    var checked = 0;
    for (final name in ['', '_hay']) {
      final curbs = Perth.curbsOf(_features(name));
      final bays = <(int, int), List<Json>>{};
      final centers = <(int, int), LatLng>{};
      for (final feature in _features(name)) {
        final ring = feature.lines.first;
        final lats = [for (final point in ring) point.latitude]..sort();
        final lons = [for (final point in ring) point.longitude]..sort();
        final center = LatLng(
          (lats.first + lats.last) / 2,
          (lons.first + lons.last) / 2,
        );
        final key = (
          (center.latitude * 200000).round(),
          (center.longitude * 200000).round(),
        );
        bays.putIfAbsent(key, () => []).add(feature.fields);
        centers[key] = center;
      }
      for (final MapEntry(key: key, value: rows) in bays.entries) {
        final center = centers[key]!;
        // Chaque place est dans une rangée, et une seule.
        final curb = curbs
            .where(
              (curb) => curb.points.any(
                (point) =>
                    (point.latitude - center.latitude).abs() < 4e-6 &&
                    (point.longitude - center.longitude).abs() < 4e-6,
              ),
            )
            .single;
        final texts = [for (final row in rows) _text(row['RESTRICT_DESC'])];
        for (final text in texts) {
          expect(_signs, contains(text));
        }
        final isRead = texts.every((text) => _signs[text] != null);
        for (var half = 0; half < 7 * 48; half++) {
          final (day, hour) = (half ~/ 48, half % 48 / 2);
          int? expected;
          for (final text in texts) {
            for (final (first, last, from, to, isFree)
                in _signs[text] ?? const <_Period>[]) {
              if (day < first || day > last) continue;
              if (hour < from || hour >= to) continue;
              final rank = _strictness(text, isFree: isFree);
              if (expected == null || rank > expected) expected = rank;
            }
          }
          // « OTHER TIMES », ou une nuit mal dite : dès que rien d'autre ne
          // parle.
          for (final text in texts) {
            if (expected != null || (_signs[text]?.isNotEmpty ?? false)) {
              continue;
            }
            expected = _strictness(text, isFree: false);
          }
          final wall = DateTime(2026, 12, 21 + day, 0, half % 48 * 30);
          final answer = curb.rules.at(wall);
          final reason = '$texts, jour $day, $hour h';
          expect(_rank(answer.permission), expected ?? 0, reason: reason);
          if (isRead) expect(answer.isCertain, isTrue, reason: reason);
          checked++;
        }
      }
    }
    expect(checked, greaterThan(200 * 7 * 48));
  });

  test('une rangée garde son nom, quel que soit l’ordre de la réponse', () {
    for (final name in ['', '_hay']) {
      Set<String> idsOf(Iterable<CityFeature> features) => {
        for (final curb in Perth.curbsOf(features.toList()))
          '${curb.id} ${curb.capacity}',
      };
      final features = _features(name);
      expect(idsOf(features.reversed), idsOf(features));
    }
  });

  test('aucune place perdue, aucune comptée deux fois', () {
    final features = _features('');
    final curbs = Perth.curbsOf(features);
    final drawn = {
      for (final feature in features)
        [
          for (final point in feature.lines.first)
            '${point.latitude.toStringAsFixed(5)}'
                '${point.longitude.toStringAsFixed(5)}',
        ].join(),
    };
    expect(
      curbs.fold(0, (sum, curb) => sum + curb.points.length),
      drawn.length,
    );
    // Des rangées, pas des miettes.
    expect(curbs.length, lessThan(drawn.length * 0.6));
    expect(curbs.map((curb) => curb.id).toSet(), hasLength(curbs.length));
    // Une zone d'un seul tenant n'est pas une place.
    expect(curbs.where((curb) => curb.capacity == null), isNotEmpty);
  });

  test('tous les panneaux de la ville sont lus, sauf ceux de la nuit', () {
    final unread = <String>{};
    var count = 0;
    for (final row in _recorded('_signs')['features'] as List) {
      final sign = (row as Map)['attributes'] as Json;
      count++;
      final [curb] = _curbsOf([
        (
          '${sign['RESTRICT_TYPE']}',
          '${sign['FEE']}',
          '${sign['RESTRICT_DESC'] ?? ''}',
        ),
      ]);
      if (curb.rules.hasOpaqueClause) unread.add(_text(sign['RESTRICT_DESC']));
      // Gardé à d'autres ou interdit : jamais « libre » à toute heure.
      if (!_text(sign['RESTRICT_TYPE']).startsWith('MOTOR')) {
        final week = [
          for (var half = 0; half < 7 * 48; half++)
            curb.rules.at(DateTime(2026, 12, 21, 0, half * 30)).permission,
        ];
        expect(week.any((permission) => _rank(permission) > 1), isTrue);
        expect(week, isNot(contains(CurbPermission.paid)));
      }
    }
    expect(count, 188);
    // Une nuit à cheval sur deux jours. L'interdiction du même genre vaut,
    // elle, à toute heure.
    expect(unread, hasLength(8));
    expect(unread.every((text) => text.contains(RegExp('6PM ?-'))), isTrue);
  });

  test('les statuts se lisent en français', () async {
    Future<ParkingSpot> spotOf(List<(String, String, String)> signs) async {
      final api = cityAlone(
        const Perth(),
        (_) => json({
          'type': 'FeatureCollection',
          'features': [
            for (final (type, fee, text) in signs)
              {
                'properties': {
                  'RESTRICT_TYPE': type,
                  'FEE': fee,
                  'RESTRICT_DESC': text,
                },
                'geometry': {
                  'type': 'Polygon',
                  'coordinates': [
                    [
                      [115.859, -31.947],
                      [115.85906, -31.947],
                      [115.85906, -31.94702],
                      [115.859, -31.94702],
                      [115.859, -31.947],
                    ],
                  ],
                },
              },
          ],
        }),
      );
      return (await api.fetchSpots(_northbridge)).single;
    }

    String headline(ParkingSpot spot, DateTime time) =>
        curbSpotStatus(spot, time).headline;

    final spot = await spotOf([
      (
        'MOTOR VEHICLE PARKING',
        'Y',
        'MOTOR VEHICLE 2 HOUR MON-FRI 9AM-4.15PM, SAT 8AM-6PM, NO FEE SUN '
            '12PM-6PM',
      ),
      ('CLEARWAY (PM)', 'N', 'CLEARWAY MON-FRI 4.15PM-6PM'),
    ]);
    expect(
      headline(spot, _localTime(22, 10)),
      'Payant jusqu’à 16\u00A0h\u00A015',
    );
    expect(
      curbSpotStatus(spot, _localTime(22, 10)).detail,
      'Ensuite, stationnement interdit. 2\u00A0h au plus.',
    );
    expect(
      headline(spot, _localTime(22, 17)),
      'Stationnement interdit jusqu’à 18\u00A0h',
    );
    expect(
      headline(spot, _localTime(27, 13)),
      'Gratuit · 2\u00A0h au plus, sauf panneau contraire',
    );
    expect(
      headline(
        await spotOf([
          (
            'NO STANDING',
            'N',
            'NO STANDING AT ALL TIMES RESIDENT PERMITS EXCEPTED AREA 1',
          ),
        ]),
        _localTime(22, 10),
      ),
      'Réservé\u00A0: résidents',
    );
  });

  group('un panneau tordu', () {
    CurbRules rulesOf(String type, String fee, String text) =>
        _curbsOf([(type, fee, text)]).single.rules;
    final noon = DateTime(2026, 12, 22, 12);

    test('un chiffre ou un jour resté sans lecture se lit sur place', () {
      for (final text in [
        'MOTOR VEHICLE 2 HOUR MON-FRI 8AM-6PM, SCHOOL DAYS 7.30',
        'MOTOR VEHICLE 2 HOUR 8-6PM',
        'MOTOR VEHICLE 2 HOUR SUN-MON 8AM-6PM',
        'MOTOR VEHICLE 2 HOUR MON-FRI 8AM-6PM, SAT 25PM-26PM',
      ]) {
        final rules = rulesOf('MOTOR VEHICLE PARKING', 'Y', text);
        expect(rules.at(noon).isCertain, isFalse, reason: text);
        expect(rules.at(noon).permission, CurbPermission.paid, reason: text);
        expect(rules.rawRules, [text]);
      }
    });

    test('sans texte : la règle vaut toujours', () {
      expect(
        rulesOf('WORK ZONE', 'N', '').at(noon).permission,
        CurbPermission.forbidden,
      );
      expect(
        rulesOf('MOTOR VEHICLE PARKING', 'Y', '').at(noon).permission,
        CurbPermission.paid,
      );
    });

    test('une place de moto n’est pas une place de voiture', () {
      final [curb] = _curbsOf([
        ('MOTORCYCLE NO FEE', 'N', 'MOTORCYCLE NO TIME LIMIT AT ALL TIMES'),
      ]);
      expect(curb.regime, ParkingRegime.moto);
      final [acrod] = _curbsOf([
        ('ACROD PARKING', 'N', 'ACROD 3 HOUR MON-FRI 8AM-6PM'),
      ]);
      expect(acrod.regime, ParkingRegime.handicap);
      expect(
        acrod.rules.at(DateTime(2026, 12, 27, 3)).permission,
        CurbPermission.reserved,
      );
    });
  });
}
