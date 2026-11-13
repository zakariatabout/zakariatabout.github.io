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
      final nearest = announcedGarage(data, destination, vehicle: vehicle);
      if (nearest != null) {
        final price = nearest.priceAt(
          const Duration(hours: 1),
          moto: vehicle == TariffVehicle.motorbike,
        );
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

/// Détour accepté, en mètres, pour annoncer un parking dont le tarif est
/// publié plutôt que le parking le plus proche qui n'en publie pas.
const double pricedGarageDetourMeters = 300;

/// Parking couvert annoncé par la pastille « Parking couvert à … ».
///
/// Seuls les parkings ouverts au public de passage sont candidats : jamais
/// un parc « abonnés uniquement » ni « réservé aux clients ». C'est le plus
/// proche de [destination] ; toutefois, s'il ne publie aucun tarif pour
/// [vehicle] (cas des parkings privés relevés dans OpenStreetMap) et qu'un
/// autre en publie un à moins de [pricedGarageDetourMeters] de plus, c'est
/// ce dernier qui est annoncé : distance ET prix aident à décider. Tous
/// restent listés, du plus proche au plus éloigné, dans la feuille.
ParkingGarage? announcedGarage(
  CityInsights insights,
  LatLng destination, {
  TariffVehicle vehicle = TariffVehicle.car,
}) {
  final garages = insights.garagesByDistance(destination);
  if (garages.isEmpty) return null;
  final nearest = garages.first;
  final moto = vehicle == TariffVehicle.motorbike;
  const oneHour = Duration(hours: 1);
  final limit = nearest.distanceTo(destination) + pricedGarageDetourMeters;
  for (final garage in garages) {
    if (garage.distanceTo(destination) > limit) break;
    if (garage.priceAt(oneHour, moto: moto) != null) return garage;
  }
  return nearest;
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
/// [onDemoToGarage], s'il est fourni, en rejoue la démonstration ;
/// [onOpenLink] ouvre une page officielle ou le site d'un exploitant de
/// parking (sans lui, le bouton « Site de l'exploitant » n'apparaît pas).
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
    // Tous les parkings, abonnés compris : ceux qu'un visiteur de passage ne
    // peut pas utiliser sont listés à part et étiquetés, jamais mêlés aux
    // autres. Les vélostations (aucune place voiture ni moto) sont omises.
    final garages = [
      for (final garage in insights.garagesByDistance(
        destination,
        publicOnly: false,
      ))
        if (garage.hasMotorVehicleSpaces) garage,
    ];
    final open = [
      for (final garage in garages)
        if (garage.isPublic) garage,
    ];
    final restricted = [
      for (final garage in garages)
        if (!garage.isPublic) garage,
    ];
    final cityLoaded = insights.isAvailable(CityDataSource.garages);
    final osmLoaded = insights.isAvailable(CityDataSource.osmGarages);
    Widget tile(ParkingGarage garage) => _GarageTile(
      garage: garage,
      distanceMeters: garage.distanceTo(destination),
      vehicle: vehicle,
      hasDisabledPermit: hasDisabledPermit,
      onNavigate: onNavigateToGarage == null
          ? null
          : () => onNavigateToGarage!(garage),
      onDemo: onDemoToGarage == null ? null : () => onDemoToGarage!(garage),
      onOpenLink: onOpenLink,
    );
    return (
      'Parkings couverts à proximité',
      [
        if (open.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: ParkRadarSpacing.sm),
            child: Text(
              'Aucun parking couvert ouvert au public de passage recensé à '
              'proximité.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        for (final garage in open) tile(garage),
        if (restricted.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: ParkRadarSpacing.xs),
            child: Text(
              'Accès réservé ou à vérifier',
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
          for (final garage in restricted) tile(garage),
        ],
        // Une source en panne laisse une liste incomplète : on le dit, pour
        // qu'une absence ne soit pas lue comme « il n'y a rien ».
        if (!cityLoaded && !osmLoaded)
          _note(
            context,
            'Ni les parkings de la Ville de Paris ni ceux d’OpenStreetMap '
            'n’ont pu être chargés cette fois.',
          )
        else if (!cityLoaded)
          _note(
            context,
            'Les parkings de la Ville de Paris n’ont pas pu être chargés '
            'cette fois : seuls les parkings privés relevés dans '
            'OpenStreetMap sont listés, sans tarif.',
          )
        else if (!osmLoaded)
          _note(
            context,
            'Les parkings privés d’OpenStreetMap n’ont pas pu être chargés '
            'cette fois : seuls ceux de la Ville de Paris sont listés.',
          ),
        _note(
          context,
          'Parkings recensés par la Ville de Paris, complétés par les '
          'parkings privés relevés dans OpenStreetMap. Les tarifs et '
          'horaires sont ceux publiés par les exploitants : ils peuvent '
          'avoir changé. Le nombre de places libres n’est pas publié.',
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
    this.vehicle = TariffVehicle.car,
    this.hasDisabledPermit = false,
    this.onNavigate,
    this.onDemo,
    this.onOpenLink,
  });

  /// Paliers montrés quand ils sont publiés : ceux qui servent à décider.
  static const _usefulTiers = [
    Duration(minutes: 30),
    Duration(hours: 1),
    Duration(hours: 2),
    Duration(hours: 4),
    Duration(hours: 24),
  ];

  final ParkingGarage garage;
  final double distanceMeters;
  final TariffVehicle vehicle;
  final bool hasDisabledPermit;
  final VoidCallback? onNavigate;
  final VoidCallback? onDemo;
  final ValueChanged<String>? onOpenLink;

  /// « 30 min », « 1 h », « 1 h 30 ».
  static String _durationLabel(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes % 60;
    if (hours == 0) return '$minutes min';
    return minutes == 0
        ? '$hours h'
        : '$hours h ${minutes.toString().padLeft(2, '0')}';
  }

  /// « 1 place PMR », « 5 places PMR ».
  static String _spaces(int count, String kind) =>
      '$count place${count > 1 ? 's' : ''} $kind';

  static String _capitalized(String text) =>
      text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

  /// Paliers utiles d'une grille ; si aucun n'est publié, toute la grille.
  static List<GarageRate> _tiers(List<GarageRate> rates) {
    final useful = [
      for (final rate in rates)
        if (_usefulTiers.contains(rate.duration)) rate,
    ];
    return useful.isEmpty ? rates : useful;
  }

  /// Suite de prix « intitulé : montant » qui passe à la ligne entre deux
  /// prix, jamais au milieu de l'un d'eux.
  Widget _prices(
    ThemeData theme,
    List<(String, double)> prices, {
    String? label,
  }) {
    final style = theme.textTheme.bodyMedium;
    final strong = style?.copyWith(
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Wrap(
      spacing: ParkRadarSpacing.sm,
      runSpacing: 2,
      children: [
        if (label != null) Text('$label :', style: strong),
        for (final (name, price) in prices)
          Text.rich(
            TextSpan(
              text: '$name : ',
              children: [
                TextSpan(
                  text: price == 0 ? 'gratuit' : formatEuros(price),
                  style: strong,
                ),
              ],
            ),
            style: style,
          ),
      ],
    );
  }

  Widget _rates(ThemeData theme, List<GarageRate> rates, {String? label}) =>
      _prices(theme, [
        for (final rate in rates) (_durationLabel(rate.duration), rate.price),
      ], label: label);

  /// Ce que coûte le parking à l'utilisateur, d'après la seule donnée
  /// publiée : la grille de son véhicule, ou l'absence de tarif dite telle
  /// quelle.
  List<Widget> _pricing(ThemeData theme) {
    final style = theme.textTheme.bodyMedium;
    final pass = vehicle == TariffVehicle.motorbike
        ? garage.motorbikePassHourly
        : null;
    final passLine = pass == null
        ? null
        : Text('Avec le Pass 2RM : ${formatEuros(pass)} l’heure', style: style);
    if (garage.isSubscribersOnly) {
      final resident = garage.monthlyResident;
      final other = garage.monthlyNonResident;
      return [
        Text('Pas d’accès pour le public de passage.', style: style),
        // Abonnements mensuels types publiés par la Ville, chacun avec son
        // public : un montant n'est jamais présenté comme « le » prix.
        if (resident != null || other != null)
          _prices(theme, [
            if (resident != null) ('résident', resident),
            if (other != null) ('non-résident', other),
          ], label: 'Abonnement mensuel'),
        ?passLine,
      ];
    }
    if (garage.isFree) return [Text('Gratuit', style: style)];
    final car = _tiers(garage.rates());
    if (vehicle != TariffVehicle.motorbike) {
      return [
        if (car.isEmpty)
          Text('Tarif non publié', style: style)
        else
          _rates(theme, car),
      ];
    }
    final moto = _tiers(garage.rates(moto: true));
    return [
      if (moto.isNotEmpty)
        _rates(theme, moto, label: 'Moto')
      else
        Text(
          car.isEmpty ? 'Tarif non publié' : 'Tarif moto non publié',
          style: style,
        ),
      ?passLine,
      if (moto.isEmpty && car.isNotEmpty) _rates(theme, car, label: 'Voiture'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final fromOsm = garage.source == GarageSource.openStreetMap;
    final moto = vehicle == TariffVehicle.motorbike;
    final (accessLabel, accessTone, accessIcon) = garage.isSubscribersOnly
        ? ('Abonnés uniquement', colors.warning, Icons.lock_outline)
        : garage.isCustomersOnly
        ? ('Réservé aux clients', colors.warning, Icons.lock_outline)
        : garage.isPublic
        ? (null, colors.neutral, Icons.help_outline)
        : ('Accès non précisé', colors.neutral, Icons.help_outline);
    final pmr = garage.pmrSpaces ?? 0;
    final charging = garage.evSpaces ?? 0;
    final motorbikes = garage.motorbikeSpaces ?? 0;
    final facts = <String>[
      if ((garage.totalSpaces ?? 0) > 0) '${garage.totalSpaces} places',
      // « POUR ABONNES » répéterait l'étiquette d'accès.
      if (!garage.isSubscribersOnly) ?garage.hoursLabel,
      // Espace insécable : l'unité ne passe jamais seule à la ligne.
      if (garage.heightLimitCm != null)
        'hauteur max '
            '${(garage.heightLimitCm! / 100).toStringAsFixed(2).replaceAll('.', ',')}'
            '\u00A0m',
      if (pmr > 0) _spaces(pmr, 'PMR'),
      if (charging > 0) _spaces(charging, 'avec recharge'),
      if (moto && motorbikes > 0) _spaces(motorbikes, 'moto'),
    ];
    final hasRates = garage.rates(moto: moto).isNotEmpty;
    final provenance = [
      if (garage.ratesDate != null && hasRates && !garage.isSubscribersOnly)
        'Tarifs au ${ParkInsightSheet._date(garage.ratesDate!)}',
      if (fromOsm) 'Source : OpenStreetMap',
    ];
    final notes = [
      // OpenStreetMap : tarif ou gratuité saisis par un contributeur, en
      // clair et attribués à leur source.
      if (fromOsm) ...garage.notes,
      // Ville : les remarques « tarif PMR » intéressent le titulaire d'une
      // carte mobilité inclusion.
      if (!fromOsm && hasDisabledPermit)
        for (final note in garage.notes)
          if (note.toUpperCase().contains('PMR')) _capitalized(note),
    ];
    final canNavigate = !garage.isSubscribersOnly;
    final url = garage.url;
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
            ],
          ),
          Text(
            [
              ?garage.operatorLabel,
              'à ${formatWalkDistance(distanceMeters)}',
            ].join(' · '),
            style: theme.textTheme.bodyMedium,
          ),
          if (garage.address != null) Text(garage.address!, style: muted),
          if (accessLabel != null) ...[
            const SizedBox(height: ParkRadarSpacing.xxs),
            _GarageTag(label: accessLabel, tone: accessTone, icon: accessIcon),
          ],
          const SizedBox(height: ParkRadarSpacing.xxs),
          ..._pricing(theme),
          if (facts.isNotEmpty) Text(facts.join(' · '), style: muted),
          for (final note in notes) Text(note, style: muted),
          if (provenance.isNotEmpty) Text(provenance.join(' · '), style: muted),
          const SizedBox(height: ParkRadarSpacing.xs),
          // Wrap : en texte agrandi sur un petit écran, les boutons passent
          // à la ligne au lieu de déborder.
          Wrap(
            spacing: ParkRadarSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Un parc réservé aux abonnés n'est jamais proposé comme
              // destination à un visiteur.
              if (onNavigate != null && canNavigate)
                FilledButton.tonalIcon(
                  onPressed: onNavigate,
                  icon: const Icon(Icons.navigation, size: 18),
                  label: const Text('Y aller'),
                ),
              if (onDemo != null && canNavigate)
                TextButton.icon(
                  onPressed: onDemo,
                  icon: const Icon(Icons.play_circle_outline, size: 18),
                  label: const Text('Démo'),
                ),
              if (url != null && onOpenLink != null)
                TextButton.icon(
                  onPressed: () => onOpenLink!(url),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('Site de l’exploitant'),
                ),
            ],
          ),
          const Divider(height: ParkRadarSpacing.lg),
        ],
      ),
    );
  }
}

/// Étiquette d'accès d'un parking (« Abonnés uniquement », « Réservé aux
/// clients ») : bordure et texte, pas seulement une couleur de fond.
class _GarageTag extends StatelessWidget {
  const _GarageTag({
    required this.label,
    required this.tone,
    required this.icon,
  });

  final String label;
  final ParkRadarTone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tone.background,
        border: Border.all(color: tone.border),
        borderRadius: ParkRadarRadii.control,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: tone.foreground),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: tone.foreground,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
