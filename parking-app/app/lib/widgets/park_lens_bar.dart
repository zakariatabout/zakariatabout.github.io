import 'package:flutter/material.dart';

import '../controllers/destination_view.dart';
import '../design_system/design_system.dart';
import '../l10n/l10n.dart';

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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final lenses = [
      (PlaceLens.street, Icons.signpost_outlined, tr('Dans la rue'), null),
      (PlaceLens.garages, Icons.local_parking, tr('Parkings'), garageCount),
      if (stationCount > 0)
        (PlaceLens.charging, Icons.ev_station, tr('Bornes'), stationCount),
    ];
    // Chaque onglet a la place que demandent ses mots : ils s'écrivent tous à
    // la même taille, dans toutes les langues.
    final parts = {
      for (final (lens, _, label, count) in lenses)
        lens: _Segment.widthFor(context, label, count).round(),
    };
    // Place de l'onglet choisi, en parts de la largeur.
    var before = 0.0;
    var own = 0.0;
    var total = 0.0;
    for (final MapEntry(key: lens, value: part) in parts.entries) {
      if (lens == selected) {
        before = total;
        own = part.toDouble();
      }
      total += part;
    }
    return Container(
      key: const Key('lens-bar'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: scheme.onSurface.withValues(alpha: 0.07),
        borderRadius: ParkRadarRadii.card,
      ),
      child: Stack(
        children: [
          if (own > 0)
            Positioned.fill(
              // La pastille glisse d'un onglet à l'autre.
              child: AnimatedFractionallySizedBox(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : ParkRadarMotion.panel,
                curve: ParkRadarMotion.enter,
                alignment: Alignment(2 * before / (total - own) - 1, 0),
                widthFactor: own / total,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF33425C) : Colors.white,
                    borderRadius: _Segment.radius,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.4 : 0.1,
                        ),
                        blurRadius: 6,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Row(
            children: [
              for (final (lens, icon, label, count) in lenses)
                Expanded(
                  flex: parts[lens]!,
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

  static const radius = BorderRadius.all(Radius.circular(13));
  static const double _padding = 6;
  static const double _iconSize = 17;
  static const double _gap = 5;
  static const _style = TextStyle(
    fontSize: 13.5,
    height: 1.2,
    letterSpacing: -0.1,
    fontWeight: FontWeight.w700,
  );
  static const _countStyle = TextStyle(
    fontSize: 12.5,
    height: 1.2,
    letterSpacing: -0.1,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// Place que demandent les mots d'un onglet, écrits en entier.
  static double widthFor(BuildContext context, String label, int? count) =>
      2 * _padding +
      _iconSize +
      _gap +
      textWidth(context, label, _style) +
      (count == null ? 0 : _gap + textWidth(context, '$count', _countStyle));

  final IconData icon;
  final String label;
  final int? count;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final foreground = isSelected
        ? colors.brand
        : theme.colorScheme.onSurfaceVariant;
    final style = _style.copyWith(
      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
      color: foreground,
    );
    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      label: count == null ? label : '$label, $count',
      child: ExcludeSemantics(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: _padding),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                // Le contenu se réduit plutôt que d'être coupé (texte
                // agrandi, petit écran).
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: _iconSize, color: foreground),
                      const SizedBox(width: _gap),
                      Text(label, style: style),
                      if (count case final count?) ...[
                        const SizedBox(width: _gap),
                        Text(
                          '$count',
                          style: _countStyle.copyWith(
                            color: foreground.withValues(alpha: 0.75),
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
    );
  }
}
