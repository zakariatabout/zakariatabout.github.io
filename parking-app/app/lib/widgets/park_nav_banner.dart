import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../design_system/design_system.dart';
import '../navigation/maneuver.dart';
import '../navigation/maneuver_icon.dart';
import '../navigation/turn_lane.dart';
import '../services/routing_service.dart';
import 'park_lane_guide.dart';
import 'park_motion.dart';

/// Ce que valent les mesures du GPS pendant le guidage.
enum GpsSignal {
  good,

  /// On est parti sans mesure précise : la voiture est par là.
  rough,

  /// Sous un tunnel, il se tait : la position est déduite de l'allure.
  tunnel,
  lost,
}

/// Bandeau d'instruction du guidage : grande flèche blanche, distance
/// énorme, nom de la voie — sur un bleu plein, comme un GPS de voiture.
///
/// Le bandeau ne décide de rien : il affiche l'étape dont on approche la
/// manœuvre ([step]), la distance restante et, s'il existe, l'aperçu de la
/// manœuvre suivante dans un onglet « Puis » accroché dessous.
class ParkNavBanner extends StatelessWidget {
  const ParkNavBanner({
    super.key,
    required this.step,
    required this.distanceLabel,
    this.metersToTurn,
    this.arrivalLabel,
    this.hasArrived = false,
    this.nextStep,
    this.zoneLabel,
    this.isExploring = false,
    this.rerouting = false,
    this.hasNewRoute = false,
    this.gps = GpsSignal.good,
    this.demo = false,
    this.onRepeat,
  });

  /// Étape dont on approche la manœuvre ; null avant le premier calcul.
  final RouteStep? step;

  /// Distance déjà formatée (« 350 m », « 1.2 km »), ou null.
  final String? distanceLabel;

  /// La même distance, en mètres : elle remplit la barre d'approche.
  final double? metersToTurn;

  /// Ce qui attend au bout de l'itinéraire (le nom du parking…) ; null au bout
  /// d'un tour de recherche, qui ne mène nulle part.
  final String? arrivalLabel;
  final bool hasArrived;
  final RouteStep? nextStep;

  /// Repère de boucle (« Étape 2/6 · Rue Oberkampf »), ou null.
  final String? zoneLabel;

  /// Vrai pendant un tour dont les règles sont à lire sur place : le vert du
  /// repère y promettrait des places.
  final bool isExploring;
  final bool rerouting;

  /// L'itinéraire vient de changer : on le dit un instant, sans rien demander.
  final bool hasNewRoute;
  final GpsSignal gps;

  /// Vrai en mode démonstration : l'écran le dit en toutes lettres.
  final bool demo;

  /// Redit l'instruction à voix haute ; `null` quand la voix est coupée.
  final VoidCallback? onRepeat;

  /// Distance à laquelle la flèche donne deux petits coups : c'est maintenant.
  static const double _imminentMeters = 60;

  /// Distance à laquelle les voies apparaissent : le temps de se ranger.
  static const double _lanesFromMeters = 700;

  static const _blue = [ParkRadarNav.bannerTop, ParkRadarNav.banner];
  static const _green = [
    ParkRadarNav.arrivalBannerTop,
    ParkRadarNav.arrivalBanner,
  ];

  /// Distance dite par un lecteur d'écran, qui relit le bandeau dès qu'elle
  /// change : par paliers, pas tous les dix mètres.
  static String _spokenDistance(double? meters, String label) {
    final limit = meters == null ? null : formatDistanceLimit(meters);
    return limit == null
        ? label
        : tr('à moins de {distance}', {'distance': limit});
  }

  /// Ce qu'on lit en premier : la voie sur laquelle on s'engage. La flèche
  /// porte déjà l'action ; on ne garde le verbe que lorsqu'il n'y a pas de
  /// nom de voie. Au bout, c'est [arrival] que l'on cherche des yeux.
  static String headline(RouteStep? step, {String? arrival}) {
    if (step == null) return tr('Suivez l’itinéraire');
    if (step.kind.isArrival) {
      return switch (step.kind) {
        _ when arrival == null => tr('Fin du tour'),
        ManeuverKind.arriveLeft => tr('{place}, à\u00A0gauche', {
          'place': arrival,
        }),
        ManeuverKind.arriveRight => tr('{place}, à\u00A0droite', {
          'place': arrival,
        }),
        _ => arrival,
      };
    }
    // Au bord d'une voie rapide, on cherche un panneau, pas une plaque.
    final street = step.isRamp
        ? step.sign?.headline ?? step.streetName
        : step.streetName;
    if (street == null || street.isEmpty) return step.instruction;
    if (step.kind == ManeuverKind.roundabout && step.roundaboutExit != null) {
      return tr('{ordinal} sortie · {street}', {
        'ordinal': grammar.ordinal(step.roundaboutExit!),
        'street': street,
      });
    }
    return street;
  }

