import 'dart:async';

import 'package:flutter/material.dart';

import '../config.dart';
import '../design_system/design_system.dart';
import '../models/city_insights.dart';
import '../services/paris_parking_rules.dart';
import '../services/paris_time.dart';
import '../services/parking_timer_store.dart';
import 'park_insights.dart';

/// Durées proposées pour la fin du ticket. Le stationnement visiteur est
/// limité à 6 heures consécutives au même emplacement (Ville de Paris).
const parkTimerDurations = <Duration>[
  if (AppConfig.debugShortTimer) Duration(minutes: 1),
  Duration(minutes: 30),
  Duration(hours: 1),
  Duration(minutes: 90),
  Duration(hours: 2),
  Duration(hours: 3),
  Duration(hours: 4),
  Duration(hours: 6),
];

/// « 30 min », « 1 h », « 1 h 30 ».
String formatStay(Duration duration) {
  final minutes = duration.inMinutes;
  if (minutes < 60) return '$minutes min';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours h' : '$hours h ${rest.toString().padLeft(2, '0')}';
}

/// « 16 h 40 » (heure locale de l'appareil).
String formatClock(DateTime moment) =>
    '${moment.hour} h ${moment.minute.toString().padLeft(2, '0')}';

/// Fiche « voiture garée » : depuis quand, où, si c'est payant, la fin du
/// ticket avec rappel, un repère libre, et les actions utiles au retour.
///
/// La fiche se rafraîchit seule (compte à rebours) tant qu'elle est affichée.
class ParkParkedCard extends StatefulWidget {
  const ParkParkedCard({
    super.key,
    required this.parkedAt,
    required this.timer,
    required this.onRelease,
    this.tariff,
    this.vehicle = TariffVehicle.car,
    this.hasDisabledPermit = false,
    this.distanceLabel,
    this.reminderSupported = false,
    this.busy = false,
    this.onWalkToCar,
    this.onSetTimer,
    this.onEditNote,
    this.onPay,
    this.destinationLabel,
    this.onWalkToDestination,
    this.clock,
  });

  final DateTime? parkedAt;
  final ParkingTimer timer;
  final VoidCallback onRelease;

  /// Grille de la zone, si elle est connue (sinon seules les règles horaires
  /// sont affichées).
  final StreetParkingTariff? tariff;
  final TariffVehicle vehicle;

  /// Titulaire d'une CMI « stationnement » : la voirie est gratuite.
  final bool hasDisabledPermit;

  /// « à 350 m au nord-est », ou null si la position courante est inconnue.
  final String? distanceLabel;

  /// Vrai si le système sait notifier à la fin du ticket.
  final bool reminderSupported;
  final bool busy;
  final VoidCallback? onWalkToCar;
  final VoidCallback? onSetTimer;
  final VoidCallback? onEditNote;
  final VoidCallback? onPay;

  /// « Destination à 350 m » : le dernier bout se fait à pied. Null si
  /// aucune destination n'est connue ou si la voiture est devant.
  final String? destinationLabel;
  final VoidCallback? onWalkToDestination;
  final DateTime Function()? clock;

  @override
  State<ParkParkedCard> createState() => _ParkParkedCardState();
}

class _ParkParkedCardState extends State<ParkParkedCard> {
  Timer? _ticker;

