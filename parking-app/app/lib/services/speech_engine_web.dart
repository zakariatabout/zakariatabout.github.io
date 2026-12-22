import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'speech_engine.dart';

SpeechEngine createSpeechEngine() => BrowserSpeechEngine();

/// Voix du navigateur.
///
/// flutter_tts n'y convient pas : il refuse une phrase tant que la précédente
/// n'est pas finie, même après `stop()`, parle deux fois trop lentement, et
/// garde la langue du téléphone.
class BrowserSpeechEngine implements SpeechEngine {
  /// Gardée tant qu'elle parle : sans référence, Chrome peut l'oublier et ne
  /// jamais signaler sa fin.
  web.SpeechSynthesisUtterance? _utterance;
  Completer<void>? _silence;

  /// Une phrase demandée juste après un arrêt peut être avalée avec lui.
  static const _afterCancel = Duration(milliseconds: 60);

  void _finish() {
    _utterance = null;
    _silence?.complete();
    _silence = null;
  }

  @override
  void prepare() {
    try {
      web.window.speechSynthesis.speak(
        web.SpeechSynthesisUtterance(' ')..volume = 0,
      );
    } catch (_) {
      // Navigateur sans synthèse vocale : le guidage reste visuel.
    }
  }

  @override
  Future<void> speak(String text) async {
    _finish();
    final silence = _silence = Completer<void>();
    try {
      final synthesis = web.window.speechSynthesis;
      if (synthesis.speaking || synthesis.pending) {
        synthesis.cancel();
        await Future<void>.delayed(_afterCancel);
      }
      // Une phrase plus récente a pu prendre la place pendant l'attente.
      if (!identical(_silence, silence)) return;
      final utterance = web.SpeechSynthesisUtterance(text)..lang = 'fr-FR';
      final end = (web.Event _) {
        if (_utterance == utterance) _finish();
      }.toJS;
      utterance
        ..onend = end
        ..onerror = end;
      _utterance = utterance;
      synthesis.speak(utterance);
    } catch (_) {
      if (identical(_silence, silence)) _finish();
    }
    return silence.future;
  }

  @override
  Future<void> stop() async {
    _finish();
    try {
      web.window.speechSynthesis.cancel();
    } catch (_) {}
  }

  @override
  Future<void> dispose() => stop();
}
