import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../l10n/l10n.dart';
import 'speech_engine.dart';

SpeechEngine createSpeechEngine() => NativeSpeechEngine();

/// Voix d'iOS et d'Android, par flutter_tts.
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
  }

  final FlutterTts _tts;

  /// Réglage en cours ou fait ; `null` tant que l'app n'a pas à parler.
  Future<void>? _ready;
  String? _voiceId;
  SpeechPace _pace = SpeechPace.normal;
  AppLanguage? _language;

  Completer<void>? _phrase;
  bool _started = false;

  static bool get _isApple => defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> _configure() async {
    await _applyVoice();
    try {
      await _tts.awaitSpeakCompletion(false);
      if (_isApple) {
        // Comportement d'un GPS de voiture. Sans ce réglage, iOS range la voix
        // dans la catégorie « ambiante » : elle se tait dès que l'interrupteur
        // de sonnerie est sur silencieux, et se mélange à la musique sans la
        // baisser — une instruction inaudible au moment de tourner.
        //
        // La session n'est pas ouverte ici : elle s'ouvre avec la première
        // phrase. L'ouvrir d'avance couperait la musique sans rien dire.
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
      // Réglage de confort : son échec laisse le son par défaut.
    }
  }

  Future<void> _applyVoice() async {
    try {
      await _tts.setSpeechRate(_pace.native);
      final voices = await this.voices();
      final chosen =
          voices.where((voice) => voice.id == _voiceId).firstOrNull ??
          // Android parle déjà avec la voix réglée dans le téléphone ; iOS,
          // avec sa voix de base même quand une meilleure est téléchargée.
          (_isApple ? voices.firstOrNull : null);
      await (chosen == null
          // iOS ne connaît pas tous les accents ; Android prend alors le plus
          // proche.
          ? _tts.setLanguage(
              '${appLanguage.code}-'
              '${_isApple ? appLanguage.region : appRegion}',
            )
          : _tts.setVoice(
              _isApple
                  ? {'identifier': chosen.id}
                  : {'name': chosen.id, 'locale': chosen.locale},
            ));
    } catch (_) {
      // Un moteur absent (simulateur muet) ne doit jamais casser le guidage
      // visuel.
    }
  }

  @override
  Future<List<SpeechVoice>> voices() async {
    try {
      final raw = await _tts.getVoices;
      if (raw is! List) return const [];
      return usableVoices([
        for (final voice in raw)
          if (voice is Map) ?_voiceOf(voice),
      ]);
    } catch (_) {
      return const [];
    }
  }

  static SpeechVoice? _voiceOf(Map<Object?, Object?> raw) {
    final name = raw['name'];
    final locale = raw['locale'];
    if (name is! String || locale is! String) return null;
    if (raw['identifier'] case final String identifier) {
      final byName = qualityFromName(name);
      return SpeechVoice(
        id: identifier,
        name: voiceFirstName(name),
        locale: locale,
        quality: switch (raw['quality']) {
          _
              when byName == VoiceQuality.robotic ||
                  identifier.contains('eloquence') =>
            VoiceQuality.robotic,
          'premium' => VoiceQuality.premium,
          'enhanced' => VoiceQuality.natural,
          _ => VoiceQuality.basic,
        },
      );
    }
    // Android : « fr-fr-x-frd-local » n'est pas un nom qu'on montre, et une
    // voix annoncée peut rester à télécharger.
    if ('${raw['features']}'.contains('notInstalled')) return null;
    return SpeechVoice(
      id: name,
      name: '',
      locale: locale,
      quality: switch (raw['quality']) {
        'very high' => VoiceQuality.premium,
        'high' => VoiceQuality.natural,
        _ => VoiceQuality.basic,
      },
      isOnline: raw['network_required'] == '1',
    );
  }

  @override
  void configure({String? voiceId, SpeechPace pace = SpeechPace.normal}) {
    if (voiceId == _voiceId && pace == _pace && _language == appLanguage) {
      return;
    }
    _voiceId = voiceId;
    _pace = pace;
    _language = appLanguage;
    if (_ready case final ready?) _ready = ready.then((_) => _applyVoice());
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
  void prepare() {
    // La langue de l'app a pu changer depuis le dernier réglage.
    configure(voiceId: _voiceId, pace: _pace);
    _ready ??= _configure();
  }

  @override
  Future<void> speak(String text) async {
    _finish();
    final phrase = _phrase = Completer<void>();
    try {
      prepare();
      await _ready;
      await _tts.stop();
      // Une phrase plus récente a pu prendre la place pendant l'attente.
      if (identical(_phrase, phrase)) {
        // Android ne baisse la musique que si on le lui demande.
        await _tts.speak(text, focus: true);
      }
    } catch (_) {
      // Silencieux par conception : la voix est un plus, pas un prérequis.
      if (identical(_phrase, phrase)) _finish();
    }
    return phrase.future;
  }

  @override
  Future<void> stop() async {
    final wasSpeaking = _phrase != null;
    _finish();
    try {
      await _tts.stop();
      // iOS ne rend la musique à son volume qu'au bout d'une phrase dite en
      // entier : coupée, elle la laisserait basse.
      if (wasSpeaking && _isApple) await _tts.setSharedInstance(false);
    } catch (_) {}
  }

  @override
  Future<void> dispose() => stop();
}
