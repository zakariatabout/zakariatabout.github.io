import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../l10n/l10n.dart';
import '../design_system/design_system.dart';
import '../models/city_insights.dart';
import '../services/garage_summary.dart';
import '../services/paris_parking_rules.dart';

export '../services/garage_summary.dart' show formatEuros;

/// Rubriques des données de quartier, publiées par la Ville de Paris.
/// (Parkings et bornes ont leurs propres listes dans la fiche.)
enum InsightSection { tariff, roadworks, markets, restrictions }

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

/// Rangée de pastilles « infos quartier » (tarif, travaux, marché, zone
/// restreinte) : une par donnée réellement disponible, rien sinon.
class ParkInsightChips extends StatelessWidget {
  const ParkInsightChips({
    super.key,
    required this.insights,
    required this.nowParis,
    required this.onOpen,
    this.arrivalParis,
    this.vehicle = TariffVehicle.car,
    this.hasDisabledPermit = false,
  });

  /// Titulaire d'une CMI « stationnement » : la voirie est gratuite.
  final bool hasDisabledPermit;

  /// Véhicule de l'utilisateur : détermine le tarif horaire affiché.
  final TariffVehicle vehicle;
  final CityInsights insights;

  /// Heure murale de Paris.
  final DateTime nowParis;

  /// Arrivée prévue, à l'heure de Paris : les règles se lisent à ce moment-là.
  final DateTime? arrivalParis;
  final ValueChanged<InsightSection> onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.parkRadarColors;
    final at = arrivalParis ?? nowParis;
    final chips = <Widget>[];

    final tariff = insights.tariff;
    if (tariff != null) {
      final paid = ParisStreetParkingRules.isPaidAt(at);
      final rates = tariff.hourlyRates(
        vehicle: vehicle,
        saturday: at.weekday == DateTime.saturday,
      );
      chips.add(
        hasDisabledPermit
            ? _InsightChip(
                icon: Icons.accessible,
                label: tr('Gratuit avec votre carte'),
                tone: colors.success,
                onTap: () => onOpen(InsightSection.tariff),
              )
            : _InsightChip(
                icon: paid ? Icons.euro : Icons.check_circle_outline,
                label: paid && rates.isNotEmpty
                    ? tr('{price}/h · zone\u00A0{zone}', {
                        'price': formatEuros(rates.first),
                        'zone': tariff.zone,
                      })
                    : tr('Gratuit {until}', {
                        'until': grammar.until(
                          ParisStreetParkingRules.nextChange(at),
                          nowParis,
                        ),
                      }),
                tone: paid ? colors.info : colors.success,
                onTap: () => onOpen(InsightSection.tariff),
              ),
      );
    }

    if (insights.roadworks.isNotEmpty) {
      final closed = insights.roadworks.any((work) => work.isRoadClosed);
      final count = insights.roadworks.length;
      chips.add(
        _InsightChip(
          icon: Icons.construction,
          label: closed
              ? tr('Rue barrée à proximité')
              : trCount(count, '{count} chantier', '{count} chantiers'),
          tone: closed ? colors.danger : colors.warning,
          onTap: () => onOpen(InsightSection.roadworks),
        ),
      );
    }

    final market = nextMarketSession(insights.markets, at);
    if (market != null) {
      chips.add(
        _InsightChip(
          icon: Icons.storefront,
          label: market.session.isOngoingAt(at)
              ? (arrivalParis == null
                    ? tr('Marché en cours')
                    : tr('Marché à votre arrivée'))
              : tr('Marché {when}', {
                  'when': grammar.moment(
                    market.session.start,
                    nowParis,
                    saysToday: true,
                  ),
                }),
          tone: colors.warning,
          onTap: () => onOpen(InsightSection.markets),
        ),
      );
    }

