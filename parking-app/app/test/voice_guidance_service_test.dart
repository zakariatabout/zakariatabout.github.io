import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/navigation/turn_lane.dart';
import 'package:parking_app/services/route_progress_tracker.dart';
import 'package:parking_app/services/routing_service.dart';
import 'package:parking_app/services/voice_guidance_service.dart';

import 'support/speech.dart';

RouteProgressSnapshot snapshot(double toManeuver) => RouteProgressSnapshot(
  alongRouteMeters: 100,
  distanceToRouteMeters: 3,
  stepIndex: 1,
  distanceToNextManeuverMeters: toManeuver,
  remainingRouteMeters: 500,
  remainingDurationSeconds: 120,
);

RouteStep step(
  String instruction, {
  String? brief,
  String maneuver = 'turn:right',
  double distance = 200,
  List<TurnLane> lanes = const [],
}) => RouteStep(
  instruction: instruction,
  brief: brief,
  maneuver: maneuver,
  location: const LatLng(48.8566, 2.3522),
  durationSeconds: 30,
  distanceMeters: distance,
  lanes: lanes,
);

void main() {
  late RecordingSpeech engine;
  late VoiceGuidanceService voice;

  setUp(() {
    engine = RecordingSpeech();
    voice = VoiceGuidanceService(engine: engine);
  });

  group('paliers', () {
    test('chaque palier une seule fois, dans l’ordre', () async {
      final turn = step('Tournez à droite sur Rue Oberkampf');

      await voice.onProgress(snapshot(600), turn); // trop loin : rien
      await voice.onProgress(snapshot(390), turn); // palier 400
      await voice.onProgress(snapshot(360), turn); // déjà annoncé
      await voice.onProgress(snapshot(110), turn); // palier 120
      await voice.onProgress(snapshot(20), turn); // palier 30 : ordre direct
      await voice.onProgress(snapshot(5), turn);

      expect(engine.spoken, [
        'Dans 400 mètres, tournez à droite sur Rue Oberkampf',
        'Dans 100 mètres, tournez à droite sur Rue Oberkampf',
        'Tournez à droite sur Rue Oberkampf',
      ]);
    });

    test('un palier franchi d’un coup emporte les précédents', () async {
      final turn = step('Tournez à gauche');

      await voice.onProgress(snapshot(25), turn);
      await voice.onProgress(snapshot(110), turn); // ne « rattrape » jamais

      expect(engine.spoken, ['Tournez à gauche']);
    });

    test('une manœuvre annoncée de près n’est pas rappelée', () async {
      final turn = step('Tournez à gauche');

      await voice.onProgress(snapshot(150), turn);
      await voice.onProgress(snapshot(115), turn);
      await voice.onProgress(snapshot(28), turn);

      expect(engine.spoken, [
        'Dans 150 mètres, tournez à gauche',
        'Tournez à gauche',
      ]);
    });

    test('plus on roule vite, plus tôt part l’ordre', () async {
      final turn = step('Tournez à droite');

      await voice.onProgress(snapshot(50), turn, speedMetersPerSecond: 8);
      expect(engine.spoken.last, startsWith('Dans 50 mètres'));
      // 50 km/h : quatre secondes avant le virage.
      await voice.onProgress(snapshot(50), turn, speedMetersPerSecond: 14);
      expect(engine.spoken.last, 'Tournez à droite');
    });

    test('sur voie rapide, une sortie s’annonce de bien plus loin', () async {
      final exit = step('Prenez la sortie à droite');

      // 120 km/h.
      for (final meters in [1700.0, 1480.0, 900.0, 490.0, 200.0, 130.0]) {
        await voice.onProgress(
          snapshot(meters),
          exit,
          speedMetersPerSecond: 33.3,
        );
      }

      expect(engine.spoken, [
        'Dans 1,5 kilomètre, prenez la sortie à droite',
        'Dans 500 mètres, prenez la sortie à droite',
        'Prenez la sortie à droite',
      ]);
    });

    test('ralentir ne fait pas répéter ce qui vient d’être dit', () async {
      final exit = step('Prenez la sortie à droite');

      await voice.onProgress(snapshot(1000), exit, speedMetersPerSecond: 25);
      await voice.onProgress(snapshot(390), exit, speedMetersPerSecond: 12);
      expect(engine.spoken, hasLength(1));
      await voice.onProgress(snapshot(115), exit, speedMetersPerSecond: 12);
      expect(engine.spoken.last, startsWith('Dans 100 mètres'));
    });

    test('aller tout droit ne se dit qu’une fois', () async {
      final ahead = step('Continuez tout droit', maneuver: 'turn:straight');

      for (final meters in [390.0, 110.0, 20.0]) {
        await voice.onProgress(snapshot(meters), ahead);
      }

      expect(engine.spoken, ['Dans 100 mètres, continuez tout droit']);
    });

    test('un petit rond-point : la sortie à prendre, puis l’ordre', () async {
      final entry = step(
        'Au rond-point, prenez la 2e sortie sur Rue Bichat',
        maneuver: 'roundabout:right',
        distance: 45,
      );
      final exit = step(
        'Sortez du rond-point sur Rue Bichat',
        maneuver: 'exit roundabout:right',
      );

      await voice.onProgress(snapshot(20), entry, nextStep: exit);
      await voice.onProgress(snapshot(45), exit);
      await voice.onProgress(snapshot(15), exit);

      expect(engine.spoken, [
        'Au rond-point, prenez la 2e sortie sur Rue Bichat',
        'Sortez du rond-point sur Rue Bichat',
      ]);
    });

    test('la fin du trajet ne s’annonce pas deux fois', () async {
      final end = step(
        'Vous êtes arrivé, sur votre droite',
        maneuver: 'arrive:right',
      );

      await voice.onProgress(snapshot(110), end);
      await voice.onProgress(snapshot(28), end);
      await voice.announceArrival('Vous êtes arrivé : Indigo Bastille.');
      await voice.onProgress(snapshot(3), end);

      expect(engine.spoken, [
        'Dans 100 mètres, vous arrivez à destination, sur votre droite',
        'Vous êtes arrivé : Indigo Bastille.',
      ]);
    });
  });

  group('départ et recalcul', () {
    test('le départ s’annonce avec la première instruction', () async {
      voice.startTrip();
      await voice.onProgress(snapshot(200), step('Tournez à droite'));

      expect(engine.spoken, [
        'Le guidage démarre. Dans 200 mètres, tournez à droite',
      ]);
    });

    test('première manœuvre lointaine : le départ, et la distance', () async {
      voice.startTrip();
      await voice.onProgress(snapshot(1240), step('Tournez à droite'));
      expect(engine.spoken, [
        'Le guidage démarre. Continuez pendant 1,2 kilomètre.',
      ]);

      voice.startTrip();
      await voice.onProgress(snapshot(500), step('Tournez à droite'));
      expect(engine.spoken.last, 'Le guidage démarre.');
    });

    test('un itinéraire recalculé redit sa première manœuvre', () async {
      await voice.onProgress(snapshot(100), step('Tournez à droite'));
      await voice.announceRerouting();
      // Même rang, même palier : seule l'étape est neuve.
      await voice.onProgress(snapshot(100), step('Tournez à gauche'));

      expect(engine.spoken, [
        'Dans 100 mètres, tournez à droite',
        'Recalcul de l’itinéraire.',
        'Dans 100 mètres, tournez à gauche',
      ]);
    });

    test('un second trajet redit tout, même arrivée comprise', () async {
      for (var trip = 0; trip < 2; trip++) {
        voice.startTrip();
        await voice.onProgress(snapshot(100), step('Tournez à droite'));
        await voice.announceSearchZone('Rue Sedaine', index: 0, total: 1);
        await voice.announceArrival();
      }

      expect(engine.spoken, hasLength(6));
      expect(engine.spoken.sublist(3), engine.spoken.sublist(0, 3));
    });
  });

  group('une seule voix', () {
    setUp(() {
      engine = RecordingSpeech(lasting: true);
      voice = VoiceGuidanceService(engine: engine);
    });

    /// Laisse la voix prendre la suite de la phrase qui vient de finir.
    Future<void> finish() async {
      engine.finish();
      await pumpEventQueue();
    }

    test('l’ordre de tourner coupe la phrase en cours', () async {
      final turn = step('Tournez à droite');
      voice.announceSearchZone('Rue Sedaine', index: 0, total: 1);
      voice.onProgress(snapshot(25), turn);

      expect(engine.spoken, [
        'Rue Sedaine. Roulez doucement et cherchez une place.',
        'Tournez à droite',
      ]);
    });

    test('un rappel attend, puis donne la distance du moment', () async {
      final turn = step('Tournez à droite');
      voice.announceSearchZone('Rue Sedaine', index: 0, total: 1);
      voice.onProgress(snapshot(115), turn);
      voice.onProgress(snapshot(90), turn);
      expect(engine.spoken, hasLength(1));

      await finish();
      voice.onProgress(snapshot(68), turn);
      expect(engine.spoken.last, 'Dans 70 mètres, tournez à droite');
    });

    test('l’ordre laisse finir la phrase qui parle du même virage', () async {
      final turn = step('Tournez à droite');
      voice.onProgress(snapshot(45), turn);
      voice.onProgress(snapshot(28), turn);
      expect(engine.spoken, ['Dans 50 mètres, tournez à droite']);

      await finish();
      voice.onProgress(snapshot(18), turn);
      expect(engine.spoken.last, 'Tournez à droite');
    });

    test('la rue où chercher attend la fin de l’ordre', () async {
      voice.onProgress(snapshot(25), step('Tournez à droite sur Rue Sedaine'));
      voice.announceSearchZone('Rue Sedaine', index: 1, total: 4);
      expect(engine.spoken, ['Tournez à droite sur Rue Sedaine']);

      await finish();
      expect(
        engine.spoken.last,
        'Étape 2 sur 4. Rue Sedaine. Roulez doucement et cherchez une place.',
      );
    });

    test('l’arrivée passe devant ce qui attendait', () async {
      voice.onProgress(snapshot(25), step('Tournez à droite'));
      voice.announceSearchZone('Rue Sedaine', index: 3, total: 4);
      voice.announceArrival('Fin de la boucle.');

      await finish();
      await finish();
      expect(engine.spoken, ['Tournez à droite', 'Fin de la boucle.']);
    });

    test('un recalcul coupe tout et oublie ce qui attendait', () async {
      voice.onProgress(snapshot(25), step('Tournez à droite'));
      voice.announceSearchZone('Rue Sedaine', index: 0, total: 4);
      voice.announceRerouting();
      expect(engine.spoken.last, 'Recalcul de l’itinéraire.');

      await finish();
      expect(engine.spoken, hasLength(2));
    });

    test('une voix qui ne finit jamais ne bloque pas la suite', () {
      fakeAsync((time) {
        voice.announceSearchZone('Rue Sedaine', index: 0, total: 1);
        voice.announceGpsLost();
        time.elapse(const Duration(seconds: 3));
        expect(engine.spoken, hasLength(1));
        time.elapse(const Duration(seconds: 10));
        expect(engine.spoken.last, startsWith('Signal GPS perdu'));
      });
    });

    test('couper le son fait taire la voix et ce qui attendait', () async {
      voice.onProgress(snapshot(25), step('Tournez à droite'));
      voice.announceSearchZone('Rue Sedaine', index: 0, total: 1);
      voice.muted = true;
      await pumpEventQueue();
      expect(engine.spoken, hasLength(1));
    });
  });

  test('la file à tenir se dit avec la première annonce seulement', () async {
    final turn = step(
      'Tournez à droite',
      lanes: const [
        TurnLane([LaneArrow.straight], isValid: false),
        TurnLane([LaneArrow.right], isValid: true),
        TurnLane([LaneArrow.right], isValid: true),
      ],
    );
    await voice.onProgress(snapshot(390), turn);
    await voice.onProgress(snapshot(110), turn);
    await voice.onProgress(snapshot(20), turn);
    expect(engine.spoken, [
      'Dans 400 mètres, tournez à droite. Tenez les voies de droite.',
      'Dans 100 mètres, tournez à droite',
      'Tournez à droite',
    ]);
  });

  test('un enchaînement laisse de côté la rue comme la direction', () async {
    await voice.onProgress(
      snapshot(20),
      step('Tournez à droite sur Rue A', distance: 60),
      nextStep: step(
        'Prenez la bretelle à droite, direction Lille',
        brief: 'Prenez la bretelle à droite',
      ),
    );
    await voice.onProgress(
      snapshot(20),
      step('Tournez à gauche', distance: 60),
      nextStep: step('Serrez à gauche sur Rue B', brief: 'Serrez à gauche'),
    );
    expect(engine.spoken, [
      'Tournez à droite sur Rue A, puis prenez la bretelle à droite',
      'Tournez à gauche, puis serrez à gauche',
    ]);
  });

  test('rue à explorer : la voix fait lire les panneaux', () async {
    await voice.announceSearchZone(
      'Rue A',
      index: 0,
      total: 3,
      isExploration: true,
    );
    expect(engine.spoken, [
      'Étape 1 sur 3. Rue A. Roulez doucement et lisez bien les panneaux.',
    ]);
  });

  group('répéter', () {
    test('redit la manœuvre avec la distance du moment', () async {
      final turn = step('Tournez à droite sur Rue Oberkampf');
      await voice.repeat(); // Rien à redire avant la première position.
      await voice.onProgress(snapshot(1240), turn);
      await voice.repeat();
      await voice.onProgress(snapshot(220), turn); // palier 400
      await voice.onProgress(snapshot(160), turn);
      await voice.repeat();
      await voice.onProgress(snapshot(10), turn); // l'ordre
      await voice.repeat();

      expect(engine.spoken, [
        'Dans 1,2 kilomètre, tournez à droite sur Rue Oberkampf',
        'Dans 200 mètres, tournez à droite sur Rue Oberkampf',
        'Dans 150 mètres, tournez à droite sur Rue Oberkampf',
        'Tournez à droite sur Rue Oberkampf',
        'Tournez à droite sur Rue Oberkampf',
      ]);
    });

    test('ce qu’on vient de redire n’est pas annoncé de nouveau', () async {
      final turn = step('Tournez à droite');
      await voice.onProgress(snapshot(410), turn);
      await voice.repeat();
      await voice.onProgress(snapshot(390), turn); // palier 400, déjà dit
      expect(engine.spoken, ['Dans 400 mètres, tournez à droite']);

      await voice.onProgress(snapshot(130), turn);
      await voice.repeat();
      await voice.onProgress(snapshot(115), turn); // palier 120
      await voice.repeat();
      await voice.onProgress(snapshot(100), turn);
      expect(engine.spoken, hasLength(4));
    });

    test(
      'voix coupée au départ puis rallumée : elle sait où l’on en est',
      () async {
        final turn = step('Tournez à droite');
        voice.muted = true;
        voice.startTrip();
        await voice.onProgress(snapshot(210), turn);
        voice.muted = false;
        await voice.repeat();
        await voice.onProgress(snapshot(205), turn);
        expect(engine.spoken, ['Dans 200 mètres, tournez à droite']);
      },
    );

    test('ne dit rien le son coupé, ni une fois arrivé', () async {
      final turn = step('Tournez à droite');
      await voice.onProgress(snapshot(600), turn);
      voice.muted = true;
      await voice.repeat();
      voice.muted = false;
      await voice.announceArrival();
      await voice.repeat();
      expect(engine.spoken, ['Vous êtes arrivé.']);
    });
  });

  test('au bout d’un tour, il n’y a pas de destination', () async {
    final end = step('Vous êtes arrivé, sur votre droite', maneuver: 'arrive');
    voice.startTrip(isTour: true);
    await voice.onProgress(snapshot(200), end);
    await voice.repeat();
    expect(engine.spoken, [
      'Le guidage démarre. Dans 200 mètres, fin du tour',
      'Dans 200 mètres, fin du tour',
    ]);

    voice.startTrip();
    await voice.onProgress(snapshot(200), end);
    expect(engine.spoken.last, contains('vous arrivez à destination'));
  });

  test('la phrase d’essai part du geste, même le son coupé', () async {
    voice.muted = true;
    await voice.playSample();
    expect(engine.prepared, 1);
    expect(engine.spoken, [VoiceGuidanceService.sample]);
  });

  test('muet : aucune annonce, ni départ rattrapé plus tard', () async {
    voice.muted = true;
    final turn = step('Tournez');

    voice.startTrip();
    await voice.onProgress(snapshot(390), turn);
    await voice.announceRerouting();
    await voice.announceGpsLost();
    expect(engine.spoken, isEmpty);

    voice.muted = false;
    await voice.onProgress(snapshot(110), turn);
    expect(engine.spoken, ['Dans 100 mètres, tournez']);
  });

  test('une écriture que la voix ne lit pas n’est pas prononcée', () async {
    await voice.onProgress(
      snapshot(100),
      step('Tournez à droite sur 道玄坂', brief: 'Tournez à droite'),
    );
    await voice.announceSearchZone('道玄坂', index: 0, total: 3);
    await voice.announceSearchZone('Center Gai', index: 1, total: 3);
    await voice.announceArrival('Vous êtes arrivé : 道玄坂駐車場.');

    expect(engine.spoken, [
      'Dans 100 mètres, tournez à droite',
      'Étape 1 sur 3. Roulez doucement et cherchez une place.',
      'Étape 2 sur 3. Center Gai. Roulez doucement et cherchez une place.',
      'Vous êtes arrivé.',
    ]);
  });
}
