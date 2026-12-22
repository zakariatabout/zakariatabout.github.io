import 'package:flutter/material.dart';

import '../controllers/destination_view.dart';
import '../design_system/design_system.dart';

/// Sélecteur « Dans la rue · Parkings · Bornes » de la fiche de destination.
///
/// Une seule famille de lieux est montrée à la fois, sur la carte comme dans
/// la liste : c'est ce qui garde la carte lisible.
class ParkLensBar extends StatelessWidget {
  const ParkLensBar({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.garageCount,
    required this.stationCount,
  });

  final PlaceLens selected;
  final ValueChanged<PlaceLens> onSelected;

  /// Null tant que le nombre n'est pas connu.
  final int? garageCount;

  /// L'onglet des bornes n'apparaît que s'il y en a.
  final int stationCount;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('lens-bar'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: 0.07),
        borderRadius: ParkRadarRadii.card,
      ),
      child: Row(
        children: [
          for (final (lens, icon, label, count) in [
            (PlaceLens.street, Icons.signpost_outlined, 'Dans la rue', null),
            (PlaceLens.garages, Icons.local_parking, 'Parkings', garageCount),
            if (stationCount > 0)
              (PlaceLens.charging, Icons.ev_station, 'Bornes', stationCount),
          ])
            Expanded(
              // « Dans la rue » est plus long que « Bornes ».
              flex: lens == PlaceLens.street ? 6 : 5,
              child: _Segment(
                key: Key('lens-${lens.name}'),
                icon: icon,
                label: label,
                count: count,
                isSelected: lens == selected,
                onTap: () => onSelected(lens),
              ),
            ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    super.key,
    required this.icon,
    required this.label,
    required this.count,
    required this.isSelected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int? count;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final isDark = theme.brightness == Brightness.dark;
    final foreground = isSelected
        ? colors.brand
        : theme.colorScheme.onSurfaceVariant;
    final style = TextStyle(
      fontSize: 13.5,
      height: 1.2,
      letterSpacing: -0.1,
      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
      color: foreground,
    );
    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      label: count == null ? label : '$label, $count',
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: ParkRadarMotion.standard,
          curve: ParkRadarMotion.enter,
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? const Color(0xFF33425C) : Colors.white)
                : Colors.transparent,
            borderRadius: const BorderRadius.all(Radius.circular(13)),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.1),
                      blurRadius: 6,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : const [],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: const BorderRadius.all(Radius.circular(13)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  // Le contenu se réduit plutôt que d'être coupé (texte
                  // agrandi, petit écran).
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 17, color: foreground),
                        const SizedBox(width: 5),
                        Text(label, style: style),
                        if (count case final count?) ...[
                          const SizedBox(width: 5),
                          Text(
                            '$count',
                            style: style.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: foreground.withValues(alpha: 0.75),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