  @override
  Widget build(BuildContext context) {
    final step = this.step;
    final next = nextStep;
    final headlineText = rerouting
        ? tr('Recalcul de l’itinéraire…')
        : headline(step, arrival: arrivalLabel);
    final isLast = step?.kind.isArrival ?? false;
    final isOver = hasArrived && isLast && !rerouting;
    final isThere = isOver && arrivalLabel != null;
    final meters = rerouting ? null : metersToTurn;
    final isImminent = meters != null && meters <= _imminentMeters;
    final isArriving = isImminent && isLast && arrivalLabel != null;
    // Au bout, « 0 m » n'apprend plus rien.
    final distanceLabel = rerouting || isOver ? null : this.distanceLabel;

    final lanes = meters != null && meters <= _lanesFromMeters && step != null
        ? step.lanes
        : const <TurnLane>[];
    final badges = rerouting || step == null || isLast
        ? const <String>[]
        : [
            if (step.sign?.exit case final exit?)
              tr('Sortie {number}', {'number': exit}),
            ?step.sign?.roads.firstOrNull,
          ];
    final onRepeat = rerouting ? null : this.onRepeat;
    // En paysage ou sur un petit téléphone, les voies passent avant la fin
    // d'un long nom.
    final isShort = MediaQuery.sizeOf(context).height < 600;
    final headlineLines = isShort && (lanes.isNotEmpty || badges.isNotEmpty)
        ? 1
        : 2;
    final showsZone = zoneLabel != null && (!isShort || gps == GpsSignal.good);

    final banner = Semantics(
      container: true,
      liveRegion: true,
      button: onRepeat != null,
      onTap: onRepeat,
      onTapHint: onRepeat == null ? null : tr('réécouter l’instruction'),
      label: rerouting
          ? tr('Recalcul de l’itinéraire')
          : [
              if (isThere) tr('Vous êtes arrivé'),
              if (distanceLabel != null) _spokenDistance(meters, distanceLabel),
              isLast
                  ? headlineText
                  : step?.instruction ?? tr('Suivez l’itinéraire'),
              if (lanes.isNotEmpty) laneSummary(lanes),
            ].join(', '),
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Repeatable(
              onTap: onRepeat,
              child: AnimatedContainer(
                duration: ParkRadarMotion.panel,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isArriving ? _green : _blue,
                  ),
                  borderRadius: ParkRadarNav.bannerRadius,
                  boxShadow: const [
                    BoxShadow(
                      color: ParkRadarNav.bannerShadow,
                      blurRadius: 22,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: _Approach(
                  step: step,
                  meters: meters,
                  padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
                  child: _AboveLanes(
                    lanes: lanes,
                    kind: step?.kind ?? ManeuverKind.straight,
                    child: Row(
                      children: [
                        AnimatedSwitcher(
                          duration: ParkRadarMotion.standard,
                          switchInCurve: ParkRadarMotion.enter,
                          switchOutCurve: ParkRadarMotion.exit,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: ScaleTransition(
                                  scale: Tween<double>(
                                    begin: 0.7,
                                    end: 1,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          child: rerouting
                              ? const SizedBox.square(
                                  key: ValueKey('rerouting'),
                                  dimension: ParkRadarNav.arrowSize,
                                  child: Padding(
                                    padding: EdgeInsets.all(14),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 4,
                                      color: Colors.white,
                                    ),
                                  ),
                                )
                              : ParkNudge(
                                  key: ValueKey(
                                    '${step?.maneuver}|${step?.roundaboutExit}',
                                  ),
                                  isDue: isImminent,
                                  child: ManeuverIcon(
                                    kind: step?.kind ?? ManeuverKind.straight,
                                    size: ParkRadarNav.arrowSize,
                                    roundaboutExit: step?.roundaboutExit,
                                    exitAngleDegrees: step?.roundaboutExitAngle,
                                    drivesOnLeft: step?.drivesOnLeft ?? false,
                                  ),
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (isThere)
                                const _ArrivedText()
                              else
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (distanceLabel != null)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: 4,
                                        ),
                                        child: _DistanceText(
                                          label: distanceLabel,
                                        ),
                                      ),
                                    for (final badge in badges)
                                      _RoadBadge(label: badge),
                                  ],
                                ),
                              Text(
                                headlineText,
                                maxLines: headlineLines,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: distanceLabel == null && !isThere
                                      ? 22
                                      : 20,
                                  height: 1.15,
                                  fontWeight: FontWeight.w700,
                                  color: ParkRadarNav.onBanner,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (demo)
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: _BannerTag(label: tr('DÉMO')),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if ((next != null || hasNewRoute) && !rerouting || showsZone)
              Padding(
                padding: const EdgeInsets.only(left: 14),
                child: Wrap(
                  spacing: 6,
                  children: [
                    if (next != null && !rerouting) _ThenTab(step: next),
                    if (hasNewRoute && !rerouting) const _NewRouteTab(),
                    // Un seul des deux : une seconde ligne ferait descendre les
                    // boutons sous le doigt.
                    if (showsZone && (!hasNewRoute || rerouting))
                      _ZoneTab(label: zoneLabel!, isExploring: isExploring),
                  ],
                ),
              ),
            if (gps != GpsSignal.good)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _GpsNotice(gps),
              ),
          ],
        ),
      ),
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: ParkRadarNav.maxTextScale,
      child: banner,
    );
  }
}

/// Bandeau qu'on touche n'importe où pour réentendre l'instruction : au volant,
/// une grande cible vaut mieux qu'un petit bouton.
class _Repeatable extends StatelessWidget {
  const _Repeatable({required this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => ParkPress(
    depth: onTap == null ? 0 : 0.02,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: child,
    ),
  );
}

/// Le bandeau, et sous lui les voies du carrefour quand il approche.
class _AboveLanes extends StatelessWidget {
  const _AboveLanes({
    required this.lanes,
    required this.kind,
    required this.child,
  });

  final List<TurnLane> lanes;
  final ManeuverKind kind;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : ParkRadarMotion.standard,
    curve: ParkRadarMotion.enter,
    alignment: Alignment.topCenter,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        if (lanes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 2),
            child: ParkLaneGuide(lanes: lanes, kind: kind),
          ),
      ],
    ),
  );
}

