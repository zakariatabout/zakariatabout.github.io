import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../l10n/l10n.dart';
import '../navigation/speed_unit.dart';

/// Compteur de vitesse du guidage et, à côté, le panneau de la rue où l'on
/// est. Il rougit quand on va plus vite.
///
/// La limitation vient d'OpenStreetMap ; là où elle n'est pas renseignée, pas
/// de panneau : une limite devinée serait pire que pas de limite.
class ParkSpeedometer extends StatefulWidget {
  const ParkSpeedometer({
    super.key,
    required this.speedMetersPerSecond,
    this.speedLimit,
    this.signs = (unit: SpeedUnit.kilometers, isPlate: false),
  });

  /// `null` quand le signal GPS est perdu.
  final double? speedMetersPerSecond;

  /// Vitesse permise en km/h ; `null` si on l'ignore.
  final int? speedLimit;

  final SpeedSigns signs;

  @override
  State<ParkSpeedometer> createState() => _ParkSpeedometerState();
}

class _ParkSpeedometerState extends State<ParkSpeedometer> {
  static const double _size = 64;

  /// Vitesse où l'arc fait le tour du cadran, en km/h.
  static const double _fullScale = 130;

  /// Dépassement qui fait rougir le compteur, en km/h : moins, c'est
  /// l'imprécision du GPS.
  static const double _tolerance = 3;

  bool _isTooFast = false;

  /// En km/h ; `null` sans signal.
  double? get _speed => switch (widget.speedMetersPerSecond) {
    null => null,
    final value when value.isFinite && value > 0 => value * 3.6,
    _ => 0,
  };

  @override
  void initState() {
    super.initState();
    _judge();
  }

  @override
  void didUpdateWidget(ParkSpeedometer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _judge();
  }

  /// Une fois rouge, il le reste jusqu'à la limite : à la frontière, il
  /// clignoterait.
  void _judge() {
    final speed = _speed;
    final limit = widget.speedLimit;
    _isTooFast =
        speed != null &&
        limit != null &&
        speed > limit + (_isTooFast ? 0 : _tolerance);
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final motion = still ? Duration.zero : ParkRadarMotion.standard;
    final unit = widget.signs.unit;
    final speed = switch (widget.speedMetersPerSecond) {
      null => null,
      final value when value.isFinite && value > 0 => unit.fromMetersPerSecond(
        value,
      ),
      _ => 0,
    };
    final limit = switch (widget.speedLimit) {
      null => null,
      final value => unit.fromKilometersPerHour(value),
    };
    return Semantics(
      container: true,
      label: [
        speed == null
            ? tr('Vitesse inconnue')
            : tr('Vitesse\u00A0: {speed} {unit}', {
                'speed': speed,
                'unit': unit.spokenLabel,
              }),
        if (limit != null)
          _isTooFast
              ? tr('au-dessus de la limite, {limit}', {'limit': limit})
              : tr('limitée à {limit}', {'limit': limit}),
      ].join(', '),
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: motion,
          height: _size,
          decoration: BoxDecoration(
            color: _isTooFast ? ParkRadarNav.tooFast : ParkRadarNav.bar,
            borderRadius: const BorderRadius.all(Radius.circular(_size / 2)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x66000000),
                blurRadius: 10,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(end: math.min(1, (_speed ?? 0) / _fullScale)),
                // Le temps d'une position GPS à la suivante.
                duration: still
                    ? Duration.zero
                    : const Duration(milliseconds: 900),
                builder: (context, reading, face) => CustomPaint(
                  foregroundPainter: _DialPainter(
                    reading,
                    isTooFast: _isTooFast,
                  ),
                  child: face,
                ),
                child: _DialFace(
                  speed: speed,
                  unit: unit.label,
                  unitColor: _isTooFast
                      ? ParkRadarNav.onBar
                      : ParkRadarNav.barMuted,
                ),
              ),
              AnimatedSize(
                duration: motion,
                curve: ParkRadarMotion.enter,
                alignment: Alignment.centerLeft,
                child: AnimatedSwitcher(
                  duration: motion,
                  child: limit == null
                      ? const SizedBox(height: _size)
                      : Padding(
                          key: ValueKey(limit),
                          padding: const EdgeInsets.only(left: 2, right: 9),
                          child: SpeedLimitSign(
                            limit,
                            isPlate: widget.signs.isPlate,
                          ),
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

/// La vitesse, au milieu du cadran.
class _DialFace extends StatelessWidget {
  const _DialFace({
    required this.speed,
    required this.unit,
    required this.unitColor,
  });

  final int? speed;
  final String unit;
  final Color unitColor;

  @override
  Widget build(BuildContext context) => Container(
    width: _ParkSpeedometerState._size,
    height: _ParkSpeedometerState._size,
    padding: const EdgeInsets.all(7),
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
          Text(
            unit,
            style: TextStyle(
              fontSize: 11,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: unitColor,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Panneau de limitation de vitesse, tel qu'on le voit au bord de la route.
class SpeedLimitSign extends StatelessWidget {
  const SpeedLimitSign(this.limit, {super.key, this.isPlate = false});

  final int limit;

  /// Plaque blanche « LIMIT 25 », comme aux États-Unis, au lieu du disque
  /// cerclé de rouge.
  final bool isPlate;

  @override
  Widget build(BuildContext context) {
    final number = Text(
      '$limit',
      style: const TextStyle(
        fontSize: 20,
        height: 1.0,
        fontWeight: FontWeight.w800,
        color: Color(0xFF111827),
        letterSpacing: -0.5,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    );
    return Container(
      width: isPlate ? 40 : 48,
      height: 48,
      padding: EdgeInsets.all(isPlate ? 3 : 7),
      decoration: BoxDecoration(
        color: Colors.white,
        shape: isPlate ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: isPlate ? BorderRadius.circular(6) : null,
        border: isPlate
            ? Border.all(color: const Color(0xFF111827), width: 1.5)
            : Border.all(color: const Color(0xFFD5121E), width: 5),
        // Liseré du panneau : sur le compteur rougi, son cercle se perdrait.
        boxShadow: isPlate
            ? null
            : const [BoxShadow(color: Colors.white, spreadRadius: 1.5)],
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: isPlate
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'LIMIT',
                    style: TextStyle(
                      fontSize: 10,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF111827),
                    ),
                  ),
                  number,
                ],
              )
            : number,
      ),
    );
  }
}

/// Cadran ouvert vers le bas, et l'arc de la vitesse.
class _DialPainter extends CustomPainter {
  const _DialPainter(this.reading, {required this.isTooFast});

  /// De 0 à l'arrêt à 1 au bout du cadran.
  final double reading;
  final bool isTooFast;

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
      pen..color = isTooFast ? const Color(0x40FFFFFF) : ParkRadarNav.barRim,
    );
    if (reading <= 0) return;
    canvas.drawArc(
      dial,
      _start,
      _sweep * reading,
      false,
      pen..color = isTooFast ? ParkRadarNav.onBar : ParkRadarNav.route,
    );
  }

  @override
  bool shouldRepaint(_DialPainter oldDelegate) =>
      oldDelegate.reading != reading || oldDelegate.isTooFast != isTooFast;
}
