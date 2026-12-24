import 'dart:async';

import '../navigation/maneuver.dart';
import '../navigation/turn_lane.dart';
import 'readable_name.dart';
import 'route_progress_tracker.dart';
import 'routing_service.dart';
import 'speech_engine.dart';

export 'speech_engine.dart';

/// Décide quoi annoncer et quand, à la manière d'un GPS : pré-annonce à
/// distance, rappel à l'approche, ordre au moment de tourner. Chaque palier
/// n'est prononcé qu'une fois par manœuvre.
///
/// Seuls l'ordre de tourner et un recalcul coupent une phrase en cours : le
/// reste attend que la voix se libère, et donne la distance du moment.
class VoiceGuidanceService {
  VoiceGuidanceService({required this.engine});

  final SpeechEngine engine;

  /// Phrase d'essai : une voix se choisit à l'oreille.
  static const sample = 'Dans 200 mètres, tournez à droite.';

  /// Paliers d'annonce (mètres) : pré-annonce, approche, imminence.
  static const farThresholdMeters = 400.0;
  static const nearThresholdMeters = 120.0;
  static const nowThresholdMeters = 30.0;

  /// L'ordre se dit en deux secondes : au-delà de 30 km/h, il part plus tôt.
  static const _nowSeconds = 4.0;
  static const _nowMaxMeters = 150.0;

  /// Au-delà de 60 km/h, on se range et on ralentit de bien plus loin :
  /// première annonce trois quarts de minute avant, rappel un quart de minute
  /// avant, soit 1 500 m puis 500 m sur l'autoroute.
  static const _fastMetersPerSecond = 17.0;
  static const _fastFarSeconds = 45.0;
  static const _fastFarMaxMeters = 1500.0;
  static const _fastNearSeconds = 15.0;
  static const _fastNearMaxMeters = 500.0;

  /// Annoncée de moins loin, une manœuvre n'a pas besoin de rappel : il
  /// suivrait de quelques secondes.
  static const _reminderMinMeters = 180.0;

  static const _smallRoundaboutMeters = 60.0;
  static const _repeatMarginMeters = 100.0;

  /// Deux manœuvres séparées de moins que cette distance sont enchaînées
  /// dans la même phrase (« …, puis tournez à droite »).
  static const chainThresholdMeters = 90.0;

  /// Au-delà, une ligne droite est annoncée (« Continuez pendant… »).
  static const longStretchMeters = 600.0;

  bool get muted => _muted;
  bool _muted = false;
  set muted(bool value) {
    _muted = value;
    if (value) unawaited(stop());
  }

  /// Vrai pour un tour de recherche : au bout, il n'y a pas de destination.
  bool _isTour = false;

  /// Vrai du départ jusqu'à la première phrase, qui l'annonce.
  bool _departing = false;

  /// Manœuvre dont on approche, dernier palier dit pour elle, et ligne droite
  /// à annoncer avant elle.
  RouteStep? _step;
  _Stage? _said;
  bool _stretchDue = false;

  /// Dernière position sur l'itinéraire, pour redire l'instruction du moment.
  ({double meters, double speed, RouteStep? nextStep})? _latest;

  final Set<int> _announcedZones = {};
  bool _arrivalAnnounced = false;

  /// Phrase en cours, et la manœuvre dont elle parle ; `null` quand la voix est
  /// libre.
  ({RouteStep? step, int number})? _phrase;
  int _phrases = 0;

  /// Annonces qui attendent que la voix se libère.
  final Map<_Notice, String> _waiting = {};

  /// Nouveau trajet : tout est à redire. Le départ s'annonce avec la première
  /// instruction, dans la même phrase.
  void startTrip({bool isTour = false}) {
    _waiting.clear();
    _announcedZones.clear();
    _arrivalAnnounced = false;
    _step = null;
    _latest = null;
    _isTour = isTour;
    _departing = true;
  }

  /// Fait entendre la voix réglée, hors guidage.
  Future<void> playSample() {
    engine.prepare();
    return engine.speak(sample);
  }

  /// Redit tout de suite la manœuvre dont on approche, avec la distance du
  /// moment. À la fin du trajet, il n'y a plus rien à redire.
  Future<void> repeat() async {
    final step = _step;
    final latest = _latest;
    if (_muted || _arrivalAnnounced || step == null || latest == null) return;
    final stage = _stageAt(latest.meters, latest.speed);
    // Ce qui vient d'être redit n'est pas à annoncer de nouveau, ni dans
    // quelques secondes.
    final covered =
        stage ??
        (latest.meters <= _farAt(latest.speed) + _repeatMarginMeters
            ? _Stage.far
            : null);
    if (covered != null && covered.index > (_said?.index ?? -1)) {
      _said = covered;
    }
    return _say(
      _instruction(step, stage ?? _Stage.far, latest.meters, latest.nextStep),
      step: step,
    );
  }

