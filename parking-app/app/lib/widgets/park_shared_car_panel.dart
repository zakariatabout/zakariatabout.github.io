import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../l10n/l10n.dart';
import 'park_responsive_map_panel.dart';
import 'park_sheet_parts.dart';

/// La voiture d'un proche, reçue dans un lien : la rejoindre est tout ce qu'on
/// a à faire.
class ParkSharedCarPanel extends StatelessWidget {
  const ParkSharedCarPanel({
    super.key,
    required this.onWalk,
    required this.onParkNearby,
    required this.onKeep,
    this.street,
    this.distanceLabel,
  });

  /// « Rue de Rivoli, Paris », une fois connue.
  final String? street;

  /// « à 350 m au nord-est », ou null si la position courante est inconnue.
  final String? distanceLabel;
  final VoidCallback onWalk;

  /// Venir en voiture : où se garer autour.
  final VoidCallback onParkNearby;

  /// La suivre comme la sienne, avec ses rappels.
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final where = [?street, ?distanceLabel].join(' · ');
    return ParkSheetContent(
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.local_parking,
                color: context.parkRadarColors.success.foreground,
              ),
              const SizedBox(width: ParkRadarSpacing.xs),
              Expanded(
                child: Text(
                  tr('Voiture garée ici'),
                  style: theme.textTheme.titleLarge,
                ),
              ),
            ],
          ),
          if (where.isNotEmpty) ...[
            const SizedBox(height: ParkRadarSpacing.xxs),
            Text(where, style: theme.textTheme.bodyMedium),
          ],
          const SizedBox(height: ParkRadarSpacing.sm),
          ParkActionGrid([
            ParkAction(
              icon: Icons.directions_car_filled_outlined,
              label: tr('Me garer à côté'),
              onTap: onParkNearby,
            ),
            ParkAction(
              icon: Icons.push_pin_outlined,
              label: tr('C’est ma voiture'),
              semanticsLabel: tr(
                'C’est ma voiture\u00A0: la garder en mémoire',
              ),
              onTap: onKeep,
            ),
          ]),
        ],
      ),
      footer: ParkMainAction(
        ParkAction(
          icon: Icons.directions_walk,
          label: tr('Y aller à pied'),
          onTap: onWalk,
        ),
      ),
    );
  }
}
