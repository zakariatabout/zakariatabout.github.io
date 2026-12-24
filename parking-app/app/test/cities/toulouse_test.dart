import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/cities/toulouse.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';

import '../support/cities.dart';
import '../support/osm.dart';

/// Allées Charles-de-Fitte, à Saint-Cyprien : stationnement payant.
const _stCyprien = LatLng(43.5977, 1.431);

String _recorded(String name) =>
    utf8.decode(gunzip('test/fixtures/cities/toulouse$name.json.gz'));

List<Json> _rows(String name) =>
    (jsonDecode(_recorded(name)) as List).cast<Json>();

/// Vraies réponses de la ville à l'app, enregistrées le 24/12/2026, pour deux
/// quartiers : [blue] est celui des Sept-Deniers, en zone bleue.
http.Response _answer(http.Request request, {bool blue = false}) {
  final dataset = request.url.pathSegments.reversed.elementAt(2);
  return json(
    _recorded(switch (dataset) {
      'stationnement-sur-voierie' => blue ? '_blue' : '',
      'numero-de-rue' => blue ? '_blue_numbers' : '_numbers',
      'horodateurs' => '_meters',
      _ => '_zones',
    }),
  );
}

List<CityCurb> _curbs({bool blue = false}) => Toulouse.curbsOf(
  _rows(blue ? '_blue' : ''),
  _rows(blue ? '_blue_numbers' : '_numbers'),
  meters: _rows('_meters'),
  zones: _rows('_zones'),
);

/// Heure de Toulouse (UTC+1 en décembre). Le 21 est un lundi.
DateTime _localTime(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour - 1, minute);

/// Ce que dit la page « Bien stationner à Toulouse », lue le 24/12/2026 : du
/// lundi au samedi, première et dernière heure, prix, minutes au plus.
const _official = {
  '2a': (9, 20, _center, 150),
  '3a': (9, 20, _center, 150),
  '2b': (9, 19, _suburbs, 300),
  '3b': (9, 19, _shops, 180),
  '7a': (9, 19, _shops, 180),
  '7b': (8, 19, _shops, 180),
  '8b': (9, 19, _longer, 300),
};

const _center = '€1.50 /h; 1 h €1.50; 2 h €3.00; max €30.00';
const _suburbs =
    '€1.00 /h; 1 h €1.00; 2 h €2.00; 3 h €4.00; 4 h €6.00; max €30.00';
const _shops = '€1.00 /h; 30 minutes free; 1 h €1.00; 2 h €2.00; max €30.00';
const _longer = '€0.50 /h; 1 h €0.50; 2 h €1.00; 4 h €2.00; max €30.00';

