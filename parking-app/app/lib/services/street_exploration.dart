import 'package:latlong2/latlong.dart';

import '../models/street_segment.dart';
import 'search_loop_planner.dart';

/// Rues voisines où aller lire les panneaux, quand personne n'a publié leurs
/// règles.
///
/// Rien n'y dit qu'on peut se garer. Sont écartées celles où chercher ne sert
/// à rien : interdites des deux côtés, ponts et tunnels, grands axes ; les
/// rues privées ne sont jamais chargées. [settled] donne celles dont la règle
/// est déjà connue.
List<LoopCandidate> streetsToExplore(
  Iterable<StreetSegment> streets, {
  required LatLng destination,
  Set<int> settled = const {},
}) {
  // Un sommet commun à deux rues est un carrefour.
  final uses = <LatLng, int>{};
  for (final street in streets) {
    for (final point in street.points) {
      uses.update(point, (count) => count + 1, ifAbsent: () => 1);
    }
  }
  bool isDeadEnd(LatLng end) =>
      uses[end] == 1 && _distance(end, destination) < _loadedMeters;

  final result = <LoopCandidate>[];
  for (final street in streets) {
    final interest = _interest[street.highwayType];
    if (interest == null ||
        street.parkingForbidden ||
        street.isBridgeOrTunnel ||
        settled.contains(street.id)) {
      continue;
    }
    final sides = 2 - (street.describedSides - (street.parkingSides ?? 0));
    for (final points in _portions(street.points, uses)) {
      final portion = StreetSegment(
        id: -1 - result.length,
        name: street.name,
        highwayType: street.highwayType,
        points: points,
        isOneWay: street.isOneWay,
      );
      final leadsNowhere = isDeadEnd(points.first) || isDeadEnd(points.last);
      final room = portion.lengthMeters * sides / _metersPerCar;
      result.add(
        LoopCandidate.unknown(
          segment: portion,
          room: (room * interest * (leadsNowhere ? 0.5 : 1)).floor(),
        ),
      );
    }
  }
  return result;
}

const _distance = Distance();

/// Ce que valent ces rues pour qui cherche : on roule lentement dans une rue
/// de quartier, on s'arrête mal sur une avenue.
const _interest = {
  'residential': 1.0,
  'unclassified': 1.0,
  'living_street': 0.8,
  'tertiary': 0.8,
  'secondary': 0.4,
};

/// Trottoir pris par une voiture garée en long, entrées d'immeuble comprises.
const _metersPerCar = 7.0;

/// Au-delà, la rue suivante n'est peut-être pas chargée : un bout de rue sans
/// voisine n'est pas forcément une impasse.
const _loadedMeters = 400.0;

/// En deçà, une portion se rattache à la suivante.
const _shortestMeters = 80.0;

/// [points] coupés aux carrefours, en portions que l'on parcourt d'un trait.
Iterable<List<LatLng>> _portions(
  List<LatLng> points,
  Map<LatLng, int> uses,
) sync* {
  var start = 0;
  var length = 0.0;
  var left = 0.0;
  for (var index = 1; index < points.length; index++) {
    left += _distance(points[index - 1], points[index]);
  }
  for (var index = 1; index < points.length; index++) {
    final step = _distance(points[index - 1], points[index]);
    length += step;
    left -= step;
    final isLast = index == points.length - 1;
    final isCrossing = uses[points[index]]! > 1;
    if (isLast ||
        (isCrossing && length >= _shortestMeters && left >= _shortestMeters)) {
      yield points.sublist(start, index + 1);
      start = index;
      length = 0;
    }
  }
}
