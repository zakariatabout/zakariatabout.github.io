import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../controllers/street_options.dart';
import '../design_system/design_system.dart';
import '../models/city_insights.dart';
import '../services/curb_spot_rules.dart';
import '../services/garage_summary.dart';
import '../services/walking.dart';
import 'park_curb_spots.dart';
import 'park_motion.dart';

/// « 140 m · 3 min à pied » : la distance est mesurée à vol d'oiseau, la
/// durée estimée sur un trajet réel.
String walkLabel(double meters) => tr(
  '{distance} · {minutes}\u00A0min à pied',
  {'distance': formatDistance(meters), 'minutes': walkMinutes(meters)},
);

/// Flèche en fin de ligne : partir tout de suite, sans ouvrir la fiche.
class ParkGoButton extends StatelessWidget {
  const ParkGoButton({super.key, required this.onPressed, this.tooltip});

  final VoidCallback onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final brand = context.parkRadarColors.brand;
    return ParkPress(
      depth: 0.1,
      child: IconButton.filledTonal(
        onPressed: onPressed,
        tooltip: tooltip,
        style: IconButton.styleFrom(
          backgroundColor: brand.withValues(alpha: 0.12),
          foregroundColor: brand,
        ),
        icon: const Icon(Icons.navigation, size: 20),
      ),
    );
  }
}

/// Ligne d'un lieu où se garer : vignette, nom, ce qu'on y trouve, distance.
class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    required this.leading,
    required this.title,
    required this.primary,
    required this.secondary,
    required this.semanticLabel,
    this.primaryColor,
    this.onTap,
    this.onGo,
    this.goTooltip,
  });

  final Widget leading;
  final String title;

  /// Ce qui décide : « Gratuit jusqu’à 20 h », « 132 places libres ».
  final String? primary;
  final Color? primaryColor;
  final String secondary;
  final String semanticLabel;
  final VoidCallback? onTap;
  final VoidCallback? onGo;
  final String? goTooltip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final lines = ParkRadarBreakpoints.linesFor(context, 2);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: onTap != null,
            onTap: onTap,
            label: semanticLabel,
            child: ExcludeSemantics(
              child: InkWell(
                onTap: onTap,
                borderRadius: ParkRadarRadii.control,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      leading,
                      const SizedBox(width: ParkRadarSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              // Le nom est ce qu'on cherchera des yeux sur
                              // place : le couper n'aide pas.
                              maxLines: lines,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                                height: 1.25,
                              ),
                            ),
                            if (primary case final primary?)
                              Text(
                                primary,
                                maxLines: lines,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  height: 1.3,
                                  color: primaryColor,
                                ),
                              ),
                            Text(
                              secondary,
                              maxLines: lines,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: muted,
                                height: 1.35,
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
        if (onGo case final onGo?)
          ParkGoButton(onPressed: onGo, tooltip: goTooltip)
        else if (onTap != null)
          Icon(Icons.chevron_right, color: muted),
      ],
    );
  }
}

/// Vignette ronde numérotée : le même numéro que sur la carte, ou « 1-2 »
/// pour une rue qui en porte plusieurs.
class ParkStepBadge extends StatelessWidget {
  const ParkStepBadge({
    super.key,
    required this.step,
    required this.color,
    this.lastStep,
    this.size = 32,
  });

  final int step;
  final int? lastStep;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final onColor =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : const Color(0xFF0D0E0F);
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.1),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          [step, ?lastStep].join('-'),
          style: TextStyle(
            fontSize: size * 0.45,
            height: 1,
            fontWeight: FontWeight.w800,
            color: onColor,
          ),
        ),
      ),
    );
  }
}

/// Une rue où se garer.
class ParkStreetRow extends StatelessWidget {
  const ParkStreetRow({
    super.key,
    required this.option,
    required this.color,
    this.onTap,
  });

  final StreetOption option;