  /// À appeler sur chaque mise à jour de progression. [step] est l'étape dont
  /// on approche la manœuvre ; [nextStep] la suivante, pour l'enchaînement.
  /// Se termine quand la phrase prononcée, s'il y en a une, est finie.
  Future<void> onProgress(
    RouteProgressSnapshot snapshot,
    RouteStep step, {
    RouteStep? nextStep,
    double speedMetersPerSecond = 0,
  }) async {
    final departing = _departing;
    final meters = snapshot.distanceToNextManeuverMeters;
    _latest = (meters: meters, speed: speedMetersPerSecond, nextStep: nextStep);
    // Un itinéraire recalculé a ses propres étapes, même au même rang.
    if (!identical(step, _step)) {
      // La toute première manœuvre est déjà couverte par l'annonce de départ.
      _stretchDue = departing || _step != null;
      _step = step;
      _said = null;
    }
    // Muette, elle suit quand même : rallumée, elle sait où l'on en est.
    if (_muted) {
      _departing = false;
      return;
    }

    final stage = _stageAt(meters, speedMetersPerSecond);
    if (stage == null) {
      if (_phrase != null) return;
      if (_stretchDue && meters >= longStretchMeters) {
        _stretchDue = false;
        return _say('Continuez pendant ${spokenDistance(meters)}.');
      }
      if (departing) return _say('');
      return;
    }

    _stretchDue = false;
    // Un palier franchi d'un coup emporte les précédents : on ne rattrape
    // jamais une annonce devenue obsolète.
    if (_said != null && stage.index <= _said!.index) return;
    if (!_isWorthSaying(step, stage, meters)) {
      if (departing && _phrase == null) return _say('');
      return;
    }
    if (_phrase case final current?) {
      final urgent = stage == _Stage.now && step.kind != ManeuverKind.straight;
      // Le conducteur est déjà en train d'entendre cette manœuvre.
      if (!urgent || identical(current.step, step)) return;
    }
    // Se ranger prend du temps : la file se dit avec la première annonce.
    final lanes = _said == null && stage != _Stage.now
        ? laneAdvice(step.lanes, step.kind)
        : null;
    _said = stage == _Stage.far && meters <= _reminderMinMeters
        ? _Stage.near
        : stage;
    final instruction = _instruction(step, stage, meters, nextStep);
    return _say(
      lanes == null ? instruction : '$instruction. $lanes',
      step: step,
    );
  }

  /// Entrée dans une rue de la boucle de recherche : c'est LE moment où le
  /// conducteur doit lever les yeux vers les places. Une fois par rue.
  Future<void> announceSearchZone(
    String streetName, {
    required int index,
    required int total,
    bool isExploration = false,
  }) {
    if (!_announcedZones.add(index)) return Future.value();
    final rank = total > 1 ? 'Étape ${index + 1} sur $total. ' : '';
    final name = hasForeignScript(streetName) ? '' : '$streetName. ';
    return _notify(
      _Notice.searchZone,
      '$rank${name}Roulez doucement et '
      '${isExploration ? 'lisez bien les panneaux' : 'cherchez une place'}.',
    );
  }

  /// Fin d'itinéraire. [message] précise la suite proposée à l'écran ; un nom
  /// que la voix ne sait pas lire laisse place à l'annonce simple.
  Future<void> announceArrival([String? message]) {
    if (_arrivalAnnounced) return Future.value();
    _arrivalAnnounced = true;
    _waiting.clear();
    return _notify(
      _Notice.arrival,
      message == null || hasForeignScript(message)
          ? 'Vous êtes arrivé.'
          : message,
    );
  }

  Future<void> announceRerouting() async {
    _waiting.clear();
    _arrivalAnnounced = false;
    if (!_muted) return _say('Recalcul de l’itinéraire.');
  }

  Future<void> announceGpsLost() =>
      _notify(_Notice.gpsLost, 'Signal GPS perdu. Recherche en cours.');

  Future<void> stop() {
    _waiting.clear();
    _phrase = null;
    return engine.stop();
  }

  Future<void> dispose() {
    _waiting.clear();
    _phrase = null;
    return engine.dispose();
  }

  Future<void> _notify(_Notice notice, String text) async {
    if (_muted) return;
    _waiting[notice] = text;
    if (_phrase == null) return _sayWaiting();
  }

