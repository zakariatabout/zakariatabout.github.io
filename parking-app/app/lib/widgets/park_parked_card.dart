import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../config.dart';
import '../design_system/design_system.dart';
import '../models/city_insights.dart';
import '../services/curb_spot_rules.dart';
import '../services/paris_parking_rules.dart';
import '../services/paris_time.dart';
import '../services/parked_curb.dart';
import '../services/parking_reminder_service.dart';
import '../services/parking_timer_store.dart';
import '../services/street_names.dart';
import 'park_insights.dart';
import 'park_responsive_map_panel.dart';
import 'park_sheet_parts.dart';

/// Durées proposées pour la fin du ticket. À Paris, le stationnement visiteur
/// est limité à 6 heures consécutives au même emplacement ; ailleurs, la
/// limite est celle du panneau.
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
String formatStay(Duration duration) => grammar.duration(duration.inMinutes);

/// « jusqu’à 16 h 40 » : l'heure de fin d'un ticket, à la minute près.
String _untilClock(DateTime moment) => grammar.untilClock(moment.toLocal());

/// Avertissement « marché » de la fiche voiture garée.
@immutable
class ParkedMarketNotice {
  const ParkedMarketNotice({
    required this.marketName,
    required this.title,
    required this.detail,
    required this.urgent,
    required this.sessionStart,
    this.alertAt,
  });

  /// « Marché Bastille ».
  final String marketName;

  /// « Marché Bastille : demain 7 h – 13 h 30 ».
  final String title;

  /// Où est la voiture par rapport à l'emprise, et la prudence à garder.
  final String detail;

  /// Vrai si le marché est en cours ou commence dans les 24 heures.
  final bool urgent;
  final DateTime sessionStart;

  /// La veille du marché à 19 h (heure de Paris), si ce moment est encore
  /// à venir : c'est l'heure du rappel proposé. Null sinon.
  final DateTime? alertAt;

  /// Heure du rappel, la veille du marché.
  static const int alertHour = 19;
}