/// « Sortie 3 », « A 1 » : ce qu'on cherche des yeux sur les panneaux.
class _RoadBadge extends StatelessWidget {
  const _RoadBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 14,
          height: 1.15,
          fontWeight: FontWeight.w800,
          color: ParkRadarNav.banner,
        ),
      ),
    ),
  );
}

/// Barre au bas du bandeau, qui se remplit à l'approche de la manœuvre : on
/// voit venir le virage sans lire de chiffre.
class _Approach extends StatelessWidget {
  const _Approach({
    required this.step,
    required this.meters,
    required this.padding,
    required this.child,
  });

  /// Distance à laquelle la barre apparaît.
  static const double _from = 200;

  final RouteStep? step;
  final double? meters;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final meters = this.meters;
    final isClose = meters != null && meters <= _from;
    return Stack(
      children: [
        Padding(padding: padding, child: child),
        Positioned(
          left: 18,
          right: 18,
          bottom: 5,
          height: 4,
          child: AnimatedOpacity(
            opacity: isClose ? 1 : 0,
            duration: ParkRadarMotion.standard,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.25),
                borderRadius: ParkRadarRadii.pill,
              ),
              child: TweenAnimationBuilder<double>(
                // Une barre par manœuvre : jamais de retour en arrière.
                key: ObjectKey(step),
                tween: Tween(
                  begin: 0,
                  end: isClose ? 1 - (meters / _from).clamp(0.0, 1.0) : 0,
                ),
                // Le temps d'une position GPS à la suivante.
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(seconds: 1),
                builder: (context, filled, bar) => FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: filled,
                  child: bar,
                ),
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: ParkRadarRadii.pill,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// « 350 m » : nombre énorme, unité rétrogradée. En grands caractères, le tout
/// rétrécit plutôt que de perdre son unité.
class _DistanceText extends StatelessWidget {
  const _DistanceText({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final space = label.lastIndexOf('\u00A0');
    final value = space == -1 ? label : label.substring(0, space);
    final unit = space == -1 ? '' : label.substring(space + 1);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: ParkRollingText(
        value,
        style: const TextStyle(
          fontSize: 38,
          height: 1.0,
          fontWeight: FontWeight.w800,
          color: ParkRadarNav.onBanner,
          letterSpacing: -0.8,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
        suffix: unit.isEmpty
            ? null
            : TextSpan(
                text: '\u00A0$unit',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                ),
              ),
      ),
    );
  }
}

/// « Vous êtes arrivé », à la place de la distance.
class _ArrivedText extends StatelessWidget {
  const _ArrivedText();

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(
      tr('Vous êtes arrivé'),
      style: const TextStyle(
        fontSize: 28,
        height: 1.2,
        fontWeight: FontWeight.w800,
        color: ParkRadarNav.onBanner,
        letterSpacing: -0.5,
      ),
    ),
  );
}

/// Onglet « Puis » : la manœuvre d'après, pour anticiper sa voie.
class _ThenTab extends StatelessWidget {
  const _ThenTab({required this.step});

  final RouteStep step;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: ParkRadarNav.thenTab,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(14)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 5, 12, 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              tr('Puis'),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: ParkRadarNav.onBanner,
              ),
            ),
            const SizedBox(width: 6),
            ManeuverIcon(
              kind: step.kind,
              size: 22,
              roundaboutExit: step.roundaboutExit,
              exitAngleDegrees: step.roundaboutExitAngle,
              drivesOnLeft: step.drivesOnLeft,
            ),
          ],
        ),
      ),
    );
  }
}