  Future<void> _sayWaiting() async {
    for (final notice in _Notice.values) {
      if (_waiting.remove(notice) case final text?) return _say(text);
    }
  }

  Future<void> _say(String text, {RouteStep? step}) async {
    final sentence = [
      if (_departing) 'Le guidage démarre.',
      if (text.isNotEmpty) text,
    ].join(' ');
    _departing = false;
    final phrase = _phrase = (step: step, number: ++_phrases);
    // Une voix qui ne signale jamais sa fin ne doit pas bloquer la suite.
    await engine
        .speak(sentence)
        .timeout(
          Duration(milliseconds: 2000 + 90 * sentence.length),
          onTimeout: () {},
        );
    // Coupée par une phrase plus urgente : la suite lui appartient.
    if (_phrase != phrase) return;
    _phrase = null;
    return _sayWaiting();
  }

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

  _Stage? _stageAt(double meters, double speed) {
    final now = (speed * _nowSeconds).clamp(nowThresholdMeters, _nowMaxMeters);
    if (meters <= now) return _Stage.now;
    if (meters <= _nearAt(speed)) return _Stage.near;
    if (meters <= _farAt(speed)) return _Stage.far;
    return null;
  }

  static double _nearAt(double speed) => speed < _fastMetersPerSecond
      ? nearThresholdMeters
      : (speed * _fastNearSeconds).clamp(
          nearThresholdMeters,
          _fastNearMaxMeters,
        );

  static double _farAt(double speed) => speed < _fastMetersPerSecond
      ? farThresholdMeters
      : (speed * _fastFarSeconds).clamp(farThresholdMeters, _fastFarMaxMeters);

  bool _isWorthSaying(RouteStep step, _Stage stage, double meters) {
    // Dans un petit rond-point, l'entrée vient de dire quelle sortie prendre.
    if (step.leavesRoundabout) {
      return stage == _Stage.now || meters > _smallRoundaboutMeters;
    }
    return switch (step.kind) {
      // Aller tout droit ne se dit qu'une fois, à l'approche du carrefour.
      ManeuverKind.straight =>
        stage == _Stage.near || (stage == _Stage.now && _said == null),
      // La fin du trajet a son annonce à elle (announceArrival).
      final kind when kind.isArrival => stage != _Stage.now,
      _ => true,
    };
  }

  String _instruction(
    RouteStep step,
    _Stage stage,
    double meters,
    RouteStep? nextStep,
  ) {
    // Enchaînement : la manœuvre suivante arrive trop vite pour avoir sa
    // propre pré-annonce. On ne chaîne ni depuis ni vers une arrivée.
    final chained =
        nextStep != null &&
            !step.kind.isArrival &&
            !nextStep.kind.isArrival &&
            !nextStep.leavesRoundabout &&
            step.distanceMeters > 0 &&
            step.distanceMeters <= chainThresholdMeters
        ? ', puis ${_lowerFirst(_withoutStreet(nextStep))}'
        : '';
    // « 道玄坂 » : la voix se tairait ou l'épellerait. La manœuvre suffit, le
    // nom reste à l'écran, comme sur la plaque.
    final instruction = hasForeignScript(step.instruction)
        ? _withoutStreet(step)
        : step.instruction;
    final endsTour = _isTour && step.kind.isArrival;
    if (stage == _Stage.now) {
      return endsTour ? 'Fin du tour.' : '$instruction$chained';
    }
    final coming = endsTour
        ? 'fin du tour'
        : step.kind.isArrival
        ? instruction.replaceFirst(
            'Vous êtes arrivé',
            'vous arrivez à destination',
          )
        : _lowerFirst(instruction);
    return 'Dans ${spokenDistance(meters)}, $coming$chained';
  }

  /// Version courte d'une instruction pour un enchaînement : sans le nom de
  /// voie ni la direction, qui alourdissent une phrase déjà longue.
  String _withoutStreet(RouteStep step) =>
      step.instruction.split(_afterManeuver).first;

  static final _afterManeuver = RegExp(' sur (?!votre)|, direction ');

  static int _roundDistance(double meters) {
    if (meters >= 300) return (meters / 100).round() * 100;
    if (meters >= 100) return (meters / 50).round() * 50;
    return (meters / 10).round() * 10;
  }

  String _lowerFirst(String text) =>
      text.isEmpty ? text : text[0].toLowerCase() + text.substring(1);
}

/// Paliers d'une manœuvre, du plus lointain au plus proche.
enum _Stage { far, near, now }

/// Annonces qui attendent leur tour, de la plus à la moins importante.
enum _Notice { arrival, searchZone, gpsLost }
