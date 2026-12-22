import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../navigation/maneuver.dart';
import '../navigation/maneuver_icon.dart';
import '../services/routing_service.dart';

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
    this.nextStep,
    this.zoneLabel,
    this.rerouting = false,
    this.gpsLost = false,
    this.demo = false,
  });

  /// Étape dont on approche la manœuvre ; null avant le premier calcul.
  final RouteStep? step;

  /// Distance déjà formatée (« 350 m », « 1.2 km »), ou null.
  final String? distanceLabel;
  final RouteStep? nextStep;

  /// Repère de boucle (« Étape 2/6 · Rue Oberkampf »), ou null.
  final String? zoneLabel;
  final bool rerouting;
  final bool gpsLost;

  /// Vrai en mode démonstration : l'écran le dit en toutes lettres.
  final bool demo;

  /// Ce qu'on lit en premier : la voie sur laquelle on s'engage. La flèche
  /// porte déjà l'action ; on ne garde le verbe que lorsqu'il n'y a pas de
  /// nom de voie.
  static String headline(RouteStep? step) {
    if (step == null) return 'Suivez l’itinéraire';
    if (step.kind.isArrival) return step.instruction;
    final street = step.streetName;
    if (street == null || street.isEmpty) return step.instruction;
    if (step.kind == ManeuverKind.roundabout && step.roundaboutExit != null) {
      return '${frenchOrdinal(step.roundaboutExit!)} sortie · $street';
    }
    return street;
  }

  @override
  Widget build(BuildContext context) {
    final step = this.step;
    final next = nextStep;
    final headlineText = rerouting
        ? 'Recalcul de l’itinéraire…'
        : headline(step);

    return Semantics(
      container: true,
      liveRegion: true,
      label: rerouting
          ? 'Recalcul de l’itinéraire'
          : [
              ?distanceLabel,
              step?.instruction ?? 'Suivez l’itinéraire',
            ].join(', '),
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [ParkRadarNav.bannerTop, ParkRadarNav.banner],
                ),
                borderRadius: ParkRadarNav.bannerRadius,
                boxShadow: [
                  BoxShadow(
                    color: ParkRadarNav.bannerShadow,
                    blurRadius: 22,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
                child: Row(
                  children: [
                    AnimatedSwitcher(
                      duration: ParkRadarMotion.standard,
                      switchInCurve: ParkRadarMotion.enter,
                      switchOutCurve: ParkRadarMotion.exit,
                      transitionBuilder: (child, animation) => FadeTransition(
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
                          : ManeuverIcon(
                              key: ValueKey(
                                '${step?.maneuver}|${step?.roundaboutExit}',
                              ),
                              kind: step?.kind ?? ManeuverKind.straight,
                              size: ParkRadarNav.arrowSize,
                              roundaboutExit: step?.roundaboutExit,
                              exitAngleDegrees: step?.roundaboutExitAngle,
                              drivesOnLeft: step?.drivesOnLeft ?? false,
                            ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (distanceLabel != null && !rerouting)
                            _DistanceText(label: distanceLabel!),
                          Text(
                            headlineText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: distanceLabel == null || rerouting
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
                      const Padding(
                        padding: EdgeInsets.only(left: 8),
                        child: _BannerTag(label: 'DÉMO'),
                      ),
                  ],
                ),
              ),
            ),
            if ((next != null && !rerouting) || zoneLabel != null)
              Padding(
                padding: const EdgeInsets.only(left: 14),
                child: Wrap(
                  spacing: 6,
                  children: [
                    if (next != null && !rerouting) _ThenTab(step: next),
                    if (zoneLabel != null) _ZoneTab(label: zoneLabel!),
                  ],
                ),
              ),
            if (gpsLost)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: _GpsLostBanner(),
              ),
          ],
        ),
      ),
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
    final space = label.lastIndexOf(' ');
    final value = space == -1 ? label : label.substring(0, space);
    final unit = space == -1 ? '' : label.substring(space + 1);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text.rich(
        TextSpan(
          text: value,
          style: const TextStyle(
            fontSize: 38,
            height: 1.0,
            fontWeight: FontWeight.w800,
            color: ParkRadarNav.onBanner,
            letterSpacing: -0.8,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
          children: [
            if (unit.isNotEmpty)
              TextSpan(
                text: ' $unit',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0,
                ),
              ),
          ],
        ),
        maxLines: 1,
      ),
    );
  }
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
            const Text(
              'Puis',
              style: TextStyle(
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

/// Repère de boucle de recherche (« Étape 2/6 »).
class _ZoneTab extends StatelessWidget {
  const _ZoneTab({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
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
              const Icon(
                Icons.local_parking,
                size: 15,
                color: ParkRadarNav.onZoneTab,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: ParkRadarNav.onZoneTab,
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

class _GpsLostBanner extends StatelessWidget {
  const _GpsLostBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: ParkRadarSpacing.sm,
        vertical: ParkRadarSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF3D1412),
        border: Border.all(color: const Color(0xFFF97066)),
        borderRadius: ParkRadarRadii.control,
      ),
      child: const Row(
        children: [
          Icon(Icons.gps_off, size: 16, color: Color(0xFFF97066)),
          SizedBox(width: 6),
          Expanded(
            child: Text(
              'Signal GPS perdu — reprise automatique en cours…',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFFFFD9D4),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
