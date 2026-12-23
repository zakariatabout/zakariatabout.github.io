import 'package:latlong2/latlong.dart';

import '../models/street_segment.dart';
import '../navigation/maneuver.dart';
import 'courtyards.dart';
import 'route_progress_tracker.dart';
import 'routing_service.dart';

/// Trajet par toutes les [streets] d'un tour, dans l'ordre, puis vers
/// [destination].
///
/// Le calculateur d'itinéraires fait demi-tour dans la première cour venue dès
/// que c'est plus court que le pâté de maisons : aucun conducteur ne s'y
/// engagerait. Quand il le propose, on lui demande d'aller au bout de la rue,
/// et on garde le trajet qui fait le moins de demi-tours.
Future<DrivingRoute?> routeThroughTour(
  Future<DrivingRoute?> Function(List<LatLng> waypoints) fetch, {
  required LatLng origin,
  required List<StreetSegment> streets,
  required LatLng destination,
}) async {
  Future<DrivingRoute?> through(Map<int, LatLng> exits) => fetch([
    origin,
    for (final (index, street) in streets.indexed) ...[
      street.midpoint,
      ?exits[index],
    ],
    destination,
  ]);

  final shortest = await through(const {});
  if (shortest == null) return null;
  final exits = _exitsBeforeUTurns(shortest, streets);
  if (exits.isNotEmpty) {
    try {
      final longer = await through(exits).timeout(_patience);
      if (longer != null &&
          _uTurnsOf(longer).length < _uTurnsOf(shortest).length &&
          longer.durationSeconds - shortest.durationSeconds <
              _mostExtraSeconds) {
        return stopInTheStreet(longer);
      }
    } on Exception {
      // Le premier trajet reste bon, demi-tour compris.
    }
  }
  return stopInTheStreet(shortest);
}

/// Le conducteur attend : le second trajet ne vaut pas plus.
const _patience = Duration(seconds: 3);

/// Au-delà, faire demi-tour est plus raisonnable.
const _mostExtraSeconds = 180;

/// Rang des étapes où l'on fait demi-tour en route.
List<int> _uTurnsOf(DrivingRoute route) => [
  for (final (index, step) in route.steps.indexed)
    if (index > 0 && step.kind == ManeuverKind.uTurn) index,
];

/// Bout, dans le sens où l'on roule, de chaque rue après laquelle [route] fait
/// demi-tour ; par rang de rue.
Map<int, LatLng> _exitsBeforeUTurns(
  DrivingRoute route,
  List<StreetSegment> streets,
) {
  final turns = _uTurnsOf(route);
  if (turns.isEmpty) return const {};
  final tracker = RouteProgressTracker();
  final stretches = tracker.stretchesAlong(route, streets);
  const distance = Distance();
  final exits = <int, LatLng>{};
  for (final turn in turns) {
    final turnsAt = tracker.stepOffsets[turn];
    final last = stretches.lastIndexWhere(
      (stretch) => stretch != null && stretch.fromMeters <= turnsAt,
    );
    if (last < 0) continue;
    final street = streets[last];
    final entry = tracker.positionAt(stretches[last]!.fromMeters);
    if (entry == null) continue;
    final entersByStart =
        distance(entry, street.points.first) <=
        distance(entry, street.points.last);
    // Juste avant le carrefour, où plusieurs rues se touchent.
    exits[last] = street.pointAt(entersByStart ? 0.9 : 0.1);
  }
  return exits;
}
