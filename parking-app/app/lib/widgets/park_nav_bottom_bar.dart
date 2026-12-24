import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../l10n/l10n.dart';
import 'park_motion.dart';

/// Barre basse du guidage : heure d'arrivée en grand, durée et distance
/// restantes, puis l'action principale sur toute la largeur. Au bout du
/// trajet, elle dit qu'on y est.
///
/// Les deux boutons ronds (arrêter, son) encadrent l'heure d'arrivée, à
/// portée de pouce, exactement là où on les cherche sur un GPS de voiture.
class ParkNavBottomBar extends StatelessWidget {
  const ParkNavBottomBar({
    super.key,
    required this.etaLabel,
    required this.remainingLabel,
    required this.onStop,
    required this.onToggleMute,
    required this.muted,
    required this.primaryLabel,
    required this.primaryIcon,
    required this.onPrimary,
    this.arrivalLabel,
    this.primaryBusy = false,
    this.caption,
    this.secondaryLabel,
    this.onSecondary,
    this.tertiaryLabel,
    this.onTertiary,
    this.onDetails,
    this.isOpen = false,
  });

  /// « 18 h 42 », ou null tant qu'aucune position n'a été reçue.
  final String? etaLabel;

  /// « 6 min · 2,4 km » ; au bout du trajet, où l'on est.
  final String? remainingLabel;

  /// « Arrivé » : prend la place de l'heure d'arrivée une fois au bout.
  final String? arrivalLabel;
  final VoidCallback onStop;
  final VoidCallback onToggleMute;
  final bool muted;
  final String primaryLabel;
  final IconData primaryIcon;
  final VoidCallback? onPrimary;
  final bool primaryBusy;

  /// Ligne d'aide au-dessus de l'action (« Gratuit · 3 min à pied »), ou
  /// null ; un tout petit écran s'en passe.
  final String? caption;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  /// Seconde issue proposée en fin de boucle (parking couvert le plus
  /// proche), ou null.
  final String? tertiaryLabel;
  final VoidCallback? onTertiary;

  /// Ouvre ou referme la suite du trajet, d'un appui sur l'heure ; null s'il
  /// n'y en a pas.
  final VoidCallback? onDetails;
  final bool isOpen;

