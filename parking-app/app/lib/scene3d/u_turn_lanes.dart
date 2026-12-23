import 'dart:math' as math;

import 'triangle_batch.dart';

/// Demi-tour dessiné comme une boucle.
class SpreadUTurn {
  const SpreadUTurn({required this.before, required this.center});

  /// Où il se fait sur le tracé d'origine.
  final double before;

  /// Milieu de la boucle sur le nouveau tracé.
  final double center;

  /// Longueur ajoutée par la boucle.
  static const loopMeters = math.pi * _laneMeters;

  /// Part de l'écart entre les deux voies à [meters] de la boucle : 1 contre
  /// elle, 0 une fois revenu au milieu de la rue.
  static double apartAt(double meters) => 1 - smoothStep(12, 40, meters.abs());

  static const _laneMeters = 3.4;
}

/// Écarte l'aller et le retour de chaque demi-tour, comme les deux voies d'une
/// rue.
///
/// Un itinéraire y revient sur lui-même au même point : dessinés ainsi, le
/// ruban, la flèche et la voiture se retourneraient sur place. On tient sa
/// droite, ou sa gauche là où l'on roule à gauche.
({List<(double, double)> points, List<SpreadUTurn> turns}) spreadUTurns(
  List<(double, double)> points, {
  required bool drivesOnLeft,
}) {
  final folds = [
    for (var index = 1; index < points.length - 1; index++)
      if (_foldsAt(points, index)) index,
  ];
  if (folds.isEmpty) return (points: points, turns: const []);

  final along = List<double>.filled(points.length, 0);
  for (var index = 1; index < points.length; index++) {
    along[index] = along[index - 1] + _gap(points[index - 1], points[index]);
  }
  const lane = SpreadUTurn._laneMeters;
  final side = drivesOnLeft ? -1 : 1;
  final spread = <(double, double)>[];
  final turns = <SpreadUTurn>[];
  var length = 0.0;
  void add(double x, double y) {
    if (spread.isNotEmpty) {
      final step = _gap(spread.last, (x, y));
      if (step < 0.01) return;
      length += step;
    }
    spread.add((x, y));
  }

  /// Point à [at] mètres du départ, décalé vers le bord où l'on roule.
  void addShifted((double, double) point, double at, (double, double) heading) {
    var apart = 0.0;
    for (final fold in folds) {
      apart = math.max(apart, SpreadUTurn.apartAt(at - along[fold]));
    }
    final shift = side * lane * apart;
    add(point.$1 + heading.$2 * shift, point.$2 - heading.$1 * shift);
  }

  for (var index = 0; index < points.length; index++) {
    final point = points[index];
    final into = index == 0 ? null : _heading(points[index - 1], point);
    final out = index == points.length - 1
        ? null
        : _heading(point, points[index + 1]);
    if (folds.contains(index)) {
      addShifted(point, along[index], into!);
      final from = length;
      for (var piece = 1; piece < 8; piece++) {
        final angle = math.pi * piece / 8;
        final forward = lane * math.sin(angle);
        final across = side * lane * math.cos(angle);
        add(
          point.$1 + into.$1 * forward + into.$2 * across,
          point.$2 + into.$2 * forward - into.$1 * across,
        );
      }
      addShifted(point, along[index], out!);
      turns.add(SpreadUTurn(before: along[index], center: (from + length) / 2));
    } else {
      // Dans un coude, on suit la bissectrice.
      addShifted(point, along[index], _between(into ?? out!, out ?? into!));
    }
    if (out == null) break;
    // Assez de points pour s'écarter en douceur.
    final segment = along[index + 1] - along[index];
    for (var ahead = 4.0; ahead < segment - 2; ahead += 4) {
      final at = along[index] + ahead;
      if (!folds.any((fold) => (at - along[fold]).abs() < 44)) continue;
      addShifted(
        (point.$1 + out.$1 * ahead, point.$2 + out.$2 * ahead),
        at,
        out,
      );
    }
  }
  return (points: spread, turns: turns);
}

/// Vrai si le tracé repart d'où il vient au point [index].
bool _foldsAt(List<(double, double)> points, int index) {
  final (intoX, intoY) = _heading(points[index - 1], points[index]);
  final (outX, outY) = _heading(points[index], points[index + 1]);
  return intoX * outX + intoY * outY < -0.94;
}

double _gap((double, double) a, (double, double) b) {
  final dx = b.$1 - a.$1;
  final dy = b.$2 - a.$2;
  return math.sqrt(dx * dx + dy * dy);
}

(double, double) _heading((double, double) from, (double, double) to) {
  final length = _gap(from, to);
  return length == 0
      ? (0, 1)
      : ((to.$1 - from.$1) / length, (to.$2 - from.$2) / length);
}

(double, double) _between((double, double) a, (double, double) b) =>
    _heading((0, 0), (a.$1 + b.$1, a.$2 + b.$2));
