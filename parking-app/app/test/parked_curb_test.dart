import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';
import 'package:parking_app/services/parked_curb.dart';
import 'package:parking_app/services/parking_timer_store.dart';

const _distance = Distance(roundResult: false);
const _car = LatLng(52.5070, 13.4400);

/// Trottoir d'est en ouest, à [north] mètres au nord de la voiture.
ParkingSpot _curb(
  Map<String, String> tags, {
  double north = 0,
  String zone = 'Europe/Berlin',
}) {
  final middle = _distance.offset(_car, north, 0);
  return ParkingSpot(
    regime: ParkingRegime.payant,
    origin: StreetRulesOrigin.openStreetMap,
    points: [
      _distance.offset(middle, 60, 270),
      _distance.offset(middle, 60, 90),
    ],
    streetName: 'Simon-Dach-Straße',
    timeZoneId: zone,
    rules: CurbRules.fromTags((attribute) => tags[attribute]),
  );
}

const _paid = {
  'fee:conditional': 'yes @ (Mo-Sa 09:00-20:00); no @ (Mo-Sa 20:00-09:00; Su)',
  'maxstay': '2 hours',
  'charge': '3 EUR/hour',
};

void main() {
  group('quelle règle est celle de la voiture', () {
    test('la même des deux côtés de la rue : c’est elle', () {
      final curb = ParkedCurb.of(_car, [
        _curb(_paid, north: 6),
        _curb(_paid, north: -6),
      ]);
      // Jeudi 24 décembre 2026, 11 h à Berlin.
      final status = curbSpotStatus(curb!.spot, DateTime.utc(2026, 12, 24, 10));
      expect(status.headline, startsWith('Payant jusqu’à 20\u00A0h'));
      expect(status.detail, contains('2\u00A0h au plus'));
    });

    test('différente d’un trottoir à l’autre : on ne choisit pas', () {
      expect(
        ParkedCurb.of(_car, [
          _curb(_paid, north: 6),
          _curb({'restriction': 'no_parking'}, north: -6),
        ]),
        isNull,
      );
    });

    test('un trottoir plus loin est celui d’un autre', () {
      expect(ParkedCurb.of(_car, [_curb(_paid, north: 30)]), isNull);
      expect(
        ParkedCurb.of(_car, [
          _curb(_paid),
          _curb({'restriction': 'no_parking'}, north: 30),
        ]),
        isNotNull,
      );
    });

    test('sans règle publiée, rien', () {
      expect(
        ParkedCurb.of(_car, [
          ParkingSpot(regime: ParkingRegime.payant, points: const [_car]),
        ]),
        isNull,
      );
    });
  });

  test('retenue avec la voiture, elle se relit telle quelle', () {
    final timer = ParkingTimer(curb: ParkedCurb(_curb(_paid)));
    expect(timer.isEmpty, isFalse);
    final read = ParkingTimer.fromJson(jsonDecode(jsonEncode(timer.toJson())));
    for (final hour in [3, 10, 19]) {
      final at = DateTime.utc(2026, 12, 24, hour);
      final before = curbSpotStatus(timer.curb!.spot, at);
      final after = curbSpotStatus(read.curb!.spot, at);
      expect(after.headline, before.headline);
      expect(after.detail, before.detail);
    }
    for (final raw in [
      null,
      'x',
      {'regime': 'payant'},
      {'regime': 'inconnu', 'origin': 'openStreetMap', 'rules': {}},
      {'regime': 'payant', 'origin': 'openStreetMap', 'rules': 3},
    ]) {
      expect(ParkedCurb.fromJson(raw), isNull, reason: '$raw');
    }
  });

  group('ce qui va changer', () {
    StreetChange? after(Map<String, String> tags, DateTime instant) =>
        ParkingTimer(
          curb: ParkedCurb(_curb(tags)),
        ).changeAfter(instant, isParis: false);

    test('gratuite la nuit, payante demain à 9\u00A0h', () {
      final change = after(_paid, DateTime.utc(2026, 12, 23, 21))!;
      expect(change.at, DateTime.utc(2026, 12, 24, 8));
      expect(change.localTime.hour, 9);
      expect(change.isBan, isFalse);
    });

    test('payante, puis gratuite : rien à faire', () {
      expect(after(_paid, DateTime.utc(2026, 12, 24, 10)), isNull);
    });

    test('payante, puis interdite : il faut bouger', () {
      final change = after({
        'fee': 'yes',
        'restriction:conditional': 'no_stopping @ (Mo-Fr 16:00-18:00)',
      }, DateTime.utc(2026, 12, 24, 10))!;
      expect(change.at, DateTime.utc(2026, 12, 24, 15));
      expect(change.isBan, isTrue);
    });

    test('la nuit du changement d’heure compte juste', () {
      // Samedi 27 mars 2027, 22 h à Berlin ; dimanche à 3 h, l'heure avance.
      final change = after({
        'restriction:conditional': 'no_parking @ (Su 09:00-12:00)',
      }, DateTime.utc(2027, 3, 27, 21))!;
      expect(change.at, DateTime.utc(2027, 3, 28, 7));
      expect(change.localTime.hour, 9);
    });

    test('une condition illisible ne promet rien', () {
      expect(
        after({
          'fee': 'no',
          'restriction:conditional':
              'no_parking @ (Mo-Fr 16:00-18:00); no_parking @ (snow)',
        }, DateTime.utc(2026, 12, 24, 10)),
        isNull,
      );
    });

    test('à Paris, la règle commune ; dans un parking, aucune', () {
      // Vendredi 13 novembre 2026, 22 h à Paris.
      final evening = DateTime.utc(2026, 11, 13, 21);
      final paid = DateTime.utc(2026, 11, 14, 8);
      const street = ParkingTimer.empty;
      expect(street.changeAfter(evening, isParis: true)!.at, paid);
      expect(street.changeAt(paid, isParis: true)!.isBan, isFalse);
      for (final other in [
        DateTime.utc(2026, 11, 14, 8, 30),
        DateTime.utc(2026, 11, 13, 19),
        // Dimanche 9 h : rien ne devient payant.
        DateTime.utc(2026, 11, 15, 8),
      ]) {
        expect(street.changeAt(other, isParis: true), isNull);
      }
      expect(street.changeAfter(evening, isParis: false), isNull);
      expect(
        const ParkingTimer(
          garage: ParkedGarage(name: 'Parking'),
        ).changeAfter(evening, isParis: true),
        isNull,
      );
    });
  });
}
