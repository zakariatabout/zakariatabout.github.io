import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/parking_spot.dart';
import '../design_system/design_system.dart';
import '../models/city_insights.dart';
import '../services/charge_label.dart';
import '../services/curb_spot_rules.dart';
import '../services/garage_summary.dart';
import '../services/street_names.dart';
import 'park_glass.dart';
import 'park_sheet_parts.dart';

/// Couleur de fond d'une pastille selon ce qu'on peut faire sur la place.
Color curbSpotColor(
  CurbSpotKind kind,
  CurbSpotAccess access,
  ParkRadarColors colors,
) {
  return switch (access) {
    CurbSpotAccess.free => colors.availabilityHigh,
    CurbSpotAccess.paid => colors.brand,
    CurbSpotAccess.allowed => colors.curbAllowed,
    CurbSpotAccess.conditional => colors.info.foreground,
    CurbSpotAccess.forbidden => colors.danger.foreground,
    CurbSpotAccess.reserved =>
      kind == CurbSpotKind.deliveryShared || kind == CurbSpotKind.deliveryOnly
          ? colors.warning.foreground
          : colors.neutral.foreground,
  };
}

/// Symbole porté par la pastille : l'information ne repose jamais sur la
/// seule couleur. « € » = payant, « 0 € » = gratuit à cet instant.
///
/// [inEuros] est faux hors de Paris : la monnaie du lieu n'est pas toujours
/// l'euro, la pastille le dit alors en toutes lettres.
({IconData? icon, String? text}) curbSpotSymbol(
  CurbSpotKind kind,
  CurbSpotAccess access, {
  bool inEuros = true,
}) {
  return switch (kind) {
    CurbSpotKind.disabled => (icon: Icons.accessible, text: null),
    CurbSpotKind.deliveryShared ||
    CurbSpotKind.deliveryOnly => (icon: Icons.local_shipping, text: null),
    CurbSpotKind.charging => (icon: Icons.ev_station, text: null),
    CurbSpotKind.motorbike => (icon: Icons.two_wheeler, text: null),
    _ => switch (access) {
      CurbSpotAccess.free => (
        icon: null,
        text: inEuros ? '0\u00A0€' : tr('Gratuit'),
      ),
      CurbSpotAccess.paid => (icon: null, text: inEuros ? '€' : tr('Payant')),
      CurbSpotAccess.allowed => (icon: null, text: 'P'),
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
    this.vacantPlaces,
    this.inEuros = true,
    this.compact = false,
  });

  final CurbSpotKind kind;
  final CurbSpotAccess access;

  /// Nombre de places publiées ; null si la source ne le dit pas.
  final int? places;

  /// Places que des capteurs disent libres en ce moment ; null sans capteur.
  final int? vacantPlaces;

  /// Prix affiché en euros (Paris), ou en toutes lettres (ailleurs).
  final bool inEuros;

  /// Carte dézoomée : un simple point de couleur.
  final bool compact;

  static const double height = 24;
  static const double compactSize = 14;

  /// Largeur approchée de la pastille, pour savoir si deux se chevauchent.
  double get estimatedWidth {
    if (compact) return compactSize;
    final (:icon, :text) = _symbol;
    return 15 +
        (icon == null ? 0 : 13) +
        (text?.length ?? 0) * 7.5 +
        (_count == null ? 0 : 3 + _count!.length * 7.5);
  }

  /// Ce que porte la pastille : des places libres vues par capteur, sinon ce
  /// qu'on peut faire ici.
  ({IconData? icon, String? text}) get _symbol => switch (vacantPlaces) {
    final vacant? => (
      icon: null,
      text: trCount(vacant, '{count} libre', '{count} libres'),
    ),
    null => curbSpotSymbol(kind, access, inEuros: inEuros),
  };

  String? get _count => switch (places) {
    final places? when places > 1 && vacantPlaces == null => '×$places',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.parkRadarColors;
    final fill = switch (vacantPlaces) {
      null => curbSpotColor(kind, access, colors),
      0 => colors.neutral.foreground,
      _ => colors.availabilityHigh,
    };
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
    final symbol = _symbol;
    final count = _count;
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
  static String get legend => tr('€ payant · 0\u00A0€ gratuit · ×N places');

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
    this.streetPlaces,
    this.arrival,
    this.vehicle = TariffVehicle.car,
    this.hasDisabledPermit = false,
    this.tariffs = const [],
    this.photo,
    this.onGo,
    this.onPay,
  });

  final ParkingSpot spot;
  final DateTime now;

  /// Places de toute la rue, quand on vient d'elle : la fiche décrit une
  /// seule de ses rangées.
  final int? streetPlaces;

  /// Arrivée prévue : la règle est lue pour ce moment-là. Null pour une
  /// arrivée maintenant.
  final DateTime? arrival;
  final TariffVehicle vehicle;
  final bool hasDisabledPermit;

  /// Grilles des zones tarifaires : le prix est celui de la zone de la place.
  final List<StreetParkingTariff> tariffs;

  /// De quoi voir la rue et ses panneaux.
  final Widget? photo;

  /// « Y aller » : guidage jusqu'à l'emplacement.
  final VoidCallback? onGo;

  /// « Payer » : proposé seulement quand la place est payante à cet instant.
  final VoidCallback? onPay;

  bool get _isParis => spot.origin == StreetRulesOrigin.parisData;

  /// Instant auquel la règle est lue.
  DateTime get _at => arrival ?? now;

  /// « À votre arrivée, demain 6 h » ; null pour une arrivée maintenant.
  String? get _arrivalLabel {
    final wall = arrival == null ? null : curbSpotLocalTime(spot, arrival!);
    final today = curbSpotLocalTime(spot, now);
    return wall == null || today == null
        ? null
        : tr('À votre arrivée, {when}', {'when': grammar.moment(wall, today)});
  }

  /// « Au niveau du 2 rue Amelot », « Rue Amelot », ou null.
  String? get _address {
    final street = spot.streetName;
    if (street == null) return null;
    final pretty = prettyStreetName(street);
    final number = spot.houseNumber;
    final side = spot.sideLabel;
    if (number == null) {
      return side == null ? pretty : '$pretty · ${shownSide(side)}';
    }
    // Le nom d'une rue étrangère garde sa majuscule.
    final isLower = _isParis && appLanguage == AppLanguage.french;
    return tr('Au niveau du {number} {street}', {
      'number': number,
      'street': isLower ? _lowerFirst(pretty) : pretty,
    });
  }

  static String _lowerFirst(String text) =>
      '${text.substring(0, 1).toLowerCase()}${text.substring(1)}';

  static String _upperFirst(String text) => text.isEmpty
      ? text
      : '${text.substring(0, 1).toUpperCase()}${text.substring(1)}';

  /// « 1 h » et « 6 € », « 6 h » et « 75 € »… ; vide si la grille de la zone
  /// de la place n'est pas connue.
  List<(String, String)> get _ladder {
    final tariff = tariffOfSpot(spot, tariffs);
    if (tariff == null) return const [];
    return [
      for (final hours in const [1, 2, 6])
        if (tariff.costFor(Duration(hours: hours), vehicle: vehicle)
            case final cost?)
          (grammar.duration(hours * 60), formatEuros(cost)),
    ];
  }

  /// « 12 places », « environ 12 places » si la source ne donne que la
  /// longueur du trottoir, « 2 places ici, 21 dans la rue » depuis la rue.
  String? get _places {
    final places = spot.capacity;
    if (places == null) return null;
    final isEstimated =
        !_isParis && spot.capacitySource == ParkingCapacitySource.calculated;
    final count = isEstimated
        ? trCount(places, 'environ {count} place', 'environ {count} places')
        : trCount(places, '{count} place', '{count} places');
    final street = streetPlaces;
    return street == null || street <= places
        ? count
        : tr('{places} ici, {total} dans la rue', {
            'places': count,
            'total': street,
          });
  }

  List<(IconData, String)> _notes(CurbSpotKind kind, CurbSpotStatus status) {
    final rules = spot.rules;
    if (rules == null) {
      return [
        if (kind == CurbSpotKind.paidVisitors)
          (
            Icons.home_outlined,
            tr('Voie rotative\u00A0: pas de tarif résident.'),
          ),
        if (kind == CurbSpotKind.paidMixed && spot.residentialZone != null)
          (
            Icons.home_outlined,
            tr('Zone résidentielle {zone}.', {'zone': spot.residentialZone}),
          ),
        if (curbSpotIsOnMarket(spot))
          (
            Icons.storefront_outlined,
            tr(
              'La Ville rattache cet emplacement à un marché\u00A0: les jours de '
              'marché, fiez-vous aux panneaux.',
            ),
          ),
      ];
    }
    final charge = rules.charge;
    final isCertain = rules.at(curbSpotLocalTime(spot, _at)).isCertain;
    return [
      if (charge != null && status.access != CurbSpotAccess.paid)
        (
          Icons.payments_outlined,
          tr('Tarif quand c’est payant\u00A0: {price}.', {
            'price': chargeLabel(charge),
          }),
        ),
      if (rules.zone case final zone?)
        (
          Icons.home_outlined,
          tr('Zone de stationnement {zone}.', {'zone': zone}),
        ),
      if (spot.source case final source? when source.gaps.isNotEmpty)
        (
          Icons.info_outline,
          tr(
            'Non publié par {publisher}, à lire sur les panneaux\u00A0: {gaps}.',
            {
              'publisher': source.publisher,
              'gaps': grammar.join([for (final gap in source.gaps) gap.label]),
            },
          ),
        ),
      if (rules.mentionsHolidays)
        (
          Icons.event_outlined,
          tr(
            'La règle change les jours fériés\u00A0: l’app ne les connaît pas ici.',
          ),
        ),
      // Une règle que l'app ne sait pas lire est montrée telle quelle.
      if (!isCertain && rules.rawRules.isNotEmpty)
        (
          Icons.description_outlined,
          tr('Règle d’origine\u00A0: {rules}', {
            'rules': rules.rawRules.join('\u00A0; '),
          }),
        ),
    ];
  }

  String get _source {
    final surveyedAt = spot.surveyedAt ?? spot.sourceUpdatedAt;
    return switch (spot.origin) {
      StreetRulesOrigin.parisData => [
        tr('Inventaire Ville de Paris'),
        if (surveyedAt != null)
          tr('relevé du {date}', {'date': _day(surveyedAt)}),
        tr('la signalisation sur place prévaut'),
      ],
      StreetRulesOrigin.city => [
        ?spot.source?.publisher,
        tr('la signalisation sur place prévaut'),
      ],
      StreetRulesOrigin.openStreetMap => [
        tr('Contributeurs d’OpenStreetMap'),
        tr('à vérifier sur les panneaux'),
      ],
    }.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final kind = curbSpotKind(spot);
    final status = curbSpotStatus(
      spot,
      _at,
      readAt: now,
      vehicle: vehicle,
      hasDisabledPermit: hasDisabledPermit,
      tariffs: tariffs,
    );
    final tone = switch (status.access) {
      CurbSpotAccess.free => colors.success,
      CurbSpotAccess.paid ||
      CurbSpotAccess.allowed ||
      CurbSpotAccess.conditional => colors.info,
      CurbSpotAccess.reserved => colors.warning,
      CurbSpotAccess.forbidden => colors.danger,
    };
    final facts = _upperFirst(
      [
        // Le statut dit déjà « Payant », « Gratuit »… : ne pas le répéter, ni
        // le contredire le soir, quand une place payante est gratuite.
        if (_isParis || spot.regime == ParkingRegime.moto) kind.audience,
        if (kind != CurbSpotKind.forbidden) ...[
          ?_places,
          ?curbSpotLayoutLabel(spot),
        ],
      ].join(' · '),
    );
    final isPaidKind =
        kind == CurbSpotKind.paidMixed ||
        kind == CurbSpotKind.paidVisitors ||
        (kind == CurbSpotKind.motorbike && vehicle == TariffVehicle.motorbike);
    final ladder = isPaidKind && !hasDisabledPermit
        ? _ladder
        : const <(String, String)>[];
    // Un capteur ne dit rien d'une arrivée plus tard.
    final occupancy = arrival == null ? curbOccupancy(spot, now) : null;
    final canGo =
        onGo != null &&
        (status.access.isOpen || status.access == CurbSpotAccess.conditional);
    final canPay =
        onPay != null &&
        _isParis &&
        arrival == null &&
        status.access == CurbSpotAccess.paid;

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
            if (_address case final address?)
              Padding(
                padding: const EdgeInsets.only(bottom: ParkRadarSpacing.sm),
                child: Text(address, style: theme.textTheme.titleLarge),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: tone.background,
                border: Border.all(color: tone.border),
                borderRadius: ParkRadarRadii.card,
              ),
              child: Padding(
                padding: const EdgeInsets.all(ParkRadarSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_arrivalLabel case final label?)
                      Text(
                        label,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: tone.foreground,
                        ),
                      ),
                    Text(
                      status.headline,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 18,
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
            if (occupancy != null)
              Padding(
                padding: const EdgeInsets.only(top: ParkRadarSpacing.sm),
                child: _LiveLine(
                  vacancies: occupancy.vacant,
                  monitored: occupancy.monitored,
                  age: liveAgeLabel(spot.occupancyAsOf!, now),
                ),
              ),
            if (ladder.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: ParkRadarSpacing.sm),
                child: ParkPriceGrid(
                  [
                    tr('Tarif visiteur en journée'),
                    if (tariffZoneOfArrondissement(spot.arrondissement)
                        case final zone?)
                      tr('zone\u00A0{zone}', {'zone': zone}),
                  ].join(' · '),
                  ladder,
                ),
              ),
            const SizedBox(height: ParkRadarSpacing.xs),
            if (facts.isNotEmpty) ParkFact(Icons.local_parking, facts),
            for (final (icon, note) in _notes(kind, status))
              ParkFact(icon, note),
            ?photo,
            const SizedBox(height: ParkRadarSpacing.sm),
            Text(
              _source,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (canGo || canPay)
              Padding(
                padding: const EdgeInsets.only(top: ParkRadarSpacing.md),
                child: Row(
                  children: [
                    if (canGo)
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: onGo,
                          icon: const Icon(Icons.navigation, size: 18),
                          label: Text(tr('Y aller')),
                        ),
                      ),
                    if (canGo && canPay)
                      const SizedBox(width: ParkRadarSpacing.xs),
                    if (canPay)
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: onPay,
                          icon: const Icon(Icons.euro, size: 18),
                          label: Text(tr('Payer')),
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
}

/// « 2 places libres sur 6 équipées d’un capteur · il y a 1 min ».
class _LiveLine extends StatelessWidget {
  const _LiveLine({
    required this.vacancies,
    required this.monitored,
    required this.age,
  });

  final int vacancies;
  final int monitored;
  final String age;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final tone = vacancies > 0 ? colors.success : colors.neutral;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.sensors, size: 20, color: tone.foreground),
        const SizedBox(width: ParkRadarSpacing.xs),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: vacancies == 0
                      ? tr('Aucune place libre')
                      : trCount(
                          vacancies,
                          '{count} place libre',
                          '{count} places libres',
                        ),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: tone.foreground,
                  ),
                ),
                TextSpan(
                  text: trCount(
                    monitored,
                    ' sur {count} équipée d’un capteur · {age}',
                    ' sur {count} équipées d’un capteur · {age}',
                    {'age': age},
                  ),
                ),
              ],
            ),
            style: theme.textTheme.bodyLarge,
          ),
        ),
      ],
    );
  }
}
