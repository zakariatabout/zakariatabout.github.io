import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/cities/city_streets.dart';
import 'package:parking_app/services/cities/long_island_plane.dart';
import 'package:parking_app/services/cities/new_york.dart';
import 'package:parking_app/services/cities/new_york_signs.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/local_plane.dart';

import '../support/cities.dart';
import '../support/osm.dart';

/// Vraies réponses de la ville, enregistrées le 24/12/2026 : panneaux, tarifs
/// et horodateurs de Times Square.
final _timesSquare =
    jsonDecode(utf8.decode(gunzip('test/fixtures/cities/new_york.json.gz')))
        as Json;

List<Json> _rows(String key) => (_timesSquare[key] as List).cast<Json>();

/// Un côté nord de rue qui va vers l'ouest : (pieds, flèche, texte).
List<Json> _side(
  List<(int, String?, String)> signs, {
  String order = 'P-1',
  Json Function(int feet)? at,
}) => [
  for (final (feet, arrow, text) in signs)
    {
      'order_number': order,
      'on_street': 'WEST   83 STREET',
      'side_of_street': 'N',
      'distance_from_intersection': '$feet',
      'sign_description': text,
      'arrow_direction': ?arrow,
      ...(at?.call(feet) ??
          {'sign_x_coord': '${990000 - feet}', 'sign_y_coord': '226000'}),
    },
];

/// Ce que la rue permet un jour de juillet 2026 (le 13 est un lundi).
CurbAnswer _at(CityCurb curb, int day, int hour, [int minute = 0]) =>
    curb.rules.at(DateTime.utc(2026, 7, day, hour, minute));

String _code(CurbAnswer answer) => switch (answer.permission) {
  CurbPermission.forbidden => answer.isCleaning ? 'N' : 'X',
  CurbPermission.loadingOnly => 'L',
  CurbPermission.reserved || CurbPermission.chargingOnly => 'R',
  CurbPermission.paid => 'P${answer.maxStayMinutes ?? ''}',
  CurbPermission.free => 'F${answer.maxStayMinutes ?? ''}',
  CurbPermission.allowed => 'A',
};

/// 336 demi-heures à partir de [monday], « F*18 P120*20 … ».
String _week(CityCurb curb, DateTime monday) {
  final runs = <(String, int)>[];
  for (var i = 0; i < 336; i++) {
    final wall = monday.add(Duration(minutes: 30 * i + 7));
    final code = _code(curb.rules.at(wall));
    runs.add(
      runs.isNotEmpty && runs.last.$1 == code
          ? (code, runs.removeLast().$2 + 1)
          : (code, 1),
    );
  }
  return [for (final (code, count) in runs) '$code*$count'].join(' ');
}

const _cleaning = 'NO PARKING (SANITATION BROOM SYMBOL) MONDAY 9AM-10:30AM <->';
const _meter = '2 HMP 9AM-7PM EXCEPT SUNDAY <->';

