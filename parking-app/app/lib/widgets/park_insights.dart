import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../design_system/design_system.dart';
import '../models/city_insights.dart';
import '../services/paris_parking_rules.dart';

/// Rubriques des données de quartier affichées autour d'une destination.
enum InsightSection {
  tariff,
  garages,
  charging,
  roadworks,
  markets,
  restrictions,
}

/// « 6 € », « 4,40 € » : montant à la française, sans décimales inutiles.
String formatEuros(double amount) {
  final rounded = (amount * 100).round() / 100;
  final text = rounded == rounded.roundToDouble()
      ? rounded.round().toString()
      : rounded.toStringAsFixed(2).replaceAll('.', ',');
  return '$text €';
}

/// « 350 m », « 1,2 km ».
String formatWalkDistance(double meters) {
  if (meters < 1000) return '${(meters / 10).round() * 10} m';
  return '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
}

const _weekdayNames = [
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
];

/// « 20 h », « demain 9 h », « lundi 9 h ». Le jour même, l'heure seule
/// suffit ; [sameDayPrefix] permet d'écrire « aujourd’hui 7 h » quand la
/// phrase l'exige.
String formatRelativeHour(
  DateTime moment,
  DateTime now, {
  String sameDayPrefix = '',
}) {
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(moment.year, moment.month, moment.day);
  final offset = day.difference(today).inDays;
  final hour = moment.minute == 0
      ? '${moment.hour} h'
      : '${moment.hour} h ${moment.minute.toString().padLeft(2, '0')}';
  final prefix = switch (offset) {
    0 => sameDayPrefix,
    1 => 'demain ',
    _ => '${_weekdayNames[moment.weekday - 1]} ',
  };
  return '$prefix$hour';
}

/// Coût estimé d'un séjour visiteur commençant à [arrival] : seule la partie
/// qui tombe en plage payante est facturée. Null si la grille ne couvre pas
/// la durée (au-delà de 6 h) ou si le tarif est inconnu.
double? estimateStreetCost(
  StreetParkingTariff tariff,
  DateTime arrival,
  Duration stay, {
  TariffVehicle vehicle = TariffVehicle.car,
}) {
  final paid = ParisStreetParkingRules.paidDurationWithin(arrival, stay);
  if (paid == Duration.zero) return 0;
  return tariff.costFor(
    paid,
    vehicle: vehicle,
    saturday: arrival.weekday == DateTime.saturday,
  );
}

/// Rangée de pastilles « infos quartier » : une pastille par donnée
/// réellement disponible, rien quand il n'y a rien à dire.
class ParkInsightChips extends StatelessWidget {
  const ParkInsightChips({
    super.key,
    required this.insights,
    required this.loading,
    required this.destination,
    required this.nowParis,
    required this.onOpen,
    this.vehicle = TariffVehicle.car,
    this.hasDisabledPermit = false,
  });

  /// Titulaire d'une CMI « stationnement » : la voirie est gratuite.
  final bool hasDisabledPermit;

  /// Véhicule de l'utilisateur : détermine le tarif horaire affiché.
  final TariffVehicle vehicle;
  final CityInsights? insights;
  final bool loading;
  final LatLng destination;

  /// Heure murale de Paris (les règles horaires s'y appliquent).
  final DateTime nowParis;
  final ValueChanged<InsightSection> onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.parkRadarColors;
    final data = insights;
    final chips = <Widget>[];