  DateTime get _now => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    // Une image toutes les 20 s suffit à un affichage à la minute.
    _ticker = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _elapsedLabel(DateTime parkedAt) {
    final elapsed = _now.difference(parkedAt);
    if (elapsed.isNegative || elapsed.inMinutes < 1) return 'à l’instant';
    if (elapsed.inHours < 1) return 'il y a ${elapsed.inMinutes} min';
    if (elapsed.inHours < 24) {
      return 'il y a ${formatStay(Duration(minutes: elapsed.inMinutes))}';
    }
    final days = elapsed.inDays;
    return 'il y a $days jour${days > 1 ? 's' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final parkedAt = widget.parkedAt;
    final nowParis = atParis(_now);
    final paid = ParisStreetParkingRules.isPaidAt(nowParis);
    final change = ParisStreetParkingRules.nextChange(nowParis);
    final tariff = widget.tariff;
    final rates = tariff?.hourlyRates(
      vehicle: widget.vehicle,
      saturday: nowParis.weekday == DateTime.saturday,
    );
    final free = !paid || widget.hasDisabledPermit;
    final ruleTone = free ? colors.success : colors.info;
    final rate = paid && rates != null && rates.isNotEmpty
        ? ' · ${formatEuros(rates.first)}/h (zone ${tariff!.zone})'
        : '';
    final ruleLabel = widget.hasDisabledPermit
        ? (paid
              ? 'Gratuit avec votre carte · Ticket HANDI sur place payante'
              : 'Gratuit')
        : paid
        ? 'Payant jusqu’à ${formatRelativeHour(change, nowParis)}$rate'
        : 'Gratuit jusqu’à ${formatRelativeHour(change, nowParis)}';

    final subtitle = [
      if (parkedAt != null) 'Garé ${_elapsedLabel(parkedAt)}',
      if (widget.distanceLabel != null) 'voiture ${widget.distanceLabel}',
    ].join(' · ');

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.local_parking, color: colors.success.foreground),
            const SizedBox(width: ParkRadarSpacing.xs),
            Expanded(
              child: Text(
                'Stationnement enregistré',
                style: theme.textTheme.titleLarge,
              ),
            ),
          ],
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: ParkRadarSpacing.xxs),
          Text(subtitle, style: theme.textTheme.bodyMedium),
        ],
        const SizedBox(height: ParkRadarSpacing.sm),
        Semantics(
          container: true,
          label: ruleLabel,
          child: ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: ruleTone.background,
                border: Border.all(color: ruleTone.border),
                borderRadius: ParkRadarRadii.control,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: ParkRadarSpacing.sm,
                  vertical: ParkRadarSpacing.xs,
                ),
                child: Row(
                  children: [
                    Icon(
                      widget.hasDisabledPermit
                          ? Icons.accessible
                          : free
                          ? Icons.check_circle_outline
                          : Icons.euro,
                      size: ParkRadarSizes.compactIcon,
                      color: ruleTone.foreground,
                    ),
                    const SizedBox(width: ParkRadarSpacing.xs),
                    Expanded(
                      child: Text(
                        ruleLabel,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: ruleTone.foreground,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: ParkRadarSpacing.xxs),
        if (widget.timer.endsAt == null && widget.timer.note == null)
          // Rien de réglé : les deux invitations tiennent sur une ligne.
          Wrap(
            spacing: ParkRadarSpacing.xxs,
            children: [
              if (widget.onSetTimer != null)
                TextButton.icon(
                  onPressed: widget.onSetTimer,
                  icon: const Icon(Icons.alarm_add),
                  label: const Text('Fin du ticket'),
                ),
              if (widget.onEditNote != null)
                TextButton.icon(
                  onPressed: widget.onEditNote,
                  icon: const Icon(Icons.push_pin_outlined),
                  label: const Text('Ajouter un repère'),
                ),
            ],
          )
        else ...[
          _timerRow(context),
          _noteRow(context),
        ],
        const SizedBox(height: ParkRadarSpacing.xxs),
        Wrap(
          spacing: ParkRadarSpacing.xs,
          runSpacing: ParkRadarSpacing.xs,
          children: [
            if (widget.onWalkToCar != null)
              FilledButton.tonalIcon(
                onPressed: widget.onWalkToCar,
                icon: const Icon(Icons.directions_walk, size: 18),
                label: const Text('Y aller à pied'),
              ),
            if (widget.onPay != null)
              OutlinedButton.icon(
                onPressed: widget.onPay,
                icon: const Icon(Icons.euro, size: 18),
                label: const Text('Payer'),
              ),
            if (widget.destinationLabel != null &&
                widget.onWalkToDestination != null)
              Semantics(
                label:
                    'Itinéraire à pied vers votre destination, '
                    '${widget.destinationLabel}',
                button: true,
                child: ExcludeSemantics(
                  child: OutlinedButton.icon(
                    onPressed: widget.onWalkToDestination,
                    icon: const Icon(Icons.flag_outlined, size: 18),
                    label: Text(widget.destinationLabel!),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: ParkRadarSpacing.sm),
        FilledButton.icon(
          onPressed: widget.busy ? null : widget.onRelease,
          icon: widget.busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.directions_car_filled_outlined),
          label: const Text('Je libère ma place'),
        ),
      ],
    );
  }

  Widget _timerRow(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final endsAt = widget.timer.endsAt;
    if (endsAt == null) {
      if (widget.onSetTimer == null) return const SizedBox.shrink();
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: widget.onSetTimer,
          icon: const Icon(Icons.alarm_add),
          label: const Text('Fin du ticket'),
        ),
      );
    }
    final remaining = endsAt.difference(_now);
    final over = remaining.isNegative;
    final soon = !over && remaining <= const Duration(minutes: 10);
    final tone = over
        ? colors.danger
        : soon
        ? colors.warning
        : colors.neutral;
    final detail = over
        ? (remaining.inMinutes == 0
              ? 'terminée à l’instant'
              : 'dépassée depuis '
                    '${formatStay(Duration(minutes: -remaining.inMinutes))}')
        : remaining.inMinutes < 1
        ? 'dans moins d’une minute'
        : 'dans ${formatStay(Duration(minutes: remaining.inMinutes))}';
    final label = 'Fin du ticket à ${formatClock(endsAt.toLocal())} · $detail';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.alarm, size: 20, color: tone.foreground),
            const SizedBox(width: ParkRadarSpacing.xs),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: tone.foreground,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (widget.onSetTimer != null)
              TextButton(
                onPressed: widget.onSetTimer,
                child: const Text('Modifier'),
              ),
          ],
        ),
        if (!widget.reminderSupported)
          Text(
            'Sur cet appareil, le rappel ne s’affiche que lorsque l’app est '
            'ouverte.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  Widget _noteRow(BuildContext context) {
    final theme = Theme.of(context);
    final note = widget.timer.note;
    if (widget.onEditNote == null && note == null) {
      return const SizedBox.shrink();
    }
    if (note == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: widget.onEditNote,
          icon: const Icon(Icons.push_pin_outlined),
          label: const Text('Ajouter un repère'),
        ),
      );
    }
    return Row(
      children: [
        Icon(
          Icons.push_pin,
          size: 20,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: ParkRadarSpacing.xs),
        Expanded(
          child: Text(
            note,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium,
          ),
        ),
        if (widget.onEditNote != null)
          IconButton(
            onPressed: widget.onEditNote,
            tooltip: 'Modifier le repère',
            icon: const Icon(Icons.edit_outlined),
          ),
      ],
    );
  }
}

