import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../services/location_service.dart';

/// Ce que l'allure du téléphone dit de la voiture.
enum ParkingGuess {
  /// On roule, ou rien ne prouve qu'on en est descendu.
  none,

  /// Elle s'est arrêtée et le téléphone s'en éloigne au pas d'un piéton.
  likely,

  /// On marche depuis trop longtemps pour un bouchon.
  certain,
}

/// Comprend qu'on s'est garé sans que rien ne soit touché : la voiture
/// s'arrête, puis son téléphone s'en va à pied.
///
/// Un feu rouge ou un bouchon y ressemblent un moment. Ce qui les trahit : une
/// voiture qui repart dépasse vite l'allure d'un piéton, et dans un bouchon
/// elle est plus souvent à l'arrêt qu'en marche.
class ParkingDetector {
  /// [start] : début du trajet.
  ParkingDetector(DateTime start) : _movedAt = start, _droveAt = start;

  static const _distance = Distance(roundResult: false);

  /// Allures, en m/s : à l'arrêt en dessous de la première, plus un piéton
  /// au-dessus de la deuxième, une voiture à coup sûr au-dessus de la dernière.
  static const _still = 0.6;
  static const _brisk = 2.4;
  static const _driving = 4.5;

  /// Un arrêt plus court est une manœuvre.
  static const _shortestRest = 12.0;

  /// Sans mesure aussi longtemps, le téléphone est sous terre : la voiture est
  /// restée où il s'est tu.
  static const _underground = 45.0;

  /// Deux arrêts plus proches que cela n'en font qu'un : le dernier compte.
  static const _sameSpot = 30.0;

  /// Temps donné à un téléphone qui se dit à l'arrêt pour montrer qu'il
  /// s'éloigne.
  static const _strollWindow = Duration(seconds: 20);
  static const _strollShortest = Duration(seconds: 8);

  /// Plus rien ne bouge depuis aussi longtemps, ou plus rien ne roule : il n'y
  /// a plus de trajet à suivre.
  static const _longestStop = Duration(minutes: 15);
  static const _longestStroll = Duration(minutes: 30);
  static const _longestArrival = Duration(minutes: 3);

  DateTime _movedAt;
  DateTime _droveAt;
  bool _hasDriven = false;
  LocationSample? _last;
  int _fast = 0;
  int _faster = 0;

  /// Mesures d'affilée où le téléphone se dit à l'arrêt.
  final _halted = <LocationSample>[];

  /// Vrai si l'on a cessé d'écouter le GPS depuis la dernière mesure.
  bool _isAway = false;

  LocationSample? _rest;
  bool _isHidden = false;
  double _restSeconds = 0;
  double _walkSeconds = 0;
  double _awaySeconds = 0;
  ParkingGuess _guess = ParkingGuess.none;

  ParkingGuess get guess => _guess;

  /// Où la voiture est restée, et depuis quand ; `null` tant qu'elle ne s'est
  /// pas arrêtée.
  LocationSample? get car =>
      _restSeconds + _awaySeconds >= _shortestRest ? _rest : null;

  /// Vrai si le téléphone, écouté tout du long, s'est tu en y arrivant : elle
  /// est sous un toit.
  bool get isCarHidden => _isHidden;

  /// On cesse d'écouter le GPS : son silence ne dira rien de la voiture.
  void lookAway() => _isAway = true;

