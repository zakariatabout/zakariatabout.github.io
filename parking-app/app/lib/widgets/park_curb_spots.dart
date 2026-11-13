import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../models/city_insights.dart';
import '../services/curb_spot_rules.dart';
import '../services/paris_parking_service.dart';
import '../services/street_names.dart';
import 'park_glass.dart';

/// Couleur de fond d'une pastille selon ce qu'on peut faire sur la place.
Color curbSpotColor(
  CurbSpotKind kind,
  CurbSpotAccess access,
  ParkRadarColors colors,
) {
  return switch (access) {
    CurbSpotAccess.free => colors.availabilityHigh,
    CurbSpotAccess.paid => colors.brand,
    CurbSpotAccess.conditional => colors.info.foreground,
    CurbSpotAccess.reserved =>
      kind == CurbSpotKind.deliveryShared || kind == CurbSpotKind.deliveryOnly
          ? colors.warning.foreground
          : colors.neutral.foreground,
  };
}

/// Symbole porté par la pastille : l'information ne repose jamais sur la
/// seule couleur. « € » = payant, « 0 € » = gratuit à cet instant.
({IconData? icon, String? text}) curbSpotSymbol(
  CurbSpotKind kind,
  CurbSpotAccess access,
) {
  return switch (kind) {
    CurbSpotKind.disabled => (icon: Icons.accessible, text: null),
    CurbSpotKind.deliveryShared ||
    CurbSpotKind.deliveryOnly => (icon: Icons.local_shipping, text: null),
    CurbSpotKind.charging => (icon: Icons.ev_station, text: null),
    CurbSpotKind.motorbike => (icon: Icons.two_wheeler, text: null),
    _ => switch (access) {
      CurbSpotAccess.free => (icon: null, text: '0 €'),
      CurbSpotAccess.paid => (icon: null, text: '€'),
      _ => (icon: Icons.block, text: null),
    },
  };
}

/// Pastille d'un emplacement de voirie sur la carte : ce qu'on peut y faire
/// (symbole + couleur) et combien de places il compte.
class ParkSpotBadge extends StatelessWidget {
  const ParkSpotBadge({
    super.key,
    required this.kind,
    required this.access,
    this.places,
    this.compact = false,
  });

  final CurbSpotKind kind;
  final CurbSpotAccess access;

  /// Nombre de places publiées ; null si la source ne le dit pas.
  final int? places;

  /// Carte dézoomée : un simple point de couleur.
  final bool compact;

  static const double height = 24;
  static const double compactSize = 14;

