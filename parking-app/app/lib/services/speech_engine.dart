import 'speech_engine_native.dart'
    if (dart.library.js_interop) 'speech_engine_web.dart'
    as device;

/// Voix du guidage. La logique d'annonce ne connaît que ce contrat : elle se
/// teste sans appareil.
abstract class SpeechEngine {
  /// Voix de l'appareil, ou du navigateur.
  factory SpeechEngine.device() => device.createSpeechEngine();

  /// À appeler pendant l'appui qui lance le guidage : Safari ne laisse parler
  /// une page que si sa première phrase part d'un geste.
  void prepare();

  /// Coupe la phrase en cours, puis prononce [text]. Se termine quand la voix
  /// se tait : phrase dite, coupée ou refusée.
  Future<void> speak(String text);

  Future<void> stop();

  Future<void> dispose();
}