/// Prochain marché à signaler parmi ceux relevés près de la voiture : celui
/// qui se tient le plus tôt (en cours, ou dans les sept jours), puis le plus
/// proche. Null si aucun n'a de créneau publié.
///
/// L'avertissement ne dit jamais que le stationnement est interdit : la Ville
/// publie l'emprise et les horaires du marché, pas l'arrêté de stationnement.
/// Seuls les panneaux font foi.
ParkedMarketNotice? parkedMarketNotice(
  List<ParkedMarket> markets,
  DateTime now,
) {
  final nowParis = atParis(now);
  ({ParkedMarket entry, MarketSession session})? best;
  for (final entry in markets) {
    final session = entry.market.nextSession(nowParis);
    if (session == null) continue;
    final current = best;
    if (current == null ||
        session.start.isBefore(current.session.start) ||
        (session.start.isAtSameMomentAs(current.session.start) &&
            entry.distanceMeters < current.entry.distanceMeters)) {
      best = (entry: entry, session: session);
    }
  }
  if (best == null) return null;
  final session = best.session;
  final entry = best.entry;
  final name = prettyStreetName(entry.market.name);
  final ongoing = session.isOngoingAt(nowParis);
  final title = ongoing
      ? tr('{market}\u00A0: en cours {until}', {
          'market': name,
          'until': grammar.until(session.end, session.start),
        })
      : tr('{market}\u00A0: {start} – {end}', {
          'market': name,
          'start': grammar.moment(session.start, nowParis, saysToday: true),
          'end': grammar.moment(session.end, session.start),
        });
  final where = entry.isOnFootprint
      ? tr(
          'Votre voiture est sur l’emprise publiée de ce marché, ou tout '
          'contre.',
        )
      : tr('Emprise du marché à environ {distance} de votre voiture.', {
          'distance': formatDistance(entry.distanceMeters),
        });
  final start = atParis(session.start);
  final eve = nextParisHour(
    DateTime.utc(start.year, start.month, start.day - 1, 12),
    ParkedMarketNotice.alertHour,
  );
  return ParkedMarketNotice(
    marketName: name,
    title: title,
    detail:
        '$where '
        '${tr('Le stationnement peut y être interdit ce jour-là\u00A0: fiez-vous aux panneaux.')}',
    urgent:
        ongoing || session.start.difference(now) <= const Duration(hours: 24),
    sessionStart: session.start,
    alertAt: !ongoing && eve.isAfter(now.add(const Duration(minutes: 1)))
        ? eve
        : null,
  );
}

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
    this.isParis = true,
    this.tariff,
    this.vehicle = TariffVehicle.car,
    this.hasDisabledPermit = false,
    this.distanceLabel,
    this.reminderSupported = false,
    this.busy = false,
    this.onWalkToCar,
    this.onSetTimer,
    this.onStreetAlert,
    this.onEditNote,
    this.onPay,
    this.destinationLabel,
    this.onWalkToDestination,
    this.onMarketAlert,
    this.onShare,
    this.clock,
  });

  final DateTime? parkedAt;
  final ParkingTimer timer;
  final VoidCallback onRelease;

  /// Vrai si la voiture est garée à Paris : les heures payantes y sont les
  /// mêmes dans toute la ville. Ailleurs, ce sont celles de la rue si elles
  /// sont connues ([ParkingTimer.curb]), et le panneau fait foi.
  final bool isParis;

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

  /// Null à côté de la voiture : on y est.
  final VoidCallback? onWalkToCar;
  final VoidCallback? onSetTimer;

  /// « Me prévenir » avant que la rue devienne payante, ou interdite.
  final ValueChanged<DateTime>? onStreetAlert;
  final VoidCallback? onEditNote;
  final VoidCallback? onPay;

  /// « Destination à 350 m » : le dernier bout se fait à pied. Null si
  /// aucune destination n'est connue ou si la voiture est devant.
  final String? destinationLabel;
  final VoidCallback? onWalkToDestination;

  /// « Me prévenir la veille » d'un marché proche de la voiture. Le bouton
  /// n'apparaît que si le système sait notifier et que la veille est encore
  /// à venir.
  final ValueChanged<ParkedMarketNotice>? onMarketAlert;

  /// Dire à un proche où elle est.
  final VoidCallback? onShare;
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
    if (elapsed.isNegative || elapsed.inMinutes < 1) {
      return tr('Garé à l’instant');
    }
    if (elapsed.inHours < 24) {
      return tr('Garé il y a {duration}', {'duration': formatStay(elapsed)});
    }
    return trCount(
      elapsed.inDays,
      'Garé il y a {count} jour',
      'Garé il y a {count} jours',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final parkedAt = widget.parkedAt;
    final garage = widget.timer.garage;
    // Une carte de stationnement dispense de payer, pas de bouger.
    final change = switch (widget.timer.changeAfter(
      _now,
      isParis: widget.isParis,
    )) {
      final change? when change.isBan || !widget.hasDisabledPermit => change,
      _ => null,
    };
    final isFreeForNow = change != null && widget.isParis;
    final hasTimer = widget.timer.endsAt != null;
    final curb = garage == null && !widget.isParis ? widget.timer.curb : null;
    final (:tone, :icon, :label) = garage != null
        ? (
            tone: colors.info,
            icon: Icons.garage_outlined,
            label: [garage.name, ?garage.price].join(' · '),
          )
        : widget.isParis
        ? _parisRule(colors)
        : curb != null
        ? _curbRule(colors, curb)
        : (
            tone: colors.neutral,
            icon: Icons.signpost_outlined,
            label: widget.hasDisabledPermit
                ? tr(
                    'Lisez le panneau\u00A0: les droits de votre carte changent d’un '
                    'pays à l’autre',
                  )
                : tr(
                    'Lisez le panneau\u00A0: heures payantes et durée maximale y '
                    'sont affichées',
                  ),
          );

    final actions = _actions(
      isPaymentDue:
          widget.isParis &&
          garage == null &&
          !hasTimer &&
          !widget.hasDisabledPermit &&
          ParisStreetParkingRules.isPaidAt(atParis(_now)),
      canPay: !isFreeForNow,
      canSetTimer: !hasTimer && !isFreeForNow,
    );
    final subtitle = [
      if (parkedAt != null) _elapsedLabel(parkedAt),
      if (widget.distanceLabel case final distance?)
        tr('voiture {where}', {'where': distance}),
    ].join(' · ');

    final details = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.local_parking, color: colors.success.foreground),
            const SizedBox(width: ParkRadarSpacing.xs),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  tr('Stationnement enregistré'),
                  style: theme.textTheme.titleLarge,
                ),
              ),
            ),
          ],
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: ParkRadarSpacing.xxs),
          Text(subtitle, style: theme.textTheme.bodyMedium),
        ],
        const SizedBox(height: ParkRadarSpacing.sm),
        DecoratedBox(
          decoration: BoxDecoration(
            color: tone.background,
            border: Border.all(color: tone.border),
            borderRadius: ParkRadarRadii.control,
          ),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: ParkRadarSpacing.sm,
                    vertical: ParkRadarSpacing.xs,
                  ),
                  child: MergeSemantics(
                    child: Row(
                      children: [
                        Icon(
                          icon,
                          size: ParkRadarSizes.compactIcon,
                          color: tone.foreground,
                        ),
                        const SizedBox(width: ParkRadarSpacing.xs),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: tone.foreground,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (curb != null)
                                Text(
                                  tr(
                                    'D’après la carte\u00A0: le panneau fait foi.',
                                  ),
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
                ),
              ),
              if (change != null && !hasTimer && widget.onStreetAlert != null)
                TextButton(
                  onPressed: () => widget.onStreetAlert!(change.at),
                  child: Text(tr('Me prévenir')),
                ),
            ],
          ),
        ),
        if (parkedMarketNotice(widget.timer.markets, _now) case final notice?)
          _marketNotice(context, notice),
        const SizedBox(height: ParkRadarSpacing.xxs),
        if (widget.timer.endsAt case final endsAt?) _timerRow(context, endsAt),
        if (widget.timer.note case final note?) _noteRow(context, note),
        const SizedBox(height: ParkRadarSpacing.xs),
        ParkActionGrid(actions.others),
      ],
    );
    return ParkSheetContent(
      body: details,
      // Toujours sous les yeux, même quand le reste défile.
      footer: ParkMainAction(actions.main, isQuiet: actions.isQuiet),
    );
  }

  /// Garé depuis si peu qu'on est encore devant la voiture, ou presque.
  static const _justParked = Duration(minutes: 15);

  /// L'action du moment, et les autres.
  ///
  /// On vient de se garer : payer, puis finir à pied. On revient : retrouver la
  /// voiture, puis repartir.
  ({ParkAction main, List<ParkAction> others, bool isQuiet}) _actions({
    required bool isPaymentDue,
    required bool canPay,
    required bool canSetTimer,
  }) {
    final parkedAt = widget.parkedAt;
    final isArriving =
        parkedAt != null && _now.difference(parkedAt) < _justParked;
    final pay = widget.onPay == null || !canPay
        ? null
        : ParkAction(icon: Icons.euro, label: tr('Payer'), onTap: widget.onPay);
    final walkToCar = widget.onWalkToCar == null
        ? null
        : ParkAction(
            icon: Icons.directions_walk,
            label: tr('Retrouver ma voiture'),
            onTap: widget.onWalkToCar,
          );
    final destination = widget.destinationLabel;
    final walkOn = destination == null || widget.onWalkToDestination == null
        ? null
        : ParkAction(
            icon: widget.onWalkToCar == null
                ? Icons.directions_walk
                : Icons.flag_outlined,
            label: destination,
            semanticsLabel: tr(
              'Itinéraire à pied vers votre destination, {place}',
              {'place': destination},
            ),
            onTap: widget.onWalkToDestination,
          );
    final release = ParkAction(
      icon: Icons.directions_car_filled_outlined,
      label: tr('Je libère ma place'),
      isBusy: widget.busy,
      onTap: widget.onRelease,
    );
    final main = isArriving
        ? (isPaymentDue ? pay : null) ?? walkOn ?? walkToCar ?? release
        : walkToCar ?? release;
    return (
      main: main,
      others: [
        for (final action in [
          pay,
          walkToCar,
          walkOn,
          if (canSetTimer && widget.onSetTimer != null)
            ParkAction(
              icon: Icons.alarm_add,
              label: tr('Fin du ticket'),
              onTap: widget.onSetTimer,
            ),
          if (widget.timer.note == null && widget.onEditNote != null)
            ParkAction(
              icon: Icons.push_pin_outlined,
              label: tr('Ajouter un repère'),
              onTap: widget.onEditNote,
            ),
          if (widget.onShare != null)
            ParkAction(
              icon: Icons.ios_share,
              label: tr('Partager'),
              semanticsLabel: tr('Dire à un proche où est garée la voiture'),
              onTap: widget.onShare,
            ),
          release,
        ])
          if (action != null && action != main) action,
      ],
      // Libérer une place qu'on vient de prendre n'est pas ce qu'on cherche.
      isQuiet: isArriving && main == release,
    );
  }

  /// Ce que la rue permet en ce moment, hors de Paris.
  ({ParkRadarTone tone, IconData icon, String label}) _curbRule(
    ParkRadarColors colors,
    ParkedCurb curb,
  ) {
    final status = curbSpotStatus(
      curb.spot,
      _now,
      vehicle: widget.vehicle,
      hasDisabledPermit: widget.hasDisabledPermit,
    );
    final (tone, icon) = switch (status.access) {
      CurbSpotAccess.free => (colors.success, Icons.check_circle_outline),
      CurbSpotAccess.paid => (colors.info, Icons.euro),
      CurbSpotAccess.allowed => (colors.info, Icons.local_parking),
      CurbSpotAccess.conditional => (colors.info, Icons.info_outline),
      CurbSpotAccess.reserved ||
      CurbSpotAccess.forbidden => (colors.warning, Icons.warning_amber),
    };
    return (
      tone: tone,
      icon: icon,
      label: [status.headline, ?status.detail].join('. '),
    );
  }

  /// Payant ou gratuit, et jusqu'à quand : la règle commune à tout Paris.
  ({ParkRadarTone tone, IconData icon, String label}) _parisRule(
    ParkRadarColors colors,
  ) {
    final nowParis = atParis(_now);
    final paid = ParisStreetParkingRules.isPaidAt(nowParis);
    if (widget.hasDisabledPermit) {
      return (
        tone: colors.success,
        icon: Icons.accessible,
        label: paid
            ? tr('Gratuit avec votre carte · Ticket HANDI sur place payante')
            : tr('Gratuit'),
      );
    }
    final until = grammar.until(
      ParisStreetParkingRules.nextChange(nowParis),
      nowParis,
    );
    if (!paid) {
      return (
        tone: colors.success,
        icon: Icons.check_circle_outline,
        label: tr('Gratuit {until}', {'until': until}),
      );
    }
    final tariff = widget.tariff;
    final rates = tariff?.hourlyRates(
      vehicle: widget.vehicle,
      saturday: nowParis.weekday == DateTime.saturday,
    );
    final rate = rates != null && rates.isNotEmpty
        ? tr(' · {price}/h (zone\u00A0{zone})', {
            'price': formatEuros(rates.first),
            'zone': tariff!.zone,
          })
        : '';
    return (
      tone: colors.info,
      icon: Icons.euro,
      label: '${tr('Payant {until}', {'until': until})}$rate',
    );
  }

  Widget _marketNotice(BuildContext context, ParkedMarketNotice notice) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final tone = notice.urgent ? colors.warning : colors.neutral;
    final alertAt = widget.timer.marketAlertAt;
    final alertPlanned = alertAt != null && alertAt.isAfter(_now);
    final canAskAlert =
        !alertPlanned &&
        notice.alertAt != null &&
        widget.reminderSupported &&
        widget.onMarketAlert != null;
    return Padding(
      padding: const EdgeInsets.only(top: ParkRadarSpacing.xs),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tone.background,
          border: Border.all(color: tone.border),
          borderRadius: ParkRadarRadii.control,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            ParkRadarSpacing.sm,
            ParkRadarSpacing.xs,
            ParkRadarSpacing.sm,
            ParkRadarSpacing.xs,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                label: '${notice.title}. ${notice.detail}',
                child: ExcludeSemantics(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.storefront,
                        size: ParkRadarSizes.compactIcon,
                        color: tone.foreground,
                      ),
                      const SizedBox(width: ParkRadarSpacing.xs),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              notice.title,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: tone.foreground,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              notice.detail,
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
              ),
              if (alertPlanned)
                Padding(
                  padding: const EdgeInsets.only(top: ParkRadarSpacing.xxs),
                  child: Text(
                    tr('Rappel prévu {when}.', {
                      'when': grammar.todayAt(atParis(alertAt), atParis(_now)),
                    }),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: tone.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              else if (canAskAlert)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => widget.onMarketAlert!(notice),
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: Text(tr('Me prévenir la veille')),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Fin du ticket, et le temps qu'il reste.
  (String, String?) _ticketLabel(DateTime endsAt) {
    final left = endsAt.difference(_now);
    if (left.isNegative) {
      return left.inMinutes == 0
          ? (tr('Ticket terminé à l’instant'), null)
          : (
              tr('Ticket dépassé de {duration}', {
                'duration': formatStay(-left),
              }),
              null,
            );
    }
    return (
      tr('Ticket {until}', {'until': _untilClock(endsAt)}),
      left.inMinutes < 1
          ? tr('moins d’une minute')
          : tr('encore {duration}', {'duration': formatStay(left)}),
    );
  }

  /// La rue devient payante ou interdite : quand on sera prévenu.
  (String, String?) _changeLabel(StreetChange change) {
    final now = widget.isParis
        ? atParis(_now)
        : widget.timer.curb!.localTime(_now)!;
    if (!change.at.isAfter(_now)) {
      return (
        tr(change.isBan ? 'Interdit {since}' : 'Payant {since}', {
          'since': grammar.since(change.localTime, change.localTime),
        }),
        null,
      );
    }
    final lead = ParkingReminderScheduler.leadFor(change);
    if (widget.reminderSupported && change.at.subtract(lead).isAfter(_now)) {
      final at = change.localTime.subtract(lead);
      return (tr('Rappel {at}', {'at': grammar.at(at, now)}), null);
    }
    final left = change.at.difference(_now);
    return (
      tr(change.isBan ? 'Interdit {from}' : 'Payant {from}', {
        'from': grammar.from(change.localTime, now),
      }),
      left.inMinutes < 1
          ? tr('dans moins d’une minute')
          : tr('dans {duration}', {'duration': formatStay(left)}),
    );
  }

  Widget _timerRow(BuildContext context, DateTime endsAt) {
    final theme = Theme.of(context);
    final colors = context.parkRadarColors;
    final remaining = endsAt.difference(_now);
    final over = remaining.isNegative;
    final soon = !over && remaining <= const Duration(minutes: 10);
    final tone = over
        ? colors.danger
        : soon
        ? colors.warning
        : colors.neutral;
    final change = widget.timer.changeAt(endsAt, isParis: widget.isParis);
    final (label, detail) = change == null
        ? _ticketLabel(endsAt)
        : _changeLabel(change);
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: tone.foreground,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.alarm, size: 20, color: tone.foreground),
            const SizedBox(width: ParkRadarSpacing.xs),
            Expanded(
              child: MergeSemantics(
                child: Wrap(
                  spacing: ParkRadarSpacing.xs,
                  children: [
                    Text(
                      label,
                      style: style?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    if (detail != null) Text(detail, style: style),
                  ],
                ),
              ),
            ),
            if (widget.onSetTimer != null)
              TextButton(
                onPressed: widget.onSetTimer,
                child: Text(tr('Modifier')),
              ),
          ],
        ),
        if (!widget.reminderSupported)
          Text(
            tr(
              'Sur cet appareil, le rappel ne s’affiche que lorsque l’app est '
              'ouverte.',
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  Widget _noteRow(BuildContext context, String note) {
    final theme = Theme.of(context);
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
            tooltip: tr('Modifier le repère'),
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
    this.isParis = true,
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

  /// Vrai si la voiture est garée à Paris : coûts estimés et durée maximale
  /// y sont connus.
  final bool isParis;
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
            Text(tr('Fin du ticket'), style: theme.textTheme.titleLarge),
            const SizedBox(height: ParkRadarSpacing.xxs),
            Text(
              reminderSupported
                  ? tr(
                      'Choisissez la durée payée\u00A0: ParkRadar vous prévient '
                      '10 minutes avant la fin, puis à la fin.',
                    )
                  : tr(
                      'Choisissez la durée payée\u00A0: le compte à rebours '
                      's’affiche dans l’app.',
                    ),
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
                subtitle: Text(_untilClock(now.add(duration))),
                trailing: switch (tariff == null || hasDisabledPermit
                    ? null
                    : estimateStreetCost(
                        tariff!,
                        nowParis,
                        duration,
                        vehicle: vehicle,
                      )) {
                  null => null,
                  0 => Text(tr('gratuit')),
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
                label: Text(tr('Supprimer le rappel')),
              ),
            const SizedBox(height: ParkRadarSpacing.xs),
            Text(
              isParis
                  ? tr(
                      'Les coûts sont des estimations au tarif visiteur\u00A0; '
                      'ParkRadar ne paie pas à votre place et ne sait pas '
                      'ce que vous avez réellement réglé. Durée maximale\u00A0: '
                      '6 heures au même emplacement.',
                    )
                  : tr(
                      'ParkRadar ne paie pas à votre place. La durée maximale '
                      'est celle du panneau.',
                    ),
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
