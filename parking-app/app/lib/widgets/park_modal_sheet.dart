import 'package:flutter/material.dart';

import '../design_system/park_radar_tokens.dart';
import '../l10n/l10n.dart';

/// Ouvre une fiche par-dessus la carte : elle se tire, défile, et se ferme par
/// sa croix, d'un toucher à côté ou d'un glissement vers le bas.
Future<T?> showParkSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  // Sinon le clavier de la recherche revient quand la fiche se ferme.
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: false,
    isScrollControlled: true,
    barrierLabel: tr('Fermer la fiche'),
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SheetTop(),
        Flexible(child: builder(context)),
      ],
    ),
  );
}

/// Poignée à tirer, et croix toujours au même endroit.
class _SheetTop extends StatelessWidget {
  const _SheetTop();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: ParkRadarSizes.minimumTouchTarget,
      child: Stack(
        children: [
          Align(
            alignment: const Alignment(0, -0.4),
            child: Container(
              width: 36,
              height: 5,
              decoration: BoxDecoration(
                color: scheme.outlineVariant,
                borderRadius: ParkRadarRadii.pill,
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: tr('Fermer'),
              onPressed: () => Navigator.maybePop(context),
              icon: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.onSurface.withValues(alpha: 0.08),
                  shape: BoxShape.circle,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(
                    Icons.close,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
