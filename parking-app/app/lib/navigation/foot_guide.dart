import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../scene3d/local_frame.dart';
import '../services/compass.dart' show shortestTurn;
import '../services/walking_route_service.dart';

/// Ce qu'il faut montrer à un piéton, là où il est.
@immutable
class FootDirection {
  const FootDirection({
    required this.meters,
    required this.bearing,
    this.isThere = false,
    this.isAstray = false,
    this.turn,
    this.metersToTurn = 0,
    this.along = 0,
  });

  /// Ce qui reste à marcher ; à vol d'oiseau tant qu'on ne connaît pas les
  /// rues.
  final double meters;

  /// Direction à prendre, en degrés depuis le nord.
  final double bearing;

  /// Vrai si le lieu est à portée de vue, à la précision du GPS.
  final bool isThere;

  /// Vrai si l'on s'est éloigné du chemin : il en faut un autre.
  final bool isAstray;

  /// Prochain changement de direction, et à combien de mètres.
  final WalkingTurn? turn;
  final double metersToTurn;

  /// Ce qui est déjà fait du chemin, en mètres.
  final double along;
}

/// Conduit un piéton jusqu'à [target] : la flèche suit les rues, puis montre
/// le lieu lui-même quand on en approche.
class FootGuide {
  FootGuide(this.target) : _frame = LocalFrame(target);

  final LatLng target;
  final LocalFrame _frame;

  /// Chemin en mètres autour de [target], et distance de chaque point au
  /// départ.
  List<math.Point<double>> _path = const [];
  List<double> _along = const [];
  List<WalkingTurn> _turns = const [];
  bool _isThere = false;

  /// Le chemin finit au milieu de la rue : le lieu est un peu à côté.
  set route(WalkingRoute? route) {
    _path = [
      if (route != null) ...[
        for (final point in route.points) _place(point),
        const math.Point(0, 0),
      ],
    ];
    var along = 0.0;
    _along = [
      for (final (index, point) in _path.indexed)
        index == 0 ? 0.0 : along += point.distanceTo(_path[index - 1]),
    ];
    _turns = route == null ? const [] : _turnsOf(route.turns);
  }

  /// Un écart plus petit ne se remarque pas en marchant : un trottoir qui
  /// contourne un passage n'est pas un virage.
  static const _wiggle = 8.0;
  static const _leastTurn = 40.0;

  /// Virages que l'on voit sur le terrain. Le service en compte bien plus :
  /// [told] ne sert qu'à nommer les rues, et à dire escaliers et ascenseurs.
  List<WalkingTurn> _turnsOf(List<WalkingTurn> told) {
    final corners = _corners();
    return [
      for (final turn in told)
        if (turn.move == WalkingMove.stairs || turn.move == WalkingMove.lift)
          turn,
      for (var i = 1; i < corners.length - 1; i++)
        ?_turnAt(corners[i - 1], corners[i], corners[i + 1], told),
    ]..sort((a, b) => a.along.compareTo(b.along));
  }

  WalkingTurn? _turnAt(int before, int at, int after, List<WalkingTurn> told) {
    final along = _along[at];
    final change = shortestTurn(
      _bearing(_path[before], _path[at]),
      _bearing(_path[at], _path[after]),
    );
    // Les derniers pas mènent au lieu lui-même, que la flèche montre.
    if (change.abs() < _leastTurn || _along.last - along < 15) return null;
    return WalkingTurn(
      along: along,
      move: change.abs() > 150
          ? WalkingMove.back
          : change < 0
          ? WalkingMove.left
          : WalkingMove.right,
      street: told
          .where((turn) => (turn.along - along).abs() < 25)
          .map((turn) => turn.street)
          .nonNulls
          .firstOrNull,
    );
  }

  /// Points du chemin qui restent une fois ses petits écarts oubliés (méthode
  /// de Douglas et Peucker).
  List<int> _corners() {
    final kept = [0];
    void keep(int first, int last) {
      var (farthest, gap) = (first, _wiggle);
      for (var index = first + 1; index < last; index++) {
        final away = _nearestOn(_path[first], _path[last], _path[index]).gap;
        if (away > gap) (farthest, gap) = (index, away);
      }
      if (farthest == first) {
        kept.add(last);
      } else {
        keep(first, farthest);
        keep(farthest, last);
      }
    }

    keep(0, _path.length - 1);
    return kept;
  }

