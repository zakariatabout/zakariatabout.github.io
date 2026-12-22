import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'readable_name.dart';
import 'route_progress_tracker.dart';
import 'routing_service.dart';

/// Moteur de synthèse vocale abstrait : la logique d'annonce reste testable
/// sans plugin natif, et la plateforme (flutter_tts) est un détail injecté.
abstract class SpeechEngine {
  Future<void> speak(String text);
  Future<void> stop();
  Future<void> dispose();
}

/// Implémentation réelle sur flutter_tts (fr-FR). Les moteurs TTS varient
/// fortement entre iOS et Android : à valider sur appareil physique.
class FlutterTtsSpeechEngine implements SpeechEngine {
  FlutterTtsSpeechEngine() : _tts = FlutterTts() {
    _configured = _configure();
  }

  final FlutterTts _tts;
  late final Future<void> _configured;

  Future<void> _configure() async {
    try {
      await _tts.setLanguage('fr-FR');
      await _tts.setSpeechRate(0.5);
      await _tts.awaitSpeakCompletion(false);
    } catch (_) {
      // Un moteur absent (web sans voix FR, simulateur muet) ne doit jamais
      // casser le guidage visuel.
    }
    await _configureDrivingAudio();
  }

  /// Comportement audio d'un GPS de voiture. Sans ce réglage, iOS range la
  /// voix dans la catégorie « ambiante » : elle se tait dès que l'interrupteur
  /// de sonnerie est sur silencieux, et se mélange à la musique sans la
  /// baisser — une instruction inaudible au moment de tourner.
  Future<void> _configureDrivingAudio() async {
    if (kIsWeb) return;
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

  @override
  Future<void> speak(String text) async {
    try {
      await _configured;
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {
      // Silencieux par conception : la voix est un plus, pas un prérequis.
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  @override
  Future<void> dispose() => stop();
}

/// Décide quoi annoncer et quand, à la manière d'un GPS : pré-annonce à
/// distance, rappel à l'approche, ordre au moment de tourner. Chaque palier
/// n'est prononcé qu'une fois par étape, et un changement d'étape réarme tout.
class VoiceGuidanceService {
  VoiceGuidanceService({required this.engine});

  final SpeechEngine engine;

  /// Paliers d'annonce (mètres) : pré-annonce, approche, imminence.
  static const farThresholdMeters = 400.0;
  static const nearThresholdMeters = 120.0;
  static const nowThresholdMeters = 30.0;

  /// Deux manœuvres séparées de moins que cette distance sont enchaînées
  /// dans la même phrase (« …, puis tournez à droite »).
  static const chainThresholdMeters = 90.0;

  /// Au-delà, une ligne droite est annoncée (« Continuez pendant… »).
  static const longStretchMeters = 600.0;

  bool muted = false;

  int? _announcedStepIndex;
  final Set<double> _announcedThresholds = {};
  final Set<String> _announcedZones = {};
  bool _arrivalAnnounced = false;

  /// Annonce de départ du guidage.
  Future<void> announceStart() async {
    _announcedZones.clear();
    _arrivalAnnounced = false;
    if (muted) return;
    await engine.speak('Le guidage démarre. Suivez les instructions.');
  }

  /// À appeler sur chaque mise à jour de progression. [step] est l'étape dont
  /// on approche la manœuvre ; [nextStep] la suivante, pour l'enchaînement.
  Future<void> onProgress(
    RouteProgressSnapshot snapshot,
    RouteStep step, {
    RouteStep? nextStep,
  }) async {
    if (muted) return;

    final meters = snapshot.distanceToNextManeuverMeters;
    if (_announcedStepIndex != snapshot.stepIndex) {
      final firstStep = _announcedStepIndex == null;
      _announcedStepIndex = snapshot.stepIndex;
      _announcedThresholds.clear();
      // Longue ligne droite : on rassure tout de suite, sans attendre le
      // palier des 400 m (jamais au tout premier échantillon, déjà couvert
      // par l'annonce de départ).
      if (!firstStep && meters >= longStretchMeters) {
        await engine.speak('Continuez pendant ${spokenDistance(meters)}.');
        return;
      }
    }

    final threshold = _dueThreshold(meters);
    if (threshold == null || _announcedThresholds.contains(threshold)) return;
    // Une arrivée directe sous un palier « saute » les paliers supérieurs :
    // on ne rattrape jamais une annonce devenue obsolète.
    _announcedThresholds
      ..add(threshold)
      ..addAll(_skippedAbove(threshold));

    await engine.speak(_phrase(step, threshold, meters, nextStep));
  }

  /// Entrée dans une rue de la boucle de recherche : c'est LE moment où le
  /// conducteur doit lever les yeux vers les places. Une fois par rue.
  Future<void> announceSearchZone(
    String streetName, {
    required int index,
    required int total,
  }) async {
    if (!_announcedZones.add('$index|$streetName') || muted) return;
    final rank = total > 1 ? 'Étape ${index + 1} sur $total. ' : '';
    final name = hasForeignScript(streetName) ? '' : '$streetName. ';
    await engine.speak('$rank${name}Roulez doucement et cherchez une place.');
  }

  /// Fin d'itinéraire. [message] précise la suite proposée à l'écran ; un nom
  /// que la voix ne sait pas lire laisse place à l'annonce simple.
  Future<void> announceArrival([String? message]) async {
    if (_arrivalAnnounced) return;
    _arrivalAnnounced = true;
    if (muted) return;
    await engine.speak(
      message == null || hasForeignScript(message)
          ? 'Vous êtes arrivé.'
          : message,
    );
  }

  Future<void> announceRerouting() async {
    if (muted) return;
    await engine.speak('Recalcul de l’itinéraire.');
  }

  Future<void> announceGpsLost() async {
    if (muted) return;
    await engine.speak('Signal GPS perdu. Recherche en cours.');
  }

  Future<void> stop() => engine.stop();

  Future<void> dispose() => engine.dispose();

  /// Distance telle qu'on la prononce : « 400 mètres », « 1,2 kilomètre ».
  static String spokenDistance(double meters) {
    if (meters >= 950) {
      final km = (meters / 100).round() / 10;
      final whole = km == km.roundToDouble();
      final label = whole
          ? km.round().toString()
          : km.toStringAsFixed(1).replaceAll('.', ',');
      return '$label kilomètre${km >= 2 ? 's' : ''}';
    }
    return '${_roundDistance(meters)} mètres';
  }

  double? _dueThreshold(double meters) {
    if (meters <= nowThresholdMeters) return nowThresholdMeters;
    if (meters <= nearThresholdMeters) return nearThresholdMeters;
    if (meters <= farThresholdMeters) return farThresholdMeters;
    return null;
  }

  Iterable<double> _skippedAbove(double threshold) sync* {
    if (threshold <= nowThresholdMeters) yield nearThresholdMeters;
    if (threshold <= nearThresholdMeters) yield farThresholdMeters;
  }

  String _phrase(
    RouteStep step,
    double threshold,
    double meters,
    RouteStep? nextStep,
  ) {
    // Enchaînement : la manœuvre suivante arrive trop vite pour avoir sa
    // propre pré-annonce. On ne chaîne ni depuis ni vers une arrivée.
    final chained =
        nextStep != null &&
            !step.kind.isArrival &&
            !nextStep.kind.isArrival &&
            step.distanceMeters > 0 &&
            step.distanceMeters <= chainThresholdMeters
        ? ', puis ${_lowerFirst(_withoutStreet(nextStep))}'
        : '';
    // « 道玄坂 » : la voix se tairait ou l'épellerait. La manœuvre suffit, le
    // nom reste à l'écran, comme sur la plaque.
    final instruction = hasForeignScript(step.instruction)
        ? _withoutStreet(step)
        : step.instruction;
    if (threshold == nowThresholdMeters) return '$instruction$chained';
    final rounded = _roundDistance(meters);
    return 'Dans $rounded mètres, ${_lowerFirst(instruction)}$chained';
  }

  /// Version courte d'une instruction pour un enchaînement : sans le nom de
  /// voie, qui alourdit une phrase déjà longue.
  String _withoutStreet(RouteStep step) {
    final marker = step.instruction.indexOf(' sur ');
    return marker == -1
        ? step.instruction
        : step.instruction.substring(0, marker);
  }

  static int _roundDistance(double meters) {
    if (meters >= 300) return (meters / 100).round() * 100;
    if (meters >= 100) return (meters / 50).round() * 50;
    return (meters / 10).round() * 10;
  }

  String _lowerFirst(String text) =>
      text.isEmpty ? text : text[0].toLowerCase() + text.substring(1);
}