/// Choix fait dans [ParkTimerSheet] : une durée, ou la suppression du rappel.
class ParkTimerChoice {
  const ParkTimerChoice.duration(Duration this.duration);
  const ParkTimerChoice.remove() : duration = null;

  final Duration? duration;

  bool get isRemoval => duration == null;
}

/// Feuille « Fin du ticket » : une durée par ligne, avec l'heure de fin et,
/// si la grille de la zone est connue, le coût estimé.
class ParkTimerSheet extends StatelessWidget {
  const ParkTimerSheet({
    super.key,
    required this.now,
    required this.hasTimer,
    required this.reminderSupported,
    this.tariff,
    this.vehicle = TariffVehicle.car,
    this.hasDisabledPermit = false,
  });

  /// Titulaire d'une CMI « stationnement » : aucun coût à estimer.
  final bool hasDisabledPermit;

  /// Instant de référence : le ticket court à partir de maintenant.
  final DateTime now;
  final bool hasTimer;
  final bool reminderSupported;
  final StreetParkingTariff? tariff;
  final TariffVehicle vehicle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nowParis = atParis(now);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: ListView(
          key: const Key('timer-sheet'),
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            ParkRadarSpacing.md,
            0,
            ParkRadarSpacing.md,
            ParkRadarSpacing.lg,
          ),
          children: [
            Text('Fin du ticket', style: theme.textTheme.titleLarge),
            const SizedBox(height: ParkRadarSpacing.xxs),
            Text(
              reminderSupported
                  ? 'Choisissez la durée payée : ParkRadar vous prévient '
                        '10 minutes avant la fin, puis à la fin.'
                  : 'Choisissez la durée payée : le compte à rebours '
                        's’affiche dans l’app.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: ParkRadarSpacing.xs),
            for (final duration in parkTimerDurations)
              ListTile(
                contentPadding: EdgeInsets.zero,
                minTileHeight: ParkRadarSizes.minimumTouchTarget,
                leading: const Icon(Icons.timer_outlined),
                title: Text(formatStay(duration)),
                subtitle: Text(
                  'jusqu’à ${formatClock(now.add(duration).toLocal())}',
                ),
                trailing: switch (tariff == null || hasDisabledPermit
                    ? null
                    : estimateStreetCost(
                        tariff!,
                        nowParis,
                        duration,
                        vehicle: vehicle,
                      )) {
                  null => null,
                  0 => const Text('gratuit'),
                  final double cost => Text(
                    formatEuros(cost),
                    style: theme.textTheme.titleMedium,
                  ),
                },
                onTap: () =>
                    Navigator.pop(context, ParkTimerChoice.duration(duration)),
              ),
            if (hasTimer)
              TextButton.icon(
                onPressed: () =>
                    Navigator.pop(context, const ParkTimerChoice.remove()),
                icon: const Icon(Icons.alarm_off),
                label: const Text('Supprimer le rappel'),
              ),
            const SizedBox(height: ParkRadarSpacing.xs),
            Text(
              'Les coûts sont des estimations au tarif visiteur ; ParkRadar '
              'ne paie pas à votre place et ne sait pas ce que vous avez '
              'réellement réglé. Durée maximale : 6 heures au même '
              'emplacement.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
