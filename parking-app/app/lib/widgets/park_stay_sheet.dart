import 'package:flutter/material.dart';

import '../controllers/stay_options.dart';
import '../design_system/design_system.dart';
import '../l10n/l10n.dart';
import '../models/parking_spot.dart';
import '../models/street_segment.dart';
import '../services/curb_spot_rules.dart';
import '../services/garage_summary.dart';
import '../services/street_names.dart';
import '../services/weekly_schedule.dart';
import 'park_curb_spots.dart';
import 'park_place_rows.dart';

/// « 2 h : parking 9 € · rue 12 € » : le moins cher d'abord.
String stayLine(StayOptions options) {
  final street = switch ((options.street, options.streetLimit)) {
    (final street?, _) =>
      street.price.isFree
          ? tr('rue gratuite')
          : tr('rue {price}', {'price': street.price.label}),
    (_, final limit?) => tr('rue {stay} au plus', {
      'stay': grammar.duration(limit.inMinutes),
    }),
    _ => null,
  };
  final garage = switch (options.garage) {
    final garage? =>
      garage.price.isFree
          ? tr('parking gratuit')
          : tr('parking {price}', {'price': garage.price.label}),
    null => null,
  };
  final isStreetFirst =
      options.street != null && options.isStreetCheaper != false;
  return tr('{stay}\u00A0: {offers}', {
    'stay': grammar.duration(options.stay.inMinutes),
    'offers': [
      if (isStreetFirst) ...[?street, ?garage] else ...[?garage, ?street],
    ].join(' · '),
  });
}

/// La réponse en une ligne, à toucher pour changer la durée.
class ParkStayLine extends StatelessWidget {
  const ParkStayLine({super.key, required this.options, required this.onTap});

  final StayOptions options;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = context.parkRadarColors.info;
    return Semantics(
      button: true,
      hint: tr('Changer la durée'),
      child: Material(
        color: tone.background,
        shape: RoundedRectangleBorder(
          borderRadius: ParkRadarRadii.control,
          side: BorderSide(color: tone.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: ParkRadarSizes.minimumTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: ParkRadarSpacing.sm,
                vertical: ParkRadarSpacing.xs,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.savings_outlined,
                    size: 20,
                    color: tone.foreground,
                  ),
                  const SizedBox(width: ParkRadarSpacing.xs),
                  Expanded(
                    child: Text(
                      stayLine(options),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: tone.foreground,
                      ),
                    ),
                  ),
                  Icon(Icons.expand_more, color: tone.foreground),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// « Combien de temps restez-vous ? » : le prix de chaque côté, durée par
/// durée.
class ParkStaySheet extends StatefulWidget {
  const ParkStaySheet({
    super.key,
    required this.options,
    required this.optionsFor,
    required this.arrival,
    required this.onChanged,
    required this.onOpenStreet,
    required this.onOpenGarage,
    required this.onGoToGarage,
  });

  final StayOptions options;

  /// Ce que donne une autre durée.
  final StayOptions? Function(Duration stay) optionsFor;

  /// Heure d'arrivée, au lieu.
  final DateTime arrival;
  final ValueChanged<Duration> onChanged;
  final ValueChanged<ParkingSpot> onOpenStreet;
  final ValueChanged<GarageSummary> onOpenGarage;
  final ValueChanged<GarageSummary> onGoToGarage;

  @override
  State<ParkStaySheet> createState() => _ParkStaySheetState();
}

class _ParkStaySheetState extends State<ParkStaySheet> {
  late var _options = widget.options;

  void _choose(Duration stay) {
    final options = widget.optionsFor(stay);
    if (options == null) return;
    setState(() => _options = options);
    widget.onChanged(stay);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final options = _options;
    final arrival = wallClock(widget.arrival);
    final rows = [?_street(options), ?_garage(options)];
    return SafeArea(
      child: SingleChildScrollView(
        key: const Key('stay-sheet'),
        padding: const EdgeInsets.fromLTRB(
          ParkRadarSpacing.md,
          0,
          ParkRadarSpacing.md,
          ParkRadarSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr('Combien de temps restez-vous\u00A0?'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 2),
            Text(
              tr('Arrivée à {from}, départ à {to}.', {
                'from': grammar.clock(arrival),
                'to': grammar.clock(arrival.add(options.stay)),
              }),
              style: muted,
            ),
            const SizedBox(height: ParkRadarSpacing.sm),
            Wrap(
              spacing: ParkRadarSpacing.xs,
              runSpacing: ParkRadarSpacing.xs,
              children: [
                for (final stay in StayOptions.choices)
                  ChoiceChip(
                    key: Key('stay-${stay.inHours}'),
                    label: Text(grammar.duration(stay.inMinutes)),
                    showCheckmark: false,
                    selected: stay == options.stay,
                    onSelected: (_) => _choose(stay),
                  ),
              ],
            ),
            const SizedBox(height: ParkRadarSpacing.xs),
            ...options.isStreetCheaper == false ? rows.reversed : rows,
            if (options.streetLimit case final limit?)
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: ParkRadarSpacing.xs,
                ),
                child: Text(
                  tr(
                    'Dans la rue, on ne peut pas rester aussi longtemps ici'
                    '\u00A0: {stay} au plus.',
                    {'stay': grammar.duration(limit.inMinutes)},
                  ),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            const SizedBox(height: ParkRadarSpacing.xs),
            Text(
              [
                if (options.street == null && options.streetLimit == null)
                  tr('Le prix de la rue n’est pas connu pour cette durée.'),
                if (options.garage == null)
                  tr(
                    'Aucun parking public proche ne publie un prix pour cette '
                    'durée.',
                  ),
                tr(
                  'Prix publiés, qui peuvent avoir changé\u00A0: le panneau et '
                  'la borne font foi. Une place dans la rue n’est jamais '
                  'garantie.',
                ),
              ].join(' '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget? _street(StayOptions options) {
    final street = options.street;
    if (street == null) return null;
    final name = prettyStreetName(
      street.spot.streetName ?? StreetSegment.unnamed,
    );
    return ParkStayRow.street(
      title: [
        shownName(name),
        if (street.spot.sideLabel case final side?) shownSide(side),
      ].join(' · '),
      color: curbSpotColor(
        CurbSpotKind.unknown,
        street.price.isFree ? CurbSpotAccess.free : CurbSpotAccess.paid,
        context.parkRadarColors,
      ),
      price: street.price.label,
      distanceMeters: street.distanceMeters,
      isCheapest: options.isStreetCheaper ?? false,
      onTap: () => widget.onOpenStreet(street.spot),
    );
  }

  Widget? _garage(StayOptions options) {
    final garage = options.garage;
    if (garage == null) return null;
    return ParkStayRow.garage(
      summary: garage.summary,
      price: garage.price.label,
      isCheapest: options.isStreetCheaper == false,
      onTap: () => widget.onOpenGarage(garage.summary),
      onGo: () => widget.onGoToGarage(garage.summary),
    );
  }
}
