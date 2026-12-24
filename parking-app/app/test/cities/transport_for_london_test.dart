import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/cities/transport_for_london.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';

import '../support/cities.dart';
import '../support/osm.dart';

/// Carrefour de Vauxhall Cross.
const _vauxhall = LatLng(51.4857, -0.1239);

/// Vraie réponse de TfL à la demande de l'app, enregistrée le 24/12/2026.
String _recorded() =>
    utf8.decode(gunzip('test/fixtures/cities/transport_for_london.json.gz'));

final List<CityFeature> _features = CityReader.featuresOf(
  jsonDecode(_recorded()),
  Uri(),
);

/// Heure de Londres (UTC en décembre). Le 21 est un lundi.
DateTime _localTime(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour, minute);

String _textOf(Json row) =>
    '${row['PROHIBITION']} | ${row['DAY_TIME']} | ${row['EXEMPTION']}';

/// Chaque texte de l'échantillon, lu à l'œil : ce que le trottoir permet, les
/// jours (0 pour lundi), les heures, la durée en minutes. Le reste du temps,
/// c'est interdit. Faux à la fin : le panneau reste à lire.
typedef _Meaning = (CurbPermission, List<int>, List<(int, int)>, int?, bool);
const _monSat = [0, 1, 2, 3, 4, 5];
const _daily = [..._monSat, 6];
const _day = [(0, 24)];
const _meanings = <String, _Meaning>{
  'No Stopping At Any Time | null | null': (
    CurbPermission.forbidden, _daily, _day, null, true, //
  ),
  'No Stopping | Mon-Sat 7am - 7pm | null': (
    CurbPermission.forbidden, _daily, _day, null, false, //
  ),
  'No Stopping At Any Time | null | Except buses': (
    CurbPermission.reserved, _daily, _day, null, true, //
  ),
  'No Stopping At Any Time | null | Except taxis at authorised times': (
    CurbPermission.reserved, _daily, _day, null, true, //
  ),
  'Parking | Mon-Sat 7am - 7pm | 30 mins No return within 1 hour': (
    CurbPermission.allowed, _monSat, [(7, 19)], 30, true, //
  ),
  'Parking | Mon-Sat 7am - 7pm | 1 hour No return within 2 hours': (
    CurbPermission.allowed, _monSat, [(7, 19)], 60, true, //
  ),
  'No Stopping | Mon-Sat 7am - 7pm | '
      'Except 10am-4pm parking 30 mins No return within 1 hour': (
    CurbPermission.allowed, _monSat, [(10, 16)], 30, true, //
  ),
  'Parking | null | 2 mins pick up or set down only': (
    CurbPermission.forbidden, _daily, _day, null, false, //
  ),
  'Parking at any time | null | Solo Motor Bicycles Only': (
    CurbPermission.allowed, _daily, _day, null, true, //
  ),
  'Parking on any day | Any Day 10am - 4pm | Solo Motor Bicycles Only': (
    CurbPermission.allowed, _daily, [(10, 16)], null, true, //
  ),
  'No Stopping | Mon-Sat 7am - 7pm | Except 10am-4pm loading max 20 mins': (
    CurbPermission.loadingOnly, _monSat, [(10, 16)], null, true, //
  ),
  'No Stopping | Mon-Sat 7am - 7pm | Except 10am-4pm loading max 20 mins '
      "and disabled persons' vehicles max 3 hours": (
    CurbPermission.loadingOnly, _monSat, [(10, 16)], null, true, //
  ),
  'No Stopping | Mon-Sat 7am - 7pm | Except loading max 20 mins': (
    CurbPermission.loadingOnly, _monSat, [(7, 19)], null, true, //
  ),
  'No Stopping | Mon-Sat 7am - 7pm | Except loading max 20 mins '
      "and disabled persons' vehicles max 3 hours": (
    CurbPermission.loadingOnly, _monSat, [(7, 19)], null, true, //
  ),
  'No Stopping | Mon-Sat 7am - 7pm | Except loading max 40 mins '
      "and disabled persons' vehicles max 3 hours": (
    CurbPermission.loadingOnly, _monSat, [(7, 19)], null, true, //
  ),
  'No Stopping At Any Time | null | Except loading max 20 mins': (
    CurbPermission.loadingOnly, _daily, _day, null, true, //
  ),
  'No Stopping At Any Time | null | Except Loading max 40 mins': (
    CurbPermission.loadingOnly, _daily, _day, null, true, //
  ),
  'No Stopping At Any Time | null | Except loading max 20 mins '
      "and disabled persons' vehicles max 3 hours": (
    CurbPermission.loadingOnly, _daily, _day, null, true, //
  ),
  'No Stopping At Any Time | null | Except loading max 20 mins '
      "and disabled person's vehicles max 20 mins": (
    CurbPermission.loadingOnly, _daily, _day, null, true, //
  ),
  'No Stopping At Any Time | null | '
      'Except 10am-4pm and 7pm-7am loading max 20 mins': (
    CurbPermission.loadingOnly, //
    _daily,
    [(0, 7), (10, 16), (19, 24)],
    null,
    true,
  ),
};