void main() {
  // Lus à part par un autre programme, dans un autre langage : 97 % des
  // 441 000 panneaux de la ville portent l'un de ces 700 textes.
  test('700 panneaux, demi-heure par demi-heure, en été et en hiver', () {
    final signs =
        jsonDecode(
              utf8.decode(
                gunzip('test/fixtures/cities/new_york_signs.json.gz'),
              ),
            )
            as List;
    expect(signs, hasLength(700));
    for (final sign in signs.cast<List<dynamic>>()) {
      final text = sign.first as String;
      final curb = NewYork.curbsOf(
        _side([(100, null, text), (200, null, text)]),
      )[1];
      expect(_week(curb, DateTime.utc(2026, 7, 13)), sign[1], reason: text);
      expect(_week(curb, DateTime.utc(2027, 1, 4)), sign.last, reason: text);
    }
  });

  group('un panneau', () {
    test('qui ne parle pas de stationnement ne dit rien', () {
      for (final text in [
        'PAY-BY-CELL LOCATOR NUMBER',
        'METERS ARE NOT IN EFFECT ABOVE TIMES (TO BE USED ONLY FOR CONFLICTING '
            'STREET CLEANING AND METERED PARKING REGULATIONS)',
        'NO ENGINE IDLING MAX FINE \$2000 (SUPERSEDES SR-1340)',
        'BACK IN 90 DEGREE PARKING ONLY',
      ]) {
        expect(readNewYorkSign(text), isEmpty, reason: text);
      }
    });

    test('illisible n’est jamais perdu : la règle est à lire sur place', () {
      for (final text in [
        'NO PARKING STADIUM EVENT <->',
        'NO PARKING (SANITATION BROOM SYMBOL) MODAY FRIDAY 9AM-10AM -->',
        'PARKING PERMITTED TUESDAY 8AM-6PM ONLY <->',
        'Description Not Available',
      ]) {
        final curb = NewYork.curbsOf(
          _side([(100, null, text), (200, null, text)]),
        )[1];
        expect(_at(curb, 13, 9).isCertain, isFalse, reason: text);
        expect(curb.rules.rawRules, isNotEmpty, reason: text);
      }
    });

    test('dit aussi comment se garer', () {
      expect(newYorkLayout('BACK IN 90 DEGREE PARKING ONLY'), 'Bataille');
      expect(newYorkLayout('BACK IN ANGLE PARKING ONLY'), 'Epi');
      expect(newYorkLayout(_meter), isNull);

      // Il vaut du côté où pointe sa flèche, comme les règles : ici, de 100 à
      // 200 pieds, en deux morceaux.
      final curbs = NewYork.curbsOf(
        _side([
          (50, null, _meter),
          (100, null, _meter),
          (100, 'West', 'BACK IN ANGLE PARKING ONLY -->'),
          (200, null, _meter),
        ]),
      );
      expect(
        [for (final curb in curbs) (curb.id, curb.layout)],
        [
          ('P-1:0', null),
          ('P-1:50', null),
          ('P-1:100', 'Epi'),
          ('P-1:150', 'Epi'),
          ('P-1:200', null),
        ],
      );
    });
  });

  group('entre deux poteaux', () {
    test('vaut la règle vers laquelle ils pointent', () {
      final curbs = NewYork.curbsOf(
        _side([
          (40, 'East', 'NO STANDING ANYTIME -->'),
          (40, 'West', '2 HMP 9AM-7PM EXCEPT SUNDAY -->'),
          (110, 'East', '2 HMP 9AM-7PM EXCEPT SUNDAY -->'),
          (110, 'West', 'NO STANDING HOTEL LOADING ZONE -->'),
          (170, 'East', 'NO STANDING HOTEL LOADING ZONE -->'),
        ]),
      );
      // Rien au-delà du dernier poteau : personne n'en parle.
      expect(
        [for (final curb in curbs) (curb.id, _code(_at(curb, 13, 12)))],
        [('P-1:0', 'X'), ('P-1:40', 'P120'), ('P-1:110', 'R')],
      );
      expect(curbs.first.regime, ParkingRegime.interdit);
      expect(curbs[1].streetName, 'West 83rd Street');
      expect(curbs[1].facing, closeTo(0, 0.01), reason: 'côté nord');
    });

    test('s’ils se contredisent, la plus stricte', () {
      final curbs = NewYork.curbsOf(
        _side([
          (40, 'West', '2 HMP 9AM-7PM EXCEPT SUNDAY -->'),
          (110, 'East', 'NO STANDING MONDAY-FRIDAY 4PM-7PM -->'),
        ]),
      );
      expect(_code(_at(curbs.single, 13, 12)), 'P120');
      expect(_code(_at(curbs.single, 13, 17)), 'X');
    });

    test('un côté de rue nettoyé l’est sur toute sa longueur', () {
      final curbs = NewYork.curbsOf(
        _side([
          (40, null, _cleaning),
          (40, 'West', '2 HMP 9AM-7PM EXCEPT SUNDAY -->'),
          (110, 'East', '2 HMP 9AM-7PM EXCEPT SUNDAY -->'),
          (110, 'West', 'NLZ (SYMBOL) LOADING ONLY MONDAY-FRIDAY 7AM-7PM -->'),
          (170, 'East', 'NLZ (SYMBOL) LOADING ONLY MONDAY-FRIDAY 7AM-7PM -->'),
        ]),
      );
      final loading = curbs.singleWhere((curb) => curb.id == 'P-1:110');
      expect(_code(_at(loading, 13, 9)), 'N', reason: 'lundi 9 h');
      expect(_code(_at(loading, 14, 9)), 'L');
      expect(_code(_at(loading, 14, 20)), 'F');
    });

    test('un tarif se lit au numéro affiché', () {
      final curb = NewYork.curbsOf(
        [
          ..._side([(40, null, _meter), (110, null, _meter)]),
          ..._side([
            (40, null, 'PAY-BY-CELL LOCATOR NUMBER'),
          ]).map((sign) => {...sign, 'sign_notes': '106338'}),
        ],
        NewYork.ratesOf([
          {
            'pay_by_cel': '106338',
            'all_vehi_2': r'$1.50 1st Hour / $2.50 2nd Hour',
          },
          {'pay_by_cel': '1', 'all_vehi_2': 'N/A'},
        ]),
      )[1];
      expect(curb.rules.charge, r'$1.50 /h; 1 h $1.50; 2 h $4.00');
    });

    // Toutes les écritures de la ville, relevées le 24/12/2026.
    test('chaque heure a son prix', () {
      for (final (published, read) in [
        (
          r'$5.00 1st Hour / $8.25 2nd Hour',
          r'$5.00 /h; 1 h $5.00; 2 h $13.25',
        ),
        (
          r'$5.00 1st Hour / $8.25 2nd Hour / $12.00 3rd Hour',
          r'$5.00 /h; 1 h $5.00; 2 h $13.25; 3 h $25.25',
        ),
        (
          r"$5.50 1st Hour / $9.00 2nd Hour / $5.50 Add'l Hours",
          r'$5.50 /h; 1 h $5.50; 2 h $14.50; 3 h $20.00; 4 h $25.50',
        ),
        // Le vendredi, chaque heure coûte autant que la première.
        (
          r'$1.50 1st Hour / $2.50 2nd Hour (Mon-Thurs) / $1.50 per Hour '
              '(Friday)',
          r'$1.50 /h; 1 h $1.50',
        ),
        // La suite ne vaut que le soir.
        (
          r'$5.50 1st Hour / $9.00 2nd Hour; $5.50 1st Hour / $9.00 2nd Hour '
              r"/ $5.50 Add'l Hours PM",
          r'$5.50 /h; 1 h $5.50; 2 h $14.50',
        ),
        (r'$2.00 1st Hour', r'$2.00 /h; 1 h $2.00'),
        (r'$1.50 per Hour', r'$1.50 /h'),
        (r'$1.00 per 30 Minutes', r'$2.00 /h'),
        (r'$0.00 1st Hour / $2.50 2nd Hour', null),
        ('N/A', null),
      ]) {
        expect(
          NewYork.ratesOf([
            {'pay_by_cel': '1', 'all_vehi_2': published},
          ])['1'],
          read,
          reason: published,
        );
      }
    });
  });

  group('des positions douteuses', () {
    final signs = [
      for (final feet in [40, 110, 170, 240, 300]) (feet, null, _meter),
    ];

    test('un poteau saisi une rue plus loin reste dans la sienne', () {
      final curbs = NewYork.curbsOf(
        _side(
          signs,
          at: (feet) => {
            'sign_x_coord': '${990000 - (feet == 170 ? 900 : feet)}',
            'sign_y_coord': '226000',
          },
        ),
      );
      final reference = NewYork.curbsOf(_side(signs));
      expect(curbs, hasLength(reference.length));
      for (final (index, curb) in curbs.indexed) {
        final plane = LocalPlane(reference[index].points.first);
        expect(
          plane.length([curb.points.first, reference[index].points.first]),
          lessThan(1),
          reason: curb.id,
        );
      }
    });

    test('cinq poteaux au même endroit se rangent à leur distance', () {
      final curbs = NewYork.curbsOf(
        _side(
          [
            ...signs,
            for (final feet in [360, 420, 480, 540]) (feet, null, _meter),
          ],
          at: (feet) => {
            // 110 et 480 sont justes ; les autres, au début de la rue.
            'sign_x_coord':
                '${990000 - (feet == 110 || feet == 480 ? feet : 0)}',
            'sign_y_coord': '226000',
          },
        ),
      );
      final at300 = curbs.singleWhere((curb) => curb.id == 'P-1:300');
      final (x, _) = LongIslandPlane.toFeet(at300.points.first);
      expect(x, closeTo(990000 - 300, 25));
    });

    test('sans coordonnées, il se place entre ses voisins', () {
      final curbs = NewYork.curbsOf(
        _side(
          signs,
          at: (feet) => feet == 170 || feet == 300
              ? {}
              : {'sign_x_coord': '${990000 - feet}', 'sign_y_coord': '226000'},
        ),
      );
      for (final feet in [170, 300]) {
        final curb = curbs.singleWhere((curb) => curb.id == 'P-1:$feet');
        final (x, _) = LongIslandPlane.toFeet(curb.points.first);
        expect(x, closeTo(990000 - feet, 0.5), reason: '$feet pieds');
      }
    });

    test('si rien ne dit où ils sont, la rue se tait', () {
      expect(
        NewYork.curbsOf(
          _side([
            (40, 'East', _meter.replaceAll('<->', '-->')),
            (110, null, _meter),
          ], at: (_) => {'sign_x_coord': '990000', 'sign_y_coord': '226000'}),
        ),
        isEmpty,
      );
    });
  });

  test('le quadrillage de la ville tombe juste', () {
    // Horodateurs que la ville publie dans les deux systèmes.
    for (final post in _rows('posts')) {
      final point = LatLng(numberOf(post['lat'])!, numberOf(post['long'])!);
      final (x, y) = LongIslandPlane.toFeet(point);
      expect(x, closeTo(numberOf(post['x'])!, 0.1));
      expect(y, closeTo(numberOf(post['y'])!, 0.1));
      final back = LongIslandPlane.toLatLng(x, y);
      expect(back.latitude, closeTo(point.latitude, 1e-9));
      expect(back.longitude, closeTo(point.longitude, 1e-9));
    }
  });

  test('ses requêtes : les côtés de rue du quartier, puis leurs panneaux, '
      'jamais l’endroit exact', () async {
    final api = cityAlone(
      const NewYork(),
      (request) => json(
        request.url.path.contains('e7yp')
            ? <Object>[]
            : request.url.queryParameters.containsKey(r'$group')
            ? [
                {'order_number': 'P-01'},
                {'order_number': "X' or 1=1"},
              ]
            : _side([(40, null, _meter), (110, null, _meter)]),
      ),
    );
    await api.fetchSpots(const LatLng(40.758012, -73.985467));
    final queries = [for (final request in api.requests) request.url.query];
    expect(queries, hasLength(3), reason: 'tarifs, rues, panneaux');
    for (final query in queries) {
      expect(query, isNot(contains('758012')));
      expect(query, isNot(contains('985467')));
    }
    expect(
      api.requests.last.url.queryParameters[r'$where'],
      endsWith("order_number in ('P-01')"),
      reason: 'un numéro qui n’en est pas un ne passe pas',
    );
  });

  test('sans les tarifs, un trottoir payant reste payant', () async {
    final signs = _rows('signs');
    final api = cityAlone(
      const NewYork(),
      (request) => request.url.path.contains('e7yp')
          ? json('panne')
          : json(
              request.url.queryParameters.containsKey(r'$group')
                  ? [
                      {'order_number': 'P-01'},
                    ]
                  : signs,
            ),
      area: recordedArea('new_york', newYork),
    );
    final spots = await api.fetchSpots(newYork);
    final paid = spots.where((spot) => spot.regime == ParkingRegime.payant);
    expect(paid, isNotEmpty);
    expect(paid.map((spot) => spot.rules!.charge).toSet(), {null});
  });

  // Un juge que l'app ne lit pas : la ville publie la position exacte de ses
  // horodateurs, avec leurs heures.
  test('devant les vrais horodateurs, la bonne règle, du bon côté', () {
    final streets = CityStreets(recordedArea('new_york', newYork));
    final spots = streets.spotsOf(
      const NewYork().source,
      NewYork.curbsOf(_rows('signs'), NewYork.ratesOf(_rows('meters'))),
    );
    const sides = {'N': 'nord', 'S': 'sud', 'E': 'est', 'W': 'ouest'};
    var exact = 0;
    var compared = 0;
    for (final post in _rows('posts')) {
      final plane = LocalPlane(
        LatLng(numberOf(post['lat'])!, numberOf(post['long'])!),
      );
      final near = [
        for (final spot in spots) (plane.footOn(spot.points).distance, spot),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      final (distance, spot) = near.first;
      if (distance > 12) continue;
      compared++;
      final isSameSide = spot.sideLabel!.contains(
        sides[post['side_of_street']]!,
      );
      if (isSameSide && _agrees(spot, '${post['meter_hours']}')) exact++;
    }
    expect(compared, greaterThanOrEqualTo(30));
    expect(exact / compared, greaterThan(0.8));
  });
}

/// Vrai si [spot] est payant pour une voiture aux heures de l'horodateur
/// (« 6HR Pas Mon-Fri 1800-2400 »), sauf interdiction, et livraison aux
/// siennes (« 3HR Com Mon-Fri 0700-1800 »).
bool _agrees(ParkingSpot spot, String hours) {
  const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final parts = RegExp(
    r'(\d+)\s*HR (Com|Pass?) (\w{3})(?:-(\w{3}))? (\d{2})(\d{2})-(\d{2})(\d{2})',
  ).allMatches(hours);
  for (final part in parts) {
    final days = (names.indexOf(part[3]!), names.indexOf(part[4] ?? part[3]!));
    int minutes(int group) =>
        int.parse(part[group]!) * 60 + int.parse(part[group + 1]!);
    for (var day = days.$1; day <= days.$2; day++) {
      for (var at = minutes(5) + 7; at < minutes(7); at += 30) {
        final answer = spot.rules!.at(
          DateTime.utc(2026, 7, 13 + day).add(Duration(minutes: at)),
        );
        final expected = part[2] == 'Com'
            ? 'L'
            : 'P${int.parse(part[1]!) * 60}';
        if (!{expected, 'X', 'N', 'R'}.contains(_code(answer))) return false;
      }
    }
  }
  return true;
}
