import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../l10n/l10n.dart';
import '../models/city_insights.dart';
import '../services/garage_summary.dart';
import 'park_place_rows.dart';

/// Fiche d'une station de recharge touchée sur la carte.
class ParkStationSheet extends StatelessWidget {
  const ParkStationSheet({
    super.key,
    required this.station,
    required this.distanceMeters,
    required this.now,
    required this.sourceLabel,
    this.photo,
    required this.onGo,
  });

  final ChargingStation station;

  /// À vol d'oiseau, depuis la destination.
  final double distanceMeters;
  final DateTime now;

  /// « Ville de Paris (Belib’) », « OpenStreetMap ».
  final String sourceLabel;

  /// La station, vue de la rue.
  final Widget? photo;
  final VoidCallback onGo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Un point peut garder le même état des jours durant : son âge n'est dit
    // que s'il est récent.
    final updated = switch (station.lastUpdated) {
      final at? when now.difference(at).inMinutes < 60 => at,
      _ => null,
    };
    return SafeArea(
      child: SingleChildScrollView(
        key: const Key('station-sheet'),
        padding: const EdgeInsets.fromLTRB(
          ParkRadarSpacing.md,
          0,
          ParkRadarSpacing.md,
          ParkRadarSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ParkChargingRow(station: station, distanceMeters: distanceMeters),
            ?photo,
            const SizedBox(height: ParkRadarSpacing.xs),
            Text(
              [
                station.hasLiveStatus
                    ? updated == null
                          ? tr(
                              'État publié en direct\u00A0: une borne libre peut être '
                              'prise avant votre arrivée.',
                            )
                          : tr(
                              'Relevé {age}\u00A0: une borne '
                              'libre peut être prise avant votre arrivée.',
                              {'age': liveAgeLabel(updated, now)},
                            )
                    : tr('La source ne dit pas si les bornes sont libres.'),
                tr('Source\u00A0: {source}.', {'source': sourceLabel}),
              ].join(' '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: ParkRadarSpacing.md),
            FilledButton.icon(
              onPressed: onGo,
              icon: const Icon(Icons.navigation),
              label: Text(tr('Y aller')),
            ),
          ],
        ),
      ),
    );
  }
}
