import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/services/speech_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> calls;

  /// Ce que l'appareil signale : début, fin ou arrêt d'une phrase.
  Future<void> device(String event) => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall(event)),
    (_) {},
  );

  setUp(() {
    calls = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method == 'speak' ? 'dit ${_text(call)}' : call.method);
      return 1;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('parle français, et rend la main à la fin de la phrase', () async {
    final engine = SpeechEngine.device();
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
    final engine = SpeechEngine.device();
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
    final engine = SpeechEngine.device();
    engine.speak('Dans 100 mètres…');
    engine.speak('Tournez à droite');
    await pumpEventQueue();

    expect(calls.where((call) => call.startsWith('dit')), [
      'dit Tournez à droite',
    ]);
  });

  test('sans voix sur l’appareil, le guidage n’attend pas', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'absent'),
    );
    final engine = SpeechEngine.device();

    await engine.speak('Tournez à droite');
    await engine.stop();
    await engine.dispose();
  });

  test('se taire libère la voix', () async {
    final engine = SpeechEngine.device();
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