  /// Couleur de son numéro sur la carte.
  final Color color;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.parkRadarColors;
    final status = option.status;
    final vacant = option.vacantPlaces;
    final places = option.places;
    final count = places < 1
        ? null
        : trCount(places, '{count} place', '{count} places', {
            if (option.arePlacesEstimated) 'count': '≈ $places',
          });
    final primary = vacant != null && vacant > 0
        ? trCount(vacant, '{count} place libre', '{count} places libres')
        : option.ruleLabel;
    final secondary = [
      if ((vacant ?? 0) > 0) ?status?.headline,
      ?count,
      if (vacant == 0) tr('aucune vue libre'),
      walkLabel(option.distanceMeters),
    ].join(' · ');
    final title = [
      shownName(option.name),
      if (option.side case final side?) shownSide(side),
    ].join(' · ');
    return _PlaceRow(
      leading: switch (option.step) {
        final step? => ParkStepBadge(
          step: step,
          lastStep: option.lastStep,
          color: color,
        ),
        null => _StreetDot(color: color),
      },
      title: title,
      primary: primary,
      primaryColor: vacant != null && vacant > 0
          ? colors.success.foreground
          : status == null
          ? null
          : curbSpotColor(CurbSpotKind.unknown, status.access, colors),
      secondary: secondary,
      semanticLabel: [
        if (option.step case final step?)
          switch (option.lastStep) {
            final last? => tr('Étapes {step} à {last}', {
              'step': step,
              'last': last,
            }),
            null => tr('Étape {step}', {'step': step}),
          },
        title,
        ?primary,
        secondary,
      ].join(', '),
      onTap: onTap,
    );
  }
}

/// Vignette d'une rue hors tour : son trait sur la carte.
class _StreetDot extends StatelessWidget {
  const _StreetDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 32,
    height: 32,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      shape: BoxShape.circle,
    ),
    child: Container(
      width: 16,
      height: 5,
      decoration: BoxDecoration(
        color: color,
        borderRadius: ParkRadarRadii.pill,
      ),
    ),
  );
}

/// Un parking, avec ce qui aide à choisir : places libres, prix, distance.
class ParkGarageRow extends StatelessWidget {
  const ParkGarageRow({
    super.key,
    required this.summary,
    required this.now,
    this.onTap,
    this.onGo,
  });

  final GarageSummary summary;
  final DateTime now;
  final VoidCallback? onTap;
  final VoidCallback? onGo;

  @override
  Widget build(BuildContext context) {
    final colors = context.parkRadarColors;
    final garage = summary.garage;
    final availability = summary.availability;
    final isFree = (summary.freeSpaces ?? 0) > 0;
    final primary = [?availability, ?summary.price].join(' · ');
    final secondary = [
      walkLabel(summary.distanceMeters),
      if (summary.liveAsOf case final asOf?)
        liveAgeLabel(asOf, now)
      else if (summary.kindLabel case final kind?
          when !(garage.description?.saysKind ?? false) &&
              !garage.name.toLowerCase().contains(kind))
        kind,
      if (summary.isUsable && !garage.isPublic) tr('accès à vérifier'),
    ].join(' · ');
    return _PlaceRow(
      leading: ParkGarageBadge(isUsable: summary.isUsable),
      title: garage.name,
      primary: primary.isEmpty ? tr('Tarif non publié') : primary,
      primaryColor: !summary.isUsable
          ? colors.danger.foreground
          : isFree || summary.isFree
          ? colors.success.foreground
          : null,
      secondary: secondary,
      semanticLabel: [
        spokenGarageName(garage),
        primary.isEmpty ? tr('Tarif non publié') : primary,
        secondary,
      ].join(', '),
      onTap: onTap,
      onGo: summary.isUsable ? onGo : null,
      goTooltip: goToGarageLabel(garage),
    );
  }
}

/// Ce que coûte un séjour : dans une rue, ou dans un parking.
class ParkStayRow extends StatelessWidget {
  const ParkStayRow.street({
    super.key,
    required String this.title,
    required Color this.color,
    required this.price,
    required this.distanceMeters,
    this.isCheapest = false,
    this.onTap,
  }) : garage = null,
       onGo = null;

