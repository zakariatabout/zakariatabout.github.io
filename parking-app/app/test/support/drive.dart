import 'dart:math' as math;

import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/location_service.dart';

const _distance = Distance(roundResult: false);

/// Chemin suivi au sol, mètre par mètre.
class Track {
  Track(this.points) {
    for (var index = 1; index < points.length; index++) {
      _along.add(_along.last + _distance(points[index - 1], points[index]));
    }
  }

  /// Rues mises bout à bout depuis [start] : longueur, puis virage à prendre au
  /// bout, en degrés (à droite s'il est positif).
  factory Track.of(LatLng start, List<(double, double)> streets) {
    var heading = 20.0;
    final points = [start];
    for (final (meters, turn) in streets) {
      points.add(_distance.offset(points.last, meters, heading));
      heading += turn;
    }
    return Track(points);
  }

  final List<LatLng> points;
  final List<double> _along = [0];

  double get length => _along.last;

  /// Abscisse du point [index].
  double alongOf(int index) => _along[index];

  LatLng at(double meters) {
    final along = meters.clamp(0.0, length);
    var index = 0;
    while (index < points.length - 2 && _along[index + 1] < along) {
      index++;
    }
    final span = _along[index + 1] - _along[index];
    final part = span == 0 ? 0.0 : (along - _along[index]) / span;
    final a = points[index];
    final b = points[index + 1];
    return LatLng(
      a.latitude + (b.latitude - a.latitude) * part,
      a.longitude + (b.longitude - a.longitude) * part,
    );
  }

  /// Direction, arrondie dans les virages comme celle d'une vraie voiture.
  double headingAt(double meters) =>
      (_distance.bearing(
            at(math.max(0, meters - 4)),
            at(math.min(length, meters + 4)),
          ) +
          360) %
      360;

  /// Ce qui reste à faire à partir de [meters].
  List<LatLng> from(double meters) => [
    at(meters),
    for (final (index, point) in points.indexed)
      if (_along[index] > meters + 1) point,
  ];

  /// Jusqu'au point [index], puis tout droit : le virage est manqué.
  Track missing(int index) => Track([
    ...points.take(index + 1),
    _distance.offset(points[index], 700, headingAt(_along[index] - 14)),
  ]);
}

/// Voiture qui parcourt [track], une image par vingtième de seconde.
class SimulatedCar {
  /// Elle ralentit pour tourner, jusqu'à l'abscisse [straightFrom].
  SimulatedCar(this.track, {required double speed, double? straightFrom}) {
    final allowed = [
      for (var meters = 0.0; meters <= track.length + 2; meters += 2)
        straightFrom != null && meters > straightFrom
            ? speed
            : switch (_turnAt(meters)) {
                > 60 => math.min(speed, 4.5),
                > 25 => math.min(speed, 7.5),
                _ => speed,
              },
    ];
    for (var index = allowed.length - 2; index >= 0; index--) {
      allowed[index] = math.min(
        allowed[index],
        math.sqrt(allowed[index + 1] * allowed[index + 1] + 2 * 2.2 * 2),
      );
    }
    var along = 0.0;
    var pace = 0.0;
    while (along < track.length - 1) {
      _along.add(along);
      _speed.add(pace);
      final wanted = allowed[along ~/ 2];
      pace = pace < wanted
          ? math.min(wanted, pace + 1.8 * _tick)
          : math.max(wanted, pace - 3 * _tick);
      along += pace * _tick;
    }
  }

  static const _tick = 0.05;

  final Track track;
  final _along = <double>[];
  final _speed = <double>[];

  double get seconds => _along.length * _tick;

  int _frame(double second) =>
      (second / _tick).round().clamp(0, _along.length - 1);

  double alongAt(double second) => _along[_frame(second)];
  double speedAt(double second) => _speed[_frame(second)];

  /// Instant où elle passe l'abscisse [meters].
  double passes(double meters) =>
      _along.indexWhere((along) => along >= meters) * _tick;

  double _turnAt(double meters) {
    final before = track.headingAt(math.max(0, meters - 9));
    final after = track.headingAt(math.min(track.length, meters + 9));
    return ((after - before + 540) % 360 - 180).abs();
  }
}

/// Mesure du GPS, et l'instant où le téléphone la livre.
typedef Delivery = ({double at, LocationSample sample});

/// Ce que dit le GPS d'une voiture en ville : une mesure par seconde, livrée
/// six à huit dixièmes plus tard, et une erreur d'environ [noise] mètres par
/// axe qui dérive lentement, comme entre deux rangées d'immeubles.
List<Delivery> gpsOf(
  SimulatedCar car, {
  required DateTime start,
  required double noise,
  required int seed,
}) {
  final random = math.Random(seed);
  double gauss() =>
      math.sqrt(-2 * math.log(1 - random.nextDouble())) *
      math.cos(2 * math.pi * random.nextDouble());
  final memory = math.exp(-1 / 15);
  final fresh = noise * math.sqrt(1 - memory * memory);
  var east = noise * gauss();
  var north = noise * gauss();
  final deliveries = <Delivery>[];
  for (var second = 0.0; second < car.seconds; second++) {
    east = east * memory + fresh * gauss();
    north = north * memory + fresh * gauss();
    final along = car.alongAt(second);
    final speed = car.speedAt(second);
    final heading = car.track.headingAt(along);
    // Dans sa file, un peu à droite de l'axe.
    final lane = _distance.offset(car.track.at(along), 2, heading + 90);
    final wobble = speed > 1 ? math.min(40, 14 / speed) : 40;
    deliveries.add((
      at: second + 0.6 + 0.2 * random.nextDouble(),
      sample: LocationSample(
        position: LatLng(
          lane.latitude + north / 111320,
          lane.longitude +
              east / 111320 / math.cos(lane.latitude * math.pi / 180),
        ),
        timestamp: start.add(Duration(milliseconds: (second * 1000).round())),
        accuracyMeters: math.max(4, noise * 1.2),
        speedMetersPerSecond: speed < 0.3
            ? 0
            : math.max(0.1, speed + 0.25 * gauss()),
        headingDegrees: (heading + wobble * gauss() + 720) % 360 + 0.001,
      ),
    ));
  }
  return deliveries;
}
