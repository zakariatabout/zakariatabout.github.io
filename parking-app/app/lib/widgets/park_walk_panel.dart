import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../l10n/l10n.dart';
import '../controllers/walk_controller.dart';
import '../design_system/design_system.dart';
import '../navigation/foot_guide.dart';
import '../services/compass.dart';
import '../services/walking_route_service.dart';
import 'park_motion.dart';
import 'park_responsive_map_panel.dart';

/// À pied vers sa voiture ou sa destination : une flèche qui tourne avec le
/// téléphone, ce qui reste à marcher, et rien d'autre à comprendre.
class ParkWalkPanel extends StatelessWidget {
  const ParkWalkPanel({
    super.key,
    required this.walk,
    required this.onDone,
    this.note,
  });

  final WalkController walk;

  /// Repère de la place (« 2e sous-sol, place 214 »).
  final String? note;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: walk,
    builder: (context, _) {
      final theme = Theme.of(context);
      final isThere = walk.direction?.isThere ?? false;
      final label = Text(
        !isThere
            ? tr('Arrêter')
            : walk.isToCar
            ? tr('Voiture retrouvée')
            : tr('Terminer'),
      );
      return ParkSheetContent(
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _card(context),
            if (note case final note?) ...[
              const SizedBox(height: ParkRadarSpacing.sm),
              Row(
                children: [
                  Icon(Icons.push_pin, color: theme.colorScheme.primary),
                  const SizedBox(width: ParkRadarSpacing.xs),
                  Expanded(
                    child: Text(
                      note,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
        footer: isThere
            ? FilledButton.icon(
                onPressed: onDone,
                icon: const Icon(Icons.check),
                label: label,
              )
            : FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  foregroundColor: theme.colorScheme.onSurface,
                ),
                onPressed: onDone,
                child: label,
              ),
      );
    },
  );

  Widget _card(BuildContext context) {
    final direction = walk.direction;
    final turn = walk.turn;
    final isThere = direction?.isThere ?? false;
    final isRight =
        isThere || turn != null && turn.abs() <= WalkController.aheadDegrees;
    final (:title, :hint, :detail) = _words(direction, turn);
    final next = turn == null ? null : _next(direction);
    final left = walk.timeLeft;
    final minutes = isThere || left == null
        ? null
        : math.max(1, (left.inSeconds / 60).round());
    return Semantics(
      container: true,
      liveRegion: true,
      label: _spoken(direction, hint, next?.spoken),
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: ParkRadarMotion.standard,
          padding: const EdgeInsets.all(ParkRadarSpacing.md),
          decoration: BoxDecoration(
            // Vert : c'est par là.
            color: isRight ? const Color(0xFF15803D) : const Color(0xFF1D4ED8),
            borderRadius: ParkRadarRadii.card,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox.square(
                    dimension: 104,
                    child: isThere
                        ? const Icon(Icons.check_circle, size: 88, color: _ink)
                        : direction == null
                        ? const Center(
                            child: CircularProgressIndicator(color: _ink),
                          )
                        // Une flèche au hasard enverrait du mauvais côté.
                        : turn == null
                        ? const Icon(
                            Icons.directions_walk,
                            size: 72,
                            color: _ink,
                          )
                        : ParkTurningArrow(degrees: turn),
                  ),
                  const SizedBox(width: ParkRadarSpacing.md),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              ParkRollingText(
                                title,
                                style: TextStyle(
                                  fontSize: isThere || direction == null
                                      ? 28
                                      : 44,
                                  height: 1.05,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -1,
                                  color: _ink,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              if (minutes != null) ...[
                                const SizedBox(width: ParkRadarSpacing.xs),
                                Text(
                                  tr('{minutes}\u00A0min', {
                                    'minutes': minutes,
                                  }),
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    color: _soft,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          hint,
                          style: const TextStyle(
                            fontSize: 20,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: _ink,
                          ),
                        ),
                        if (detail != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            detail,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: _soft,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (next != null) ...[
                const SizedBox(height: ParkRadarSpacing.sm),
                Row(
                  children: [
                    Icon(next.icon, size: 26, color: _ink),
                    const SizedBox(width: ParkRadarSpacing.xs),
                    Expanded(
                      child: Text(
                        next.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          height: 1.2,
                          fontWeight: FontWeight.w700,
                          color: _ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static const _ink = Color(0xFFFFFFFF);
  static const _soft = Color(0xE6FFFFFF);

  /// Ce qui reste, et par où aller.
  ({String title, String hint, String? detail}) _words(
    FootDirection? direction,
    double? turn,
  ) => switch (direction) {
    null => (
      title: tr('Un instant'),
      hint: tr('Recherche de votre position'),
      detail: null,
    ),
    FootDirection(isThere: true) => (
      title: tr('Vous y êtes'),
      hint: walk.isToCar
          ? tr('Votre voiture est tout près')
          : tr('C’est tout près de vous'),
      detail: null,
    ),
    _ when turn == null => (
      title: formatDistance(direction.meters),
      hint: tr('Faites quelques pas'),
      detail: tr('La flèche s’orientera. C’est vers {side}.', {
        'side': compassName(direction.bearing),
      }),
    ),
    _ => (
      title: formatDistance(direction.meters),
      hint: _turnWords(turn),
      detail: null,
    ),
  };

  /// Le prochain virage, dès qu'on peut le voir venir.
  static ({IconData icon, String text, String spoken})? _next(
    FootDirection? direction,
  ) {
    final turn = direction?.turn;
    if (direction == null ||
        direction.isThere ||
        turn == null ||
        direction.metersToTurn > 250) {
      return null;
    }
    final (icon, move, spoken) = switch (turn.move) {
      WalkingMove.left => (
        Icons.turn_left,
        tr('à gauche'),
        tr('puis à gauche'),
      ),
      WalkingMove.right => (
        Icons.turn_right,
        tr('à droite'),
        tr('puis à droite'),
      ),
      WalkingMove.back => (
        Icons.u_turn_left,
        tr('demi-tour'),
        tr('puis demi-tour'),
      ),
      WalkingMove.stairs => (
        Icons.stairs,
        tr('escaliers'),
        tr('puis escaliers'),
      ),
      WalkingMove.lift => (
        Icons.elevator,
        tr('ascenseur'),
        tr('puis ascenseur'),
      ),
    };
    final distance = formatDistance(math.max(10, direction.metersToTurn));
    final street = turn.street;
    return (
      icon: icon,
      text: street == null
          ? tr('Dans {distance}, {move}', {'distance': distance, 'move': move})
          : tr('Dans {distance}\u00A0: {street}', {
              'distance': distance,
              'street': street,
            }),
      spoken: [spoken, ?street].join(', '),
    );
  }

  static String _turnWords(double turn) => switch (turn.abs()) {
    <= WalkController.aheadDegrees => tr('Tout droit'),
    <= 55 => tr(turn < 0 ? 'Un peu à gauche' : 'Un peu à droite'),
    <= 135 => tr(turn < 0 ? 'À gauche' : 'À droite'),
    _ => tr('Demi-tour'),
  };

  /// Un lecteur d'écran répète ce qui change : la distance n'y bouge que par
  /// paliers.
  String _spoken(FootDirection? direction, String hint, String? next) {
    if (direction == null || direction.isThere) return hint;
    final step = direction.meters < 100 ? 20 : 100;
    final meters = math.max(step, (direction.meters / step).round() * step);
    return [
      tr(walk.isToCar ? 'Voiture à {distance}' : 'Destination à {distance}', {
        'distance': formatDistance(meters.toDouble()),
      }),
      hint,
      ?next,
    ].join(', ');
  }
}

/// « le nord-ouest », pour une direction en degrés.
String compassName(double bearing) => switch (_eighth(bearing)) {
  0 => tr('le nord'),
  1 => tr('le nord-est'),
  2 => tr('l’est'),
  3 => tr('le sud-est'),
  4 => tr('le sud'),
  5 => tr('le sud-ouest'),
  6 => tr('l’ouest'),
  _ => tr('le nord-ouest'),
};

/// « au nord-ouest » : derrière une distance.
String compassSide(double bearing) => switch (_eighth(bearing)) {
  0 => tr('au nord'),
  1 => tr('au nord-est'),
  2 => tr('à l’est'),
  3 => tr('au sud-est'),
  4 => tr('au sud'),
  5 => tr('au sud-ouest'),
  6 => tr('à l’ouest'),
  _ => tr('au nord-ouest'),
};

int _eighth(double bearing) => ((bearing % 360 + 22.5) ~/ 45) % 8;

/// Grande flèche qui tourne vers [degrees] sans à-coup, par le plus court.
class ParkTurningArrow extends StatefulWidget {
  const ParkTurningArrow({super.key, required this.degrees});

  /// Zéro : droit devant.
  final double degrees;

  @override
  State<ParkTurningArrow> createState() => _ParkTurningArrowState();
}

class _ParkTurningArrowState extends State<ParkTurningArrow>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late final ValueNotifier<double> _shown;
  Duration _last = Duration.zero;

  /// Temps qu'il faut pour rattraper les deux tiers du retard, en secondes.
  static const _lag = 0.09;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _shown = ValueNotifier(widget.degrees);
  }

  @override
  void didUpdateWidget(ParkTurningArrow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.degrees == widget.degrees) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _shown.value = widget.degrees;
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final seconds = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    final gap = shortestTurn(_shown.value, widget.degrees);
    if (gap.abs() < 0.3) {
      _shown.value = widget.degrees;
      _ticker.stop();
      return;
    }
    _shown.value += gap * (1 - math.exp(-seconds / _lag));
  }

  @override
  void dispose() {
    _ticker.dispose();
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _shown,
    builder: (context, degrees, arrow) =>
        Transform.rotate(angle: degrees * math.pi / 180, child: arrow),
    child: const CustomPaint(painter: _ArrowPainter()),
  );
}

class _ArrowPainter extends CustomPainter {
  const _ArrowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas.drawCircle(
      Offset(s / 2, s / 2),
      s / 2,
      Paint()..color = const Color(0x33FFFFFF),
    );
    final arrow = Path()
      ..moveTo(s * 0.50, s * 0.12)
      ..lineTo(s * 0.80, s * 0.47)
      ..lineTo(s * 0.61, s * 0.47)
      ..lineTo(s * 0.61, s * 0.86)
      ..lineTo(s * 0.39, s * 0.86)
      ..lineTo(s * 0.39, s * 0.47)
      ..lineTo(s * 0.20, s * 0.47)
      ..close();
    canvas
      ..drawPath(
        arrow,
        Paint()
          ..color = ParkWalkPanel._ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.05
          ..strokeJoin = StrokeJoin.round,
      )
      ..drawPath(arrow, Paint()..color = ParkWalkPanel._ink);
  }

  @override
  bool shouldRepaint(_ArrowPainter oldDelegate) => false;
}
