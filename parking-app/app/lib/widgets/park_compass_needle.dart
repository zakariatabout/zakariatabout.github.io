import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design_system/design_system.dart';

/// Aiguille de boussole : la pointe rouge montre le nord.
class ParkCompassNeedle extends StatelessWidget {
  const ParkCompassNeedle({super.key, required this.bearing});

  /// Direction du haut de la carte, en degrés.
  final double bearing;

  @override
  Widget build(BuildContext context) {
    final colors = context.parkRadarColors;
    return Transform.rotate(
      angle: -bearing * math.pi / 180,
      child: CustomPaint(
        size: const Size.square(ParkRadarSizes.icon),
        painter: _NeedlePainter(
          north: Theme.of(context).colorScheme.error,
          south: colors.mapControlForeground.withValues(alpha: 0.45),
        ),
      ),
    );
  }
}

class _NeedlePainter extends CustomPainter {
  const _NeedlePainter({required this.north, required this.south});

  final Color north;
  final Color south;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final long = size.shortestSide / 2;
    final wide = long * 0.42;
    Path half(double tip) => Path()
      ..moveTo(center.dx, center.dy + tip)
      ..lineTo(center.dx + wide, center.dy)
      ..lineTo(center.dx - wide, center.dy)
      ..close();
    canvas
      ..drawPath(half(-long), Paint()..color = north)
      ..drawPath(half(long), Paint()..color = south);
  }

  @override
  bool shouldRepaint(_NeedlePainter oldDelegate) =>
      oldDelegate.north != north || oldDelegate.south != south;
}
