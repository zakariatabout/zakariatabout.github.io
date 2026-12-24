import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../design_system/design_system.dart';

/// Choix de l'heure d'arrivée : maintenant, ou l'une des prochaines heures
/// pleines, à l'heure du lieu.
class ParkArrivalSheet extends StatelessWidget {
  const ParkArrivalSheet({
    super.key,
    required this.localNow,
    required this.onSelected,
    this.selectedHour,
  });

  /// Heure murale de la destination.
  final DateTime localNow;

  /// Heure planifiée ; null pour « maintenant ».
  final int? selectedHour;

  /// Reçoit l'heure choisie, ou null pour « maintenant ».
  final ValueChanged<int?> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = [for (var h = localNow.hour + 1; h < 24; h++) h];
    final tomorrow = [for (var h = 0; h <= localNow.hour; h++) h];
    Widget hours(String title, List<int> hours) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: ParkRadarSpacing.md),
        Text(title, style: theme.textTheme.labelLarge),
        const SizedBox(height: ParkRadarSpacing.xs),
        Wrap(
          spacing: ParkRadarSpacing.xs,
          runSpacing: ParkRadarSpacing.xs,
          children: [
            for (final hour in hours)
              ChoiceChip(
                key: Key('arrival-$hour'),
                label: Text('$hour\u00A0h'),
                showCheckmark: false,
                selected: hour == selectedHour,
                onSelected: (_) => onSelected(hour),
              ),
          ],
        ),
      ],
    );
    return SafeArea(
      child: SingleChildScrollView(
        key: const Key('arrival-sheet'),
        padding: const EdgeInsets.fromLTRB(
          ParkRadarSpacing.md,
          0,
          ParkRadarSpacing.md,
          ParkRadarSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr('Quand arrivez-vous\u00A0?'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 2),
            Text(
              tr(
                'À l’heure du lieu\u00A0: il est {time} là-bas. Les règles de rue '
                'et les horaires sont lus pour cette heure.',
                {'time': grammar.clock(localNow)},
              ),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: ParkRadarSpacing.md),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ChoiceChip(
                key: const Key('arrival-now'),
                avatar: const Icon(Icons.bolt, size: 18),
                label: Text(tr('Maintenant')),
                showCheckmark: false,
                selected: selectedHour == null,
                onSelected: (_) => onSelected(null),
              ),
            ),
            if (today.isNotEmpty) hours(tr('Aujourd’hui'), today),
            hours(tr('Demain'), tomorrow),
          ],
        ),
      ),
    );
  }
}
