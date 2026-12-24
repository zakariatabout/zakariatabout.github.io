import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../design_system/design_system.dart';
import '../l10n/l10n.dart';
import '../models/geocoding_result.dart';
import '../models/saved_place.dart';
import 'park_place_rows.dart';

/// Ce que la recherche propose sous son champ : les lieux enregistrés d'abord,
/// puis ce qu'elle a trouvé. Une ligne par lieu, et la même flèche partout
/// pour partir sans passer par sa fiche.
class ParkSearchList extends StatelessWidget {
  const ParkSearchList({
    super.key,
    this.places = const [],
    this.results = const [],
    required this.onSelectPlace,
    required this.onSelectResult,
    this.onGo,
    this.distanceTo,
    this.here,
    this.header,
    this.footer,
  });

  final List<SavedPlace> places;
  final List<GeocodingResult> results;
  final ValueChanged<SavedPlace> onSelectPlace;
  final ValueChanged<GeocodingResult> onSelectResult;

  /// Partir tout de suite vers ce lieu. Null : on ne fait que le choisir.
  final ValueChanged<SavedPlace>? onGo;

  /// Distance écrite jusqu'à un lieu ; null si elle n'aide pas à choisir.
  final String? Function(LatLng place)? distanceTo;

  /// Première ligne : l'endroit où l'on est.
  final ({String title, VoidCallback onTap})? here;
  final Widget? header;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final colors = context.parkRadarColors;
    final scheme = Theme.of(context).colorScheme;
    final go = onGo;
    final rows = [
      ?header,
      if (here case (:final title, :final onTap)?)
        _SearchRow(
          icon: Icons.my_location,
          color: colors.brand,
          title: title,
          onTap: onTap,
        ),
      for (final place in places)
        _SearchRow(
          icon: switch (place.kind) {
            SavedPlaceKind.home => Icons.home_rounded,
            SavedPlaceKind.work => Icons.work_rounded,
            SavedPlaceKind.favorite => Icons.star_rounded,
            SavedPlaceKind.recent => Icons.history_rounded,
          },
          color: switch (place.kind) {
            SavedPlaceKind.home || SavedPlaceKind.work => colors.brand,
            SavedPlaceKind.favorite => colors.warning.foreground,
            SavedPlaceKind.recent => scheme.onSurfaceVariant,
          },
          title: place.title,
          detail: place.secondaryLine,
          distance: distanceTo?.call(place.position),
          onTap: () => onSelectPlace(place),
          onGo: go == null ? null : () => go(place),
        ),
      for (final result in results)
        _SearchRow(
          icon: _iconOf(result.kind),
          color: colors.brand,
          title: addressLines(result.displayName).title,
          detail: addressLines(result.displayName).detail,
          distance: distanceTo?.call(result.location),
          onTap: () => onSelectResult(result),
          onGo: go == null
              ? null
              : () => go(
                  SavedPlace.fromAddress(
                    displayName: result.displayName,
                    position: result.location,
                  ),
                ),
        ),
      ?footer,
    ];
    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: ParkRadarSpacing.xxs),
      itemCount: rows.length,
      separatorBuilder: (_, _) => Divider(
        height: 1,
        indent: 56, // aligné sur le texte, pas sur la pastille
        color: scheme.outlineVariant.withValues(alpha: 0.45),
      ),
      itemBuilder: (_, index) => rows[index],
    );
  }

  static IconData _iconOf(GeocodingKind kind) => switch (kind) {
    GeocodingKind.city => Icons.location_city,
    GeocodingKind.address => Icons.home_outlined,
    GeocodingKind.street => Icons.signpost_outlined,
    GeocodingKind.station => Icons.train_outlined,
    GeocodingKind.airport => Icons.flight_outlined,
    GeocodingKind.parking || GeocodingKind.car => Icons.local_parking,
    GeocodingKind.place || GeocodingKind.mapPoint => Icons.place_outlined,
  };
}

/// « 10, Rue de Rivoli, Paris » se lit en deux lignes : « 10 Rue de Rivoli »,
/// puis « Paris ».
({String title, String? detail}) addressLines(String displayName) {
  final parts = [
    for (final part in displayName.split(','))
      if (part.trim() case final text when text.isNotEmpty) text,
  ];
  if (parts.isEmpty) return (title: displayName, detail: null);
  // Le numéro reste avec sa rue.
  final isNumberFirst = parts.length >= 2 && int.tryParse(parts.first) != null;
  final titled = isNumberFirst ? 2 : 1;
  final rest = parts.skip(titled).join(', ');
  return (
    title: parts.take(titled).join(' '),
    detail: rest.isEmpty ? null : rest,
  );
}

class _SearchRow extends StatelessWidget {
  const _SearchRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.onTap,
    this.detail,
    this.distance,
    this.onGo,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? detail;
  final String? distance;
  final VoidCallback onTap;
  final VoidCallback? onGo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lines = ParkRadarBreakpoints.linesFor(context, 1);
    // La distance d'abord : une longue adresse la couperait.
    final below = [?distance, ?detail].join(' · ');
    return ListTile(
      minTileHeight: 54,
      horizontalTitleGap: ParkRadarSpacing.sm,
      contentPadding: EdgeInsets.only(
        left: ParkRadarSpacing.sm,
        right: onGo == null ? ParkRadarSpacing.sm : ParkRadarSpacing.xxs,
      ),
      leading: Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: ParkRadarSizes.compactIcon, color: color),
      ),
      title: Text(
        title,
        maxLines: lines,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
          color: scheme.onSurface,
        ),
      ),
      subtitle: below.isEmpty
          ? null
          : Text(
              below,
              maxLines: lines,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
      trailing: onGo == null
          ? null
          : ParkGoButton(
              onPressed: onGo!,
              tooltip: tr('Partir vers {place}', {'place': title}),
            ),
      onTap: onTap,
    );
  }
}
