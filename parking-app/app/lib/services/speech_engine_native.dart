import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'speech_engine.dart';

SpeechEngine createSpeechEngine() => NativeSpeechEngine();

/// Voix d'iOS et d'Android (fr-FR), par flutter_tts.
class NativeSpeechEngine implements SpeechEngine {
  NativeSpeechEngine() : _tts = FlutterTts() {
    // L'arrêt de la phrase précédente est signalé après coup, parfois quand la
    // suivante est déjà demandée : tant qu'elle n'a pas commencé, une fin ne
    // la concerne pas.
    _tts
      ..setStartHandler(() => _started = true)
      ..setCompletionHandler(_onSilence)
      ..setCancelHandler(_onSilence)
      ..setErrorHandler((_) => _onSilence());
    _configured = _configure();
  }

  final FlutterTts _tts;
  late final Future<void> _configured;

  Completer<void>? _phrase;
  bool _started = false;

  Future<void> _configure() async {
    try {
      await _tts.setLanguage('fr-FR');
      await _tts.setSpeechRate(0.5);
      await _tts.awaitSpeakCompletion(false);
    } catch (_) {
      // Un moteur absent (simulateur muet) ne doit jamais casser le guidage
      // visuel.
    }
    await _configureDrivingAudio();
  }

  /// Comportement audio d'un GPS de voiture. Sans ce réglage, iOS range la
  /// voix dans la catégorie « ambiante » : elle se tait dès que l'interrupteur
  /// de sonnerie est sur silencieux, et se mélange à la musique sans la
  /// baisser — une instruction inaudible au moment de tourner.
  Future<void> _configureDrivingAudio() async {
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await _tts.setSharedInstance(true);
        await _tts.setIosAudioCategory(
          // « playback » : la voix passe même en mode silencieux.
          IosTextToSpeechAudioCategory.playback,
          [
            // Baisse la musique le temps de l'annonce, met en pause un
            // podcast ou un livre audio plutôt que de parler par-dessus.
            IosTextToSpeechAudioCategoryOptions.duckOthers,
            IosTextToSpeechAudioCategoryOptions
                .interruptSpokenAudioAndMixWithOthers,
          ],
          IosTextToSpeechAudioMode.voicePrompt,
        );
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        await _tts.setAudioAttributesForNavigation();
      }
    } catch (_) {
      // Réglage de confort : son échec laisse la voix par défaut.
    }
  }

  void _onSilence() {
    if (_started) _finish();
  }

  void _finish() {
    _started = false;
    _phrase?.complete();
    _phrase = null;
  }

  @override
  void prepare() {}

  @override
  Future<void> speak(String text) async {
    _finish();
    final phrase = _phrase = Completer<void>();
    try {
      await _configured;
      await _tts.stop();
      // Une phrase plus récente a pu prendre la place pendant l'attente.
      if (identical(_phrase, phrase)) await _tts.speak(text);
    } catch (_) {
      // Silencieux par conception : la voix est un plus, pas un prérequis.
      if (identical(_phrase, phrase)) _finish();
    }
    return phrase.future;
  }

  @override
  Future<void> stop() async {
    _finish();
    try {
      await _tts.stop();
    } catch (_) {}
  }

  @override
  Future<void> dispose() => stop();
}