    if (insights.restrictedZones.isNotEmpty) {
      final zone = insights.restrictedZones.first;
      chips.add(
        _InsightChip(
          icon: Icons.do_not_disturb_on_outlined,
          label: zone.kind == RestrictedZoneKind.limitedTraffic
              ? tr('Zone à trafic limité')
              : tr('Paris Respire'),
          tone: colors.warning,
          onTap: () => onOpen(InsightSection.restrictions),
        ),
      );
    }

    if (chips.isEmpty) return const SizedBox.shrink();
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
/// [onOpenLink] ouvre une page officielle.
class ParkInsightSheet extends StatelessWidget {
  const ParkInsightSheet({
    super.key,
    required this.section,
    required this.insights,
    required this.destination,
    required this.nowParis,
    this.arrivalParis,
    this.vehicle = TariffVehicle.car,
    this.hasDisabledPermit = false,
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

  /// Heure murale de Paris.
  final DateTime nowParis;

  /// Arrivée prévue, à l'heure de Paris : les règles se lisent à ce moment-là.
  final DateTime? arrivalParis;
  final ValueChanged<String>? onOpenLink;

  DateTime get _at => arrivalParis ?? nowParis;

  /// « jusqu’à demain 9 h » : ce qui suit le premier mot ne se coupe pas en fin
  /// de ligne.
  static String _tied(String text) {
    final rest = text.indexOf(' ') + 1;
    return text.substring(0, rest) +
        text.substring(rest).replaceAll(' ', '\u00A0');
  }

  @override
  Widget build(BuildContext context) {
    final (title, children) = switch (section) {
      InsightSection.tariff => _tariff(context),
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
    final arrival = arrivalParis;
    final paid = ParisStreetParkingRules.isPaidAt(_at);
    final change = ParisStreetParkingRules.nextChange(_at);
    final until = _tied(grammar.until(change, nowParis));
    final tone = paid ? colors.info : colors.success;
    final sector = insights.residentialSector;
    final meter = insights.meters.isEmpty ? null : insights.meters.first;

    return (
      tr('Stationnement en voirie · zone\u00A0{zone}', {'zone': tariff.zone}),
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
              arrival != null
                  ? tr(
                      paid
                          ? 'À votre arrivée, {when}\u00A0: payant {until}.'
                          : 'À votre arrivée, {when}\u00A0: gratuit {until}.',
                      {
                        'when': grammar.moment(arrival, nowParis),
                        'until': until,
                      },
                    )
                  : paid
                  ? tr('Payant en ce moment, {until}.', {'until': until})
                  : tr('Gratuit en ce moment. Payant {from}.', {
                      'from': _tied(grammar.from(change, nowParis)),
                    }),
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
                      tooltip: tr('Règles officielles'),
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
              ? tr('Tarif visiteur sans carte, à titre indicatif')
              : tr('Si vous vous garez {when} ({vehicle}, tarif visiteur)', {
                  'when': arrival == null
                      ? tr('maintenant')
                      : grammar.at(arrival, nowParis),
                  'vehicle': switch (vehicle) {
                    TariffVehicle.car => tr('voiture'),
                    TariffVehicle.motorbike => tr('deux-roues motorisé'),
                    TariffVehicle.heavy => tr('véhicule lourd'),
                  },
                }),
          style: Theme.of(context).textTheme.labelLarge,
        ),
        for (final hours in const [1, 2, 3, 4, 6])
          if (estimateStreetCost(
                tariff,
                _at,
                Duration(hours: hours),
                vehicle: vehicle,
              )
              case final cost?)
            _row(
              context,
              grammar.duration(hours * 60),
              cost == 0 ? tr('gratuit') : formatEuros(cost),
            ),
        if (paid &&
            ParisStreetParkingRules.paidDurationWithin(
                  _at,
                  ParisStreetParkingRules.maxVisitorDuration,
                ) <
                ParisStreetParkingRules.maxVisitorDuration)
          _note(
            context,
            tr(
              'Le stationnement redevient gratuit à {hour}\u00A0: seules les heures '
              'payantes sont comptées.',
              {'hour': grammar.openingHour(20 * 60)},
            ),
          ),
        const Divider(height: ParkRadarSpacing.lg),
        if (tariff.hourlyMotorbikeWeekday.isNotEmpty)
          _row(
            context,
            tr('Deux-roues motorisé, 1re heure'),
            formatEuros(tariff.hourlyMotorbikeWeekday.first),
          ),
        if (tariff.hourlyHeavyVehicle.isNotEmpty)
          _row(
            context,
            tr('Véhicule lourd, 1re heure'),
            formatEuros(tariff.hourlyHeavyVehicle.first),
          ),
        _row(
          context,
          tr('Durée maximale au même emplacement'),
          grammar.duration(360),
        ),
        if (sector != null) _row(context, tr('Secteur résidentiel'), sector),
        if (meter != null)
          _row(
            context,
            tr('Horodateur à {distance}', {
              'distance': formatDistance(meter.distanceTo(destination)),
            }),
            meter.paymentModes.isEmpty ? '—' : meter.paymentLabel,
          ),
        _note(
          context,
          tr(
            'Payant du lundi au samedi de {from} à {to}, hors dimanches et jours '
            'fériés (Ville de Paris). Tarifs issus du jeu de données «\u00A0zones '
            'tarifaires\u00A0»\u00A0; les horodateurs proviennent d’un relevé de 2024. '
            'Le prix affiché sur place ou dans l’application de paiement fait '
            'foi.',
            {
              'from': grammar.openingHour(9 * 60),
              'to': grammar.openingHour(20 * 60),
            },
          ),
        ),
      ],
    );
  }

  // ── Travaux ──────────────────────────────────────────────────────────────

  (String, List<Widget>) _roadworks(BuildContext context) {
    final colors = context.parkRadarColors;
    return (
      tr('Travaux perturbant la circulation'),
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
                if (work.endDate != null)
                  tr('jusqu’au {date}', {'date': _date(work.endDate!)}),
                'à ${formatDistance(work.distanceTo(destination))}',
              ].join(' · '),
            ),
          ),
        _note(
          context,
          tr(
            'Chantiers déclarés «\u00A0perturbants\u00A0» par la Ville de Paris. '
            'L’itinéraire ParkRadar ne les contourne pas automatiquement.',
          ),
        ),
      ],
    );
  }

  // ── Marchés ──────────────────────────────────────────────────────────────

  (String, List<Widget>) _markets(BuildContext context) {
    return (
      tr('Marchés découverts'),
      [
        for (final market in insights.markets)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.storefront),
            title: Text(market.name),
            subtitle: Text(
              [
                ?market.daysLabel,
                if (market.nextSession(_at) case final session?)
                  session.isOngoingAt(_at)
                      ? tr(
                          arrivalParis == null
                              ? 'en cours {until}'
                              : 'à votre arrivée, {until}',
                          {'until': grammar.until(session.end, nowParis)},
                        )
                      : tr('prochain\u00A0: {when}', {
                          'when': grammar.moment(session.start, nowParis),
                        }),
                ?market.locationText,
              ].join(' · '),
            ),
          ),
        _note(
          context,
          tr(
            'Les jours de marché, le stationnement peut être interdit sur '
            'l’emprise et autour\u00A0: fiez-vous aux panneaux, pas à la carte.',
          ),
        ),
      ],
    );
  }

  // ── Restrictions de circulation ──────────────────────────────────────────

  (String, List<Widget>) _restrictions(BuildContext context) {
    return (
      tr('Circulation restreinte'),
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
                    tooltip: tr('Ouvrir le document officiel'),
                    icon: const Icon(Icons.open_in_new),
                    onPressed: () => onOpenLink!(zone.url!),
                  ),
          ),
        _note(
          context,
          tr(
            'Votre destination se trouve dans un périmètre où la circulation '
            'est encadrée par la Ville de Paris. Consultez le document '
            'officiel pour savoir qui peut y entrer et quand.',
          ),
        ),
      ],
    );
  }

  static String _date(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';
}