  /// [isOnRoute] : le téléphone suit l'itinéraire. Un bouchon aussi : il en
  /// faut alors plus pour croire à un piéton.
  ParkingGuess read(LocationSample sample, {required bool isOnRoute}) {
    final last = _last;
    final wasAway = _isAway;
    _last = sample;
    _isAway = false;
    if (last == null) return _guess;
    final gap =
        sample.timestamp.difference(last.timestamp).inMilliseconds / 1000;
    if (gap <= 0) return _guess;
    final speed = math.max(sample.speedMetersPerSecond, _strollOf(sample));
    if (speed >= _still) _movedAt = sample.timestamp;
    if (speed >= _driving) _droveAt = sample.timestamp;

    _faster = speed >= _driving ? _faster + 1 : 0;
    if (_faster >= 2) {
      _hasDriven = true;
      _forget();
      return _guess;
    }
    if (!_hasDriven) return _guess;

    // Un téléphone immobile peut se taire : retrouvé presque au même endroit,
    // il s'est reposé tout ce temps-là.
    final hasStayed =
        gap >= _shortestRest &&
        _distance(last.position, sample.position) <
            math.max(last.accuracyMeters, _still * gap);
    if (_walkSeconds == 0 && (hasStayed || gap >= _underground)) {
      _rest ??= last;
      _restSeconds += gap;
      _isHidden = _isHidden || gap >= _underground && !wasAway;
    }
    // Une seule mesure peut mentir.
    _fast = speed > _brisk ? _fast + 1 : 0;
    if (_fast >= 2) {
      _forget();
      return _guess;
    }
    final elapsed = math.min(gap, 5.0);
    if (speed < _still) {
      _standStill(sample, elapsed);
    } else if (_restSeconds >= _shortestRest) {
      _walkSeconds += elapsed;
      _awaySeconds += elapsed;
    } else {
      _forget();
    }
    return _guess = _weigh(sample, isOnRoute: isOnRoute);
  }

  /// Vrai quand suivre la voiture ne sert plus à rien : elle est garée, ou l'on
  /// a oublié d'arrêter le trajet. [hasArrived] : il est fini.
  bool isIdle(DateTime now, {bool hasArrived = false}) =>
      _guess == ParkingGuess.certain ||
      now.difference(_movedAt) >=
          (hasArrived ? _longestArrival : _longestStop) ||
      now.difference(_droveAt) >=
          (hasArrived ? _longestArrival : _longestStroll);

  /// On a l'app sous les yeux : le trajet n'est pas oublié, si longtemps que la
  /// voiture attende.
  void stayAwake(DateTime now) => _movedAt = _droveAt = now;

  /// « Non, je continue » : ne redemande rien avant que la voiture reparte.
  void dismiss() {
    _hasDriven = false;
    _forget();
  }

  /// Allure d'un piéton dont le téléphone annonce zéro : beaucoup ne disent la
  /// vitesse qu'en voiture. Zéro si la position ne fait que trembler.
  double _strollOf(LocationSample sample) {
    if (sample.speedMetersPerSecond >= _still) {
      _halted.clear();
      return 0;
    }
    Duration since(LocationSample past) =>
        sample.timestamp.difference(past.timestamp);
    _halted
      ..removeWhere((past) => since(past) > _strollWindow)
      ..add(sample);
    final first = _halted.first;
    if (since(first) < _strollShortest) return 0;
    final meters = _distance(first.position, sample.position);
    final error = math.max(first.accuracyMeters, sample.accuracyMeters);
    if (meters < 2 * error) return 0;
    // Un saut du GPS n'est pas une voiture qui repart.
    return math.min(_brisk, meters * 1000 / since(first).inMilliseconds);
  }

  void _forget() {
    _rest = null;
    _isHidden = false;
    _restSeconds = 0;
    _walkSeconds = 0;
    _awaySeconds = 0;
    _guess = ParkingGuess.none;
  }

  void _standStill(LocationSample sample, double elapsed) {
    final rest = _rest;
    if (rest == null) {
      _rest = sample;
      _restSeconds = elapsed;
    } else if (_distance(rest.position, sample.position) < _sameSpot) {
      if (_walkSeconds > 0) {
        // Un créneau en plusieurs fois.
        _forget();
        _rest = sample;
        _restSeconds = elapsed;
        return;
      }
      _restSeconds += elapsed;
      if (sample.accuracyMeters < rest.accuracyMeters) {
        _rest = LocationSample(
          position: sample.position,
          timestamp: rest.timestamp,
          accuracyMeters: sample.accuracyMeters,
        );
      }
    } else {
      // Un piéton attend de traverser.
      _awaySeconds += elapsed;
    }
  }

  ParkingGuess _weigh(LocationSample sample, {required bool isOnRoute}) {
    final rest = _rest;
    if (rest == null || _walkSeconds < 0.5 * _awaySeconds) {
      return ParkingGuess.none;
    }
    final gone = _distance(rest.position, sample.position);
    if (_walkSeconds >= 180 && gone >= 2 * _sameSpot) {
      return ParkingGuess.certain;
    }
    return _walkSeconds >= (isOnRoute ? 60 : 30) && gone >= 25
        ? ParkingGuess.likely
        : _guess;
  }
}
