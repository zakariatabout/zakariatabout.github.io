import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../models/geocoding_result.dart';
import '../models/saved_place.dart';
import '../services/featured_cities.dart';
import 'park_responsive_map_panel.dart';
import 'park_saved_places.dart';

/// Fiche d'accueil : chercher autour de soi, reprendre un lieu enregistré, ou
/// découvrir une ville.
class ParkWelcomePanel extends StatelessWidget {
  const ParkWelcomePanel({
    super.key,
    required this.places,
    required this.onAroundMe,
    required this.onSelect,
    required this.onGo,
    required this.onDefine,
    required this.onRemove,
    required this.onClearRecents,
    required this.onSelectCity,
  });

  final SavedPlaces places;
  final VoidCallback onAroundMe;
  final ValueChanged<SavedPlace> onSelect;

  /// Partir vers ce lieu sans passer par sa fiche.
  final ValueChanged<SavedPlace> onGo;
  final ValueChanged<SavedPlaceKind> onDefine;
  final ValueChanged<SavedPlace> onRemove;
  final VoidCallback onClearRecents;
  final ValueChanged<GeocodingResult> onSelectCity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ParkSheetContent(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Où voulez-vous vous garer ?',
            style: theme.textTheme.titleLarge,
          ),
          // La phrase d'accueil ne sert qu'à la découverte : dès qu'un lieu
          // est enregistré, elle laisse la place aux raccourcis.
          if (places.isEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'Cherchez une adresse, dans n’importe quelle ville : rues, '
              'parkings et bornes autour d’elle.',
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
          ParkSavedPlacesPanel(
            places: places,
            onSelect: onSelect,
            onGo: onGo,
            onDefine: onDefine,
            onRemove: onRemove,
            onClearRecents: onClearRecents,
          ),
          if (places.favorites.isEmpty && places.recents.isEmpty) ...[
            const SizedBox(height: ParkRadarSpacing.md),
            Text('Voir ce que ça donne', style: theme.textTheme.labelLarge),
            const SizedBox(height: ParkRadarSpacing.xs),
            _CityRail(onSelect: onSelectCity),
          ],
        ],
      ),
      footer: FilledButton.icon(
        onPressed: onAroundMe,
        icon: const Icon(Icons.my_location),
        label: const Text('Autour de moi'),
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
                          city.strength,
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
