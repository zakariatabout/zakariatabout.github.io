import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/cities/washington.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';

import '../support/cities.dart';
import '../support/osm.dart';

/// Gallery Place, au coin de 7th Street et H Street NW.
const _galleryPlace = LatLng(38.8997, -77.0219);

/// Vraie réponse de la ville à la demande de l'app, autour de ce carrefour,
/// enregistrée le 24/12/2026.
String _recorded() =>
    utf8.decode(gunzip('test/fixtures/cities/washington.json.gz'));

final List<CityFeature> _faces = CityReader.featuresOf(
  jsonDecode(_recorded()),
  Uri(),
);

/// Heure de Washington (UTC−5 en décembre). Le 21 est un lundi.
DateTime _localTime(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour + 5, minute);

/// Ce que l'app fait d'un texte de la ville, sur un côté de rue quelconque.
CurbRules _rulesOf(String? text) => Washington.curbsOf([
  (
    fields: {'GLOBALID': '1', 'PTP_POLICY_DESC': text},
    lines: const [
      [LatLng(38.9, -77.02), LatLng(38.9, -77.021)],
    ],
  ),
]).single.rules;

void main() {
  test('une seule demande : les côtés de rue payants', () async {
    final api = cityAlone(const Washington(), (_) => json('{"features":[]}'));
    await api.fetchSpots(_galleryPlace);
    final uri = api.requests.single.url;
    expect(uri.host, 'maps2.dcgis.dc.gov');
    expect(uri.path, endsWith('/MapServer/0/query'));
    expect(uri.queryParameters['geometry'], startsWith('-77.02662,38.89640,'));
    // Les autres codes n'ont pas de sens publié.
    expect(uri.queryParameters['where'], 'PRK_POL=1');
    expect(
      uri.queryParameters['outFields']!.split(',').toSet(),
      _faces.first.fields.keys.toSet(),
    );
  });

  // La même question posée autrement : à chaque demi-heure de la semaine, la
  // phrase de la ville qui s'applique, son prix et sa durée.
  test('110 côtés de rue, heure par heure, disent ce que dit la ville', () {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    int clock(Match match, int group) {
      final hour = int.parse(match[group]!) % 12;
      return (match[group + 2] == 'PM' ? hour + 12 : hour) * 60 +
          int.parse(match[group + 1]!);
    }

    final curbs = Washington.curbsOf(_faces);
    // Un carrefour coupe quelques côtés de rue en deux.
    expect(
      curbs.map((curb) => curb.id.split('}').first).toSet(),
      hasLength(110),
    );
    final byFace = {for (final curb in curbs) curb.id: curb};
    final moments = [
      for (var day = 0; day < 7; day++)
        for (var half = 0; half < 48; half++)
          for (final minute in [0, 29]) (day, half * 30 + minute),
    ]..shuffle(math.Random(7));
    final said = <CurbPermission, int>{};
    for (final (:fields, lines: _) in _faces) {
      final rules = byFace[fields['GLOBALID']]!.rules;
      final text = '${fields['PTP_POLICY_DESC'] ?? ''}';
      final phrases = RegExp(
        r'(\d\d):(\d\d)(AM|PM)-(\d\d):(\d\d)(AM|PM) (\w{3})(?:-(\w{3}))? '
        r'\$([\d.]+) (\d+)',
      ).allMatches(text).toList();
      expect(phrases.length, text.isEmpty ? 0 : text.split(',').length);
      bool covers(Match phrase, int day, int minute) =>
          names.indexOf(phrase[7]!) <= day &&
          day <= names.indexOf(phrase[8] ?? phrase[7]!) &&
          clock(phrase, 1) <= minute &&
          minute <= clock(phrase, 4) - 1;
      bool isSaid(Iterable<int> days, int from, int to) => [
        for (var minute = from; minute < to; minute += 30) minute,
      ].any((m) => days.any((d) => phrases.any((p) => covers(p, d, m))));
      for (final (day, minute) in moments) {
        final active = phrases.where((phrase) => covers(phrase, day, minute));
        final frame = day < 5 ? const [0, 1, 2, 3, 4, 5, 6] : [day];
        // Muette en pleine journée : jamais « gratuit ».
        final isSilent =
            isSaid(frame, 0, 24 * 60) &&
            (minute >= 7 * 60 || isSaid(frame, 0, minute + 1)) &&
            (minute < 18 * 60 + 30 || isSaid(frame, minute, 24 * 60));
        final expected = text.isEmpty || active.isNotEmpty
            ? CurbPermission.paid
            : isSilent
            ? CurbPermission.reserved
            : CurbPermission.free;
        final wall = DateTime(2026, 12, 21 + day, minute ~/ 60, minute % 60);
        final answer = rules.at(wall);
        final reason = '$text, ${names[day]} $minute';
        expect(answer.permission, expected, reason: reason);
        expect(answer.isCertain, isTrue);
        if (active.isNotEmpty) {
          expect(active, hasLength(1), reason: reason);
          final [phrase] = active.toList();
          expect(answer.maxStayMinutes, int.parse(phrase[10]!));
          expect(
            rules.chargeAt(wall),
            '\$${double.parse(phrase[9]!).toStringAsFixed(2)} /h',
            reason: reason,
          );
        }
        said.update(expected, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    expect(said.values.reduce((a, b) => a + b), 110 * 7 * 48 * 2);
    expect(said.keys, hasLength(3));
  });

  test('le statut à l’heure de pointe, le soir, la nuit', () async {
    final spots = await cityAlone(
      const Washington(),
      (_) => json(_recorded()),
    ).fetchSpots(_galleryPlace);
    // 9 h 30 à 16 h, puis 18 h 30 à 22 h : entre les deux, la fourrière.
    final spot = spots.singleWhere(
      (spot) => spot.sourceId == 'dc:{09E6A22E-DF3A-4FC9-B674-ECBDC99F9A76}',
    );
    String headline(DateTime time) => curbSpotStatus(spot, time).headline;

    expect(spot.streetName, 'H St NW');
    expect(spot.capacity, 7);
    expect(
      headline(_localTime(21, 10)),
      'Payant jusqu’à 16\u00A0h · 2,30\u00A0\$/h',
    );
    expect(
      curbSpotStatus(spot, _localTime(21, 10)).detail,
      'Ensuite, réservé. 4\u00A0h au plus.',
    );
    expect(
      headline(_localTime(21, 17)),
      'Réservé\u00A0: un usage particulier jusqu’à 18\u00A0h\u00A030',
    );
    expect(
      headline(_localTime(21, 20)),
      'Payant jusqu’à 22\u00A0h · 2,75\u00A0\$/h',
    );
    expect(
      headline(_localTime(27, 12)),
      'Gratuit jusqu’à demain 7\u00A0h, sauf panneau contraire',
    );
  });

  test('un côté de rue coupé par un carrefour garde ses deux morceaux', () {
    final [face] = [
      for (final face in _faces)
        if (face.fields['BLOCK_ADDRESS'] == '500 I ST NW' &&
            face.lines.length == 2)
          face,
    ];
    final curbs = Washington.curbsOf([face]);
    expect(curbs.map((curb) => curb.points), face.lines);
    expect(curbs.map((curb) => curb.id).toSet(), hasLength(2));
    // Cinq places pour les deux : ni dix, ni cinq d'un seul côté.
    expect(curbs.map((curb) => curb.capacity), [null, null]);
  });

  // Textes relevés dans toute la ville le 24/12/2026.
  // La ville trace les deux côtés d'une rue à six mètres l'un de l'autre : la
  // lettre du côté doit dire lequel est lequel.
  test('le côté annoncé est celui du tracé, face à face', () {
    double middle(CityCurb curb, double Function(LatLng point) axis) =>
        (axis(curb.points.first) + axis(curb.points.last)) / 2;
    final blocks = <String, List<CityCurb>>{};
    for (final curb in Washington.curbsOf(_faces)) {
      expect(curb.facing, isNotNull, reason: curb.id);
      blocks.putIfAbsent(curb.stretch!, () => []).add(curb);
    }
    var pairs = 0;
    for (final sides in blocks.values) {
      final byFacing = {for (final curb in sides) curb.facing: curb};
      if (sides.length != 2 || byFacing.length != 2) continue;
      pairs++;
      if (byFacing case {0.0: final north, 180.0: final south}) {
        double latitude(LatLng point) => point.latitude;
        expect(middle(north, latitude), greaterThan(middle(south, latitude)));
      } else {
        double longitude(LatLng point) => point.longitude;
        expect(
          middle(byFacing[90.0]!, longitude),
          greaterThan(middle(byFacing[270.0]!, longitude)),
        );
      }
    }
    expect(pairs, greaterThan(30));
  });

  group('les textes que ce quartier n’a pas', () {
    CurbAnswer at(CurbRules rules, int day, int hour, [int minute = 0]) =>
        rules.at(DateTime(2026, 12, day, hour, minute));

    test('minuit s’écrit de trois façons ; la journée finit à 24 h', () {
      final waterfront = _rulesOf(
        r'12:00AM-03:00AM Mon-Sun $8.00 180,03:00AM-10:00AM Mon-Sat $3.00 420,'
        r'10:00AM-06:00PM Mon-Sat $5.00 120,06:00PM-12:00AM Mon-Sun $8.00 540',
      );
      expect(waterfront.chargeAt(DateTime(2026, 12, 21)), r'$8.00 /h');
      expect(waterfront.chargeAt(DateTime(2026, 12, 21, 3)), r'$3.00 /h');
      expect(at(waterfront, 27, 23, 59).permission, CurbPermission.paid);
      final union = _rulesOf(
        r'00:00AM-07:00AM Tue-Fri $6.90 060,00:00AM-24:00AM Sat-Sat $6.90 060,'
        r'09:30AM-04:00PM Mon-Fri $6.90 060,06:30PM-24:00AM Mon-Fri $6.90 060',
      );
      expect(at(union, 26, 23, 59).permission, CurbPermission.paid);
      expect(at(union, 26, 23, 59).maxStayMinutes, 60);
      expect(at(union, 22, 8).permission, CurbPermission.reserved);
      expect(at(union, 27, 12).permission, CurbPermission.free);
    });

    test('le soir seulement : la journée n’est pas gratuite pour autant', () {
      final rules = _rulesOf(r'06:30PM-10:00PM Mon-Sat $2.30 210');
      expect(at(rules, 21, 12).permission, CurbPermission.reserved);
      expect(at(rules, 21, 19).permission, CurbPermission.paid);
    });

    test('« No limit » ; un tarif trop beau n’est pas montré', () {
      final open = _rulesOf(r'07:00AM-09:30PM Mon-Sat $2.30 No limit');
      expect(at(open, 21, 12).maxStay, isNull);
      expect(open.charge, r'$2.30 /h');
      final cheap = _rulesOf(r'07:00AM-06:30PM Mon-Sat $0.25 480');
      expect(at(cheap, 21, 12).permission, CurbPermission.paid);
      expect(cheap.charge, isNull);
    });

    test('un texte illisible : payant, et à lire sur place', () {
      for (final text in [
        'Nats Park Zone Progressive',
        r'07:00AM-04:00PM Mon-Fri $2.30 120, 07:00AM-06:30 Sat $2.30 120, '
            r'06:30PM-10:00PM Mon-Fri $2.30 210',
        '07:00AM-10:30AM, 02:30PM-6:30pm M-F, 2 hour limit; '
            r'07:00AM-06:30PM Sat, $2.30/hr',
        r'07:00AM-06:30PM Mon-Sat $2.30 180, 06:30PM-07:00AM $2.30 750',
        r'07:00PM-07:00AM Mon-Sat $2.30 720',
      ]) {
        final rules = _rulesOf(text);
        for (final hour in [3, 12, 20]) {
          final answer = at(rules, 27, hour);
          expect(answer.permission, CurbPermission.paid, reason: text);
          expect(answer.isCertain, isFalse, reason: text);
        }
        expect(rules.charge, isNull);
        expect(rules.rawRules, [text]);
      }
    });

    test('payant, sans un mot de plus : payant, sans heure', () {
      final rules = _rulesOf(null);
      expect(at(rules, 27, 3).permission, CurbPermission.paid);
      expect(at(rules, 27, 3).until, isNull);
    });
  });
}