  static const _titleStyle = TextStyle(
    fontSize: 30,
    height: 1.05,
    fontWeight: FontWeight.w800,
    color: ParkRadarNav.onBar,
    letterSpacing: -0.5,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const _remainingStyle = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: ParkRadarNav.barMuted,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  @override
  Widget build(BuildContext context) {
    // Sur un tout petit écran, la route d'abord.
    final screen = MediaQuery.sizeOf(context);
    final isCramped = screen.height < 600 && screen.height > screen.width;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _RoundButton(
              icon: Icons.close,
              tooltip: tr('Arrêter le guidage'),
              onPressed: onStop,
            ),
            Expanded(
              child: Semantics(
                container: true,
                button: onDetails != null,
                expanded: onDetails == null ? null : isOpen,
                onTap: onDetails,
                onTapHint: isOpen
                    ? tr('refermer la suite du trajet')
                    : tr('voir la suite du trajet'),
                label: arrivalLabel != null
                    ? [arrivalLabel, ?remainingLabel].join(', ')
                    : etaLabel == null
                    ? tr('Calcul de l’heure d’arrivée')
                    : tr('Arrivée à {time}, {remaining}', {
                        'time': etaLabel,
                        'remaining': remainingLabel ?? '',
                      }),
                child: ExcludeSemantics(
                  child: InkWell(
                    onTap: onDetails,
                    borderRadius: ParkRadarRadii.control,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: arrivalLabel != null
                              ? Text(arrivalLabel!, style: _titleStyle)
                              : ParkRollingText(
                                  etaLabel ?? '—',
                                  style: _titleStyle,
                                ),
                        ),
                        const SizedBox(height: 2),
                        if (arrivalLabel != null)
                          Text(
                            remainingLabel ?? '',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: _remainingStyle,
                          )
                        else
                          // Rapetissé plutôt que coupé : la distance est au
                          // bout.
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              children: [
                                Text(
                                  remainingLabel ?? tr('Calcul en cours…'),
                                  style: _remainingStyle,
                                ),
                                if (onDetails != null)
                                  AnimatedRotation(
                                    turns: isOpen ? 0.5 : 0,
                                    duration: ParkRadarMotion.standard,
                                    child: const Icon(
                                      Icons.keyboard_arrow_up,
                                      size: 20,
                                      color: ParkRadarNav.barMuted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            _RoundButton(
              icon: muted ? Icons.volume_off : Icons.volume_up,
              tooltip: muted
                  ? tr('Réactiver le guidage vocal')
                  : tr('Couper le guidage vocal'),
              onPressed: onToggleMute,
              dimmed: muted,
            ),
          ],
        ),
        if (caption case final caption? when !isCramped) ...[
          const SizedBox(height: ParkRadarSpacing.xs),
          Text(
            // Un nombre ne quitte pas son unité en fin de ligne.
            caption.replaceAllMapped(
              RegExp(r'(\d) (?=[^\s·])'),
              (match) => '${match[1]}\u00a0',
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: ParkRadarNav.barMuted,
            ),
          ),
        ],
        const SizedBox(height: ParkRadarSpacing.sm),
        ParkPress(
          child: FilledButton.icon(
            onPressed: primaryBusy ? null : onPrimary,
            style: FilledButton.styleFrom(
              backgroundColor: ParkRadarNav.found,
              foregroundColor: ParkRadarNav.onFound,
              disabledBackgroundColor: const Color(0xFF14532D),
              disabledForegroundColor: const Color(0xFF86EFAC),
              minimumSize: const Size.fromHeight(
                ParkRadarSizes.hudActionHeight,
              ),
              shape: const RoundedRectangleBorder(
                borderRadius: ParkRadarRadii.card,
              ),
              textStyle: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
              ),
              elevation: 4,
              shadowColor: const Color(0x8022C55E),
            ),
            icon: primaryBusy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Color(0xFF86EFAC),
                    ),
                  )
                : Icon(primaryIcon, size: 26),
            label: Text(primaryLabel),
          ),
        ),
        if (secondaryLabel != null && onSecondary != null) ...[
          const SizedBox(height: ParkRadarSpacing.xxs),
          TextButton(
            onPressed: onSecondary,
            style: TextButton.styleFrom(
              foregroundColor: ParkRadarNav.onBar,
              minimumSize: const Size.fromHeight(
                ParkRadarSizes.minimumTouchTarget,
              ),
            ),
            child: Text(secondaryLabel!),
          ),
        ],
        if (tertiaryLabel != null && onTertiary != null)
          TextButton.icon(
            onPressed: onTertiary,
            style: TextButton.styleFrom(
              foregroundColor: ParkRadarNav.onBar,
              minimumSize: const Size.fromHeight(
                ParkRadarSizes.minimumTouchTarget,
              ),
            ),
            icon: const Icon(Icons.local_parking, size: 18),
            label: Text(
              tertiaryLabel!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.dimmed = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      style: IconButton.styleFrom(
        backgroundColor: ParkRadarNav.barControl,
        foregroundColor: dimmed ? ParkRadarNav.barMuted : ParkRadarNav.onBar,
        minimumSize: const Size(
          ParkRadarSizes.minimumTouchTarget,
          ParkRadarSizes.minimumTouchTarget,
        ),
        shape: const CircleBorder(),
      ),
      icon: AnimatedSwitcher(
        duration: ParkRadarMotion.standard,
        transitionBuilder: (child, animation) =>
            ScaleTransition(scale: animation, child: child),
        child: Icon(icon, key: ValueKey(icon), size: 22),
      ),
    );
  }
}
