import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/navigation/parking_detector.dart';
import 'package:parking_app/services/location_service.dart';

/// Une journée de téléphone, seconde par seconde.
class _Phone {
  _Phone({this.isOnRoute = false, this.slowestSaid = 0, this.wobble = 3});

  static const _distance = Distance(roundResult: false);

  final bool isOnRoute;

  /// En dessous de cette vitesse, il annonce zéro.
  final double slowestSaid;

  /// Erreur du GPS, en mètres.
  final double wobble;
  final detector = ParkingDetector(_start);
  final _random = math.Random(4);

  static final _start = DateTime.utc(2026, 12, 24, 10);

  LatLng here = const LatLng(48.8606, 2.3376);
  DateTime now = _start;
  int seconds = 0;

  /// Seconde où chaque avis a été rendu pour la première fois.
  final seen = <ParkingGuess, int>{};

  void go(double speed, int during, {double jitter = 0, double heading = 40}) {
    for (var second = 0; second < during; second++) {
      final pace = speed == 0
          ? 0.0
          : math.max(0.0, speed + jitter * (2 * _random.nextDouble() - 1));
      here = _distance.offset(here, pace, heading);
      now = now.add(const Duration(seconds: 1));
      seconds++;
      final guess = detector.read(
        LocationSample(
          position: _distance.offset(
            here,
            wobble * _random.nextDouble(),
            360 * _random.nextDouble(),
          ),
          timestamp: now,
          accuracyMeters: math.max(6, wobble),
          speedMetersPerSecond: pace < slowestSaid ? 0 : pace,
        ),
        isOnRoute: isOnRoute,
      );
      seen.putIfAbsent(guess, () => seconds);
    }
  }

  void silence(Duration duration) => now = now.add(duration);

  double gapTo(LatLng place) => _distance(detector.car!.position, place);
}

