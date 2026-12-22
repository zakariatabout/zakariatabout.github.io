import 'dart:async';

import 'package:parking_app/services/speech_engine.dart';

/// Voix qui retient ce qu'on lui fait dire. Ses phrases sont finies aussitôt ;
/// avec [lasting], elles durent jusqu'à [finish].
class RecordingSpeech implements SpeechEngine {
  RecordingSpeech({this.lasting = false});

  final bool lasting;
  final List<String> spoken = [];
  int prepared = 0;
  Completer<void>? _phrase;

  /// Fin de la phrase en cours.
  void finish() {
    _phrase?.complete();
    _phrase = null;
  }

  @override
  void prepare() => prepared++;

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
