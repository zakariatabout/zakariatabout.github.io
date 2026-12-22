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
        child: Container(
          width: 64,
          height: 64,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: ParkRadarNav.bar,
            shape: BoxShape.circle,
            border: Border.all(color: ParkRadarNav.barRim, width: 2),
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
    );
  }
}