void main() {
  test('garé puis parti à pied : compris en une demi-minute', () {
    final phone = _Phone()
      ..go(9, 60)
      ..go(1.2, 14)
      ..go(0, 30);
    final car = phone.here;
    final stoppedAt = phone.now.subtract(const Duration(seconds: 29));
    phone.go(1.4, 32, jitter: 0.4, heading: 130);
    expect(phone.detector.guess, ParkingGuess.likely);
    expect(phone.gapTo(car), lessThan(5));
    expect(phone.detector.car!.timestamp, stoppedAt);
    expect(phone.seen.containsKey(ParkingGuess.certain), isFalse);
    phone.go(1.4, 150, jitter: 0.4, heading: 130);
    expect(phone.detector.guess, ParkingGuess.certain);
    expect(phone.gapTo(car), lessThan(5));
  });

  test('un téléphone qui dit « 0 » au pas d’un piéton : compris aussi', () {
    final phone = _Phone(slowestSaid: 2)
      ..go(9, 60)
      ..go(0, 30);
    final car = phone.here;
    phone.go(1.3, 45, heading: 130);
    expect(phone.detector.guess, ParkingGuess.likely);
    expect(phone.gapTo(car), lessThan(12));
    phone.go(1.3, 160, heading: 130);
    expect(phone.detector.guess, ParkingGuess.certain);
    expect(phone.gapTo(car), lessThan(12));
  });

  test('un téléphone qui se tait à l’arrêt : compris aussi', () {
    for (final slowestSaid in [0.0, 2.0]) {
      final phone = _Phone(slowestSaid: slowestSaid)..go(9, 60);
      final car = phone.here;
      phone
        ..silence(const Duration(seconds: 25))
        ..go(1.3, 45, heading: 130);
      expect(phone.detector.guess, ParkingGuess.likely);
      expect(phone.gapTo(car), lessThan(5));
    }
  });

  test('un silence en roulant n’est pas un arrêt', () {
    final phone = _Phone()..go(9, 60);
    phone.here = _Phone._distance.offset(phone.here, 180, 40);
    phone
      ..silence(const Duration(seconds: 20))
      ..go(0, 5)
      ..go(1.3, 60, heading: 130);
    expect(phone.detector.guess, ParkingGuess.none);
  });

  test('un saut du GPS en marchant ne fait pas perdre la voiture', () {
    final phone = _Phone(slowestSaid: 2)
      ..go(9, 60)
      ..go(0, 30);
    final car = phone.here;
    phone.go(1.3, 20, heading: 130);
    phone.here = _Phone._distance.offset(phone.here, 60, 130);
    phone.go(1.3, 40, heading: 130);
    expect(phone.detector.guess, ParkingGuess.likely);
    expect(phone.gapTo(car), lessThan(12));
  });

  test('au feu rouge, un GPS qui tremble ne descend pas de voiture', () {
    final phone = _Phone(wobble: 14)
      ..go(9, 60)
      ..go(0, 240)
      ..go(9, 20)
      ..go(0, 90);
    expect(phone.seen.keys, [ParkingGuess.none]);
  });

  test('au feu rouge, un saut du GPS non plus', () {
    final phone = _Phone()
      ..go(9, 60)
      ..go(0, 40);
    phone.here = _Phone._distance.offset(phone.here, 45, 200);
    phone.go(0, 120);
    expect(phone.seen.keys, [ParkingGuess.none]);
  });

  test('le long de l’itinéraire, il en faut le double', () {
    final phone = _Phone(isOnRoute: true)
      ..go(9, 60)
      ..go(0, 30)
      ..go(1.4, 45, jitter: 0.4);
    expect(phone.detector.guess, ParkingGuess.none);
    phone.go(1.4, 17, jitter: 0.4);
    expect(phone.detector.guess, ParkingGuess.likely);
  });

  test('un feu pour piétons ne déplace pas la voiture', () {
    final phone = _Phone()
      ..go(9, 60)
      ..go(0, 25);
    final car = phone.here;
    phone
      ..go(1.4, 26, heading: 130)
      ..go(0, 30)
      ..go(1.4, 40, heading: 130);
    expect(phone.detector.guess, ParkingGuess.likely);
    expect(phone.gapTo(car), lessThan(5));
  });

  test('un créneau en trois fois : la dernière place compte', () {
    final phone = _Phone()
      ..go(9, 60)
      ..go(0, 15)
      ..go(1.1, 9)
      ..go(0, 14);
    final car = phone.here;
    phone.go(1.4, 40, heading: 130);
    expect(phone.detector.guess, ParkingGuess.likely);
    expect(phone.gapTo(car), lessThan(5));
  });

  test('sous terre, la voiture est restée où le téléphone s’est tu', () {
    final phone = _Phone()
      ..go(9, 60)
      ..go(3.5, 8);
    final entrance = phone.here;
    phone
      ..silence(const Duration(minutes: 4))
      ..go(1.4, 40, heading: 130);
    expect(phone.detector.guess, ParkingGuess.likely);
    expect(phone.gapTo(entrance), lessThan(5));
    expect(phone.detector.isCarHidden, isTrue);
  });

  test('entendue tout du long, ou plus écoutée : rien ne la dit sous un '
      'toit', () {
    final heard = _Phone()
      ..go(9, 60)
      ..go(0, 60)
      ..go(1.4, 40, heading: 130);
    expect(heard.detector.guess, ParkingGuess.likely);
    expect(heard.detector.isCarHidden, isFalse);

    final asleep = _Phone()
      ..go(9, 60)
      ..go(0, 30);
    asleep.detector.lookAway();
    asleep
      ..silence(const Duration(minutes: 20))
      ..go(1.4, 40, heading: 130);
    expect(asleep.detector.guess, ParkingGuess.likely);
    expect(asleep.detector.isCarHidden, isFalse);

    // Écoutée de nouveau, son silence redit quelque chose.
    asleep
      ..go(9, 60)
      ..silence(const Duration(minutes: 4))
      ..go(1.4, 40, heading: 130);
    expect(asleep.detector.isCarHidden, isTrue);
    // Repartie, elle n'y est plus.
    asleep.go(9, 5);
    expect(asleep.detector.isCarHidden, isFalse);
  });

  group('fin du trajet qu’on ne regarde plus', () {
    bool isIdle(_Phone phone, {bool hasArrived = false}) =>
        phone.detector.isIdle(phone.now, hasArrived: hasArrived);

    test('à l’arrêt, un quart d’heure ; arrivé, trois minutes', () {
      final phone = _Phone()
        ..go(9, 60)
        ..go(0, 179);
      expect(isIdle(phone, hasArrived: true), isFalse);
      phone.go(0, 2);
      expect(isIdle(phone, hasArrived: true), isTrue);
      expect(isIdle(phone), isFalse);
      phone.go(0, 720);
      expect(isIdle(phone), isTrue);
    });

    test('l’app sous les yeux, l’attente se compte de nouveau', () {
      final phone = _Phone()
        ..go(9, 60)
        ..go(0, 40 * 60);
      expect(isIdle(phone), isTrue);
      phone.detector.stayAwake(phone.now);
      expect(isIdle(phone, hasArrived: true), isFalse);
      phone.go(0, 14 * 60);
      expect(isIdle(phone), isFalse);
      phone.go(0, 61);
      expect(isIdle(phone), isTrue);
    });

    test('un GPS qui tremble n’est pas une voiture qui bouge', () {
      final phone = _Phone(wobble: 20)
        ..go(9, 60)
        ..go(0, 15 * 60);
      expect(isIdle(phone), isTrue);
    });

    test('garé puis parti à pied : dès que c’est sûr', () {
      final phone = _Phone()
        ..go(9, 60)
        ..go(0, 30)
        ..go(1.4, 100, heading: 130);
      expect(isIdle(phone), isFalse);
      phone.go(1.4, 90, heading: 130);
      expect(isIdle(phone), isTrue);
    });

    test('au pas pendant une demi-heure, ce n’est plus un trajet', () {
      final phone = _Phone()
        ..go(9, 60)
        ..go(3, 1500);
      expect(isIdle(phone), isFalse);
      phone.go(3, 310);
      expect(isIdle(phone), isTrue);
    });
  });

  test('ni feu rouge, ni bouchon, ni attente au volant', () {
    final city = _Phone(isOnRoute: true);
    for (var block = 0; block < 12; block++) {
      city
        ..go(11, 25, jitter: 2)
        ..go(5, 3)
        ..go(0, 40)
        ..go(1.8, 2)
        ..go(3.4, 2);
    }
    final jam = _Phone(isOnRoute: true)..go(12, 60);
    for (var roll = 0; roll < 40; roll++) {
      jam
        ..go(0, 14)
        ..go(1.9, 7, jitter: 0.4);
    }
    final longRolls = _Phone(isOnRoute: true)..go(12, 60);
    for (var roll = 0; roll < 20; roll++) {
      longRolls
        ..go(0, 45)
        ..go(1.9, 18, jitter: 0.4);
    }
    final crawl = _Phone(isOnRoute: true)
      ..go(12, 60)
      ..go(0, 20);
    for (var wave = 0; wave < 20; wave++) {
      crawl
        ..go(1.6, 12, jitter: 0.5)
        ..go(3, 5, jitter: 0.4);
    }
    final waiting = _Phone()
      ..go(9, 60)
      ..go(0, 1200);
    for (final phone in [city, jam, longRolls, crawl, waiting]) {
      expect(phone.seen.keys, {ParkingGuess.none});
    }
    expect(waiting.detector.car, isNotNull);
  });

  test('un piéton qui n’a jamais conduit n’a pas garé de voiture', () {
    final phone = _Phone()
      ..go(1.4, 60)
      ..go(0, 60)
      ..go(1.4, 300);
    expect(phone.seen.keys, {ParkingGuess.none});
    expect(phone.detector.car, isNull);
  });

  test('elle repart : on l’oublie', () {
    final phone = _Phone()
      ..go(9, 60)
      ..go(0, 30)
      ..go(1.4, 40, heading: 130);
    expect(phone.detector.guess, ParkingGuess.likely);
    phone.go(8, 3);
    expect(phone.detector.guess, ParkingGuess.none);
    expect(phone.detector.car, isNull);
  });

  test('« Non » vaut jusqu’à ce qu’elle reparte', () {
    final phone = _Phone()
      ..go(9, 60)
      ..go(0, 30)
      ..go(1.4, 40, heading: 130);
    phone.detector.dismiss();
    phone
      ..go(0, 30)
      ..go(1.4, 300, heading: 130);
    expect(phone.detector.guess, ParkingGuess.none);
    phone
      ..go(9, 60)
      ..go(0, 30)
      ..go(1.4, 40, heading: 130);
    expect(phone.detector.guess, ParkingGuess.likely);
  });
}
