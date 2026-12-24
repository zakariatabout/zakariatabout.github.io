import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/cities/barcelona.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';

import '../support/cities.dart';
import '../support/osm.dart';

/// Mercat de Sant Antoni.
const _santAntoni = LatLng(41.3786, 2.1617);

/// Vraie réponse de la ville à la demande de l'app, enregistrée le 24/12/2026.
String _recorded() =>
    utf8.decode(gunzip('test/fixtures/cities/barcelona.json.gz'));

final List<Json> _rows =
    (((jsonDecode(_recorded()) as Json)['result'] as Json)['records'] as List)
        .cast<Json>();

/// Une ligne par tronçon : les autres ne redisent que son tracé.
final Map<String, Json> _trams = {
  for (final row in _rows) '${row['ID_TRAM']}': row,
};

/// Heure de Barcelone (UTC+1 en décembre). Le 21 est un lundi.
DateTime _localTime(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour - 1, minute);

/// Chaque texte de l'échantillon, lu à l'œil : ses jours (0 pour lundi) et ses
/// heures.
const _week = [0, 1, 2, 3, 4];
const _meanings = <String, List<(List<int>, List<(double, double)>)>>{
  'de Dl a Dv de 08:00 a 20:00': [
    (_week, [(8, 20)]),
  ],
  'de Dl a Dv  de 09:00 a 20:00': [
    (_week, [(9, 20)]),
  ],
  'de Dl a Dv  de 09:30 a 16:00': [
    (_week, [(9.5, 16)]),
  ],
  'de Dl a Ds de 08:00 a 20:00': [
    ([..._week, 5], [(8, 20)]),
  ],
  'de Dl a Ds  de 09:00 a 20:00': [
    ([..._week, 5], [(9, 20)]),
  ],
  'de Dl a Ds  de 09:00 a 13:00': [
    ([..._week, 5], [(9, 13)]),
  ],
  'de Dl a Ds de 08:00 a 11:00 i de 15:00  a 17:00': [
    ([..._week, 5], [(8, 11), (15, 17)]),
  ],
  'de Dl a Dv de 08:00 a 20:00, Ds de 08:00 a 14:00': [
    (_week, [(8, 20)]),
    ([5], [(8, 14)]),
  ],
  'de Dl a Dv de 06:00 a 20:00, Ds 06:00 a 14:00': [
    (_week, [(6, 20)]),
    ([5], [(6, 14)]),
  ],
};

/// Livraisons dont une autre ligne de la ville dit : « réservé aux résidents
/// hors de l'horaire de livraison ».
const _sharedWithResidents = {'17560', '17561', '17562'};