/// Un tronçon que TfL décrirait ainsi.
CityCurb? _control(String type, String ban, String? hours, String? except) =>
    TransportForLondon.curbsOf([
      (
        fields: {
          'OBJECTID': 1,
          'ORDER_TYPE': type,
          'PROHIBITION': ban,
          'DAY_TIME': hours,
          'EXEMPTION': except,
          'STREET_NAME': 'A202 KENNINGTON LANE',
        },
        lines: const [
          [_vauxhall, LatLng(51.4859, -0.1239)],
        ],
      ),
    ]).firstOrNull;

void main() {
  test('une seule demande, pour le quartier', () async {
    final api = cityAlone(
      const TransportForLondon(),
      (_) => json({'type': 'FeatureCollection', 'features': <Object>[]}),
    );
    await api.fetchSpots(_vauxhall);
    final uri = api.requests.single.url;
    expect(uri.host, 'services1.arcgis.com');
    expect(uri.path, endsWith('/TfL_Red_Route_Controls/FeatureServer/1/query'));
    expect(
      uri.queryParameters['geometry'],
      '-0.12978,51.48240,-0.11822,51.48960',
    );
    expect(uri.queryParameters['outFields'], contains('EXEMPTION'));
  });

  test('chaque tronçon, heure par heure, dit ce que dit TfL', () {
    final rows = {
      for (final feature in _features)
        '${feature.fields['OBJECTID']}': feature.fields,
    };
    final curbs = TransportForLondon.curbsOf(_features);
    expect(
      curbs.length,
      _features.fold(0, (count, feature) => count + feature.lines.length),
    );
    expect(curbs.map((curb) => curb.id).toSet(), hasLength(curbs.length));

    var checked = 0;
    for (final curb in curbs) {
      final text = _textOf(rows[curb.id.split('-').first]!);
      final (use, days, spans, stay, isCertain) = _meanings[text]!;
      for (var half = 0; half < 7 * 48; half++) {
        final day = half ~/ 48;
        final hour = (half % 48) / 2;
        final answer = curb.rules.at(
          DateTime(2026, 12, 21 + day, hour.floor(), half.isOdd ? 59 : 29),
        );
        final isInHours =
            days.contains(day) &&
            spans.any((span) => hour >= span.$1 && hour < span.$2);
        expect(
          answer.permission,
          isInHours ? use : CurbPermission.forbidden,
          reason: '${curb.id}, $text, jour $day, $hour h',
        );
        expect(answer.maxStayMinutes, isInHours ? stay : null);
        expect(answer.isCertain, isCertain);
        checked++;
      }
    }
    expect(checked, 177 * 336);
  });

  group('le statut d’une place', () {
    late List<ParkingSpot> spots;

    setUp(() async {
      spots = await cityAlone(
        const TransportForLondon(),
        (_) => json(_recorded()),
      ).fetchSpots(_vauxhall);
    });

    ParkingSpot spotOf(String text) {
      final row = _features
          .firstWhere((feature) => _textOf(feature.fields) == text)
          .fields;
      return spots.singleWhere(
        (spot) => spot.sourceId == 'tfl:${row['OBJECTID']}-0',
      );
    }

    test('ligne rouge simple : ce qui suit ses heures se lit sur place', () {
      final spot = spotOf('No Stopping | Mon-Sat 7am - 7pm | null');
      final sunday = curbSpotStatus(spot, _localTime(27, 10));
      expect(sunday.headline, 'Stationnement interdit');
      expect(sunday.detail, 'Une condition est à lire sur place.');
      expect(spot.rules!.rawRules, ['No Stopping · Mon-Sat 7am - 7pm']);
      expect(spot.regime, ParkingRegime.interdit);
    });

    test('place : permise à ses heures, jamais promise ensuite', () {
      final spot = spotOf(
        'No Stopping | Mon-Sat 7am - 7pm | '
        'Except 10am-4pm parking 30 mins No return within 1 hour',
      );
      final midday = curbSpotStatus(spot, _localTime(21, 12));
      expect(midday.headline, 'Autorisé jusqu’à 16\u00A0h · prix non précisé');
      expect(
        midday.detail,
        'Ensuite, stationnement interdit. 30\u00A0min au plus.',
      );
      expect(
        curbSpotStatus(spot, _localTime(21, 17)).headline,
        'Stationnement interdit jusqu’à demain 10\u00A0h',
      );
    });

    test('arrêt de bus : réservé en permanence', () {
      final spot = spotOf('No Stopping At Any Time | null | Except buses');
      expect(
        curbSpotStatus(spot, _localTime(27, 3)).headline,
        'Réservé\u00A0: bus',
      );
    });
  });

  test('les cas rares du reste de Londres', () {
    const bay = 'Parking & Disabled Persons Vehicles';
    const loading = 'Loading and Unloading Only';
    CurbAnswer sunday(String type, String ban, String? hours, String? except) =>
        _control(
          type,
          ban,
          hours,
          except,
        )!.rules.at(DateTime(2026, 12, 27, 11));

    final always = sunday(bay, 'Parking at any time', null, null);
    expect(always.permission, CurbPermission.allowed);
    expect(always.isCertain, isTrue);

    // « Any Day » compte le dimanche, « Mon-Sat » non.
    const anyDay = 'Any Day 7am - 7pm';
    const parking = 'Parking 1 hour No return within 2 hours';
    expect(
      sunday(bay, 'No Stopping on any day', anyDay, parking).maxStayMinutes,
      60,
    );
    // Des places sans heures : rien n'est promis.
    const hourless = '30 mins No return within 1 hour';
    final parked = sunday(bay, 'Parking', null, hourless);
    expect(parked.permission, CurbPermission.forbidden);
    expect(parked.isCertain, isFalse);
    // Une exception pour les bus n'ouvre pas la place aux voitures.
    const buses = 'Except buses 1 hour No return within 2 hours';
    expect(
      sunday(bay, 'No Stopping At Any Time', null, buses).permission,
      CurbPermission.forbidden,
    );
    // Des heures de match, des jours écrits dans l'exception.
    const match = 'Mon-Sat 7am-7pm or Event days 7am-8.30pm';
    expect(
      sunday(loading, 'No Stopping', match, 'Except loading max 20 mins'),
      isA<CurbAnswer>()
          .having((a) => a.permission, 'usage', CurbPermission.loadingOnly)
          .having((a) => a.isCertain, 'sûr', isFalse),
    );
    // TfL laisse ces places à l'arrondissement : rien à en dire.
    expect(_control('Borough Bays', 'Borough Bays', null, null), isNull);
    // Une sorte de tronçon encore inconnue ne s'ouvre à personne.
    expect(
      sunday('New type', 'Parking', null, null).permission,
      CurbPermission.forbidden,
    );
    // Le numéro de la route n'est pas le nom de la rue.
    expect(
      _control(bay, 'Parking at any time', null, null)!.streetName,
      'KENNINGTON LANE',
    );
  });

  test('les heures écrites à l’anglaise', () {
    const texts = {
      'Mon-Sat 7am - 7pm': 'Mo-Sa 07:00-19:00',
      'Any Day 8am - 7pm': 'Mo-Su 08:00-19:00',
      'Mon-Fri 7am - 10am and 4pm - 7pm': 'Mo-Fr 07:00-10:00,16:00-19:00',
      'Any Day 10am to 12pm and 7pm-12am': 'Mo-Su 10:00-12:00,19:00-00:00',
      'Mon-Sat 7am-7pm or Event days 7am-8.30pm': null,
      'Mon-Sat 10am-Noon': null,
    };
    expect({
      for (final text in texts.keys) text: TransportForLondon.hoursIn(text),
    }, texts);
  });
}
