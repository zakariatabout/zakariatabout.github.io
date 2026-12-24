import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/l10n/l10n.dart';
import 'package:parking_app/services/speech_engine.dart';
import 'package:parking_app/services/speech_engine_native.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> calls;
  late List<Map<String, String>> installed;

  /// Ce que l'appareil signale : début, fin ou arrêt d'une phrase.
  Future<void> device(String event) => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall(event)),
    (_) {},
  );

  setUp(() {
    calls = [];
    installed = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(switch (call.method) {
        'speak' => 'dit ${_text(call)}',
        'setVoice' || 'setSpeechRate' => '${call.method} ${call.arguments}',
        final method => method,
      });
      return call.method == 'getVoices' ? installed : 1;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('parle français, et rend la main à la fin de la phrase', () async {
    final engine = NativeSpeechEngine();
    var silent = false;
    engine.speak('Tournez à droite').then((_) => silent = true);
    await pumpEventQueue();

    expect(calls, containsAllInOrder(['setLanguage', 'dit Tournez à droite']));
    await device('speak.onStart');
    expect(silent, isFalse);
    await device('speak.onComplete');
    expect(silent, isTrue);
  });

  test('l’arrêt de la phrase coupée ne termine pas la suivante', () async {
    final engine = NativeSpeechEngine();
    var firstSilent = false;
    var secondSilent = false;
    engine.speak('Dans 100 mètres…').then((_) => firstSilent = true);
    await pumpEventQueue();
    await device('speak.onStart');

    engine.speak('Tournez à droite').then((_) => secondSilent = true);
    await pumpEventQueue();
    expect(firstSilent, isTrue);
    expect(calls.sublist(calls.length - 2), ['stop', 'dit Tournez à droite']);

    // Signalé après coup, quand la seconde est déjà demandée.
    await device('speak.onCancel');
    expect(secondSilent, isFalse);
    await device('speak.onStart');
    await device('speak.onComplete');
    expect(secondSilent, isTrue);
  });

  test('une phrase remplacée avant d’être dite n’est pas prononcée', () async {
    final engine = NativeSpeechEngine();
    engine.speak('Dans 100 mètres…');
    engine.speak('Tournez à droite');
    await pumpEventQueue();

    expect(calls.where((call) => call.startsWith('dit')), [
      'dit Tournez à droite',
    ]);
  });

  group('sur iPhone', () {
    const thomas = {
      'name': 'Thomas',
      'locale': 'fr-FR',
      'quality': 'default',
      'identifier': 'com.apple.voice.compact.fr-FR.Thomas',
    };
    const audrey = {
      'name': 'Audrey (Premium)',
      'locale': 'fr-FR',
      'quality': 'premium',
      'identifier': 'com.apple.voice.premium.fr-FR.Audrey',
    };
    const jacques = {
      'name': 'Jacques',
      'locale': 'fr-FR',
      'quality': 'default',
      'identifier': 'com.apple.eloquence.fr-FR.Jacques',
    };
    const samantha = {
      'name': 'Samantha',
      'locale': 'en-US',
      'quality': 'premium',
      'identifier': 'com.apple.voice.premium.en-US.Samantha',
    };

    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.iOS);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    /// Dernière voix demandée à l'appareil.
    String? voiceSet() =>
        calls.where((call) => call.startsWith('setVoice')).lastOrNull;

    test('parle avec la meilleure voix française téléchargée', () async {
      installed = [jacques, thomas, samantha, audrey];
      final engine = NativeSpeechEngine();
      engine.speak('Tournez à droite');
      await pumpEventQueue();

      expect(voiceSet(), 'setVoice {identifier: ${audrey['identifier']}}');
      expect(calls, isNot(contains('setLanguage')));
      final voices = await engine.voices();
      expect(voices.map((voice) => voice.name), ['Audrey', 'Thomas']);
      expect(voices.first.description, 'France · très naturelle');
    });

    test('garde la voix choisie, et s’en passe si elle disparaît', () async {
      installed = [thomas, audrey];
      final engine = NativeSpeechEngine()
        ..configure(voiceId: thomas['identifier'], pace: SpeechPace.calm)
        ..prepare();
      await pumpEventQueue();
      expect(voiceSet(), 'setVoice {identifier: ${thomas['identifier']}}');
      expect(calls, contains('setSpeechRate 0.45'));

      installed = [audrey];
      engine.configure(voiceId: thomas['identifier']);
      await pumpEventQueue();
      expect(voiceSet(), 'setVoice {identifier: ${audrey['identifier']}}');
      expect(calls, contains('setSpeechRate 0.5'));
    });

    test('une voix ne lit que sa langue', () async {
      installed = [thomas, audrey, samantha];
      final engine = NativeSpeechEngine()
        ..configure(voiceId: thomas['identifier']);
      engine.speak('Tournez à droite');
      await pumpEventQueue();
      expect(voiceSet(), 'setVoice {identifier: ${thomas['identifier']}}');

      useLanguage(AppLanguage.english);
      engine.speak('Turn right');
      await pumpEventQueue();
      expect(voiceSet(), 'setVoice {identifier: ${samantha['identifier']}}');
      expect((await engine.voices()).map((voice) => voice.name), ['Samantha']);

      // Aucune voix de cette langue : celle de base du téléphone.
      useLanguage(AppLanguage.german);
      calls.clear();
      engine.speak('Rechts abbiegen');
      await pumpEventQueue();
      expect(voiceSet(), isNull);
      expect(calls, contains('setLanguage'));
    });

    test('ouvrir l’app ne touche pas à la musique', () async {
      final engine = NativeSpeechEngine()
        ..configure(voiceId: 'x', pace: SpeechPace.quick);
      await engine.stop();
      await pumpEventQueue();
      expect(calls, ['stop']);

      engine.prepare();
      await pumpEventQueue();
      expect(calls, contains('setSpeechRate 0.56'));
      expect(calls, isNot(contains('setSharedInstance')));
    });

    test('une phrase coupée rend son volume à la musique', () async {
      final engine = NativeSpeechEngine();
      engine.speak('Tournez à droite');
      await pumpEventQueue();
      expect(calls, isNot(contains('setSharedInstance')));

      await engine.stop();
      expect(calls.sublist(calls.length - 2), ['stop', 'setSharedInstance']);
    });
  });

  group('sur Android', () {
    test('garde la voix réglée dans le téléphone', () async {
      installed = [
        {
          'name': 'fr-fr-x-frd-local',
          'locale': 'fr-FR',
          'quality': 'high',
          'network_required': '0',
          'features': '',
        },
        {
          'name': 'fr-fr-x-frd-network',
          'locale': 'fr-FR',
          'quality': 'very high',
          'network_required': '1',
          'features': '',
        },
        {
          'name': 'fr-ca-x-caa-local',
          'locale': 'fr-CA',
          'quality': 'high',
          'network_required': '0',
          'features': 'notInstalled',
        },
      ];
      final engine = NativeSpeechEngine();
      final voices = await engine.voices();
      expect(voices.map((voice) => voice.id), ['fr-fr-x-frd-local']);
      expect(voices.single.name, 'Voix 1');

      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add('${call.method} ${call.arguments}');
        return call.method == 'getVoices' ? installed : 1;
      });
      engine.speak('Tournez à droite');
      await pumpEventQueue();
      expect(calls, contains('setLanguage fr-FR'));

      engine.configure(voiceId: 'fr-fr-x-frd-local');
      await pumpEventQueue();
      expect(
        calls,
        contains('setVoice {name: fr-fr-x-frd-local, locale: fr-FR}'),
      );
    });
  });

  test('sans voix sur l’appareil, le guidage n’attend pas', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'absent'),
    );
    final engine = NativeSpeechEngine();

    await engine.speak('Tournez à droite');
    await engine.stop();
    await engine.dispose();
  });

  test('se taire libère la voix', () async {
    final engine = NativeSpeechEngine();
    var silent = false;
    engine.speak('Tournez à droite').then((_) => silent = true);
    await pumpEventQueue();

    await engine.stop();
    expect(silent, isTrue);
    expect(calls.last, 'stop');
  });
}

/// Android reçoit un dictionnaire, les autres le texte seul.
String _text(MethodCall call) => switch (call.arguments) {
  {'text': final String text} => text,
  final other => '$other',
};
