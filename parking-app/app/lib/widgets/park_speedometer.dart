import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design_system/design_system.dart';

/// Compteur de vitesse du guidage : vitesse GPS en km/h dans une pastille.
///
/// ParkRadar n'affiche PAS de limitation de vitesse : aucune source ouverte
/// fiable ne la donne rue par rue, et une limite fausse serait pire que pas
/// de limite. Le compteur reste donc neutre (pas de rouge « excès »).
class ParkSpeedometer extends StatelessWidget {
  const ParkSpeedometer({super.key, required this.speedMetersPerSecond});

  /// `null` quand le signal GPS est perdu.
  final double? speedMetersPerSecond;

  /// Vitesse où l'arc fait le tour du cadran, en km/h.
  static const double _fullScale = 130;

  @override
  Widget build(BuildContext context) {
    final speed = switch (speedMetersPerSecond) {
      null => null,
      final value when value.isFinite && value > 0 => (value * 3.6).round(),
      _ => 0,
    };
    return Semantics(
      container: true,
      label: speed == null
          ? 'Vitesse inconnue'
          : 'Vitesse : $speed kilomètres par heure',
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: math.min(1, (speed ?? 0) / _fullScale)),
          // Le temps d'une position GPS à la suivante.
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 900),
          builder: (context, reading, face) => CustomPaint(
            foregroundPainter: _DialPainter(reading),
            child: face,
          ),
          child: Container(
            width: 64,
            height: 64,
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: ParkRadarNav.bar,
              shape: BoxShape.circle,
              boxShadow: const [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            // La pastille ne grandit pas : en grands caractères, la vitesse la
            // remplit sans en sortir.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Seul l'arc s'anime : un compteur se lit d'un coup d'œil.
                  Text(
                    speed == null ? '–' : '$speed',
                    style: const TextStyle(
                      fontSize: 24,
                      height: 1.0,
                      fontWeight: FontWeight.w800,
                      color: ParkRadarNav.onBar,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Text(
                    'km/h',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                      color: ParkRadarNav.barMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cadran ouvert vers le bas, et l'arc de la vitesse.
class _DialPainter extends CustomPainter {
  const _DialPainter(this.reading);

  /// De 0 à l'arrêt à 1 au bout du cadran.
  final double reading;

  static const _start = math.pi * 0.75;
  static const _sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final dial = (Offset.zero & size).deflate(3.5);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      dial,
      _start,
      _sweep,
      false,
      pen..color = ParkRadarNav.barRim,
    );
    if (reading <= 0) return;
    canvas.drawArc(
      dial,
      _start,
      _sweep * reading,
      false,
      pen..color = ParkRadarNav.route,
    );
  }

  @override
  bool shouldRepaint(_DialPainter oldDelegate) =>
      oldDelegate.reading != reading;
}