  @override
  Widget build(BuildContext context) {
    final colors = context.parkRadarColors;
    final fill = curbSpotColor(kind, access, colors);
    if (compact) {
      return Container(
        width: compactSize,
        height: compactSize,
        decoration: BoxDecoration(
          color: fill,
          shape: BoxShape.circle,
          border: Border.all(color: colors.mapCasing, width: 1.5),
        ),
      );
    }
    final onFill = ThemeData.estimateBrightnessForColor(fill) == Brightness.dark
        ? Colors.white
        : Colors.black;
    final symbol = curbSpotSymbol(kind, access);
    final count = places != null && places! > 1 ? '×$places' : null;
    final style = TextStyle(
      fontSize: 12,
      height: 1,
      fontWeight: FontWeight.w800,
      color: onFill,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: ParkRadarRadii.pill,
        border: Border.all(color: colors.mapCasing, width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ],
      ),
      // Le contenu se réduit plutôt que de déborder (texte agrandi).
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (symbol.icon != null) Icon(symbol.icon, size: 13, color: onFill),
            if (symbol.text != null) Text(symbol.text!, style: style),
            if (count != null) ...[
              const SizedBox(width: 3),
              Text(count, style: style.copyWith(fontWeight: FontWeight.w700)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Filtres de la carte « Places », avec le nombre de places de chacun.
class ParkSpotFilterBar extends StatelessWidget {
  const ParkSpotFilterBar({
    super.key,
    required this.filters,
    required this.selected,
    required this.places,
    required this.onSelected,
    this.caption,
  });

  /// Légende par défaut : comment lire une pastille.
  static const String legend = '€ payant · 0 € gratuit · ×N places';

  final List<CurbSpotFilter> filters;
  final CurbSpotFilter selected;

  /// Nombre de places publiées par filtre.
  final Map<CurbSpotFilter, int> places;
  final ValueChanged<CurbSpotFilter> onSelected;

  /// Phrase propre à la sélection (« Aucune place gratuite à cette
  /// heure… ») ; à défaut, la légende des pastilles.
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ParkGlass(
      borderRadius: ParkRadarRadii.card,
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SingleChildScrollView(
              key: const Key('curb-spot-filters'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: ParkRadarSpacing.xs,
              ),
              child: Row(
                children: [
                  for (final filter in filters)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ChoiceChip(
                        label: Text('${filter.label} · ${places[filter] ?? 0}'),
                        selected: filter == selected,
                        onSelected: (_) => onSelected(filter),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ParkRadarSpacing.sm,
                2,
                ParkRadarSpacing.sm,
                0,
              ),
              child: Text(
                caption ?? legend,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 10,
                  height: 1.2,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _euros(double amount) {
  final text = amount == amount.roundToDouble()
      ? amount.toStringAsFixed(0)
      : amount.toStringAsFixed(2).replaceAll('.', ',');
  return '$text €';
}

String _day(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/${date.year}';

/// Fiche d'un emplacement : ce qu'on peut y faire maintenant, son prix, où
/// il est, et d'où vient l'information.
class ParkSpotSheet extends StatelessWidget {
  const ParkSpotSheet({
    super.key,
    required this.spot,
    required this.now,
    this.vehicle = TariffVehicle.car,
    this.hasDisabledPermit = false,
    this.tariff,
    this.onGo,
    this.onPay,
  });

  final ParkingSpot spot;
  final DateTime now;
  final TariffVehicle vehicle;
  final bool hasDisabledPermit;

  /// Grille d'une zone tarifaire ; ignorée si la place est dans l'autre zone.
  final StreetParkingTariff? tariff;

  /// « Y aller » : guidage jusqu'à l'emplacement.
  final VoidCallback? onGo;

  /// « Payer » : proposé seulement quand la place est payante à cet instant.
  final VoidCallback? onPay;

  /// « Au niveau du 2 rue Amelot », « Rue Amelot », ou null.
  String? get _address {
    final street = spot.streetName;
    if (street == null) return null;
    final pretty = prettyStreetName(street);
    final number = spot.houseNumber;
    if (number == null) return pretty;
    return 'Au niveau du $number '
        '${pretty.substring(0, 1).toLowerCase()}${pretty.substring(1)}';
  }

  /// « 1 h : 6 € · 2 h : 12 € · 6 h : 75 € », ou null si la grille de la
  /// zone de la place n'est pas connue.
  String? get _ladder {
    final tariff = this.tariff;
    final zone = tariffZoneOfArrondissement(spot.arrondissement);
    if (tariff == null || zone == null || tariff.zone != zone) return null;
    final steps = <String>[
      for (final hours in const [1, 2, 6])
        if (tariff.costFor(Duration(hours: hours), vehicle: vehicle)
            case final cost?)
          '$hours h : ${_euros(cost)}',
    ];
    return steps.isEmpty ? null : steps.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final kind = curbSpotKind(spot);
    final status = curbSpotStatus(
      spot,
      now,
      vehicle: vehicle,
      hasDisabledPermit: hasDisabledPermit,
      tariff: tariff,
    );
    final tone = switch (status.access) {
      CurbSpotAccess.free => colors.success,
      CurbSpotAccess.paid => colors.info,
      CurbSpotAccess.conditional => colors.info,
      CurbSpotAccess.reserved => colors.warning,
    };
    final places = spot.capacity;
    final layout = curbSpotLayoutLabel(spot);
    final facts = [
      kind.label,
      if (places != null) '$places place${places > 1 ? 's' : ''}',
      ?layout,
    ].join(' · ');
    final isPaidKind =
        kind == CurbSpotKind.paidMixed ||
        kind == CurbSpotKind.paidVisitors ||
        (kind == CurbSpotKind.motorbike && vehicle == TariffVehicle.motorbike);
    final ladder = isPaidKind && !hasDisabledPermit ? _ladder : null;
    final surveyedAt = spot.surveyedAt ?? spot.sourceUpdatedAt;
    final notes = <String>[
      if (kind == CurbSpotKind.paidVisitors)
        'Voie rotative : pas de tarif résident.',
      if (kind == CurbSpotKind.paidMixed && spot.residentialZone != null)
        'Zone résidentielle ${spot.residentialZone}.',
      if (curbSpotIsOnMarket(spot))
        'La Ville rattache cet emplacement à un marché : les jours de '
            'marché, fiez-vous aux panneaux.',
    ];
    final canGo = onGo != null && status.access != CurbSpotAccess.reserved;

    return SafeArea(
      child: SingleChildScrollView(
        key: const Key('curb-spot-sheet'),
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
            DecoratedBox(
              decoration: BoxDecoration(
                color: tone.background,
                border: Border.all(color: tone.border),
                borderRadius: ParkRadarRadii.control,
              ),
              child: Padding(
                padding: const EdgeInsets.all(ParkRadarSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      status.headline,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: tone.foreground,
                      ),
                    ),
                    if (status.detail case final detail?)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          detail,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: tone.foreground,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: ParkRadarSpacing.sm),
            Text(
              facts,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (_address case final address?)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(address, style: theme.textTheme.bodyMedium),
              ),
            if (ladder != null)
              Padding(
                padding: const EdgeInsets.only(top: ParkRadarSpacing.xs),
                child: Text(
                  'Tarif visiteur en journée — $ladder',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            for (final note in notes)
              Padding(
                padding: const EdgeInsets.only(top: ParkRadarSpacing.xs),
                child: Text(note, style: theme.textTheme.bodyMedium),
              ),
            const SizedBox(height: ParkRadarSpacing.sm),
            Text(
              [
                'Inventaire Ville de Paris',
                if (surveyedAt != null) 'relevé du ${_day(surveyedAt)}',
                'la signalisation sur place prévaut',
              ].join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (canGo ||
                (onPay != null && status.access == CurbSpotAccess.paid))
              Padding(
                padding: const EdgeInsets.only(top: ParkRadarSpacing.sm),
                child: Wrap(
                  spacing: ParkRadarSpacing.xs,
                  runSpacing: ParkRadarSpacing.xs,
                  children: [
                    if (canGo)
                      FilledButton.icon(
                        onPressed: onGo,
                        icon: const Icon(Icons.navigation, size: 18),
                        label: const Text('Y aller'),
                      ),
                    if (onPay != null && status.access == CurbSpotAccess.paid)
                      OutlinedButton.icon(
                        onPressed: onPay,
                        icon: const Icon(Icons.euro, size: 18),
                        label: const Text('Payer'),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
