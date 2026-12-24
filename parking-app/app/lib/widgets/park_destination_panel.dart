import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../controllers/destination_view.dart';
import '../controllers/parking_map_controller.dart';
import '../controllers/street_options.dart';
import '../design_system/design_system.dart';
import '../models/city_insights.dart';
import '../models/street_source.dart';
import '../services/garage_summary.dart';
import '../services/paris_time.dart';
import 'park_insights.dart';
import 'park_lens_bar.dart';
import 'park_motion.dart';
import 'park_place_rows.dart';
import 'park_responsive_map_panel.dart';
import 'park_stay_sheet.dart';

/// Couleur du numéro d'une rue, la même dans la liste et sur la carte.
typedef StreetColor = Color Function(StreetOption street);

/// Fiche d'une destination : où se garer, dans la rue, dans un parking ou à
/// une borne, et le bouton pour y aller.
class ParkDestinationPanel extends StatefulWidget {
  const ParkDestinationPanel({
    super.key,
    required this.state,
    required this.view,
    required this.now,
    required this.streetColor,
    required this.isFavorite,
    required this.onToggleFavorite,
    required this.onLensSelected,
    required this.onOpenSection,
    required this.onOpenStreet,
    required this.onOpenGarage,
    required this.onGoToGarage,
    required this.onOpenStation,
    required this.onGoToStation,
    required this.onGoToDestination,
    required this.onStart,
    required this.onLeaveEarly,
    required this.onPreview,
    required this.onClosePreview,
    required this.onRetry,
    this.onPickArrival,
    this.onPickStay,
    this.onDemo,
    this.isLeaving = false,
    this.onStay,
    this.onParkHere,
    this.vehicle = TariffVehicle.car,
    this.hasDisabledPermit = false,
  });

  final ParkingMapState state;
  final DestinationView view;
  final DateTime now;
  final StreetColor streetColor;
  final bool isFavorite;
  final VoidCallback onToggleFavorite;
  final ValueChanged<PlaceLens> onLensSelected;
  final ValueChanged<InsightSection> onOpenSection;
  final ValueChanged<StreetOption> onOpenStreet;
  final ValueChanged<GarageSummary> onOpenGarage;
  final ValueChanged<GarageSummary> onGoToGarage;
  final ValueChanged<ChargingStation> onOpenStation;
  final ValueChanged<ChargingStation> onGoToStation;

  /// Aller à l'adresse elle-même, quand aucune place n'est à conseiller.
  final VoidCallback onGoToDestination;

  /// Suivre le tour de rues conseillé.
  final VoidCallback onStart;

  /// Partir dès que les rues, encore en chargement, seront connues.
  final VoidCallback onLeaveEarly;
  final VoidCallback onPreview;
  final VoidCallback onClosePreview;
  final VoidCallback onRetry;

  /// Null si l'heure du lieu est inconnue : on ne planifie pas une arrivée à
  /// une heure qu'on ne sait pas lire.
  final VoidCallback? onPickArrival;

  /// Changer le temps qu'on compte rester.
  final VoidCallback? onPickStay;
  final VoidCallback? onDemo;

  /// Départ demandé : on attend les rues, la position ou l'itinéraire.
  final bool isLeaving;

  /// Y renoncer ; null une fois l'itinéraire demandé.
  final VoidCallback? onStay;

  /// Noter que la voiture est à cet endroit, montré du doigt ou autour de
  /// soi. Null pour une adresse.
  final VoidCallback? onParkHere;

  final TariffVehicle vehicle;
  final bool hasDisabledPermit;

  @override
  State<ParkDestinationPanel> createState() => _ParkDestinationPanelState();
}

class _ParkDestinationPanelState extends State<ParkDestinationPanel> {
  /// Lignes montrées avant « Voir… » : assez pour choisir, sans noyer.
  static const int _firstRows = 3;

  /// Listes que l'utilisateur a dépliées.
  final Set<PlaceLens> _unfolded = {};

  ParkingMapState get _state => widget.state;
  DestinationView get _view => widget.view;

  /// Parkings où l'on peut entrer : le même compte dans l'onglet et le titre.
  int get _usableGarages =>
      _view.garages.where((garage) => garage.isUsable).length;

