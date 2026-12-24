import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../design_system/design_system.dart';
import '../l10n/l10n.dart';
import '../models/saved_place.dart';
import 'park_motion.dart';
import 'park_place_rows.dart';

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
    this.onGo,
    this.onRemove,
    this.onClearRecents,
    this.maxRows = 4,
  }) : assert(maxRows >= 0, 'maxRows ne peut pas être négatif.');

  final SavedPlaces places;

  /// Toucher un lieu : voir où s'y garer.
  final ValueChanged<SavedPlace> onSelect;

  /// Toucher sa flèche : partir tout de suite.
  final ValueChanged<SavedPlace>? onGo;

  /// Toucher « Domicile » ou « Travail » non défini, ou appuyer longuement
  /// sur une pastille définie pour la changer.
  final ValueChanged<SavedPlaceKind> onDefine;

  /// Retirer un favori ou une destination récente, en faisant glisser sa ligne
  /// vers la gauche. Sans ce rappel, elle ne glisse pas.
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
    final shortcuts = _Shortcuts(
      places: places,
      onSelect: onSelect,
      onGo: onGo,
      onDefine: onDefine,
    );
    // Ce qui sert tout de suite d'abord : deux pastilles vides ne passent pas
    // devant un lieu où l'on peut partir d'un geste.
    final isUnset = places.home == null && places.work == null;
    final hasRowsFirst = isUnset && rows.isNotEmpty;

    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!hasRowsFirst) ...[
            shortcuts,
            if (rows.isNotEmpty) const SizedBox(height: ParkRadarSpacing.xs),
          ],
          for (final (index, place) in rows.indexed)
            ParkEntrance(
              rank: index,
              child: _PlaceRow(
                // Clé par rang : deux lieux au même endroit ne peuvent pas
                // entrer en collision, même si l'appelant en a laissé passer.
                key: ValueKey('saved-place-row-$index'),
                place: place,
                onSelect: onSelect,
                onGo: onGo,
                onRemove: onRemove,
              ),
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
                child: Text(tr('Effacer les récents')),
              ),
            ),
          if (hasRowsFirst) ...[
            const SizedBox(height: ParkRadarSpacing.xs),
            shortcuts,
          ],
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
    required this.onGo,
    required this.onDefine,
  });

  /// Largeur à partir de laquelle « Domicile » tient en entier dans une
  /// demi-largeur, à taille de texte normale ; la flèche en prend sa part.
  static const double _sideBySideWidth = 260;
  static const double _sideBySideWidthWithArrow = 300;

  final SavedPlaces places;
  final ValueChanged<SavedPlace> onSelect;
  final ValueChanged<SavedPlace>? onGo;
  final ValueChanged<SavedPlaceKind> onDefine;

  @override
  Widget build(BuildContext context) {
    final home = _ShortcutChip(
      key: const Key('saved-place-home'),
      kind: SavedPlaceKind.home,
      place: places.home,
      onSelect: onSelect,
      onGo: onGo,
      onDefine: onDefine,
    );
    final work = _ShortcutChip(
      key: const Key('saved-place-work'),
      kind: SavedPlaceKind.work,
      place: places.work,
      onSelect: onSelect,
      onGo: onGo,
      onDefine: onDefine,
    );
    final textScale = MediaQuery.textScalerOf(context).scale(100) / 100;
    final hasArrow =
        onGo != null && (places.home != null || places.work != null);
    final sideBySideWidth =
        textScale * (hasArrow ? _sideBySideWidthWithArrow : _sideBySideWidth);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < sideBySideWidth) {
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
    required this.onGo,
    required this.onDefine,
  });

  static const double _minHeight = 56;

  final SavedPlaceKind kind;
  final SavedPlace? place;
  final ValueChanged<SavedPlace> onSelect;
  final ValueChanged<SavedPlace>? onGo;
  final ValueChanged<SavedPlaceKind> onDefine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final saved = place;
    final isHome = kind == SavedPlaceKind.home;
    final title = shownName(
      isHome ? SavedPlace.homeLabel : SavedPlace.workLabel,
    );
    // Défini : teinte « info », icône pleine. À définir : neutre, contour.
    final tone = saved == null ? colors.neutral : colors.info;
    final icon = switch ((isHome, saved == null)) {
      (true, false) => Icons.home_rounded,
      (true, true) => Icons.home_outlined,
      (false, false) => Icons.work_rounded,
      (false, true) => Icons.work_outline_rounded,
    };
    final subtitle = saved == null ? tr('Définir') : saved.shortAddress;
    final semanticLabel = saved == null
        ? (isHome
              ? tr('Définir le domicile')
              : tr('Définir le lieu de travail'))
        : [title, if (subtitle.isNotEmpty) subtitle, tr('y aller')].join(', ');
    // L'appui long mène toujours au choix de l'adresse : il change une
    // pastille définie, et définit l'autre comme le ferait un simple toucher.
    void define() => onDefine(kind);
    final onTap = saved == null ? define : () => onSelect(saved);

    final go = onGo;
    final hasGoButton = saved != null && go != null;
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
            child: Semantics(
              container: true,
              button: true,
              label: semanticLabel,
              onTap: onTap,
              // Non définie, le toucher suffit : pas de second geste à
              // annoncer.
              onLongPress: saved == null ? null : define,
              onLongPressHint: saved == null
                  ? null
                  : (isHome
                        ? tr('changer le domicile')
                        : tr('changer le lieu de travail')),
              child: ExcludeSemantics(
                child: InkWell(
                  onTap: onTap,
                  onLongPress: define,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: _minHeight),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        ParkRadarSpacing.sm,
                        ParkRadarSpacing.xs,
                        hasGoButton ? 0 : ParkRadarSpacing.sm,
                        ParkRadarSpacing.xs,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(icon, size: 18, color: tone.foreground),
                              const SizedBox(width: ParkRadarSpacing.xxs),
                              Expanded(
                                child: Text(
                                  title,
                                  maxLines: ParkRadarBreakpoints.linesFor(
                                    context,
                                    1,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: tone.foreground,
                                  ),
                                ),
                              ),
                            ],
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
                  ),
                ),
              ),
            ),
          ),
          if (hasGoButton)
            ParkGoButton(
              onPressed: () => go(saved),
              tooltip: isHome
                  ? tr('Partir vers le domicile')
                  : tr('Partir vers le travail'),
            ),
        ],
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
    this.onGo,
    this.onRemove,
  });

  static const double _minHeight = 56;
  static const double _badgeSize = 36;

  final SavedPlace place;
  final ValueChanged<SavedPlace> onSelect;
  final ValueChanged<SavedPlace>? onGo;
  final ValueChanged<SavedPlace>? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final isFavorite = place.kind == SavedPlaceKind.favorite;
    final tone = isFavorite ? colors.warning : colors.neutral;
    final secondary = place.secondaryLine;
    final semanticLabel = [
      isFavorite ? tr('Favori') : tr('Destination récente'),
      place.title,
      ?secondary,
      tr('y aller'),
    ].join(', ');
    final go = onGo;
    final remove = onRemove;
    final lines = ParkRadarBreakpoints.linesFor(context, 1);

    final row = Row(
      children: [
        Expanded(
          child: Semantics(
            container: true,
            button: true,
            label: semanticLabel,
            onTap: () => onSelect(place),
            // Au lecteur d'écran, glisser se dit.
            customSemanticsActions: {
              if (remove != null)
                CustomSemanticsAction(
                  label: isFavorite
                      ? 'Retirer des favoris'
                      : 'Retirer des récents',
                ): () =>
                    remove(place),
            },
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
                                place.title,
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
        if (go != null)
          ParkGoButton(
            onPressed: () => go(place),
            tooltip: tr('Partir vers {place}', {'place': place.title}),
          ),
      ],
    );
    if (remove == null) return row;
    final tint = theme.colorScheme.error;
    return Dismissible(
      key: ObjectKey(place),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => remove(place),
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsets.only(right: ParkRadarSpacing.md),
        decoration: BoxDecoration(
          color: tint.withValues(alpha: 0.12),
          borderRadius: ParkRadarRadii.control,
        ),
        child: Icon(Icons.delete_outline_rounded, color: tint),
      ),
      child: row,
    );
  }
}
