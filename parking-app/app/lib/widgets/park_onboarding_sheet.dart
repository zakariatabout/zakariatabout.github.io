import 'package:flutter/material.dart';

import '../design_system/design_system.dart';

/// Écran de bienvenue, affiché une seule fois au premier lancement.
///
/// Quatre idées, pas une de plus : ce que fait l'app, comment elle guide, ce
/// qu'elle ne promet pas, et ce qu'elle fait de la position. Le ton est
/// celui du reste de l'app : des indications, jamais une garantie.
class ParkOnboardingSheet extends StatelessWidget {
  const ParkOnboardingSheet({super.key, required this.onStart, this.onAbout});

  /// « Commencer » : ferme la feuille.
  final VoidCallback onStart;

  /// Ouvre « À propos, sources et vos données ».
  final VoidCallback? onAbout;

  static const _points = <({IconData icon, String title, String body})>[
    (
      icon: Icons.search,
      title: 'Dites où vous allez',
      body:
          'Une adresse, dans n’importe quelle ville : ParkRadar montre les '
          'rues où se garer et leurs règles, les parkings et leurs prix, les '
          'bornes de recharge.',
    ),
    (
      icon: Icons.navigation,
      title: 'Laissez-vous guider',
      body:
          'Un guidage vocal vous mène de rue en rue, puis vers un parking si '
          'la rue ne donne rien.',
    ),
    (
      icon: Icons.info_outline,
      title: 'Des indications, pas des garanties',
      body:
          'Les villes ne publient pas toutes les mêmes données : ParkRadar '
          'dit ce qu’il sait, et ce qu’il ne sait pas. Aucune place n’est '
          'réservée, et le panneau sur place prévaut toujours.',
    ),
    (
      icon: Icons.lock_outline,
      title: 'Sans compte ni publicité',
      body:
          'Vos lieux et votre stationnement sont gardés sur cet appareil. '
          'Votre position sert à vous situer et à vous guider ; elle part '
          'arrondie vers les services qui répondent.',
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
                'Bienvenue dans ParkRadar',
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: ParkRadarSpacing.xxs),
              Text(
                'Se garer en ville, sans tourner au hasard.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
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
              FilledButton(onPressed: onStart, child: const Text('Commencer')),
              if (onAbout != null)
                TextButton(
                  onPressed: onAbout,
                  child: const Text('Sources et usage de vos données'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