void main() {
  test('une seule demande, pour le quartier', () async {
    final api = cityAlone(
      const Barcelona(),
      (_) => json({
        'result': {'records': <Object>[]},
      }),
    );
    await api.fetchSpots(_santAntoni);
    final uri = api.requests.single.url;
    expect(uri.host, 'opendata-ajuntament.barcelona.cat');
    expect(uri.path, '/data/api/3/action/datastore_search_sql');
    expect(
      uri.queryParameters['sql'],
      allOf(
        contains('t."LATITUD_I" BETWEEN 41.37540 AND 41.38260'),
        contains('t."LONGITUD_I" BETWEEN 2.15721 AND 2.16679'),
        // Le prix de la ville n'est vrai que pour les véhicules « ECO ».
        isNot(contains('IMPORT')),
      ),
    );
  });

  test('chaque tronçon, heure par heure, dit ce que dit la ville', () {
    final curbs = Barcelona.curbsOf(_rows);
    expect(curbs.map((curb) => curb.stretch).toSet(), _trams.keys.toSet());

    var checked = 0;
    for (final curb in curbs) {
      final tram = _trams[curb.stretch]!;
      final kind = '${tram['TIPUS_TRAM']}';
      for (var half = 0; half < 7 * 48; half++) {
        final day = half ~/ 48;
        final hour = (half % 48) / 2;
        final answer = curb.rules.at(
          DateTime(2026, 12, 21 + day, hour.floor(), half.isOdd ? 59 : 29),
        );
        final isInHours =
            kind != 'VR' &&
            _meanings['${tram['DESCRIPCIO']}']!.any(
              (period) =>
                  period.$1.contains(day) &&
                  period.$2.any((span) => hour >= span.$1 && hour < span.$2),
            );
        expect(answer.permission, switch (kind) {
          'VR' => CurbPermission.reserved,
          'DUM' when isInHours => CurbPermission.loadingOnly,
          _ when isInHours => CurbPermission.paid,
          _ when tram['PARQUING_SOLS_DINS_HORARI'] == '1' =>
            CurbPermission.forbidden,
          _ when _sharedWithResidents.contains(curb.stretch) =>
            CurbPermission.reserved,
          _ => CurbPermission.free,
        }, reason: '${curb.id}, $kind, jour $day, $hour h');
        expect(
          answer.maxStayMinutes,
          answer.permission == CurbPermission.paid
              ? int.parse('${tram['TEMPS_MAXIM']}') * 60
              : null,
        );
        expect(answer.isCertain, isTrue);
        checked++;
      }
    }
    expect(checked, 197 * 336);
  });

  test('les places d’un tronçon ne comptent qu’une fois', () {
    final curbs = Barcelona.curbsOf(_rows);
    final places = <String, int>{};
    for (final curb in curbs) {
      places.update(
        curb.stretch!,
        (count) => count + curb.capacity!,
        ifAbsent: () => curb.capacity!,
      );
    }
    expect(places, {
      for (final MapEntry(key: id, value: tram) in _trams.entries)
        id: int.parse('${tram['PLACES']}'),
    });
    // Un morceau dessiné deux fois ne reste qu'une fois : 837 en a deux, l'un
    // sur l'autre.
    expect(curbs.where((curb) => curb.stretch == '837'), hasLength(1));
    expect(curbs.map((curb) => curb.id).toSet(), hasLength(curbs.length));
  });

  group('le statut d’une place', () {
    late List<ParkingSpot> spots;

    setUp(() async {
      spots = await cityAlone(
        const Barcelona(),
        (_) => json(_recorded()),
      ).fetchSpots(_santAntoni);
    });

    String Function(DateTime time) headlineOf(String tram) {
      final spot = spots.firstWhere(
        (spot) => spot.sourceId!.startsWith('bcn:$tram-'),
      );
      return (time) => curbSpotStatus(spot, time).headline;
    }

    test('verte : payante aux heures dites, sans le prix des « ECO »', () {
      final headline = headlineOf('837');
      final spot = spots.firstWhere((spot) => spot.sourceId == 'bcn:837-0');

      expect(headline(_localTime(21, 10)), 'Payant jusqu’à 20\u00A0h');
      expect(
        curbSpotStatus(spot, _localTime(21, 10)).detail,
        'Ensuite, gratuit. 1\u00A0h au plus.',
      );
      expect(
        headline(_localTime(27, 10)),
        'Gratuit jusqu’à demain 8\u00A0h, sauf panneau contraire',
      );
      expect(spot.streetName, 'Villarroel');
      expect(spot.rules!.charge, isNull);
      // Les jours fériés suivent une autre règle.
      expect(spot.rules!.mentionsHolidays, isTrue);
    });

    test('livraison : jamais proposée à ses heures', () {
      expect(
        headlineOf('17560')(_localTime(21, 10)),
        'Livraisons jusqu’à 20\u00A0h',
      );
      expect(
        headlineOf('17560')(_localTime(21, 22)),
        'Réservé\u00A0: résidents jusqu’à demain 8\u00A0h',
      );
      // « Seulement dans l'horaire » : la voie sert ensuite à circuler.
      final [closing, ...] = [
        for (final MapEntry(key: id, value: tram) in _trams.entries)
          if (tram['TIPUS_TRAM'] == 'DUM' &&
              tram['DESCRIPCIO'] == 'de Dl a Dv  de 09:30 a 16:00')
            id,
      ];
      expect(
        headlineOf(closing)(_localTime(21, 17)),
        'Stationnement interdit jusqu’à demain 9\u00A0h\u00A030',
      );
    });
  });

  test('les textes de toute la ville', () {
    expect(
      {
        for (final text in [
          'de Dl a Dg de 09:00 a 20:00 - inclòs festius',
          'de Dl a Dg  de 00:00 a 24:00, inclòs festius',
          'de Dl a Dv  de 10:00 a 17:000',
          'de Dl a Dv de 09:00 a 13:00, Ds de 08:30 a 10:00',
          'de Dl a Ds de 08:00 a 10:30 i de 16:00 a 17:30',
          'de Dl a Dv de 08:00 a 20:00. Exclusiu resident 08:00 a 20:00',
          'FUTBOL: de Dl a Dv de 09:00 a 20:00 (excepte festes Fútbol).',
          null,
        ])
          text: Barcelona.hoursIn(text),
      },
      {
        'de Dl a Dg de 09:00 a 20:00 - inclòs festius': 'Mo-Su 09:00-20:00',
        'de Dl a Dg  de 00:00 a 24:00, inclòs festius': 'Mo-Su 00:00-24:00',
        'de Dl a Dv  de 10:00 a 17:000': 'Mo-Fr 10:00-17:00',
        'de Dl a Dv de 09:00 a 13:00, Ds de 08:30 a 10:00':
            'Mo-Fr 09:00-13:00, Sa 08:30-10:00',
        'de Dl a Ds de 08:00 a 10:30 i de 16:00 a 17:30':
            'Mo-Sa 08:00-10:30,16:00-17:30',
        'de Dl a Dv de 08:00 a 20:00. Exclusiu resident 08:00 a 20:00': null,
        'FUTBOL: de Dl a Dv de 09:00 a 20:00 (excepte festes Fútbol).': null,
        null: null,
      },
    );
  });

  test('horaire illisible, absent ou nouveau : jamais « gratuit »', () {
    CurbAnswer sunday(Json changes) => Barcelona.curbsOf([
      {..._trams['837']!, ...changes},
    ]).single.rules.at(DateTime(2026, 12, 27, 10));

    expect(sunday({}).permission, CurbPermission.free);
    const football =
        'FUTBOL: de Dl a Dv de 09:00 a 20:00 (excepte festes Fútbol).';
    expect(sunday({'DESCRIPCIO': football}).permission, CurbPermission.paid);
    expect(sunday({'DESCRIPCIO': football}).isCertain, isFalse);
    expect(sunday({'DESCRIPCIO': null}).permission, CurbPermission.paid);
    expect(
      sunday({'PARQUING_SOLS_DINS_HORARI': null}).permission,
      CurbPermission.forbidden,
    );
    expect(sunday({'TIPUS_TRAM': 'NOU'}).permission, CurbPermission.reserved);

    final [curb] = Barcelona.curbsOf([
      {..._trams['837']!, 'DESCRIPCIO': football},
    ]);
    expect(curb.rules.rawRules, [football]);
    // Des minutes ou des jours ne se lisent pas en heures.
    final [other] = Barcelona.curbsOf([
      {..._trams['837']!, 'TIPUS_FRACCIO': '0', 'TEMPS_MAXIM': '30'},
    ]);
    expect(other.rules.at(DateTime(2026, 12, 21, 10)).maxStay, isNull);
  });
}