  /// Ce qui reste du chemin à [along] mètres du départ, le lieu au bout.
  List<LatLng> ahead(double along) {
    if (_path.length < 2) return const [];
    LatLng geo(math.Point<double> point) => _frame.toLatLng(point.x, point.y);
    return [
      geo(_pointAt(along)),
      for (final (index, point) in _path.indexed)
        if (_along[index] > along) geo(point),
    ];
  }

  /// Plus près, le GPS ne sait plus où est la voiture ; plus loin, on ne la
  /// voit pas encore.
  static const _nearest = 12.0;
  static const _farthest = 22.0;

  /// Une fois arrivé, un tremblement du GPS ne fait pas repartir.
  static const _hysteresis = 15.0;

  /// Assez près pour montrer le lieu plutôt que la rue.
  static const _inSight = 35.0;

  /// [accuracy] : erreur du GPS, en mètres.
  FootDirection read(LatLng position, {double accuracy = 10}) {
    final here = _place(position);
    const goal = math.Point<double>(0, 0);
    final crow = here.distanceTo(goal);
    final reach = accuracy.clamp(_nearest, _farthest);
    _isThere = crow <= (_isThere ? reach + _hysteresis : reach);
    if (_path.length < 2) {
      return FootDirection(
        meters: crow,
        bearing: _bearing(here, goal),
        isThere: _isThere,
      );
    }
    final (:along, :gap) = _project(here);
    final left = _along.last - along;
    // Ne montre jamais un point derrière soi, ni sous ses pieds.
    final aim = crow < _inSight && left < 2 * _inSight
        ? goal
        : _pointAt(along + (1.5 * accuracy).clamp(18, 40));
    final turn = _turns.where((turn) => turn.along > along + 4).firstOrNull;
    return FootDirection(
      meters: math.max(crow, left),
      bearing: _bearing(here, aim),
      isThere: _isThere,
      isAstray: gap > math.max(35, 2 * accuracy),
      turn: turn,
      metersToTurn: turn == null ? 0 : turn.along - along,
      along: along,
    );
  }

  math.Point<double> _place(LatLng point) =>
      math.Point(_frame.x(point.longitude), _frame.y(point.latitude));

  static double _bearing(math.Point<double> from, math.Point<double> to) =>
      math.atan2(to.x - from.x, to.y - from.y) * 180 / math.pi % 360;

  /// Point du chemin le plus proche de [here].
  ({double along, double gap}) _project(math.Point<double> here) {
    var best = (along: 0.0, gap: double.infinity);
    for (var index = 1; index < _path.length; index++) {
      final (:part, :gap) = _nearestOn(_path[index - 1], _path[index], here);
      if (gap < best.gap) {
        final length = _along[index] - _along[index - 1];
        best = (along: _along[index - 1] + length * part, gap: gap);
      }
    }
    return best;
  }

  /// Point du trait [from]–[to] le plus proche de [here] : à quelle part du
  /// trait, et à quelle distance.
  static ({double part, double gap}) _nearestOn(
    math.Point<double> from,
    math.Point<double> to,
    math.Point<double> here,
  ) {
    final (line, away) = (to - from, here - from);
    final square = line.x * line.x + line.y * line.y;
    final part = square == 0
        ? 0.0
        : ((away.x * line.x + away.y * line.y) / square).clamp(0.0, 1.0);
    return (part: part, gap: here.distanceTo(from + line * part));
  }

  math.Point<double> _pointAt(double along) {
    for (var index = 1; index < _path.length; index++) {
      if (_along[index] < along) continue;
      final length = _along[index] - _along[index - 1];
      if (length == 0) return _path[index];
      return _path[index - 1] +
          (_path[index] - _path[index - 1]) *
              ((along - _along[index - 1]) / length);
    }
    return _path.last;
  }
}
