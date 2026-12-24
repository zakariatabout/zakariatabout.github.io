import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/navigation/dead_reckoning.dart';

void main() {
  DeadReckoning at(double speed, {double toManeuver = 5000}) =>
      DeadReckoning(speedMetersPerSecond: speed, toManeuver: toManeuver);

  /// Mètres après chaque seconde de silence, jusqu'à ce qu'on ne sache plus.
  List<double> run(
    DeadReckoning reckoning, {
    bool Function(double meters)? isCovered,
  }) => [
    for (var second = 1; second < 600; second++)
      reckoning.metersAfter(
        Duration(seconds: second),
        isCovered: isCovered ?? (_) => false,
      ),
  ].takeWhile((meters) => meters != null).cast<double>().toList();

  test('à ciel ouvert, on ne suppose que quelques secondes', () {
    final meters = run(at(20));
    expect(meters, [20, 40, 60, 80, 100, 120, 140, 160, 180]);
  });

  test('on ne dépasse pas une manœuvre qu’on a pu ne pas suivre', () {
    expect(run(at(20, toManeuver: 70)), [20, 40, 60]);
  });

  test('au pas, la voiture a pu s’arrêter', () {
    expect(run(at(2)), isEmpty);
    expect(run(at(double.nan)), isEmpty);
  });

  test('sous un tunnel, on roule jusqu’à un peu après la sortie', () {
    final reckoning = at(20, toManeuver: 100);
    expect(reckoning.isInTunnel, isFalse);
    // Entrée à 30 m, sortie à 1 200 m, une manœuvre au milieu.
    final meters = run(
      reckoning,
      isCovered: (meters) => meters > 30 && meters < 1200,
    );
    expect(reckoning.isInTunnel, isTrue);
    expect(meters.last, inInclusiveRange(1380, 1440));
    expect(meters, hasLength(meters.last ~/ 20));
  });

  test('un tunnel sans fin n’est plus une estimation', () {
    expect(run(at(20), isCovered: (_) => true), hasLength(300));
  });
}
