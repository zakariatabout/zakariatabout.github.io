import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../l10n/l10n.dart';
import '../models/geocoding_result.dart';
import '../models/saved_place.dart';
import '../services/featured_cities.dart';
import 'park_responsive_map_panel.dart';
import 'park_saved_places.dart';

/// Fiche d'accueil : chercher autour de soi, dire où l'on est garé, reprendre
/// un lieu enregistré, ou découvrir une ville.
class ParkWelcomePanel extends StatelessWidget {
  const ParkWelcomePanel({
    super.key,
    required this.places,
    required this.onAroundMe,
    required this.onParkHere,
    required this.onSelect,
    required this.onGo,
    required this.onDefine,
    required this.onRemove,
    required this.onClearRecents,
    required this.onSelectCity,
    this.interruptedTrip,
    this.onResume,
    this.onForgetTrip,
  });

  final SavedPlaces places;
  final VoidCallback onAroundMe;

  /// Noter que la voiture est là où l'on est.
  final VoidCallback onParkHere;
  final ValueChanged<SavedPlace> onSelect;

  /// Partir vers ce lieu sans passer par sa fiche.
  final ValueChanged<SavedPlace> onGo;
  final ValueChanged<SavedPlaceKind> onDefine;
  final ValueChanged<SavedPlace> onRemove;
  final VoidCallback onClearRecents;
  final ValueChanged<GeocodingResult> onSelectCity;

  /// Où allait le trajet que la fermeture de l'app a interrompu.
  final String? interruptedTrip;
  final VoidCallback? onResume;
  final VoidCallback? onForgetTrip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ParkSheetContent(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Où voulez-vous vous garer\u00A0?'),
            style: theme.textTheme.titleLarge,
          ),
          // La phrase d'accueil ne sert qu'à la découverte : dès qu'un lieu
          // est enregistré, elle laisse la place aux raccourcis.
          if (places.isEmpty && interruptedTrip == null) ...[
            const SizedBox(height: 2),
            Text(
              tr(
                'Cherchez une adresse, dans n’importe quelle ville\u00A0: rues, '
                'parkings et bornes autour d’elle.',
              ),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (interruptedTrip case final trip?) ...[
            _ResumeCard(to: trip, onResume: onResume, onForget: onForgetTrip),
            const SizedBox(height: ParkRadarSpacing.sm),
          ],
          ParkSavedPlacesPanel(
            places: places,
            onSelect: onSelect,
            onGo: onGo,
            onDefine: onDefine,
            onRemove: onRemove,
            onClearRecents: onClearRecents,
          ),
          if (places.favorites.isEmpty &&
              places.recents.isEmpty &&
              interruptedTrip == null) ...[
            const SizedBox(height: ParkRadarSpacing.md),
            Text(tr('Voir ce que ça donne'), style: theme.textTheme.labelLarge),
            const SizedBox(height: ParkRadarSpacing.xs),
            _CityRail(onSelect: onSelectCity),
          ],
        ],
      ),
      footer: _Actions(onAroundMe: onAroundMe, onParkHere: onParkHere),
    );
  }
}

/// Les deux gestes d'un automobiliste : chercher une place, ou dire où il a
/// laissé sa voiture. Côte à côte tant que chacun tient sur une ligne.
class _Actions extends StatelessWidget {
  const _Actions({required this.onAroundMe, required this.onParkHere});

  /// Marges, icône et espace qui la suit.
  static const double _besideLabel = 3 * ParkRadarSpacing.sm + 24;

  final VoidCallback onAroundMe;
  final VoidCallback onParkHere;

  @override
  Widget build(BuildContext context) {
    final aroundMe = tr('Autour de moi');
    final parkHere = tr('Je suis garé');
    final theme = Theme.of(context);
    final textStyle =
        theme.filledButtonTheme.style?.textStyle?.resolve({}) ??
        theme.textTheme.labelLarge;
    double widthFor(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: textStyle),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: TextDirection.ltr,
      )..layout();
      final width = painter.width.ceil() + _besideLabel;
      painter.dispose();
      return width;
    }

    // La place se partage selon la longueur des mots, d'une langue à l'autre.
    final searchWidth = widthFor(aroundMe);
    final parkWidth = widthFor(parkHere);
    final isWide = MediaQuery.textScalerOf(context).scale(1) <= 1.05;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isRow =
            isWide &&
            constraints.maxWidth >=
                searchWidth + ParkRadarSpacing.xs + parkWidth;
        final style = isRow
            ? FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: ParkRadarSpacing.sm,
                ),
              )
            : null;
        Text label(String text) =>
            Text(text, maxLines: isRow ? 1 : null, softWrap: !isRow);
        final search = FilledButton.icon(
          onPressed: onAroundMe,
          style: style,
          icon: const Icon(Icons.my_location),
          label: label(aroundMe),
        );
        final park = FilledButton.tonalIcon(
          onPressed: onParkHere,
          style: style,
          icon: const Icon(Icons.local_parking),
          label: label(parkHere),
        );
        return isRow
            ? Row(
                children: [
                  Expanded(flex: searchWidth.round(), child: search),
                  const SizedBox(width: ParkRadarSpacing.xs),
                  Expanded(flex: parkWidth.round(), child: park),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  search,
                  const SizedBox(height: ParkRadarSpacing.xs),
                  park,
                ],
              );
      },
    );
  }
}

/// « Reprendre le trajet » : d'un geste, le guidage repart.
class _ResumeCard extends StatelessWidget {
  const _ResumeCard({
    required this.to,
    required this.onResume,
    required this.onForget,
  });

  final String to;
  final VoidCallback? onResume;
  final VoidCallback? onForget;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = context.parkRadarColors.info;
    return Material(
      color: tone.background,
      shape: RoundedRectangleBorder(
        borderRadius: ParkRadarRadii.card,
        side: BorderSide(color: tone.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: onResume,
              child: Padding(
                padding: const EdgeInsets.all(ParkRadarSpacing.sm),
                child: Row(
                  children: [
                    Icon(Icons.navigation, color: tone.foreground),
                    const SizedBox(width: ParkRadarSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Reprendre le trajet'),
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: tone.foreground,
                            ),
                          ),
                          Text(
                            tr('vers {place}', {'place': to}),
                            maxLines: ParkRadarBreakpoints.linesFor(context, 1),
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: tone.foreground,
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
          IconButton(
            onPressed: onForget,
            tooltip: tr('Oublier ce trajet'),
            color: tone.foreground,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }
}

/// Villes à découvrir, à faire défiler.
class _CityRail extends StatelessWidget {
  const _CityRail({required this.onSelect});

  final ValueChanged<GeocodingResult> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SingleChildScrollView(
      key: const Key('city-rail'),
      scrollDirection: Axis.horizontal,
      // Déborde jusqu'aux bords de la fiche : on voit qu'il y en a d'autres.
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final city in featuredCities)
            Padding(
              padding: const EdgeInsets.only(right: ParkRadarSpacing.xs),
              child: Material(
                color: scheme.onSurface.withValues(alpha: 0.05),
                borderRadius: ParkRadarRadii.card,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onSelect(city.destination),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          city.name,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          city.strength.label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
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