    if (data != null) {
      final tariff = data.tariff;
      if (tariff != null) {
        final paid = ParisStreetParkingRules.isPaidAt(nowParis);
        final rates = tariff.hourlyRates(
          vehicle: vehicle,
          saturday: nowParis.weekday == DateTime.saturday,
        );
        chips.add(
          hasDisabledPermit
              ? _InsightChip(
                  icon: Icons.accessible,
                  label: 'Gratuit avec votre carte',
                  tone: colors.success,
                  onTap: () => onOpen(InsightSection.tariff),
                )
              : _InsightChip(
                  icon: paid ? Icons.euro : Icons.check_circle_outline,
                  label: paid && rates.isNotEmpty
                      ? '${formatEuros(rates.first)}/h · zone ${tariff.zone}'
                      : 'Gratuit jusqu’à '
                            '${formatRelativeHour(ParisStreetParkingRules.nextChange(nowParis), nowParis)}',
                  tone: paid ? colors.info : colors.success,
                  onTap: () => onOpen(InsightSection.tariff),
                ),
        );
      }

      // Le plus proche d'abord : sa distance et son prix sont ce qui aide à
      // décider (« je tente la rue, ou je vais directement au parking ? »).
      final nearest = data.nearestPublicGarage(destination);
      if (nearest != null) {
        final price = nearest.price1h;
        chips.add(
          _InsightChip(
            icon: Icons.local_parking,
            label:
                'Parking couvert à '
                '${formatWalkDistance(nearest.distanceTo(destination))}'
                '${price == null ? '' : ' · ${formatEuros(price)}/h'}',
            tone: colors.info,
            onTap: () => onOpen(InsightSection.garages),
          ),
        );
      }

      if (data.chargingStations.isNotEmpty) {
        final free = data.availableChargingPoints;
        chips.add(
          _InsightChip(
            icon: Icons.ev_station,
            label: free == 0
                ? 'Bornes occupées'
                : '$free borne${free > 1 ? 's' : ''} libre${free > 1 ? 's' : ''}',
            tone: free == 0 ? colors.neutral : colors.success,
            onTap: () => onOpen(InsightSection.charging),
          ),
        );
      }

      if (data.roadworks.isNotEmpty) {
        final closed = data.roadworks.any((work) => work.isRoadClosed);
        final count = data.roadworks.length;
        chips.add(
          _InsightChip(
            icon: Icons.construction,
            label: closed
                ? 'Rue barrée à proximité'
                : '$count chantier${count > 1 ? 's' : ''}',
            tone: closed ? colors.danger : colors.warning,
            onTap: () => onOpen(InsightSection.roadworks),
          ),
        );
      }

      final market = nextMarketSession(data.markets, nowParis);
      if (market != null) {
        chips.add(
          _InsightChip(
            icon: Icons.storefront,
            label: market.session.isOngoingAt(nowParis)
                ? 'Marché en cours'
                : 'Marché ${formatRelativeHour(market.session.start, nowParis, sameDayPrefix: 'aujourd’hui ')}',
            tone: colors.warning,
            onTap: () => onOpen(InsightSection.markets),
          ),
        );
      }

      if (data.restrictedZones.isNotEmpty) {
        final zone = data.restrictedZones.first;
        chips.add(
          _InsightChip(
            icon: Icons.do_not_disturb_on_outlined,
            label: zone.kind == RestrictedZoneKind.limitedTraffic
                ? 'Zone à trafic limité'
                : 'Paris Respire',
            tone: colors.warning,
            onTap: () => onOpen(InsightSection.restrictions),
          ),
        );
      }
    }

    if (chips.isEmpty) {
      if (!loading) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: ParkRadarSpacing.sm),
        child: Row(
          children: [
            const SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: ParkRadarSpacing.xs),
            Text(
              'Infos du quartier…',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: ParkRadarSpacing.sm),
      child: SingleChildScrollView(
        key: const Key('insight-chips'),
        scrollDirection: Axis.horizontal,
        // Déborde jusqu'aux bords de la feuille : on voit qu'il y en a
        // d'autres à faire défiler.
        clipBehavior: Clip.none,
        child: Row(
          children: [
            for (final (index, chip) in chips.indexed) ...[
              if (index > 0) const SizedBox(width: ParkRadarSpacing.xs),
              chip,
            ],
          ],
        ),
      ),
    );
  }
}

/// Prochain marché (en cours ou dans les 36 h) parmi [markets].
({StreetMarket market, MarketSession session})? nextMarketSession(
  List<StreetMarket> markets,
  DateTime nowParis,
) {
  ({StreetMarket market, MarketSession session})? best;
  for (final market in markets) {
    final session = market.nextSession(nowParis);
    if (session == null) continue;
    if (session.start.difference(nowParis) > const Duration(hours: 36)) {
      continue;
    }
    if (best == null || session.start.isBefore(best.session.start)) {
      best = (market: market, session: session);
    }
  }
  return best;
}

