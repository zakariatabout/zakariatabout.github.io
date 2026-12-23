import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/navigation/maneuver.dart';
import 'package:parking_app/services/recorded_speech_engine.dart';
import 'package:parking_app/services/recorded_voice.dart';
import 'package:parking_app/services/speech_engine.dart';
import 'package:parking_app/services/voice_player.dart';

import 'support/speech.dart';

/// Les fichiers de l'app, lus sur le disque.
class _Files extends CachingAssetBundle {
  bool isDown = false;

  @override
  Future<ByteData> load(String key) async => isDown
      ? throw const FormatException('réseau absent')
      : ByteData.sublistView(File(key).readAsBytesSync());
}

class _Player implements VoicePlayer {
  final sounds = <Uint8List>[];
  final rates = <double>[];
  int stops = 0;
  bool works = true;

  @override
  bool isSupported = true;

  @override
  void prepare() {}

  @override
  Future<bool> play(Uint8List wav, {double rate = 1}) async {
    sounds.add(wav);
    rates.add(rate);
    return works;
  }

  @override
  Future<void> stop() async => stops++;
}

void main() {
  group('une annonce en phrases enregistrées', () {
    final expected = <String, List<String>?>{
      'Dans 200 mètres, tournez à droite.': ['dans-200', 'tournez-droite'],
      'Dans 200 mètres, tournez à droite sur Rue du Dr. Roux, 2e. Tenez les '
          'voies de droite.': [
        'dans-200',
        'tournez-droite',
        'voies-droite',
      ],
      'Le guidage démarre. Démarrez sur Rue de Lyon': ['depart', 'demarrez'],
      'Le guidage démarre. Dans 150 mètres, serrez à gauche': [
        'depart',
        'dans-150',
        'serrez-gauche',
      ],
      'Tournez à droite sur Rue A, puis prenez la bretelle à droite': [
        'tournez-droite',
        'puis-bretelle-droite',
      ],
      'Dans 400 mètres, prenez la sortie 25b à droite, direction Lille': [
        'dans-400',
        'sortie-droite',
      ],
      'Continuez pendant 3,4 kilomètres.': ['continuez-3000'],
      'Continuez pendant 1,3 kilomètre.': ['continuez-1500'],
      'Dans 1,2 kilomètre, tournez à droite': [
        'continuez-1000',
        'puis-tournez-droite',
      ],
      'Dans 200 mètres, vous arrivez à destination, sur votre gauche': [
        'dans-200',
        'bientot-gauche',
      ],
      'Vous êtes arrivé : Parking Bastille, sur votre gauche.': [
        'arrive-gauche',
      ],
      'Vous êtes arrivé : 12 rue de Lyon.': ['arrive'],
      'Vous êtes arrivé : Parking P1 – Gare, Nord. Est, sur votre droite.': [
        'arrive-droite',
      ],
      'Vous êtes arrivé : 12, rue du Dr. Roux.': ['arrive'],
      'Fin du tour. Si vous n’avez pas trouvé de place, relancez un tour ou '
          'choisissez un parking couvert.': [
        'fin-du-tour',
      ],
      'Fin du tour. Si rien ne convient, relancez un tour ou choisissez un '
          'parking.': [
        'fin-exploration',
      ],
      'Bonjour tout le monde. Dans 200 mètres, tournez à droite': null,
      'Étape 2 sur 6. Rue A. Roulez doucement et cherchez une place.': [
        'rue-2',
        'cherchez',
      ],
      'Étape 3 sur 3. Rue B. Roulez doucement et lisez bien les panneaux.': [
        'derniere-rue',
        'explorez',
      ],
      'Rue Seule. Roulez doucement et cherchez une place.': ['cherchez'],
      'Recalcul de l’itinéraire.': ['recalcul'],
      'Signal GPS perdu. Recherche en cours.': ['gps-perdu'],
      // L'arrivée le dira.
      'Dans 100 mètres, fin du tour': [],
      'Au rond-point, prenez la 9e sortie': null,
      'Bonjour tout le monde': null,
    };
    expected.forEach((text, codes) {
      test(text, () => expect(RecordedVoice.codesFor(text), codes));
    });
  });

  test('toute manœuvre annoncée a son enregistrement', () {
    final known = _index().keys.toSet();
    const types = [
      'depart', 'arrive', 'roundabout', 'rotary', 'exit roundabout', //
      'merge', 'fork', 'on ramp', 'off ramp', 'end of road', 'continue',
      'turn', 'new name',
    ];
    const modifiers = [
      null, 'left', 'right', 'slight left', 'slight right', 'sharp left', //
      'sharp right', 'straight', 'uturn',
    ];
    for (final type in types) {
      for (final modifier in modifiers) {
        for (final exit in [null, 1, 4, 8]) {
          for (final street in [null, 'Rue du Dr. Roux, 2e']) {
            final turn = maneuverInstruction(
              type,
              modifier,
              street,
              exit: exit,
              exitNumber: '3',
              toward: street == null ? 'Lille' : null,
            );
            final lower = turn[0].toLowerCase() + turn.substring(1);
            for (final text in [turn, 'Dans 90 mètres, $lower']) {
              final codes = RecordedVoice.codesFor(text);
              expect(codes, isNotNull, reason: text);
              expect(known.containsAll(codes!), isTrue, reason: '$codes');
            }
          }
        }
      }
    }
  });

  test('chaque phrase s’entend : même volume, bords silencieux', () async {
    final voice = await RecordedVoice.load(_Files());
    expect(voice.sound.sampleRate, 24000);
    expect(voice.clips, hasLength(128));
    for (final MapEntry(key: code, value: clip) in voice.clips.entries) {
      final sound = voice.sound.decode(clip.start, clip.length);
      expect(clip.length / 24000, inInclusiveRange(0.4, 7), reason: code);
      expect(sound.first.abs(), lessThan(400), reason: code);
      expect(sound.last.abs(), lessThan(400), reason: code);
      final loud = [
        for (var at = 0; at + 240 <= sound.length; at += 240)
          _level(Int16List.sublistView(sound, at, at + 240)),
      ];
      final peak = loud.reduce(math.max);
      final speech = loud.where((level) => level > peak * 0.1);
      final mean = math.sqrt(
        speech.fold(0.0, (sum, level) => sum + level * level) / speech.length,
      );
      final decibels = 20 * math.log(mean / 32768) / math.ln10;
      expect(decibels, inInclusiveRange(-21, -14), reason: code);
    }
  });

  group('la voix de l’app et celle du téléphone', () {
    late RecordingSpeech device;
    late _Player player;
    late _Files files;
    late RecordedSpeechEngine engine;

    setUp(() {
      device = RecordingSpeech();
      player = _Player();
      files = _Files();
      engine = RecordedSpeechEngine(device, player, bundle: files);
    });

    test('proposée d’abord, là où l’app sait la jouer', () async {
      expect((await engine.voices()).first, SpeechVoice.recorded);
      player.isSupported = false;
      expect(await engine.voices(), isNot(contains(SpeechVoice.recorded)));
      engine.configure(voiceId: SpeechVoice.recorded.id);
      await engine.speak('Tournez à droite');
      expect(device.spoken, ['Tournez à droite']);
      expect(player.sounds, isEmpty);
    });

    test('sans l’avoir choisie, le téléphone parle seul', () async {
      await engine.speak('Tournez à droite');
      expect(device.spoken, ['Tournez à droite']);
      expect(player.sounds, isEmpty);
    });

    test('une phrase entière, par l’une ou par l’autre', () async {
      engine.configure(
        voiceId: SpeechVoice.recorded.id,
        pace: SpeechPace.quick,
      );
      await engine.speak('Dans 200 mètres, tournez à droite sur Rue A');
      expect(device.spoken, isEmpty);
      expect(player.rates, [SpeechPace.quick.browser]);
      final wav = ByteData.sublistView(player.sounds.single);
      expect(ascii.decode(player.sounds.single.sublist(0, 4)), 'RIFF');
      expect(wav.lengthInBytes, wav.getUint32(40, Endian.little) + 44);
      expect(wav.lengthInBytes / 48000, inInclusiveRange(2, 4));

      await engine.speak('Au rond-point, prenez la 9e sortie');
      expect(device.spoken, ['Au rond-point, prenez la 9e sortie']);
      expect(player.sounds, hasLength(1));
      await engine.speak('Dans 100 mètres, fin du tour');
      expect(device.spoken, hasLength(1));
      expect(player.sounds, hasLength(1));
    });

    test('enregistrement injouable ou absent : le téléphone prend', () async {
      engine.configure(voiceId: SpeechVoice.recorded.id);
      files.isDown = true;
      await engine.speak('Tournez à droite');
      files.isDown = false;
      player.works = false;
      await engine.speak('Tournez à gauche');
      expect(player.sounds, hasLength(1));
      expect(device.spoken, ['Tournez à droite', 'Tournez à gauche']);
    });

    test('une phrase remplacée pendant le chargement se tait', () async {
      engine.configure(voiceId: SpeechVoice.recorded.id);
      unawaited(engine.speak('Tournez à droite'));
      await engine.speak('Tournez à gauche');
      expect(player.sounds, hasLength(1));
      unawaited(engine.speak('Tournez à droite'));
      await engine.stop();
      await pumpEventQueue();
      expect(player.sounds, hasLength(1));
      expect(device.spoken, isEmpty);
    });
  });
}

Map<String, dynamic> _index() =>
    jsonDecode(File('assets/voix/femme.json').readAsStringSync())
        as Map<String, dynamic>;

double _level(Int16List sound) => math.sqrt(
  sound.fold(0.0, (sum, sample) => sum + sample * sample) / sound.length,
);
