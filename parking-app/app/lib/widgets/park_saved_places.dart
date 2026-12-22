import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../models/saved_place.dart';

/// Lieux enregistrés de l'écran d'accueil : deux grandes pastilles
/// « Domicile » et « Travail », puis une liste compacte de favoris et de
/// destinations récentes.
///
/// Le widget ne fait qu'afficher [places] et rapporter les gestes ; il ne
/// stocke rien et occupe la hauteur de son contenu (il vit dans une feuille
/// défilante).
class ParkSavedPlacesPanel extends StatelessWidget {
  const ParkSavedPlacesPanel({
    super.key,
    required this.places,
    required this.onSelect,
    required this.onDefine,
    this.onRemove,
    this.onClearRecents,
    this.maxRows = 4,
  }) : assert(maxRows >= 0, 'maxRows ne peut pas être négatif.');

  final SavedPlaces places;

  /// Toucher un lieu : y aller.
  final ValueChanged<SavedPlace> onSelect;

  /// Toucher « Domicile » ou « Travail » non défini, ou appuyer longuement
  /// sur une pastille définie pour la changer.
  final ValueChanged<SavedPlaceKind> onDefine;

  /// Retirer un favori ou une destination récente (bouton en fin de ligne).
  /// Sans ce rappel, le bouton n'est pas affiché.
  final ValueChanged<SavedPlace>? onRemove;

  /// Effacer toutes les destinations récentes. Le lien n'apparaît que si au
  /// moins une destination récente est visible.
  final VoidCallback? onClearRecents;

  /// Nombre maximal de lignes sous les pastilles : favoris d'abord.
  final int maxRows;

  @override
  Widget build(BuildContext context) {
    final capacity = math.max(0, maxRows);
    final favorites = places.favorites.take(capacity).toList();
    final recents = places.recents.take(capacity - favorites.length).toList();
    final rows = [...favorites, ...recents];
    final theme = Theme.of(context);

    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Shortcuts(places: places, onSelect: onSelect, onDefine: onDefine),
          if (rows.isNotEmpty) const SizedBox(height: ParkRadarSpacing.xs),
          for (final (index, place) in rows.indexed)
            _PlaceRow(
              // Clé par rang : deux lieux au même endroit ne peuvent pas
              // entrer en collision, même si l'appelant en a laissé passer.
              key: ValueKey('saved-place-row-$index'),
              place: place,
              onSelect: onSelect,
              onRemove: onRemove,
            ),
          if (recents.isNotEmpty && onClearRecents != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                key: const Key('saved-places-clear-recents'),
                onPressed: onClearRecents,
                // Lien discret : petit texte, mais cible tactile de 48 pt
                // (taille minimale des TextButton du thème).
                style: TextButton.styleFrom(
                  textStyle: theme.textTheme.labelMedium,
                ),
                child: const Text('Effacer les récents'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Les deux pastilles « Domicile » et « Travail » : côte à côte, ou l'une
/// sous l'autre quand la largeur ne suffit plus (petit écran, texte agrandi).
class _Shortcuts extends StatelessWidget {
  const _Shortcuts({
    required this.places,
    required this.onSelect,
    required this.onDefine,
  });

  /// Largeur à partir de laquelle « Domicile » tient en entier dans une
  /// demi-largeur, à taille de texte normale.
  static const double _sideBySideWidth = 260;

  final SavedPlaces places;
  final ValueChanged<SavedPlace> onSelect;
  final ValueChanged<SavedPlaceKind> onDefine;

  @override
  Widget build(BuildContext context) {
    final home = _ShortcutChip(
      key: const Key('saved-place-home'),
      kind: SavedPlaceKind.home,
      place: places.home,
      onSelect: onSelect,
      onDefine: onDefine,
    );
    final work = _ShortcutChip(
      key: const Key('saved-place-work'),
      kind: SavedPlaceKind.work,
      place: places.work,
      onSelect: onSelect,
      onDefine: onDefine,
    );
    final textScale = MediaQuery.textScalerOf(context).scale(100) / 100;

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < _sideBySideWidth * textScale) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              home,
              const SizedBox(height: ParkRadarSpacing.xs),
              work,
            ],
          );
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: home),
            const SizedBox(width: ParkRadarSpacing.xs),
            Expanded(child: work),
          ],
        );
      },
    );
  }
}

class _ShortcutChip extends StatelessWidget {
  const _ShortcutChip({
    super.key,
    required this.kind,
    required this.place,
    required this.onSelect,
    required this.onDefine,
  });