class _InsightChip extends StatelessWidget {
  const _InsightChip({
    required this.icon,
    required this.label,
    required this.tone,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final ParkRadarTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: ExcludeSemantics(
        child: Material(
          color: tone.background,
          shape: StadiumBorder(side: BorderSide(color: tone.border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 17, color: tone.foreground),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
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
    );
  }
}

/// Feuille de détail d'une rubrique de données de quartier.
///
/// [onNavigateToGarage] lance un guidage direct vers un parking couvert ;
/// [onDemoToGarage], s'il est fourni, en rejoue la démonstration.
class ParkInsightSheet extends StatelessWidget {
  const ParkInsightSheet({
    super.key,
    required this.section,
    required this.insights,
    required this.destination,
    required this.nowParis,
    this.vehicle = TariffVehicle.car,
    this.hasDisabledPermit = false,
    this.onNavigateToGarage,
    this.onDemoToGarage,
    this.onOpenLink,
  });

  /// Véhicule de l'utilisateur : la grille de coûts est calculée pour lui.
  final TariffVehicle vehicle;

  /// Titulaire d'une CMI « stationnement » : la voirie est gratuite, la
  /// grille visiteur n'est montrée qu'à titre indicatif.
  final bool hasDisabledPermit;

  final InsightSection section;
  final CityInsights insights;
  final LatLng destination;
  final DateTime nowParis;
  final ValueChanged<ParkingGarage>? onNavigateToGarage;
  final ValueChanged<ParkingGarage>? onDemoToGarage;
  final ValueChanged<String>? onOpenLink;

  @override
  Widget build(BuildContext context) {
    final (title, children) = switch (section) {
      InsightSection.tariff => _tariff(context),
      InsightSection.garages => _garages(context),
      InsightSection.charging => _charging(context),
      InsightSection.roadworks => _roadworks(context),
      InsightSection.markets => _markets(context),
      InsightSection.restrictions => _restrictions(context),
    };
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: ListView(
          key: Key('insight-sheet-${section.name}'),
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            ParkRadarSpacing.md,
            0,
            ParkRadarSpacing.md,
            ParkRadarSpacing.lg,
          ),
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: ParkRadarSpacing.sm),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _note(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: ParkRadarSpacing.sm),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  Widget _row(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        Text(
          value,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );

  // ── Tarif en voirie ──────────────────────────────────────────────────────

  (String, List<Widget>) _tariff(BuildContext context) {
    final tariff = insights.tariff!;
    final colors = context.parkRadarColors;
    final paid = ParisStreetParkingRules.isPaidAt(nowParis);
    final change = ParisStreetParkingRules.nextChange(nowParis);
    final tone = paid ? colors.info : colors.success;
    final sector = insights.residentialSector;
    final meter = insights.meters.isEmpty ? null : insights.meters.first;

    return (
      'Stationnement en voirie · zone ${tariff.zone}',
      [
        DecoratedBox(
          decoration: BoxDecoration(
            color: tone.background,
            border: Border.all(color: tone.border),
            borderRadius: ParkRadarRadii.control,
          ),
          child: Padding(
            padding: const EdgeInsets.all(ParkRadarSpacing.sm),
            child: Text(
              paid
                  ? 'Payant en ce moment, jusqu’à '
                        '${formatRelativeHour(change, nowParis)}.'
                  : 'Gratuit en ce moment. Payant à partir de '
                        '${formatRelativeHour(change, nowParis)}.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: tone.foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        if (hasDisabledPermit) ...[
          const SizedBox(height: ParkRadarSpacing.sm),
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.success.background,
              border: Border.all(color: colors.success.border),
              borderRadius: ParkRadarRadii.control,
            ),
            child: Padding(
              padding: const EdgeInsets.all(ParkRadarSpacing.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.accessible,
                    size: 20,
                    color: colors.success.foreground,
                  ),
                  const SizedBox(width: ParkRadarSpacing.xs),
                  Expanded(
                    child: Text(
                      ParisStreetParkingRules.disabledPermitNotice,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.success.foreground,
                      ),
                    ),
                  ),
                  if (onOpenLink != null)
                    IconButton(
                      tooltip: 'Règles officielles',
                      icon: const Icon(Icons.open_in_new),
                      onPressed: () => onOpenLink!(
                        ParisStreetParkingRules.disabledPermitSourceUrl,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: ParkRadarSpacing.sm),
        Text(
          hasDisabledPermit
              ? 'Tarif visiteur sans carte, à titre indicatif'
              : 'Si vous vous garez maintenant (${switch (vehicle) {
                  TariffVehicle.car => 'voiture',
                  TariffVehicle.motorbike => 'deux-roues motorisé',
                  TariffVehicle.heavy => 'véhicule lourd',
                }}, tarif visiteur)',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        for (final hours in const [1, 2, 3, 4, 6])
          if (estimateStreetCost(
                tariff,
                nowParis,
                Duration(hours: hours),
                vehicle: vehicle,
              )
              case final cost?)
            _row(
              context,
              '$hours h',
              cost == 0 ? 'gratuit' : formatEuros(cost),
            ),
        if (paid &&
            ParisStreetParkingRules.paidDurationWithin(
                  nowParis,
                  ParisStreetParkingRules.maxVisitorDuration,
                ) <
                ParisStreetParkingRules.maxVisitorDuration)
          _note(
            context,
            'Le stationnement redevient gratuit à 20 h : seules les heures '
            'payantes sont comptées.',
          ),
        const Divider(height: ParkRadarSpacing.lg),
        if (tariff.hourlyMotorbikeWeekday.isNotEmpty)
          _row(
            context,
            'Deux-roues motorisé, 1re heure',
            formatEuros(tariff.hourlyMotorbikeWeekday.first),
          ),
        if (tariff.hourlyHeavyVehicle.isNotEmpty)
          _row(
            context,
            'Véhicule lourd, 1re heure',
            formatEuros(tariff.hourlyHeavyVehicle.first),
          ),
        _row(context, 'Durée maximale au même emplacement', '6 h'),
        if (sector != null) _row(context, 'Secteur résidentiel', sector),
        if (meter != null)
          _row(
            context,
            'Horodateur à ${formatWalkDistance(meter.distanceTo(destination))}',
            meter.paymentModes.isEmpty ? '—' : meter.paymentLabel,
          ),
        _note(
          context,
          'Payant du lundi au samedi de 9 h à 20 h, hors dimanches et jours '
          'fériés (Ville de Paris). Tarifs issus du jeu de données « zones '
          'tarifaires » ; les horodateurs proviennent d’un relevé de 2024. '
          'Le prix affiché sur place ou dans l’application de paiement fait '
          'foi.',
        ),
      ],
    );
  }

  // ── Parkings couverts ────────────────────────────────────────────────────

  (String, List<Widget>) _garages(BuildContext context) {
    final garages = insights.garagesByDistance(destination);
    return (
      'Parkings couverts à proximité',
      [
        for (final garage in garages)
          _GarageTile(
            garage: garage,
            distanceMeters: garage.distanceTo(destination),
            onNavigate: onNavigateToGarage == null
                ? null
                : () => onNavigateToGarage!(garage),
            onDemo: onDemoToGarage == null
                ? null
                : () => onDemoToGarage!(garage),
            onOpenLink: onOpenLink,
          ),
        _note(
          context,
          'Parkings ouverts au public recensés par la Ville de Paris. Les '
          'tarifs et horaires sont ceux publiés par les exploitants : ils '
          'peuvent avoir changé. Le nombre de places libres n’est pas '
          'publié.',
        ),
      ],
    );
  }

  // ── Bornes de recharge ───────────────────────────────────────────────────

  (String, List<Widget>) _charging(BuildContext context) {
    final colors = context.parkRadarColors;
    final stations = [...insights.chargingStations]
      ..sort(
        (a, b) =>
            a.distanceTo(destination).compareTo(b.distanceTo(destination)),
      );
    return (
      'Bornes de recharge Belib’',
      [
        for (final station in stations)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.ev_station,
              color: station.hasAvailablePoint
                  ? colors.success.foreground
                  : colors.neutral.foreground,
            ),
            title: Text(station.address),
            subtitle: Text(
              '${station.availablePoints} libre'
              '${station.availablePoints > 1 ? 's' : ''} sur '
              '${station.totalPoints} · '
              'à ${formatWalkDistance(station.distanceTo(destination))}'
              '${station.unavailablePoints > 0 ? ' · ${station.unavailablePoints} hors service' : ''}',
            ),
          ),
        _note(
          context,
          'Disponibilité en temps réel publiée par la Ville de Paris. Une '
          'borne libre peut être prise avant votre arrivée.',
        ),
      ],
    );
  }

  // ── Travaux ──────────────────────────────────────────────────────────────

  (String, List<Widget>) _roadworks(BuildContext context) {
    final colors = context.parkRadarColors;
    return (
      'Travaux perturbant la circulation',
      [
        for (final work in insights.roadworks)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.construction,
              color: work.isRoadClosed
                  ? colors.danger.foreground
                  : colors.warning.foreground,
            ),
            title: Text(work.streets),
            subtitle: Text(
              [
                ?work.impactLabel,
                ?work.impactDetail,
                if (work.endDate != null) 'jusqu’au ${_date(work.endDate!)}',
                'à ${formatWalkDistance(work.distanceTo(destination))}',
              ].join(' · '),
            ),
          ),
        _note(
          context,
          'Chantiers déclarés « perturbants » par la Ville de Paris. '
          'L’itinéraire ParkRadar ne les contourne pas automatiquement.',
        ),
      ],
    );
  }

  // ── Marchés ──────────────────────────────────────────────────────────────

  (String, List<Widget>) _markets(BuildContext context) {
    return (
      'Marchés découverts',
      [
        for (final market in insights.markets)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.storefront),
            title: Text(market.name),
            subtitle: Text(
              [
                ?market.daysLabel,
                if (market.nextSession(nowParis) case final session?)
                  session.isOngoingAt(nowParis)
                      ? 'en cours jusqu’à '
                            '${formatRelativeHour(session.end, nowParis)}'
                      : 'prochain : '
                            '${formatRelativeHour(session.start, nowParis)}',
                ?market.locationText,
              ].join(' · '),
            ),
          ),
        _note(
          context,
          'Les jours de marché, le stationnement peut être interdit sur '
          'l’emprise et autour : fiez-vous aux panneaux, pas à la carte.',
        ),
      ],
    );
  }

  // ── Restrictions de circulation ──────────────────────────────────────────

  (String, List<Widget>) _restrictions(BuildContext context) {
    return (
      'Circulation restreinte',
      [
        for (final zone in insights.restrictedZones)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.do_not_disturb_on_outlined),
            title: Text(zone.name),
            subtitle: Text(zone.summary),
            trailing: zone.url == null || onOpenLink == null
                ? null
                : IconButton(
                    tooltip: 'Ouvrir le document officiel',
                    icon: const Icon(Icons.open_in_new),
                    onPressed: () => onOpenLink!(zone.url!),
                  ),
          ),
        _note(
          context,
          'Votre destination se trouve dans un périmètre où la circulation '
          'est encadrée par la Ville de Paris. Consultez le document '
          'officiel pour savoir qui peut y entrer et quand.',
        ),
      ],
    );
  }

  static String _date(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';
}