void main() {
  test('le quartier : tronçons et numéros ; la ville : ses tarifs', () async {
    final api = cityAlone(const Toulouse(), _answer);
    await api.fetchSpots(_stCyprien);
    final urls = [for (final request in api.requests) request.url];
    expect(urls.map((url) => url.host).toSet(), {'data.toulouse-metropole.fr'});
    expect(urls, hasLength(4));
    const frame = 'in_bbox(geo_point_2d,43.59440,1.42603,43.60160,1.43597)';
    expect(
      urls.first.queryParameters['where'],
      "$frame and nb_voitures>0 and public='T'",
    );
    expect(urls[1].queryParameters['where'], frame);
    // Rien de plus que ce qui sert.
    expect(
      urls[1].queryParameters['select'],
      'numero,sti,libelle,geo_point_2d',
    );
  });

  test('hors de ses rues, une seule demande', () async {
    final api = cityAlone(const Toulouse(), (_) => json('[]'));
    expect(await api.fetchSpots(_stCyprien), isEmpty);
    expect(api.requests, hasLength(1));
  });

  // La même question posée autrement : la page de la ville pour le payant, la
  // phrase de la zone bleue recopiée à la main.
  test('heure par heure, les règles disent ce que dit la ville', () {
    var checked = 0;
    void expectWeek(
      CurbRules rules,
      (CurbPermission, String?, int?) Function(int day, int minute) official,
      String reason,
    ) {
      for (var day = 0; day < 7; day++) {
        for (var half = 0; half < 48; half++) {
          for (final minute in [half * 30, half * 30 + 29]) {
            final wall = DateTime(2026, 12, 21 + day, 0, minute);
            final answer = rules.at(wall);
            final (permission, price, stay) = official(day, minute);
            final at = '$reason, jour $day, minute $minute';
            expect(answer.permission, permission, reason: at);
            expect(answer.isCertain, isTrue, reason: at);
            expect(answer.maxStayMinutes, stay, reason: at);
            if (permission == CurbPermission.paid) {
              expect(rules.chargeAt(wall), price, reason: at);
            }
            checked++;
          }
        }
      }
    }

    final codes = <String>{};
    for (final blue in [false, true]) {
      final byId = {
        for (final row in _rows(blue ? '_blue' : '')) row['id_seg_sta']: row,
      };
      for (final curb in _curbs(blue: blue)) {
        final row = byId[curb.id.split(':').first]!;
        final code = '${row['id_reglement']}';
        codes.add(code);
        expectWeek(curb.rules, (day, minute) {
          const free = (CurbPermission.free, null, null);
          if (code == '0' || day == 6) return free;
          if (_official[code] case (
            final from,
            final to,
            final price,
            final stay,
          )) {
            // Le vendredi de cette semaine-là est Noël.
            return day != 4 && minute >= from * 60 && minute < to * 60
                ? (CurbPermission.paid, price, stay)
                : free;
          }
          // « Du lundi au Samedi : 9h-12h et 14h-19h, durée maximale : 1h30 »
          final isDisc =
              minute >= 540 && minute < 720 || minute >= 840 && minute < 1140;
          return isDisc ? (CurbPermission.free, null, 90) : free;
        }, curb.id);
        // La ville dit « sauf jours fériés », et l'app connaît ceux de France.
        expect(curb.rules.mentionsHolidays, isFalse, reason: curb.id);
        if (_official.containsKey(code)) {
          expect(
            curb.rules.fee.clauses.map((clause) => clause.rawCondition),
            everyElement(endsWith('; PH[FR] off')),
            reason: curb.id,
          );
        }
      }
    }
    expect(codes, {'0', '612', '2a', '2b', '3b'});
    expect(checked, greaterThan(100 * 7 * 96));
  });

  // Recalcul par les numéros eux-mêmes : du côté « pair », on trouve des
  // numéros pairs, et en face des impairs.
  test('chaque trottoir est du côté de ses numéros', () {
    var checked = 0;
    for (final blue in [false, true]) {
      final numbers = _rows(blue ? '_blue_numbers' : '_numbers');
      final streets = {
        for (final row in _rows(blue ? '_blue' : ''))
          row['id_seg_sta']: '${row['codsti']}',
      };
      for (final curb in _curbs(blue: blue)) {
        final [id, side] = curb.id.split(':');
        // Mètres vers l'est et vers le nord.
        final scale = math.cos(43.6 * math.pi / 180) * 111195;
        (double, double) meters(num lon, num lat) =>
            ((lon - 1.42) * scale, (lat - 43.6) * 111195);
        final line = [
          for (final point in curb.points)
            meters(point.longitude, point.latitude),
        ];
        final angle = curb.facing! * math.pi / 180;
        var own = 0;
        var other = 0;
        for (final row in numbers) {
          if ('${row['sti']}' != streets[id]) continue;
          final isOwn = (row['numero'] as int).isEven == (side == 'pair');
          final point = row['geo_point_2d'] as Json;
          final (x, y) = meters(point['lon'] as num, point['lat'] as num);
          for (var i = 1; i < line.length; i++) {
            final (ax, ay) = line[i - 1];
            final (bx, by) = line[i];
            final (dx, dy) = (bx - ax, by - ay);
            final square = dx * dx + dy * dy;
            final along = ((x - ax) * dx + (y - ay) * dy) / square;
            final aside = (dx * (y - ay) - dy * (x - ax)) / math.sqrt(square);
            if (along <= 0 || along >= 1 || aside.abs() > 40) continue;
            // À gauche du tronçon, et le trottoir aussi ?
            final isLeft = dx * math.cos(angle) - dy * math.sin(angle) > 0;
            ((aside > 0) == isLeft) == isOwn ? own++ : other++;
            break;
          }
        }
        if (own + other == 0) continue;
        expect(own, greaterThan(other * 2), reason: curb.id);
        checked++;
      }
    }
    expect(checked, greaterThan(80));
  });

  test('aucune place comptée deux fois, aucune sans son côté', () {
    final rows = {for (final row in _rows('')) '${row['id_seg_sta']}': row};
    final curbs = _curbs();
    expect(curbs.map((curb) => curb.id).toSet(), hasLength(curbs.length));
    for (final curb in curbs) {
      final [id, side] = curb.id.split(':');
      expect(rows[id]!['nb_voit_$side'], greaterThan(0));
      if (curb.capacity case final places?) {
        expect(places, rows[id]!['nb_voit_$side']);
        expect(curb.isCounted, isTrue);
      }
    }
    // La ville compte 38 tronçons sans dire de quel côté.
    final silent = rows.values.where(
      (row) => (row['nb_voit_pair'] ?? 0) + (row['nb_voit_impair'] ?? 0) == 0,
    );
    expect(silent, hasLength(38));
    expect(
      curbs.where((curb) => silent.contains(rows[curb.id.split(':').first])),
      isEmpty,
    );
  });

  test('les statuts se lisent en français', () async {
    final spots = await cityAlone(
      const Toulouse(),
      _answer,
    ).fetchSpots(_stCyprien);
    final byId = {for (final spot in spots) spot.sourceId: spot};
    final code = {for (final row in _rows('')) row['id_seg_sta']: row};
    String idOf(String wanted) => byId.keys.firstWhere(
      (id) => code[id!.split(':')[1]]!['id_reglement'] == wanted,
    )!;
    final center = byId[idOf('2a')]!;
    expect(
      curbSpotStatus(center, _localTime(22, 10)).headline,
      'Payant jusqu’à 20\u00A0h · 1,50\u00A0€/h',
    );
    expect(
      curbSpotStatus(center, _localTime(26, 21)).headline,
      'Gratuit jusqu’à lundi 9\u00A0h',
    );
    // « Résidant de 18h à 9h » : l'abonnement, pas une interdiction.
    final shops = byId[idOf('3b')]!;
    expect(
      curbSpotStatus(shops, _localTime(22, 18, 30)).headline,
      'Payant jusqu’à 19\u00A0h · 1\u00A0€/h',
    );
    expect(
      curbSpotStatus(shops, _localTime(22, 23)).headline,
      'Gratuit jusqu’à demain 9\u00A0h',
    );
  });

  group('ce que la ville ne dit pas clairement', () {
    final segment = _rows('').singleWhere((row) => row['id_seg_sta'] == '2719');
    final numbers = _rows('_numbers');
    List<CityCurb> curbsOf(
      Json changes, {
      List<Json>? meters,
      List<Json>? names,
      List<Json>? zones,
    }) => Toulouse.curbsOf(
      [
        {...segment, 'nb_voitures': 7, ...changes},
      ],
      names ?? numbers,
      meters: meters ?? _rows('_meters'),
      zones: zones ?? _rows('_zones'),
    );

    String? chargeOf({List<Json>? zones, String price = '1.5'}) => curbsOf(
      {'id_reglement': '2a'},
      meters: [
        {
          'id_reglementation': '2a',
          'horaire': '9H-20H',
          'tarif_horaire': price,
          'bareme_tarifaire': 'CV',
        },
      ],
      zones: zones,
    ).first.rules.charge;

    test('sans paliers sûrs, seul le prix de la première heure', () {
      expect(chargeOf(), _center);
      const first = '€1.50 /h; 1 h €1.50';
      Json zone(String text) => {'type': 'Zone Centre-Ville', 'tarifs': text};
      expect(chargeOf(zones: []), first);
      expect(chargeOf(zones: [zone('1heure = 1.50€, soirée = 3€')]), first);
      // Deux grilles pour la même zone.
      expect(
        chargeOf(
          zones: [zone('1heure = 1.50€, 2h = 3€'), zone('1heure = 1.50€')],
        ),
        first,
      );
      // La grille contredit l'horodateur.
      expect(chargeOf(price: '2.0'), '€2.00 /h; 1 h €2.00');
    });

    test('des horodateurs qui se contredisent : rien', () {
      final meters = [
        for (final hours in ['9H-19H', '9H-20H'])
          {'id_reglementation': '2a', 'horaire': hours, 'tarif_horaire': '1.5'},
      ];
      expect(curbsOf({'id_reglement': '2a'}, meters: meters), isEmpty);
      expect(curbsOf({'id_reglement': '2a'}, meters: []), isEmpty);
    });

    test('un prix absurde n’est pas montré', () {
      final [curb, _] = curbsOf(
        {'id_reglement': '2a'},
        meters: [
          {
            'id_reglementation': '2a',
            'horaire': '9H-20H',
            'tarif_horaire': '0',
            'duree_max_sta': '2h30',
          },
        ],
      );
      final noon = DateTime(2026, 12, 21, 12);
      expect(curb.rules.at(noon).permission, CurbPermission.paid);
      expect(curb.rules.chargeAt(noon), isNull);
    });

    test('une zone bleue aux heures mal dites se lit sur place', () {
      final [curb, _] = curbsOf({
        'id_reglement': '623',
        'zone_libelle': 'BLAGNAC CENTRE',
      });
      final answer = curb.rules.at(DateTime(2026, 12, 21, 12));
      expect(answer.permission, CurbPermission.free);
      expect(answer.isCertain, isFalse);
      expect(answer.maxStayMinutes, 120);
      expect(curb.rules.rawRules, [
        'Du lundi au Samedi ap : 8h-18h, durée maximale : 2h',
      ]);
    });

    test('« sans offre », ou une réglementation inconnue : rien', () {
      expect(curbsOf({'id_reglement': '1'}), isEmpty);
      expect(curbsOf({'id_reglement': null}), isEmpty);
      expect(curbsOf({'id_reglement': '9z'}), isEmpty);
    });

    test('des numéros qui ne tranchent pas : rien', () {
      expect(curbsOf({'id_reglement': '0'}), hasLength(2));
      expect(curbsOf({'id_reglement': '0'}, names: []), isEmpty);
      final mixed = [
        for (final (index, row) in numbers.indexed)
          {...row, 'numero': (row['numero'] as int) + index % 2},
      ];
      expect(curbsOf({'id_reglement': '0'}, names: mixed), isEmpty);
    });

    test('un seul numéro, ou ceux du tronçon suivant, ne disent rien', () {
      // Une rue qui monte vers le nord ; les pairs à l'est.
      Json number(int number, double lon, double lat) => {
        'numero': number,
        'sti': 1,
        'libelle': 'RUE DROITE',
        'geo_point_2d': {'lon': lon, 'lat': lat},
      };
      final changes = {
        'id_reglement': '0',
        'codsti': '1',
        'geo_shape': {
          'geometry': {
            'type': 'LineString',
            'coordinates': [
              [1.43, 43.600],
              [1.43, 43.601],
            ],
          },
        },
      };
      final two = number(2, 1.4301, 43.6003);
      final three = number(3, 1.4299, 43.6005);
      // Plus au nord, la numérotation a changé de côté.
      final beyond = [
        for (final n in [6, 8, 10]) number(n, 1.4299, 43.6011),
      ];
      expect(curbsOf(changes, names: [two]), isEmpty);
      expect(curbsOf(changes, names: beyond), isEmpty);
      final curbs = curbsOf(changes, names: [two, three, ...beyond]);
      expect(curbs.map((curb) => curb.facing!.round()), [90, 270]);
      expect(curbs.first.id, endsWith(':pair'));
    });

    test('des places neutralisées ne se comptent plus', () {
      final curbs = curbsOf({'id_reglement': '0', 'neutr_nb_place': 2});
      expect(curbs.map((curb) => curb.capacity), [null, null]);
      expect(curbsOf({'id_reglement': '0', 'neutr_nb_place': 7}), isEmpty);
    });
  });
}