  @override
  Widget build(BuildContext context) {
    return ParkSheetContent(
      header: _header(context),
      body: Column(
        key: Key('destination-${_view.lens.name}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.onParkHere case final onParkHere?)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.only(bottom: ParkRadarSpacing.xs),
                child: FilledButton.tonalIcon(
                  onPressed: onParkHere,
                  icon: const Icon(Icons.local_parking),
                  label: Text(
                    _state.isAroundUser
                        ? tr('Je suis garé ici')
                        : tr('Ma voiture est ici'),
                  ),
                ),
              ),
            ),
          if (_state.isParis && _state.insights != null)
            ParkInsightChips(
              insights: _state.insights!,
              nowParis: atParis(widget.now),
              arrivalParis: _state.plannedArrival,
              vehicle: widget.vehicle,
              hasDisabledPermit: widget.hasDisabledPermit,
              onOpen: widget.onOpenSection,
            ),
          if ((_view.stay, widget.onPickStay) case (
            final stay?,
            final onPickStay?,
          ) when stay.hasPrice)
            Padding(
              padding: const EdgeInsets.only(bottom: ParkRadarSpacing.xs),
              child: ParkStayLine(options: stay, onTap: onPickStay),
            ),
          ParkLensBar(
            selected: _view.lens,
            onSelected: widget.onLensSelected,
            garageCount: _view.isGarageCountKnown ? _usableGarages : null,
            stationCount: _view.stations.length,
          ),
          const SizedBox(height: ParkRadarSpacing.xs),
          ...switch (_view.lens) {
            PlaceLens.street => _streetLens(context),
            PlaceLens.garages => _garageLens(context),
            PlaceLens.charging => _chargingLens(context),
          },
        ],
      ),
      footer: _footer(context),
    );
  }

  // ── Titre ────────────────────────────────────────────────────────────────

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = Text(
      _view.subtitle,
      // « estimation » finit la phrase : elle ne doit pas être coupée.
      maxLines: 4,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    final arrival = widget.onPickArrival == null
        ? null
        : _ArrivalButton(
            label: _arrivalLabel,
            onPressed: widget.onPickArrival!,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(_view.title, style: theme.textTheme.titleLarge),
            ),
            IconButton(
              onPressed: widget.onToggleFavorite,
              visualDensity: VisualDensity.compact,
              tooltip: widget.isFavorite
                  ? tr('Retirer des favoris')
                  : tr('Ajouter aux favoris'),
              icon: Icon(widget.isFavorite ? Icons.star : Icons.star_border),
            ),
          ],
        ),
        if (ParkRadarBreakpoints.usesLargeText(context)) ...[
          subtitle,
          if (arrival != null) ...[
            const SizedBox(height: ParkRadarSpacing.xs),
            Align(alignment: AlignmentDirectional.centerStart, child: arrival),
          ],
        ] else
          Row(
            children: [
              Expanded(child: subtitle),
              if (arrival != null) ...[
                const SizedBox(width: ParkRadarSpacing.xs),
                arrival,
              ],
            ],
          ),
      ],
    );
  }

  /// « Maintenant », « À 18 h », « Demain 6 h ».
  String get _arrivalLabel {
    final arrival = _state.plannedArrival;
    if (arrival == null) return tr('Maintenant');
    final today = _state.place?.localTime(widget.now);
    final label = grammar.at(arrival, today ?? arrival);
    return '${label.substring(0, 1).toUpperCase()}${label.substring(1)}';
  }

  // ── Dans la rue ──────────────────────────────────────────────────────────

  List<Widget> _streetLens(BuildContext context) {
    final streets = listedStreets(_view.streets);
    final advice = _view.advice;
    if (advice == StreetAdvice.loading) return const [_LoadingRows()];
    return [
      if (advice != StreetAdvice.loop) ?_nextBest(),
      if (streets.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: ParkRadarSpacing.xs),
          child: Text(
            advice.hasTour ? _tourLabel : tr('Rues connues où se garer'),
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ),
      ..._rows(
        streets.length,
        more: advice.hasTour
            ? tr('Voir tout le tour')
            : tr('Voir les {count} rues', {'count': streets.length}),
        row: (index) => ParkStreetRow(
          option: streets[index],
          color: widget.streetColor(streets[index]),
          onTap: streets[index].spot == null
              ? null
              : () => widget.onOpenStreet(streets[index]),
        ),
      ),
      if (advice == StreetAdvice.exploring || _state.curbSpots.isNotEmpty)
        _SourceNote(_streetSource(streets)),
    ];
  }

  /// « Tour conseillé · 12 min environ » : la durée du trajet affiché, sinon
  /// celle du tour au départ de la destination.
  String get _tourLabel {
    final seconds =
        _state.route?.durationSeconds ??
        _state.loop?.tourDuration?.inSeconds.toDouble();
    return [
      _view.advice == StreetAdvice.exploring
          ? tr('Tour à explorer')
          : tr('Tour conseillé'),
      if (seconds != null)
        tr('{minutes}\u00A0min environ', {
          'minutes': (seconds / 60).ceil().clamp(1, 999),
        }),
    ].join(' · ');
  }

  String _streetSource(List<StreetOption> streets) {
    if (_view.advice == StreetAdvice.exploring) {
      return tr(
        'L’app ne sait pas si l’on peut se garer dans ces rues\u00A0: seul le '
        'panneau sur place le dit. Rues privées, ponts et tunnels sont '
        'écartés.',
      );
    }
    if (_state.isParis) {
      return [
        tr(
          'Places relevées par la Ville de Paris{years}\u00A0: le panneau '
          'sur place fait foi.',
          {'years': _surveyYears()},
        ),
        if (_state.loop?.difficulty != null)
          tr(
            'Le temps de recherche est une estimation, pas encore vérifiée sur '
            'le terrain.',
          ),
      ].join(' ');
    }
    return [
      if (_state.sources.isNotEmpty)
        _state.hasSensors
            ? tr(
                'Places et capteurs publiés par {publisher}. Une place libre '
                'peut être prise avant votre arrivée.',
                {'publisher': publishersOf(_state.sources)},
              )
            : tr(
                'Règles publiées par {publisher}\u00A0: le panneau sur place '
                'fait foi.',
                {'publisher': publishersOf(_state.sources)},
              )
      else
        tr(
          'Règles relevées par les contributeurs d’OpenStreetMap\u00A0: le panneau '
          'sur place fait foi.',
        ),
      if (streets.any((street) => street.arePlacesEstimated))
        tr('≈\u00A0: nombre estimé d’après la longueur du trottoir.'),
    ].join(' ');
  }

  /// « en 2020 », « entre 2019 et 2022 » : âge du relevé, qui explique qu'une
  /// place ait pu disparaître depuis.
  String _surveyYears() {
    final years = [for (final spot in _state.curbSpots) ?spot.surveyedAt?.year]
      ..sort();
    if (years.isEmpty) return '';
    return years.first == years.last
        ? tr(' en {year}', {'year': years.first})
        : tr(' entre {first} et {last}', {
            'first': years.first,
            'last': years.last,
          });
  }

  /// Quand la rue n'aide pas : le parking le plus utile, à un toucher.
  Widget? _nextBest() {
    final best = _view.bestGarage;
    if (best == null) return null;
    return _SuggestionCard(
      title: _usableGarages == 1
          ? tr('Un parking à proximité')
          : tr('Voir les {count} parkings à proximité', {
              'count': _usableGarages,
            }),
      subtitle: '${best.garage.name} · ${walkLabel(best.distanceMeters)}',
      onTap: () => widget.onLensSelected(PlaceLens.garages),
    );
  }

  // ── Parkings ─────────────────────────────────────────────────────────────

  List<Widget> _garageLens(BuildContext context) {
    final garages = _view.garages;
    if (garages.isEmpty) {
      return [
        if (_view.arePlacesLoading)
          const _LoadingRows()
        else
          _SourceNote(
            _isMissing(CityDataSource.osmGarages)
                ? tr('Les parkings n’ont pas pu être chargés cette fois.')
                : tr(
                    'OpenStreetMap ne connaît aucun parking ouvert au public '
                    'autour de cette adresse.',
                  ),
          ),
      ];
    }
    return [
      ..._rows(
        garages.length,
        // Fermés ou réservés, certains ne comptent pas dans le titre.
        more: tr('Voir tous les parkings'),
        row: (index) => ParkGarageRow(
          summary: garages[index],
          now: widget.now,
          onTap: () => widget.onOpenGarage(garages[index]),
          onGo: () => widget.onGoToGarage(garages[index]),
        ),
      ),
      _SourceNote(_garageSource()),
    ];
  }

  String _garageSource() {
    final insights = _state.insights!;
    final isCityMissing = _state.isParis && _isMissing(CityDataSource.garages);
    final isOsmMissing = _isMissing(CityDataSource.osmGarages);
    return [
      if (_state.isParis)
        switch ((isCityMissing, isOsmMissing)) {
          (false, false) => tr(
            'Parkings de la Ville de Paris, complétés par OpenStreetMap.',
          ),
          (true, _) => tr(
            'Les parkings de la Ville de Paris n’ont pas pu être chargés '
            'cette fois\u00A0: la liste est incomplète.',
          ),
          (_, true) => tr(
            'Les parkings privés d’OpenStreetMap n’ont pas pu être chargés '
            'cette fois\u00A0: la liste est incomplète.',
          ),
        }
      else ...[
        if (isOsmMissing)
          tr(
            'Les parkings d’OpenStreetMap n’ont pas pu être chargés cette '
            'fois\u00A0: la liste est incomplète.',
          )
        else
          tr('Parkings relevés dans OpenStreetMap.'),
        if (_isMissing(CityDataSource.liveOccupancy))
          tr(
            'Les places libres et les prix publiés n’ont pas pu être chargés.',
          ),
        if (insights.attributions.isNotEmpty)
          tr('Complétés par {sources}.', {
            'sources': insights.attributions.join(', '),
          }),
      ],
      tr('Tarifs et horaires publiés, qui peuvent avoir changé.'),
    ].join(' ');
  }

  // ── Bornes ───────────────────────────────────────────────────────────────

  List<Widget> _chargingLens(BuildContext context) {
    final stations = _view.stations;
    final destination = _state.destination!;
    return [
      ..._rows(
        stations.length,
        more: tr('Voir les {count} stations', {'count': stations.length}),
        row: (index) => ParkChargingRow(
          station: stations[index],
          distanceMeters: stations[index].distanceTo(destination),
          onTap: () => widget.onOpenStation(stations[index]),
          onGo: () => widget.onGoToStation(stations[index]),
        ),
      ),
      _SourceNote(
        _state.isParis
            ? tr(
                'Bornes Belib’, état publié en direct par la Ville de Paris. Une '
                'borne libre peut être prise avant votre arrivée.',
              )
            : tr('Bornes relevées dans OpenStreetMap, sans état en direct.'),
      ),
    ];
  }

  bool _isMissing(CityDataSource source) =>
      !(_state.insights?.isAvailable(source) ?? false);

  /// Premières lignes d'une liste, puis « Voir… » pour la déplier.
  List<Widget> _rows(
    int count, {
    required String more,
    required Widget Function(int index) row,
  }) {
    // Une seule ligne cachée ne vaut pas un bouton.
    final isFolded = count > _firstRows + 1 && !_unfolded.contains(_view.lens);
    return [
      for (var index = 0; index < (isFolded ? _firstRows : count); index++)
        ParkEntrance(rank: index, child: row(index)),
      if (isFolded)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const Key('show-all'),
            onPressed: () => setState(() => _unfolded.add(_view.lens)),
            icon: const Icon(Icons.expand_more),
            label: Text(more),
          ),
        ),
    ];
  }

  // ── Actions ──────────────────────────────────────────────────────────────

  Widget _footer(BuildContext context) {
    final isBusy = _state.routing;
    if (widget.isLeaving) {
      return Row(
        children: [
          Expanded(
            child: _PrimaryButton(
              icon: Icons.navigation,
              label: tr('Départ imminent…'),
              shortLabel: tr('Départ…'),
              isBusy: true,
              onPressed: null,
            ),
          ),
          const SizedBox(width: ParkRadarSpacing.xs),
          IconButton.outlined(
            onPressed: widget.onStay,
            tooltip: tr('Ne pas partir tout de suite'),
            icon: const Icon(Icons.close),
          ),
        ],
      );
    }
    if (_state.phase == ParkingMapPhase.preview) {
      return Row(
        children: [
          Expanded(
            child: _PrimaryButton(
              icon: Icons.gps_fixed,
              label: tr('Démarrer avec le GPS'),
              shortLabel: tr('Démarrer'),
              isBusy: isBusy,
              onPressed: _state.canStartGuidance ? widget.onStart : null,
            ),
          ),
          const SizedBox(width: ParkRadarSpacing.xs),
          IconButton.outlined(
            onPressed: widget.onClosePreview,
            tooltip: tr('Fermer l’aperçu'),
            icon: const Icon(Icons.close),
          ),
        ],
      );
    }
    final (label, onPressed) = switch (_view.lens) {
      PlaceLens.street when _view.advice == StreetAdvice.loading => (
        tr('Y aller'),
        widget.onLeaveEarly,
      ),
      PlaceLens.street when _view.advice.hasTour => (
        _view.advice == StreetAdvice.loop
            ? tr('Y aller')
            : tr('Explorer ces rues'),
        _state.canStartGuidance ? widget.onStart : null,
      ),
      PlaceLens.garages when _view.targetGarage != null => (
        goToGarageButton(_view.targetGarage!.garage),
        () => widget.onGoToGarage(_view.targetGarage!),
      ),
      PlaceLens.charging when _view.bestStation != null => (
        tr('Aller à la borne la plus proche'),
        () => widget.onGoToStation(_view.bestStation!),
      ),
      _ => (tr('Aller à l’adresse'), widget.onGoToDestination),
    };
    final hasTour = _view.lens == PlaceLens.street && _view.advice.hasTour;
    final canRoute = hasTour && _state.canStartGuidance;
    return Row(
      children: [
        Expanded(
          child: _PrimaryButton(
            icon: Icons.navigation,
            label: label,
            isBusy: isBusy,
            onPressed: onPressed,
          ),
        ),
        if (_view.lens == PlaceLens.street &&
            _view.advice == StreetAdvice.failed) ...[
          const SizedBox(width: ParkRadarSpacing.xs),
          IconButton.outlined(
            onPressed: widget.onRetry,
            tooltip: tr('Réessayer'),
            icon: const Icon(Icons.refresh),
          ),
        ],
        if (hasTour) ...[
          if (_view.advice == StreetAdvice.exploring) ...[
            const SizedBox(width: ParkRadarSpacing.xs),
            IconButton.outlined(
              onPressed: isBusy ? null : widget.onGoToDestination,
              tooltip: tr('Aller à l’adresse'),
              icon: const Icon(Icons.place_outlined),
            ),
          ],
          const SizedBox(width: ParkRadarSpacing.xs),
          IconButton.outlined(
            onPressed: canRoute && !isBusy ? widget.onPreview : null,
            tooltip: tr('Prévisualiser la boucle'),
            icon: const Icon(Icons.alt_route),
          ),
          if (widget.onDemo case final onDemo?
              when _view.advice == StreetAdvice.loop) ...[
            const SizedBox(width: ParkRadarSpacing.xs),
            IconButton.outlined(
              onPressed: canRoute && !isBusy ? onDemo : null,
              tooltip: tr('Voir une démo du guidage'),
              icon: const Icon(Icons.play_arrow),
            ),
          ],
        ],
      ],
    );
  }
}