class _GarageTile extends StatelessWidget {
  const _GarageTile({
    required this.garage,
    required this.distanceMeters,
    this.onNavigate,
    this.onDemo,
    this.onOpenLink,
  });

  final ParkingGarage garage;
  final double distanceMeters;
  final VoidCallback? onNavigate;
  final VoidCallback? onDemo;
  final ValueChanged<String>? onOpenLink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final facts = <String>[
      'à ${formatWalkDistance(distanceMeters)}',
      if (garage.totalSpaces != null) '${garage.totalSpaces} places',
      if (garage.price1h != null) '1 h : ${formatEuros(garage.price1h!)}',
      if (garage.price24h != null) '24 h : ${formatEuros(garage.price24h!)}',
      ?garage.hoursLabel,
      if (garage.heightLimitCm != null)
        'hauteur ${(garage.heightLimitCm! / 100).toStringAsFixed(2).replaceAll('.', ',')} m',
      if ((garage.pmrSpaces ?? 0) > 0) '${garage.pmrSpaces} places PMR',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: ParkRadarSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.local_parking, size: 20),
              const SizedBox(width: ParkRadarSpacing.xs),
              Expanded(
                child: Text(
                  garage.name,
                  style: theme.textTheme.titleMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (garage.url != null && onOpenLink != null)
                IconButton(
                  tooltip: 'Site de l’exploitant',
                  icon: const Icon(Icons.open_in_new),
                  onPressed: () => onOpenLink!(garage.url!),
                ),
            ],
          ),
          if (garage.address != null)
            Text(garage.address!, style: theme.textTheme.bodySmall),
          const SizedBox(height: 2),
          Text(facts.join(' · '), style: theme.textTheme.bodyMedium),
          const SizedBox(height: ParkRadarSpacing.xs),
          Row(
            children: [
              if (onNavigate != null)
                FilledButton.tonalIcon(
                  onPressed: onNavigate,
                  icon: const Icon(Icons.navigation, size: 18),
                  label: const Text('Y aller'),
                ),
              if (onDemo != null) ...[
                const SizedBox(width: ParkRadarSpacing.xs),
                TextButton.icon(
                  onPressed: onDemo,
                  icon: const Icon(Icons.play_circle_outline, size: 18),
                  label: const Text('Démo'),
                ),
              ],
            ],
          ),
          const Divider(height: ParkRadarSpacing.lg),
        ],
      ),
    );
  }
}