  static const double _minHeight = 56;

  final SavedPlaceKind kind;
  final SavedPlace? place;
  final ValueChanged<SavedPlace> onSelect;
  final ValueChanged<SavedPlaceKind> onDefine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final saved = place;
    final isHome = kind == SavedPlaceKind.home;
    final title = isHome ? SavedPlace.homeLabel : SavedPlace.workLabel;
    // Défini : teinte « info », icône pleine. À définir : neutre, contour.
    final tone = saved == null ? colors.neutral : colors.info;
    final icon = switch ((isHome, saved == null)) {
      (true, false) => Icons.home_rounded,
      (true, true) => Icons.home_outlined,
      (false, false) => Icons.work_rounded,
      (false, true) => Icons.work_outline_rounded,
    };
    final subtitle = saved == null ? 'Définir' : saved.shortAddress;
    final semanticLabel = saved == null
        ? (isHome ? 'Définir le domicile' : 'Définir le lieu de travail')
        : [title, if (subtitle.isNotEmpty) subtitle, 'y aller'].join(', ');
    // L'appui long mène toujours au choix de l'adresse : il change une
    // pastille définie, et définit l'autre comme le ferait un simple toucher.
    void define() => onDefine(kind);
    final onTap = saved == null ? define : () => onSelect(saved);

    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      onTap: onTap,
      // Non définie, le toucher suffit : pas de second geste à annoncer.
      onLongPress: saved == null ? null : define,
      onLongPressHint: saved == null
          ? null
          : (isHome ? 'changer le domicile' : 'changer le lieu de travail'),
      child: ExcludeSemantics(
        child: Material(
          color: tone.background,
          shape: RoundedRectangleBorder(
            borderRadius: ParkRadarRadii.card,
            side: BorderSide(color: tone.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            onLongPress: define,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minHeight),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: ParkRadarSpacing.sm,
                  vertical: ParkRadarSpacing.xs,
                ),
                child: Row(
                  children: [
                    Icon(icon, size: 22, color: tone.foreground),
                    const SizedBox(width: ParkRadarSpacing.xs),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: ParkRadarBreakpoints.linesFor(context, 1),
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: tone.foreground,
                            ),
                          ),
                          if (subtitle.isNotEmpty)
                            Text(
                              subtitle,
                              maxLines: ParkRadarBreakpoints.linesFor(
                                context,
                                1,
                              ),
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
        ),
      ),
    );
  }
}

/// Une ligne de la liste : favori (étoile) ou destination récente (horloge).
class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    super.key,
    required this.place,
    required this.onSelect,
    this.onRemove,
  });

  static const double _minHeight = 56;
  static const double _badgeSize = 36;

  final SavedPlace place;
  final ValueChanged<SavedPlace> onSelect;
  final ValueChanged<SavedPlace>? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final isFavorite = place.kind == SavedPlaceKind.favorite;
    final tone = isFavorite ? colors.warning : colors.neutral;
    final secondary = place.secondaryLine;
    final semanticLabel = [
      isFavorite ? 'Favori' : 'Destination récente',
      place.label,
      ?secondary,
      'y aller',
    ].join(', ');
    final remove = onRemove;
    final lines = ParkRadarBreakpoints.linesFor(context, 1);

    return Row(
      children: [
        Expanded(
          child: Semantics(
            container: true,
            button: true,
            label: semanticLabel,
            onTap: () => onSelect(place),
            child: ExcludeSemantics(
              child: InkWell(
                borderRadius: ParkRadarRadii.control,
                onTap: () => onSelect(place),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: _minHeight),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: ParkRadarSpacing.xxs,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: _badgeSize,
                          height: _badgeSize,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: tone.background,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            isFavorite
                                ? Icons.star_rounded
                                : Icons.history_rounded,
                            size: ParkRadarSizes.compactIcon,
                            color: tone.foreground,
                          ),
                        ),
                        const SizedBox(width: ParkRadarSpacing.sm),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                place.label,
                                maxLines: lines,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall,
                              ),
                              if (secondary != null)
                                Text(
                                  secondary,
                                  maxLines: lines,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall,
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
          ),
        ),
        if (remove != null)
          IconButton(
            tooltip: isFavorite
                ? 'Retirer ${place.label} des favoris'
                : 'Retirer ${place.label} des récents',
            color: theme.colorScheme.onSurfaceVariant,
            iconSize: ParkRadarSizes.compactIcon,
            icon: const Icon(Icons.close_rounded),
            onPressed: () => remove(place),
          ),
      ],
    );
  }
}