/// Heure d'arrivée, à toucher pour en changer.
class _ArrivalButton extends StatelessWidget {
  const _ArrivalButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final brand = context.parkRadarColors.brand;
    return Tooltip(
      message: tr('Changer l’heure d’arrivée'),
      child: TextButton.icon(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          textStyle: Theme.of(context).textTheme.labelLarge,
          foregroundColor: brand,
          backgroundColor: brand.withValues(alpha: 0.1),
        ),
        icon: const Icon(Icons.schedule, size: 17),
        label: Text(label),
      ),
    );
  }
}

/// Action principale, avec un tour d'attente pendant le calcul du trajet.
class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.icon,
    required this.label,
    required this.isBusy,
    required this.onPressed,
    this.shortLabel,
  });

  final IconData icon;
  final String label;

  /// Affiché en grands caractères, où [label] serait coupé ; « Y aller » si
  /// rien n'est précisé.
  final String? shortLabel;
  final bool isBusy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => ParkPress(
    child: FilledButton.icon(
      onPressed: isBusy ? null : onPressed,
      icon: isBusy
          ? SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            )
          : Icon(icon),
      // Un peu plus petit plutôt que coupé.
      label: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          ParkRadarBreakpoints.usesLargeText(context)
              ? shortLabel ?? tr('Y aller')
              : label,
          semanticsLabel: label,
          maxLines: 1,
        ),
      ),
    ),
  );
}

