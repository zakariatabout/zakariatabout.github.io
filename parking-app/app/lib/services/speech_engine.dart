import 'recorded_speech_engine.dart';
import 'speech_engine_native.dart'
    if (dart.library.js_interop) 'speech_engine_web.dart'
    as device;
import 'speech_voice.dart';
import 'voice_player.dart';

export 'speech_voice.dart';

/// Voix du guidage. La logique d'annonce ne connaît que ce contrat : elle se
/// teste sans appareil.
abstract class SpeechEngine {
  /// Voix de l'appareil ou du navigateur, et celle que l'app apporte.
  factory SpeechEngine.device() =>
      RecordedSpeechEngine(device.createSpeechEngine(), VoicePlayer.device());

  /// À appeler pendant l'appui qui lance le guidage : Safari ne laisse parler
  /// une page que si sa première phrase part d'un geste.
  void prepare();

  /// Voix à proposer dans la langue de l'app, la plus naturelle d'abord ; vide
  /// quand l'appareil ne les dit pas.
  Future<List<SpeechVoice>> voices();

  /// Voix et débit des phrases à venir. Sans [voiceId], ou si cette voix n'est
  /// plus là, l'appareil parle avec la plus naturelle qu'il ait.
  void configure({String? voiceId, SpeechPace pace = SpeechPace.normal});

  /// Coupe la phrase en cours, puis prononce [text]. Se termine quand la voix
  /// se tait : phrase dite, coupée ou refusée.
  Future<void> speak(String text);

  Future<void> stop();

  Future<void> dispose();
}
