import 'package:flutter/foundation.dart';

import '../l10n/l10n.dart';
import 'maneuver.dart';

/// Flèche peinte sur une voie, de la gauche vers la droite.
enum LaneArrow {
  uTurn('uturn', -180),
  sharpLeft('sharp left', -135),
  left('left', -90),
  slightLeft('slight left', -45),
  straight('straight', 0),
  slightRight('slight right', 45),
  right('right', 90),
  sharpRight('sharp right', 135);

  const LaneArrow(this.osrmName, this.degrees);

  final String osrmName;

  /// Angle avec « tout droit » (négatif = gauche).
  final double degrees;
}

/// Voie d'un carrefour, telle qu'elle est marquée au sol.
@immutable
class TurnLane {
  const TurnLane(this.arrows, {required this.isValid});

  /// Vide quand rien n'est peint.
  final List<LaneArrow> arrows;

  /// Vrai si l'itinéraire peut la prendre.
  final bool isValid;

  /// Flèche à suivre dans cette voie pour faire [kind].
  LaneArrow? arrowFor(ManeuverKind kind) {
    if (!isValid || arrows.isEmpty) return null;
    final wanted = _degreesOf(kind);
    return arrows.reduce(
      (best, arrow) =>
          (arrow.degrees - wanted).abs() < (best.degrees - wanted).abs()
          ? arrow
          : best,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TurnLane &&
      other.isValid == isValid &&
      listEquals(other.arrows, arrows);

  @override
  int get hashCode => Object.hash(isValid, Object.hashAll(arrows));
}

/// Au-delà, les flèches seraient trop petites pour être lues au volant.
const _mostLanes = 8;

/// Voies du carrefour où l'on fait [kind], de gauche à droite, d'après une
/// étape OSRM.
///
/// Vide quand elles n'apprennent rien (une seule, toutes bonnes ou aucune) et
/// quand elles contredisent la manœuvre : mieux vaut se taire que d'envoyer
/// dans la mauvaise file.
List<TurnLane> turnLanesOf(Map<String, dynamic> rawStep, ManeuverKind kind) {
  final intersections = rawStep['intersections'];
  final crossing = intersections is List ? intersections.firstOrNull : null;
  final raw = crossing is Map ? crossing['lanes'] : null;
  if (raw is! List || raw.length < 2 || raw.length > _mostLanes) {
    return const [];
  }
  final lanes = <TurnLane>[];
  for (final lane in raw) {
    if (lane is! Map || lane['valid'] is! bool) return const [];
    final painted = lane['indications'];
    lanes.add(
      TurnLane([
        for (final arrow in LaneArrow.values)
          if (painted is List && painted.contains(arrow.osrmName)) arrow,
      ], isValid: lane['valid'] as bool),
    );
  }
  final valid = lanes.where((lane) => lane.isValid);
  if (valid.isEmpty || valid.length == lanes.length) return const [];
  return valid.any((lane) => _allows(lane, kind)) ? lanes : const [];
}

/// Ce que la voix dit des voies : « Tenez les voies de droite. » `null` quand
/// le virage suffit à trouver la sienne, et quand une phrase ne peut pas la
/// désigner sans se tromper : l'écran la montre.
String? laneAdvice(List<TurnLane> lanes, ManeuverKind kind) {
  final first = lanes.indexWhere((lane) => lane.isValid);
  if (first == -1) return null;
  final last = lanes.lastIndexWhere((lane) => lane.isValid);
  final count = last - first + 1;
  final isBroken = lanes.sublist(first, last + 1).any((lane) => !lane.isValid);
  if (isBroken || count == lanes.length) return null;
  final after = lanes.length - 1 - last;
  if (first != 0 && after != 0 && first != after) return null;
  final wanted = _degreesOf(kind);
  final isObvious =
      count == 1 && (first == 0 && wanted <= -45 || after == 0 && wanted >= 45);
  if (isObvious) return null;
  final isOne = count == 1;
  return first == 0
      ? tr(isOne ? 'Tenez la voie de gauche.' : 'Tenez les voies de gauche.')
      : after == 0
      ? tr(isOne ? 'Tenez la voie de droite.' : 'Tenez les voies de droite.')
      : tr(isOne ? 'Tenez la voie du milieu.' : 'Tenez les voies du milieu.');
}

/// Les bonnes voies, pour qui ne voit pas les flèches : « voies 2 et 3 sur 4,
/// depuis la gauche ».
String laneSummary(List<TurnLane> lanes) {
  final good = [
    for (final (index, lane) in lanes.indexed)
      if (lane.isValid) '${index + 1}',
  ];
  return tr(
    good.length == 1
        ? 'voie {ranks} sur {total}, depuis la gauche'
        : 'voies {ranks} sur {total}, depuis la gauche',
    {'ranks': grammar.join(good), 'total': lanes.length},
  );
}

bool _allows(TurnLane lane, ManeuverKind kind) {
  // Une voie sans flèche va partout ; l'anneau d'un rond-point n'a pas de
  // gauche ni de droite.
  if (lane.arrows.isEmpty || kind == ManeuverKind.roundabout) return true;
  final wanted = _degreesOf(kind);
  // Une fourche et une bretelle se prennent souvent depuis des voies marquées
  // « tout droit ».
  final tolerance = switch (kind) {
    ManeuverKind.left || ManeuverKind.right => 45,
    ManeuverKind.uTurn => 90,
    _ => 50,
  };
  return lane.arrows.any(
    (arrow) => (arrow.degrees - wanted).abs() <= tolerance,
  );
}

double _degreesOf(ManeuverKind kind) => switch (kind) {
  ManeuverKind.uTurn => -180,
  ManeuverKind.sharpLeft => -135,
  ManeuverKind.left => -90,
  ManeuverKind.slightLeft || ManeuverKind.rampLeft => -45,
  ManeuverKind.forkLeft || ManeuverKind.mergeLeft => -30,
  ManeuverKind.sharpRight => 135,
  ManeuverKind.right => 90,
  ManeuverKind.slightRight || ManeuverKind.rampRight => 45,
  ManeuverKind.forkRight || ManeuverKind.mergeRight => 30,
  _ => 0,
};
