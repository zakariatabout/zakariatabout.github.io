import 'package:latlong2/latlong.dart';

import '../models/route_via.dart';
import '../navigation/maneuver.dart';
import '../navigation/route_options.dart';
import 'route_options_service.dart';
import 'routing_service.dart';

/// Autres itinéraires que [current] pour aller à [towards], chacun dès qu'il
/// est prêt.
///
/// Un moteur propose des chemins ; celui qui guide les parcourt, avec ses
/// virages, ses voies et ses durées. Ce qu'on montre est donc exactement ce
/// qu'on suivra, et les deux durées se comparent.
///
/// [current] : ce qui reste de l'itinéraire suivi, depuis l'abscisse
/// [startsAt].
///
/// Finit par une erreur si un service n'a pas répondu : il en existe alors
/// peut-être d'autres.
Stream<RouteOption> findRouteOptions({
  required DrivingRoute current,
  required double startsAt,
  required LatLng towards,
  required Future<List<RoadPath>> Function({bool avoidsTolls}) fetchPaths,
  required Future<DrivingRoute?> Function(List<RouteVia> through) fetchRoute,
  Duration pace = const Duration(milliseconds: 1100),
}) async* {
  final followed = PathLine(current.points);
  final seconds = current.durationSeconds;
  final found = <PathLine>[];
  var isFirst = true;
  var hasMissed = false;

  Future<RouteOption?> along(RoadPath path, {required bool? hasToll}) async {
    final line = PathLine(path.points);
    final vias = line.viasThrough(line.awayFrom(followed));
    if (vias.isEmpty) return null;
    // Le serveur public accepte une demande par seconde.
    if (!isFirst) await Future<void>.delayed(pace);
    isFirst = false;
    final route = await fetchRoute(vias);
    if (route == null || route.points.length < 2) {
      hasMissed = true;
      return null;
    }
    final extra = route.durationSeconds - seconds;
    if (extra > _mostExtraSeconds(seconds, avoidsToll: hasToll == false) ||
        _uTurnsOf(route) > _uTurnsOf(current)) {
      return null;
    }
    final own = PathLine(route.points);
    // Un repère tombé dans la mauvaise rue fait faire un détour.
    if ((own.reaches(towards) ?? own.length) > line.length * 1.1 + 500) {
      return null;
    }
    final away = own.awayFrom(followed);
    if (!_isAnother(away, own) ||
        found.any((other) => !_isAnother(own.awayFrom(other), own))) {
      return null;
    }
    found.add(own);
    final main = away.reduce((a, b) => b.meters > a.meters ? b : a);
    return RouteOption(
      route: route,
      extraSeconds: extra,
      startsAt: startsAt,
      leavesAt: startsAt + own.forkFrom(followed, away.first.from),
      landmark: own.at((main.from + main.to) / 2),
      hasToll: hasToll,
    );
  }

  final paths = await fetchPaths(avoidsTolls: false);
  final hasTolls = paths.any((path) => path.hasToll);
  for (final path in paths) {
    if (await along(path, hasToll: hasTolls ? path.hasToll : null)
        case final option?) {
      yield option;
    }
  }
  if (hasTolls && paths.every((path) => path.hasToll)) {
    for (final path in await fetchPaths(avoidsTolls: true)) {
      if (path.hasToll) continue;
      if (await along(path, hasToll: false) case final option?) yield option;
    }
  }
  if (hasMissed) throw StateError('Un itinéraire n’a pas répondu.');
}

/// Vrai si ce qui les sépare compte dans le trajet : sur l'autoroute, une
/// bretelle ne fait pas un autre itinéraire.
bool _isAnother(List<PathAway> away, PathLine line) {
  final meters = away.fold(0.0, (sum, part) => sum + part.meters);
  return meters > 0 && meters >= line.length * 0.04;
}

/// Au-delà, personne ne le prendrait ; pour éviter un péage, on accepte plus.
double _mostExtraSeconds(double seconds, {required bool avoidsToll}) =>
    avoidsToll
    ? (seconds > 1200 ? seconds : 1200)
    : (seconds * 0.35 > 360 ? seconds * 0.35 : 360);

int _uTurnsOf(DrivingRoute route) =>
    route.steps.skip(1).where((step) => step.kind == ManeuverKind.uTurn).length;