/// « Nouvel itinéraire » : le trait a changé sous les roues.
class _NewRouteTab extends StatelessWidget {
  const _NewRouteTab();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: ParkRadarNav.thenTab,
      borderRadius: BorderRadius.vertical(bottom: Radius.circular(14)),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 5, 12, 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.alt_route, size: 17, color: ParkRadarNav.onBanner),
          const SizedBox(width: 5),
          Text(
            tr('Nouvel itinéraire'),
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: ParkRadarNav.onBanner,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Repère de boucle de recherche (« Étape 2/6 »).
class _ZoneTab extends StatelessWidget {
  const _ZoneTab({required this.label, required this.isExploring});

  final String label;
  final bool isExploring;

  @override
  Widget build(BuildContext context) {
    final color = isExploring
        ? ParkRadarNav.onUnknownZoneTab
        : ParkRadarNav.onZoneTab;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: ParkRadarNav.zoneTab,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(14)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 5, 12, 6),
        child: ConstrainedBox(
          // Tient à côté de « Puis » sur un téléphone.
          constraints: BoxConstraints(
            maxWidth: MediaQuery.textScalerOf(context).scale(250),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isExploring ? Icons.signpost_outlined : Icons.local_parking,
                size: 15,
                color: color,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BannerTag extends StatelessWidget {
  const _BannerTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.20),
        borderRadius: ParkRadarRadii.pill,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
            color: ParkRadarNav.onBanner,
          ),
        ),
      ),
    );
  }
}

class _GpsNotice extends StatelessWidget {
  const _GpsNotice(this.gps);

  final GpsSignal gps;

  @override
  Widget build(BuildContext context) {
    final (background, accent, text) = gps == GpsSignal.lost
        ? ParkRadarNav.gpsLost
        : ParkRadarNav.gpsRough;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: ParkRadarSpacing.sm,
        vertical: ParkRadarSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: accent),
        borderRadius: ParkRadarRadii.control,
      ),
      child: Row(
        children: [
          Icon(
            gps == GpsSignal.lost ? Icons.gps_off : Icons.gps_not_fixed,
            size: 16,
            color: accent,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              switch (gps) {
                GpsSignal.lost => tr('Signal GPS perdu, recherche en cours'),
                GpsSignal.tunnel => tr('Tunnel\u00A0: position estimée'),
                _ => tr('GPS imprécis, le trajet s’ajuste'),
              },
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
