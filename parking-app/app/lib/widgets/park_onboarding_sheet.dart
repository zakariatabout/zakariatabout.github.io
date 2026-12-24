import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../l10n/l10n.dart';

/// Écran de bienvenue, affiché une seule fois au premier lancement.
///
/// Trois lignes, lues en cinq secondes : ce qu'on fait, ce que fait l'app, et
/// ce qu'elle ne promet pas. Le reste s'apprend en s'en servant.
class ParkOnboardingSheet extends StatelessWidget {
  const ParkOnboardingSheet({super.key, required this.onStart, this.onAbout});

  /// « Commencer » : ferme la feuille.
  final VoidCallback onStart;

  /// Ouvre « À propos, sources et vos données ».
  final VoidCallback? onAbout;

  static List<({IconData icon, String title, String body})> get _points => [
    (
      icon: Icons.search,
      title: tr('Dites où vous allez'),
      body: tr('Rues, règles, parkings et prix s’affichent.'),
    ),
    (
      icon: Icons.navigation,
      title: tr('Laissez-vous guider'),
      body: tr('La voix vous mène là où chercher.'),
    ),
    (
      icon: Icons.signpost_outlined,
      title: tr('Le panneau a le dernier mot'),
      body: tr('Aucune place n’est réservée ni garantie.'),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: SingleChildScrollView(
          key: const Key('onboarding-sheet'),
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
              Text(
                tr('Bienvenue dans ParkRadar'),
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: ParkRadarSpacing.md),
              for (final point in _points)
                Padding(
                  padding: const EdgeInsets.only(bottom: ParkRadarSpacing.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colors.info.background,
                            borderRadius: ParkRadarRadii.control,
                            border: Border.all(color: colors.info.border),
                          ),
                          child: Icon(
                            point.icon,
                            size: 22,
                            color: colors.info.foreground,
                          ),
                        ),
                      ),
                      const SizedBox(width: ParkRadarSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              point.title,
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              point.body,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              FilledButton(onPressed: onStart, child: Text(tr('Commencer'))),
              if (onAbout != null)
                TextButton(
                  onPressed: onAbout,
                  child: Text(tr('Sans compte ni publicité · Vos données')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