  ParkStayRow.garage({
    super.key,
    required GarageSummary summary,
    required this.price,
    this.isCheapest = false,
    this.onTap,
    this.onGo,
  }) : garage = summary.garage,
       distanceMeters = summary.distanceMeters,
       title = null,
       color = null;

  /// La rue, et son côté.
  final String? title;

  /// Couleur de la rue sur la carte.
  final Color? color;
  final ParkingGarage? garage;

  /// « 12 € », « Gratuit ».
  final String price;
  final double distanceMeters;
  final bool isCheapest;
  final VoidCallback? onTap;
  final VoidCallback? onGo;

  @override
  Widget build(BuildContext context) {
    final garage = this.garage;
    final primary = isCheapest
        ? tr('{price} · le moins cher', {'price': price})
        : price;
    final secondary = walkLabel(distanceMeters);
    return _PlaceRow(
      leading: garage == null
          ? _StreetDot(color: color!)
          : const ParkGarageBadge(isUsable: true),
      title: garage?.name ?? title!,
      primary: primary,
      primaryColor: isCheapest
          ? context.parkRadarColors.success.foreground
          : null,
      secondary: secondary,
      semanticLabel: [
        if (garage == null) title! else spokenGarageName(garage),
        primary,
        secondary,
      ].join(', '),
      onTap: onTap,
      onGo: onGo,
      goTooltip: garage == null ? null : goToGarageLabel(garage),
    );
  }
}

/// Le « P » d'un parking : bleu s'il est utilisable, gris sinon.
class ParkGarageBadge extends StatelessWidget {
  const ParkGarageBadge({super.key, required this.isUsable, this.size = 32});

  final bool isUsable;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.parkRadarColors;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isUsable
            ? const Color(0xFF1D4ED8)
            : colors.neutral.foreground.withValues(alpha: 0.55),
        borderRadius: BorderRadius.all(Radius.circular(size * 0.28)),
      ),
      child: Text(
        'P',
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.56,
          height: 1,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Une station de recharge.
class ParkChargingRow extends StatelessWidget {
  const ParkChargingRow({
    super.key,
    required this.station,
    required this.distanceMeters,
    this.onTap,
    this.onGo,
  });

  final ChargingStation station;
  final double distanceMeters;
  final VoidCallback? onTap;
  final VoidCallback? onGo;

  @override
  Widget build(BuildContext context) {
    final colors = context.parkRadarColors;
    final total = station.totalPoints;
    final free = station.availablePoints;
    final primary = station.hasLiveStatus
        ? [
            trCount(
              free,
              '{count} libre sur {total}',
              '{count} libres sur {total}',
              {'total': total},
            ),
            if (station.unavailablePoints > 0)
              tr('{count} hors service', {'count': station.unavailablePoints}),
          ].join(' · ')
        : [
            ?station.operatorName,
            if (total > 0)
              trCount(
                total,
                '{count} point de charge',
                '{count} points de charge',
              ),
            if (station.maxPowerKw case final power?) '${_kilowatts(power)} kW',
          ].join(' · ');
    final secondary = [
      walkLabel(distanceMeters),
      if (station.connectors.isNotEmpty) station.connectorLabels.join(', '),
    ].join(' · ');
    final isOpen = station.hasLiveStatus && station.hasAvailablePoint;
    return _PlaceRow(
      leading: Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: station.hasLiveStatus && !station.hasAvailablePoint
              ? colors.neutral.foreground.withValues(alpha: 0.55)
              : const Color(0xFF15803D),
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.bolt, size: 20, color: Colors.white),
      ),
      title: station.address,
      primary: primary.isEmpty ? null : primary,
      primaryColor: isOpen ? colors.success.foreground : null,
      secondary: secondary,
      semanticLabel: [
        tr('Borne {address}', {'address': station.address}),
        if (primary.isNotEmpty) primary,
        secondary,
      ].join(', '),
      onTap: onTap,
      onGo: onGo,
      goTooltip: tr('Aller à {address}', {'address': station.address}),
    );
  }

  static String _kilowatts(double power) => power == power.roundToDouble()
      ? '${power.round()}'
      : power.toStringAsFixed(1).replaceAll('.', ',');
}