/// D'où viennent les lignes au-dessus, et ce qu'elles ne garantissent pas.
class _SourceNote extends StatelessWidget {
  const _SourceNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: ParkRadarSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 16, color: muted),
          const SizedBox(width: ParkRadarSpacing.xs),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = context.parkRadarColors.info;
    return Material(
      color: tone.background,
      shape: RoundedRectangleBorder(
        borderRadius: ParkRadarRadii.card,
        side: BorderSide(color: tone.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(ParkRadarSpacing.sm),
          child: Row(
            children: [
              const ParkGarageBadge(isUsable: true),
              const SizedBox(width: ParkRadarSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: tone.foreground,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: tone.foreground,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: tone.foreground),
            ],
          ),
        ),
      ),
    );
  }
}

/// Place tenue par les lignes en cours de chargement.
class _LoadingRows extends StatelessWidget {
  const _LoadingRows();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.12);
    Widget bar(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: ParkRadarRadii.pill,
      ),
    );
    return Semantics(
      container: true,
      liveRegion: true,
      label: tr('Recherche des places en cours'),
      child: ExcludeSemantics(
        child: ParkShimmer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final width in const [170.0, 120.0, 150.0])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: ParkRadarSpacing.sm),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          bar(width, 13),
                          const SizedBox(height: 8),
                          bar(width * 0.7, 10),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
