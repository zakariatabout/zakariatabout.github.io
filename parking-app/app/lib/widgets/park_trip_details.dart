import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../l10n/l10n.dart';
import '../navigation/maneuver_icon.dart';
import '../services/routing_service.dart';
import 'park_sheet_parts.dart';

/// Une étape du trajet, après celle qu'annonce le bandeau.
@immutable
class TripStep {
  const TripStep({
    required this.step,
    required this.title,
    required this.distanceLabel,
    this.isSearched = false,
  });

  final RouteStep step;
  final String title;

  /// « 450 m » depuis l'étape d'avant.
  final String distanceLabel;

  /// Vrai si l'on y cherche une place.
  final bool isSearched;
}

/// Ce que montre la fiche de conduite tirée vers le haut : prévenir ceux qui
/// attendent, et la suite du trajet.
class ParkTripDetails extends StatelessWidget {
  const ParkTripDetails({
    super.key,
    required this.actions,
    required this.steps,
    required this.isOpen,
  });

  final List<ParkAction> actions;
  final List<TripStep> steps;

  /// Faux tant que la fiche est baissée.
  final bool isOpen;

  /// De quoi remplir la fiche qu'on commence à tirer.
  static const _firstSteps = 8;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ParkActionGrid(actions),
      if (steps.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: ParkRadarSpacing.md, bottom: 2),
          child: Text(
            tr('Ensuite'),
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: ParkRadarNav.barMuted,
            ),
          ),
        ),
      for (final step in isOpen ? steps : steps.take(_firstSteps))
        _StepRow(step),
    ],
  );
}

class _StepRow extends StatelessWidget {
  const _StepRow(this.item);

  final TripStep item;

  @override
  Widget build(BuildContext context) {
    final step = item.step;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            ManeuverIcon(
              kind: step.kind,
              size: 30,
              color: item.isSearched
                  ? ParkRadarNav.onZoneTab
                  : ParkRadarNav.onBar,
              roundaboutExit: step.roundaboutExit,
              exitAngleDegrees: step.roundaboutExitAngle,
              drivesOnLeft: step.drivesOnLeft,
            ),
            const SizedBox(width: ParkRadarSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      color: ParkRadarNav.onBar,
                    ),
                  ),
                  if (item.isSearched)
                    Text(
                      tr('On y cherche une place'),
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: ParkRadarNav.onZoneTab,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: ParkRadarSpacing.sm),
            Text(
              item.distanceLabel,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: ParkRadarNav.barMuted,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
