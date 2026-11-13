import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design_system/design_system.dart';

/// Flèche du véhicule en guidage : chevron bleu liseré de blanc, posé sur un
/// disque d'ombre. [screenHeadingDegrees] est l'angle ÉCRAN (cap + rotation
/// carte) : 0 = la flèche pointe vers le haut.
class ParkVehicleArrow extends StatelessWidget {
  const ParkVehicleArrow({super.key, this.screenHeadingDegrees = 0});

  final double screenHeadingDegrees;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: screenHeadingDegrees * math.pi / 180,
      child: const CustomPaint(
        size: Size.square(52),
        painter: _VehicleArrowPainter(),
      ),
    );
  }
}

class _VehicleArrowPainter extends CustomPainter {
  const _VehicleArrowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final center = Offset(s / 2, s / 2);

    // Halo doux : ancre la flèche sur la carte, quelle que soit la tuile.
    canvas.drawCircle(
      center,
      s * 0.48,
      Paint()..color = ParkRadarNav.vehicle.withValues(alpha: 0.16),
    );

    final arrow = Path()
      ..moveTo(s * 0.50, s * 0.12) // pointe
      ..lineTo(s * 0.80, s * 0.84)
      ..quadraticBezierTo(s * 0.50, s * 0.66, s * 0.20, s * 0.84)
      ..close();

    canvas.drawPath(
      arrow.shift(const Offset(0, 2)),
      Paint()
        ..color = const Color(0x59000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawPath(
      arrow,
      Paint()
        ..color = ParkRadarNav.vehicleRim
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.11
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(arrow, Paint()..color = ParkRadarNav.vehicle);
    // Facette claire : donne le relief d'une flèche « posée » sur la route.
    final facet = Path()
      ..moveTo(s * 0.50, s * 0.12)
      ..lineTo(s * 0.50, s * 0.70)
      ..quadraticBezierTo(s * 0.34, s * 0.74, s * 0.20, s * 0.84)
      ..close();
    canvas.drawPath(
      facet,
      Paint()..color = Colors.white.withValues(alpha: 0.22),
    );
  }

  @override
  bool shouldRepaint(_VehicleArrowPainter oldDelegate) => false;
}
