import 'dart:async';

import 'package:parking_app/services/speech_engine.dart';

/// Voix qui retient ce qu'on lui fait dire. Ses phrases sont finies aussitôt ;
/// avec [lasting], elles durent jusqu'à [finish].
class RecordingSpeech implements SpeechEngine {
  RecordingSpeech({this.lasting = false});

  final bool lasting;
  final List<String> spoken = [];
  int prepared = 0;

  /// Voix et débit demandés en dernier.
  ({String? voiceId, SpeechPace pace}) configured = (
    voiceId: null,
    pace: SpeechPace.normal,
  );

  /// Voix que l'appareil dit avoir.
  List<SpeechVoice> available = const [];
  Completer<void>? _phrase;

  /// Fin de la phrase en cours.
  void finish() {
    _phrase?.complete();
    _phrase = null;
  }

  @override
  void prepare() => prepared++;

  @override
  Future<List<SpeechVoice>> voices() async => available;

  @override
  void configure({String? voiceId, SpeechPace pace = SpeechPace.normal}) =>
      configured = (voiceId: voiceId, pace: pace);

  @override
  Future<void> speak(String text) async {
    finish();
    spoken.add(text);
    if (lasting) await (_phrase = Completer<void>()).future;
  }

  @override
  Future<void> stop() async => finish();

  @override
  Future<void> dispose() async => finish();
}
