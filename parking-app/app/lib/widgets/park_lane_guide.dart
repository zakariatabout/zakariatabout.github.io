import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../navigation/maneuver.dart';
import '../navigation/turn_lane.dart';

/// Voies du prochain carrefour, comme elles sont peintes au sol : celles qui
/// conviennent en blanc plein, les autres effacées.
class ParkLaneGuide extends StatelessWidget {
  const ParkLaneGuide({super.key, required this.lanes, required this.kind});

  final List<TurnLane> lanes;
  final ManeuverKind kind;

  static const _laneSize = Size(28, 32);

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.16),
      borderRadius: ParkRadarRadii.control,
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      // Huit voies sur un petit téléphone : elles rétrécissent ensemble.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, lane) in lanes.indexed) ...[
              if (index > 0) const _LaneMark(),
              CustomPaint(
                size: _laneSize,
                painter: _LanePainter(lane: lane, kind: kind),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// Ligne discontinue entre deux voies.
class _LaneMark extends StatelessWidget {
  const _LaneMark();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var dash = 0; dash < 3; dash++)
          Container(
            width: 2,
            height: 7,
            margin: const EdgeInsets.symmetric(vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.35),
              borderRadius: ParkRadarRadii.pill,
            ),
          ),
      ],
    ),
  );
}

class _LanePainter extends CustomPainter {
  const _LanePainter({required this.lane, required this.kind});

  final TurnLane lane;
  final ManeuverKind kind;

  static const _faded = 0.36;
  static const _lineWidth = 3.6;
  static const _head = 8.4;

  @override
  void paint(Canvas canvas, Size size) {
    final arrows = lane.arrows.isEmpty
        ? const [LaneArrow.straight]
        : lane.arrows;
    final followed = lane.arrows.isEmpty && lane.isValid
        ? LaneArrow.straight
        : lane.arrowFor(kind);
    // La tige laisse la place à la branche : une flèche à droite part de la
    // gauche de sa voie.
    final goesLeft = arrows.any((arrow) => arrow.degrees < 0);
    final goesRight = arrows.any((arrow) => arrow.degrees > 0);
    final x =
        size.width *
        (goesLeft == goesRight
            ? 0.5
            : goesRight
            ? 0.32
            : 0.68);
    // Les autres flèches s'effacent ensemble : là où elles se croisent, elles
    // ne doivent pas ressortir. Celle à suivre passe par-dessus.
    canvas.saveLayer(
      Offset.zero & size,
      Paint()..color = Colors.white.withValues(alpha: _faded),
    );
    for (final arrow in arrows) {
      if (arrow != followed) _paintArrow(canvas, size, x, arrow);
    }
    canvas.restore();
    if (followed != null) _paintArrow(canvas, size, x, followed);
  }

  void _paintArrow(Canvas canvas, Size size, double x, LaneArrow arrow) {
    final bottom = size.height - 2;
    if (arrow == LaneArrow.uTurn) {
      final left = x - size.width * 0.4;
      final radius = Radius.circular((x - left) / 2);
      final tip = Offset(left, size.height * 0.74);
      _stroke(
        canvas,
        Path()
          ..moveTo(x, bottom)
          ..lineTo(x, size.height * 0.3)
          ..arcToPoint(
            Offset(left, size.height * 0.3),
            radius: radius,
            clockwise: false,
          )
          ..lineTo(left, tip.dy - _head * 0.6),
      );
      _paintHead(canvas, tip, 180);
      return;
    }
    final direction = _direction(arrow.degrees);
    final (cornerY, reach) = switch (arrow.degrees.abs()) {
      0 => (size.height * 0.5, size.height * 0.5 - 1.5),
      45 => (size.height * 0.5, size.height * 0.52),
      90 => (size.height * 0.34, size.width * 0.62),
      _ => (size.height * 0.2, size.height * 0.56),
    };
    final corner = Offset(x, cornerY);
    final tip = corner + direction * reach;
    final bend = corner + direction * 5;
    final neck = tip - direction * (_head * 0.6);
    _stroke(
      canvas,
      Path()
        ..moveTo(x, bottom)
        ..lineTo(x, corner.dy + 5)
        ..quadraticBezierTo(corner.dx, corner.dy, bend.dx, bend.dy)
        ..lineTo(neck.dx, neck.dy),
    );
    _paintHead(canvas, tip, arrow.degrees);
  }

  /// Vecteur unité à [degrees] de « tout droit », vers la droite.
  static Offset _direction(double degrees) {
    final radians = degrees * math.pi / 180;
    return Offset(math.sin(radians), -math.cos(radians));
  }

  void _stroke(Canvas canvas, Path path) => canvas.drawPath(
    path,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = _lineWidth
      ..strokeCap = StrokeCap.butt
      ..strokeJoin = StrokeJoin.round,
  );

  void _paintHead(Canvas canvas, Offset tip, double degrees) {
    final direction = _direction(degrees);
    final normal = Offset(-direction.dy, direction.dx);
    final base = tip - direction * _head;
    canvas.drawPath(
      Path()..addPolygon([
        tip,
        base + normal * (_head * 0.66),
        base - normal * (_head * 0.66),
      ], true),
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_LanePainter oldDelegate) =>
      oldDelegate.lane != lane || oldDelegate.kind != kind;
}
