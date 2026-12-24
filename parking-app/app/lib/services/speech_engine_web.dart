import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../l10n/l10n.dart';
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

  String? _voiceId;
  SpeechPace _pace = SpeechPace.normal;

  /// Une phrase demandée juste après un arrêt peut être avalée avec lui.
  static const _afterCancel = Duration(milliseconds: 60);

  /// Un navigateur charge ses voix après la page ; certains n'en donnent
  /// jamais la liste.
  static const _voicesTimeout = Duration(seconds: 1);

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
  void configure({String? voiceId, SpeechPace pace = SpeechPace.normal}) {
    _voiceId = voiceId;
    _pace = pace;
  }

  @override
  Future<List<SpeechVoice>> voices() async {
    try {
      final synthesis = web.window.speechSynthesis;
      if (synthesis.getVoices().length == 0) {
        final loaded = Completer<void>();
        synthesis.onvoiceschanged = (web.Event _) {
          if (!loaded.isCompleted) loaded.complete();
        }.toJS;
        await loaded.future.timeout(_voicesTimeout, onTimeout: () {});
      }
      return usableVoices(_byVoice.keys);
    } catch (_) {
      return const [];
    }
  }

  /// Voix du navigateur, et l'objet qu'il attend pour chacune.
  Map<SpeechVoice, web.SpeechSynthesisVoice> get _byVoice => {
    for (final voice in web.window.speechSynthesis.getVoices().toDart)
      SpeechVoice(
        id: voice.voiceURI,
        name: voiceFirstName(voice.name),
        locale: voice.lang,
        quality: qualityFromName('${voice.name} ${voice.voiceURI}'),
        isOnline: !voice.localService,
      ): voice,
  };

  /// Voix choisie, sinon la plus naturelle de l'appareil ; `null` quand il n'en
  /// a pas dans la langue de l'app : le navigateur décide alors.
  web.SpeechSynthesisVoice? get _voice {
    final all = _byVoice;
    final usable = usableVoices(all.keys);
    final chosen =
        usable.where((voice) => voice.id == _voiceId).firstOrNull ??
        usable.firstOrNull;
    return chosen == null ? null : all[chosen];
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
      final voice = _voice;
      final utterance = web.SpeechSynthesisUtterance(text)
        ..lang = voice?.lang ?? '${appLanguage.code}-$appRegion'
        ..voice = voice
        ..rate = _pace.browser;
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
