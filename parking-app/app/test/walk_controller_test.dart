import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/walk_controller.dart';
import 'package:parking_app/services/compass.dart';
import 'package:parking_app/services/location_service.dart';
import 'package:parking_app/services/walking_route_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const distance = Distance(roundResult: false);
  const car = LatLng(48.8606, 2.3376);
  final start = DateTime.utc(2026, 12, 24, 10);
  late ValueNotifier<double?> compass;
  late DateTime now;
  late List<LatLng> asked;
  late WalkingRoute? answer;
  late List<String> felt;

  /// À [north] et [east] mètres de la voiture.
  LatLng at(double north, double east) =>
      distance.offset(distance.offset(car, north, 0), east, 90);

  setUp(() {
    compass = ValueNotifier(null);
    now = start;
    asked = [];
    answer = null;
    felt = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            felt.add('${call.arguments}'.split('.').last);
          }
          return null;
        });
  });

  WalkController walk({bool hasStreets = true}) {
    final walk = WalkController(
      target: car,
      isToCar: true,
      compass: compass,
      fetchRoute: !hasStreets
          ? null
          : (from, to) async {
              asked.add(from);
              return answer;
            },
      clock: () => now,
    );
    addTearDown(walk.dispose);
    return walk;
  }

  LocationSample sample(LatLng place, {double accuracy = 5}) =>
      LocationSample(position: place, timestamp: now, accuracyMeters: accuracy);

  /// Laisse à la vibration précédente le temps de finir.
  Future<void> rest() =>
      Future<void>.delayed(const Duration(milliseconds: 100));

  test('la flèche dit de combien se tourner', () {
    final here = walk(hasStreets: false);
    expect(here.turn, isNull);
    here.moveTo(sample(at(-200, 0)));
    expect(here.turn, isNull, reason: 'on ne sait pas vers où on regarde');
    compass.value = 90;
    expect(here.turn, closeTo(-90, 1));
    expect(here.timeLeft!.inSeconds, closeTo(154, 3));
  });

  test('un navigateur : le haut de l’écran, puis le dos du téléphone', () {
    for (final (alpha, beta, gamma, screen, expected, reason) in const [
      (0.0, 0.0, 0.0, 0, 0.0, 'à plat, vers le nord'),
      (270.0, 0.0, 0.0, 0, 90.0, 'à plat, vers l’est'),
      (270.0, 60.0, 0.0, 0, 90.0, 'incliné'),
      (270.0, 90.0, 0.0, 0, 90.0, 'droit'),
      (270.0, 110.0, 0.0, 0, 90.0, 'au-delà de la verticale'),
      (0.0, 0.0, 0.0, 90, 90.0, 'à plat, couché sur la gauche'),
      (0.0, 0.0, 0.0, 270, 270.0, 'à plat, couché sur la droite'),
      // Droit et couché : le dos du téléphone montre l'est.
      (0.0, 0.0, -90.0, 90, 90.0, 'droit et couché'),
      (45.0, 90.0, 0.0, 0, 315.0, 'droit, vers le nord-ouest'),
    ]) {
      final heading = headingOfAngles(alpha, beta, gamma, screenAngle: screen);
      expect(shortestTurn(expected, heading), closeTo(0, 0.01), reason: reason);
    }
  });

  test('l’aiguille ne tremble pas, et prend le plus court', () {
    final needle = SteadyNeedle();
    expect(needle.read(350), 350);
    expect(needle.read(351), 350, reason: 'elle hésite');
    late double heading;
    for (var turn = 0; turn < 12; turn++) {
      heading = needle.read(10);
      expect(heading, anyOf(greaterThanOrEqualTo(350), lessThan(11)));
    }
    expect(heading, closeTo(10, 2));
    expect(needle.read(170), closeTo(122, 3), reason: 'un grand geste');
  });

  test('sans boussole, la marche donne la direction', () {
    final here = walk(hasStreets: false)..moveTo(sample(at(-200, 0)));
    here.moveTo(sample(at(-200, 6)));
    expect(here.heading, isNull, reason: 'trop court pour savoir');
    here.moveTo(sample(at(-200, 14)));
    expect(here.heading, closeTo(90, 2));
    compass.value = 0;
    here.moveTo(sample(at(-200, 40)));
    expect(here.heading, 0, reason: 'la boussole sait mieux');
  });

  test(
    'un chemin pour toute la marche, un autre si l’on s’en éloigne',
    () async {
      answer = WalkingRoute(
        points: [at(-200, 0), at(0, 0)],
        meters: 200,
        seconds: 150,
      );
      final here = walk()..moveTo(sample(at(-200, 0)));
      await pumpEventQueue();
      expect(here.ahead, hasLength(greaterThan(1)));
      final whole = here.ahead;
      here.moveTo(sample(at(-197, 1)));
      expect(
        here.ahead,
        same(whole),
        reason: 'il ne se refait pas à chaque pas',
      );
      here.moveTo(sample(at(-150, 3)));
      await pumpEventQueue();
      expect(distance(here.ahead.first, at(-150, 0)), lessThan(1));
      expect(distance(here.ahead.last, car), lessThan(1));
      expect(asked, hasLength(1));

      here.moveTo(sample(at(-150, 80)));
      await pumpEventQueue();
      expect(asked, hasLength(1), reason: 'pas plus d’un toutes les 12\u00A0s');
      now = now.add(const Duration(seconds: 13));
      here.moveTo(sample(at(-150, 90)));
      await pumpEventQueue();
      expect(asked, hasLength(2));
    },
  );

  test('sans réponse, la flèche vise la voiture et l’app redemande', () async {
    final here = walk()..moveTo(sample(at(-200, 0)));
    await pumpEventQueue();
    expect(here.ahead, isEmpty);
    expect(here.direction!.meters, closeTo(200, 1));
    now = now.add(const Duration(seconds: 13));
    here.moveTo(sample(at(-190, 0)));
    await pumpEventQueue();
    expect(asked, hasLength(2));
  });

  test('à deux pas, aucun chemin n’est demandé', () async {
    walk().moveTo(sample(at(-30, 0)));
    await pumpEventQueue();
    expect(asked, isEmpty);
  });

  test('le téléphone vibre du bon côté, puis en approchant', () async {
    await rest();
    final here = walk(hasStreets: false)..moveTo(sample(at(-100, 0)));
    compass.value = 120;
    expect(felt, isEmpty);
    for (final heading in <double>[30, 10, 18, 25, 0]) {
      compass.value = heading;
    }
    expect(felt, ['lightImpact'], reason: 'une seule fois');
    await rest();
    here.moveTo(sample(at(-61, 0)));
    expect(felt, hasLength(1), reason: 'encore loin');
    here.moveTo(sample(at(-55, 0)));
    here.moveTo(sample(at(-52, 0)));
    expect(felt, ['lightImpact', 'selectionClick']);
    await rest();
    here.moveTo(sample(at(-10, 0)));
    expect(here.direction!.isThere, isTrue);
    expect(felt.last, 'mediumImpact');
    await rest();
    here.moveTo(sample(at(-9, 0)));
    expect(felt, hasLength(3));
  });

  test('refermée, une réponse en retard ne la réveille pas', () async {
    final late = Completer<WalkingRoute?>();
    final here = WalkController(
      target: car,
      isToCar: true,
      compass: compass,
      fetchRoute: (_, _) => late.future,
    )..moveTo(sample(at(-200, 0)));
    here.dispose();
    late.complete(
      WalkingRoute(points: [at(-200, 0), car], meters: 200, seconds: 150),
    );
    await pumpEventQueue();
    // Une marche refermée qui préviendrait encore lèverait une erreur.
    compass.value = 90;
  });
}
