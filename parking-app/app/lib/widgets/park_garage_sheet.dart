import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../design_system/design_system.dart';
import '../models/city_insights.dart';
import '../services/garage_summary.dart';
import 'park_place_rows.dart';
import 'park_sheet_parts.dart';

/// Fiche d'un parking : peut-on y entrer, combien ça coûte, et ce qu'il faut
/// savoir avant d'arriver devant la barrière.
class ParkGarageSheet extends StatelessWidget {
  const ParkGarageSheet({
    super.key,
    required this.summary,
    required this.now,
    this.vehicle = TariffVehicle.car,
    this.hasDisabledPermit = false,
    this.photo,
    this.onGo,
    this.onDemo,
    this.onOpenLink,
  });

  final GarageSummary summary;
  final DateTime now;

  /// Véhicule de l'utilisateur : sa grille tarifaire est montrée d'abord.
  final TariffVehicle vehicle;

  /// Titulaire d'une carte mobilité inclusion : le tarif PMR est montré.
  final bool hasDisabledPermit;

  /// L'entrée, vue de la rue.
  final Widget? photo;
  final VoidCallback? onGo;
  final VoidCallback? onDemo;

  /// Ouvre le site de l'exploitant ; sans lui, le bouton n'apparaît pas.
  final ValueChanged<String>? onOpenLink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final garage = summary.garage;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: SingleChildScrollView(
          key: const Key('garage-sheet'),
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
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ParkGarageBadge(isUsable: summary.isUsable, size: 40),
                  const SizedBox(width: ParkRadarSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(garage.name, style: theme.textTheme.titleLarge),
                        const SizedBox(height: 2),
                        Text(
                          [
                            ?garage.operatorLabel,
                            walkLabel(summary.distanceMeters),
                          ].join(' · '),
                          style: theme.textTheme.bodyMedium,
                        ),
                        if (garage.address case final address?)
                          Text(address, style: muted),
                      ],
                    ),
                  ),
                ],
              ),
              if (_state(context) case final state?) ...[
                const SizedBox(height: ParkRadarSpacing.sm),
                state,
              ],
              ?photo,
              const SizedBox(height: ParkRadarSpacing.md),
              ..._pricing(context),
              const SizedBox(height: ParkRadarSpacing.sm),
              for (final (icon, text) in _facts()) ParkFact(icon, text),
              const SizedBox(height: ParkRadarSpacing.xs),
              Text(
                _provenance(),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: ParkRadarSpacing.md),
              // Un parc réservé aux abonnés n'est jamais proposé comme
              // destination à un visiteur.
              if (onGo != null && !garage.isSubscribersOnly)
                FilledButton.icon(
                  onPressed: onGo,
                  icon: const Icon(Icons.navigation),
                  label: Text(tr('Y aller')),
                ),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: ParkRadarSpacing.xs,
                children: [
                  if (onDemo != null && !garage.isSubscribersOnly)
                    TextButton.icon(
                      onPressed: onDemo,
                      icon: const Icon(Icons.play_circle_outline, size: 18),
                      label: Text(tr('Démo')),
                    ),
                  if (garage.url case final url? when onOpenLink != null)
                    TextButton.icon(
                      onPressed: () => onOpenLink!(url),
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: Text(tr('Site de l’exploitant')),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Encadré d'état : places libres, complet, fermé, réservé. Absent quand la
  /// source n'en dit rien.
  Widget? _state(BuildContext context) {
    final colors = context.parkRadarColors;
    final live = summary.liveAsOf;
    final (tone, icon, title, detail) = switch (summary.state) {
      GarageState.restricted => (
        colors.warning,
        Icons.lock_outline,
        summary.availability!,
        summary.garage.isSubscribersOnly
            ? tr('Pas d’accès pour le public de passage.')
            : tr('Vérifiez que vous pouvez y entrer.'),
      ),
      GarageState.closed => (
        colors.danger,
        Icons.do_not_disturb_on_outlined,
        summary.availability!,
        null,
      ),
      GarageState.full => (
        colors.danger,
        Icons.do_not_disturb_on_outlined,
        summary.availability!,
        tr('Une place peut se libérer avant votre arrivée.'),
      ),
      GarageState.usable when summary.availability != null => (
        colors.success,
        Icons.check_circle_outline,
        summary.availability!,
        null,
      ),
      GarageState.usable when !summary.garage.isPublic => (
        colors.neutral,
        Icons.help_outline,
        tr('Accès non précisé'),
        tr('Rien ne dit s’il est ouvert à tous\u00A0: vérifiez à l’entrée.'),
      ),
      GarageState.usable => (null, null, null, null),
    };
    if (tone == null) return null;
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tone.background,
        border: Border.all(color: tone.border),
        borderRadius: ParkRadarRadii.card,
      ),
      child: Padding(
        padding: const EdgeInsets.all(ParkRadarSpacing.sm),
        child: Row(
          children: [
            Icon(icon, color: tone.foreground),
            const SizedBox(width: ParkRadarSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title!,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: tone.foreground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (live != null || detail != null)
                    Text(
                      [
                        if (live != null)
                          tr(
                            'Relevé {age} · '
                            '{provider}',
                            {
                              'age': liveAgeLabel(live, now),
                              'provider': summary.garage.live!.provider,
                            },
                          ),
                        ?detail,
                      ].join('\n'),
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
    );
  }

  /// Ce que coûte le parking, d'après la seule donnée publiée : la grille du
  /// véhicule, ou l'absence de tarif dite telle quelle.
  List<Widget> _pricing(BuildContext context) {
    final theme = Theme.of(context);
    final garage = summary.garage;
    final strong = theme.textTheme.titleMedium;
    final pass = vehicle == TariffVehicle.motorbike
        ? garage.motorbikePassHourly
        : null;
    final passLine = pass == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: ParkRadarSpacing.xs),
            child: Text(
              tr('Avec le Pass 2RM\u00A0: {price} l’heure', {
                'price': formatEuros(pass),
              }),
            ),
          );
    if (garage.isSubscribersOnly) {
      final resident = garage.monthlyResident;
      final other = garage.monthlyNonResident;
      // Abonnements mensuels types publiés par la Ville, chacun avec son
      // public : un montant n'est jamais présenté comme « le » prix.
      return [
        if (resident != null || other != null)
          ParkPriceGrid(tr('Abonnement mensuel'), [
            if (resident != null) (tr('Résident'), formatEuros(resident)),
            if (other != null) (tr('Non-résident'), formatEuros(other)),
          ]),
        ?passLine,
      ];
    }
    if (garage.isFree) return [Text(tr('Gratuit'), style: strong)];
    List<(String, String)> tiers({required bool moto}) => [
      for (final rate in _usefulRates(garage.rates(moto: moto)))
        (
          grammar.duration(rate.duration.inMinutes),
          rate.price == 0 ? tr('gratuit') : formatEuros(rate.price),
        ),
    ];
    final car = tiers(moto: false);
    final moto = vehicle == TariffVehicle.motorbike
        ? tiers(moto: true)
        : const <(String, String)>[];
    if (vehicle != TariffVehicle.motorbike && car.isNotEmpty) {
      return [ParkPriceGrid(tr('Tarif'), car)];
    }
    if (moto.isNotEmpty) {
      return [ParkPriceGrid(tr('Tarif moto'), moto), ?passLine];
    }
    if (car.isNotEmpty) {
      return [
        Text(tr('Tarif moto non publié')),
        ?passLine,
        const SizedBox(height: ParkRadarSpacing.xs),
        ParkPriceGrid(tr('Tarif voiture'), car),
      ];
    }
    return [
      Text(summary.price ?? tr('Tarif non publié'), style: strong),
      if (summary.price != null)
        Text(
          tr('Indiqué par un contributeur, à vérifier sur place.'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ?passLine,
    ];
  }

  List<(IconData, String)> _facts() {
    final garage = summary.garage;
    final moto = vehicle == TariffVehicle.motorbike;
    final spaces = [
      if (garage.totalSpaces case final count? when count > 0)
        trCount(count, '{count} place', '{count} places'),
      if (garage.pmrSpaces case final count? when count > 0)
        trCount(count, '{count} place PMR', '{count} places PMR'),
      if (garage.evSpaces case final count? when count > 0)
        trCount(
          count,
          '{count} place avec recharge',
          '{count} places avec recharge',
        ),
      if (garage.motorbikeSpaces case final count? when moto && count > 0)
        trCount(count, '{count} place moto', '{count} places moto'),
    ].join(' · ');
    return [
      if (garage.localName case final name?)
        (Icons.signpost_outlined, tr('Enseigne\u00A0: {name}', {'name': name})),
      // « POUR ABONNES » répéterait l'encadré.
      if (summary.hours case final hours? when !garage.isSubscribersOnly)
        (Icons.schedule, hours),
      if (garage.heightLimitCm case final height?)
        (
          Icons.height,
          // Espace insécable : l'unité ne passe jamais seule à la ligne.
          tr('Hauteur maximale {height}', {'height': formatHeight(height)}),
        ),
      if (spaces.isNotEmpty) (Icons.directions_car_outlined, spaces),
      if (garage.kind case final kind?)
        (Icons.layers_outlined, GarageDescription(kind: kind).label),
      if (garage.isParkAndRide)
        (Icons.directions_transit_outlined, tr('Parking relais')),
      // Ville : les remarques « tarif PMR » intéressent le titulaire d'une
      // carte mobilité inclusion.
      if (hasDisabledPermit)
        for (final note in garage.notes)
          if (note.toUpperCase().contains('PMR'))
            (Icons.accessible, _capitalized(note)),
      if (summary.freeSpaces == null && summary.isUsable)
        (Icons.sensors_off_outlined, tr('Places libres non publiées')),
    ];
  }

  String _provenance() {
    final garage = summary.garage;
    final rates = garage.rates(moto: vehicle == TariffVehicle.motorbike);
    return [
      if (garage.ratesDate case final date?
          when rates.isNotEmpty && !garage.isSubscribersOnly)
        tr('Tarifs au {date}', {'date': _date(date)}),
      tr('Source\u00A0: {name}', {
        'name': switch (garage.source) {
          GarageSource.parisData => tr('Ville de Paris'),
          GarageSource.openStreetMap => 'OpenStreetMap',
          GarageSource.liveFeed => garage.live?.provider ?? tr('exploitant'),
        },
      }),
    ].join(' · ');
  }

  /// Paliers montrés quand ils sont publiés : ceux qui servent à décider ; si
  /// aucun ne l'est, toute la grille.
  static List<GarageRate> _usefulRates(List<GarageRate> rates) {
    final useful = [
      for (final rate in rates)
        if (_usefulTiers.contains(rate.duration)) rate,
    ];
    return useful.isEmpty ? rates : useful;
  }

  static const _usefulTiers = [
    Duration(minutes: 30),
    Duration(hours: 1),
    Duration(hours: 2),
    Duration(hours: 4),
    Duration(hours: 24),
  ];

  static String _capitalized(String text) =>
      text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

  static String _date(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';
}
