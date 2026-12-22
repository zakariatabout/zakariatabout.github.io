import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'maneuver.dart';

/// Flèche de manœuvre dessinée, lisible d'un coup d'œil au volant : trait
/// épais, pointe large bien détachée de la tige, mêmes proportions à toutes
/// les tailles (tuile du bandeau comme pastille « Puis »).
class ManeuverIcon extends StatelessWidget {
  const ManeuverIcon({
    super.key,
    required this.kind,
    this.size = 56,
    this.color = Colors.white,
    this.roundaboutExit,
    this.exitAngleDegrees,
    this.drivesOnLeft = false,
  });

  final ManeuverKind kind;
  final double size;
  final Color color;

  /// Rang de sortie affiché au centre de l'anneau d'un rond-point.
  final int? roundaboutExit;

  /// Direction de sortie d'un rond-point par rapport à « tout droit »
  /// (négatif = gauche). Inconnue, l'anneau est dessiné sans flèche.
  final double? exitAngleDegrees;

  /// Où l'on roule à gauche, demi-tours et ronds-points tournent dans l'autre
  /// sens.
  final bool drivesOnLeft;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _ManeuverPainter(
          kind: kind,
          color: color,
          roundaboutExit: roundaboutExit,
          exitAngleDegrees: exitAngleDegrees,
          drivesOnLeft: drivesOnLeft,
        ),
      ),
    );
  }
}

/// Toutes les cotes sont en fraction du côté de l'icône.
class _ManeuverPainter extends CustomPainter {
  const _ManeuverPainter({
    required this.kind,
    required this.color,
    required this.drivesOnLeft,
    this.roundaboutExit,
    this.exitAngleDegrees,
  });

  final ManeuverKind kind;
  final Color color;
  final bool drivesOnLeft;
  final int? roundaboutExit;
  final double? exitAngleDegrees;

  static const _lineWidth = 0.13;
  static const _ringWidth = 0.10;
  static const _headLength = 0.28;

  /// Au-dessous, le rang de sortie ne se lirait pas dans l'anneau.
  static const _minimumSizeForRank = 32.0;

  /// Chaque figure est dessinée d'un seul côté ; l'autre est son miroir exact.
  bool get _isMirrored => switch (kind) {
    ManeuverKind.uTurn => !drivesOnLeft,
    ManeuverKind.roundabout => drivesOnLeft,
    _ => kind.isLeftward,
  };

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    canvas
      ..save()
      ..scale(side);
    if (_isMirrored) {
      canvas
        ..translate(1, 0)
        ..scale(-1, 1);
    }
    _paintManeuver(canvas);
    canvas.restore();
    if (kind == ManeuverKind.roundabout && side >= _minimumSizeForRank) {
      _paintRank(canvas, side);
    }
  }

  void _paintManeuver(Canvas canvas) {
    switch (kind) {
      case ManeuverKind.depart:
      case ManeuverKind.straight:
        _straight(canvas);
      case ManeuverKind.slightLeft:
      case ManeuverKind.slightRight:
        _turn(canvas, const Offset(0.34, 0.54), angle: 45, reach: 0.56);
      case ManeuverKind.left:
      case ManeuverKind.right:
        _turn(
          canvas,
          const Offset(0.25, 0.37),
          angle: 90,
          reach: 0.62,
          radius: 0.2,
        );
      case ManeuverKind.sharpLeft:
      case ManeuverKind.sharpRight:
        // Assez longue pour redescendre à l'écart de la tige.
        _turn(canvas, const Offset(0.26, 0.17), angle: 135, reach: 0.76);
      case ManeuverKind.rampLeft:
      case ManeuverKind.rampRight:
        // La voie principale continue (fantôme), on la quitte en biais.
        canvas.drawLine(
          const Offset(0.34, 0.9),
          const Offset(0.34, 0.12),
          _stroke(isGhost: true),
        );
        _turn(canvas, const Offset(0.34, 0.7), angle: 45, reach: 0.64);
      case ManeuverKind.forkLeft:
      case ManeuverKind.forkRight:
        // Branche non retenue en fantôme, branche retenue pleine.
        const junction = Offset(0.48, 0.66);
        canvas.drawLine(
          junction,
          junction - _direction(180 - 34) * 0.54,
          _stroke(isGhost: true),
        );
        _turn(canvas, junction, angle: 34, reach: 0.66);
      case ManeuverKind.mergeLeft:
      case ManeuverKind.mergeRight:
        // La voie rejointe en fantôme, notre trajet plein.
        const tip = Offset(0.56, 0.07);
        final neck = tip + const Offset(0, _headLength * 0.6);
        canvas
          ..drawLine(Offset(tip.dx, 0.9), neck, _stroke(isGhost: true))
          ..drawPath(
            Path()
              ..moveTo(0.22, 0.9)
              ..cubicTo(0.22, 0.66, tip.dx, 0.72, tip.dx, 0.44)
              ..lineTo(neck.dx, neck.dy),
            _stroke(),
          );
        _head(canvas, tip, 0);
      case ManeuverKind.uTurn:
        const tip = Offset(0.7, 0.8);
        canvas.drawPath(
          Path()
            ..moveTo(0.3, 0.9)
            ..lineTo(0.3, 0.35)
            ..arcToPoint(
              const Offset(0.7, 0.35),
              radius: const Radius.circular(0.2),
            )
            ..lineTo(tip.dx, tip.dy - _headLength * 0.6),
          _stroke(),
        );
        _head(canvas, tip, 180);
      case ManeuverKind.roundabout:
        _roundabout(canvas);
      case ManeuverKind.arrive:
        _destinationPin(canvas, 0.5);
      case ManeuverKind.arriveLeft:
      case ManeuverKind.arriveRight:
        // La rue en fantôme, la destination du côté où elle se trouve.
        canvas.drawLine(
          const Offset(0.2, 0.9),
          const Offset(0.2, 0.12),
          _stroke(isGhost: true),
        );
        _destinationPin(canvas, 0.63);
    }
  }

  Paint _stroke({bool isGhost = false, double width = _lineWidth}) => Paint()
    ..color = isGhost ? color.withValues(alpha: color.a * 0.38) : color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  /// Vecteur unité à [angle] degrés de « tout droit », vers la droite.
  static Offset _direction(double angle) {
    final radians = angle * math.pi / 180;
    return Offset(math.sin(radians), -math.cos(radians));
  }

  void _straight(Canvas canvas) {
    const tip = Offset(0.5, 0.07);
    canvas.drawLine(
      const Offset(0.5, 0.9),
      tip + const Offset(0, _headLength * 0.6),
      _stroke(),
    );
    _head(canvas, tip, 0);
  }

  /// Tige montante, coude arrondi en [corner], puis branche à [angle] degrés
  /// longue de [reach], pointe comprise.
  void _turn(
    Canvas canvas,
    Offset corner, {
    required double angle,
    required double reach,
    double radius = 0.15,
  }) {
    final direction = _direction(angle);
    final bend = corner + direction * radius;
    final neck = corner + direction * (reach - _headLength * 0.6);
    canvas.drawPath(
      Path()
        ..moveTo(corner.dx, 0.9)
        ..lineTo(corner.dx, corner.dy + radius)
        ..quadraticBezierTo(corner.dx, corner.dy, bend.dx, bend.dy)
        ..lineTo(neck.dx, neck.dy),
      _stroke(),
    );
    _head(canvas, corner + direction * reach, angle);
  }

  /// Pointe pleine aux angles adoucis, sommet en [tip].
  void _head(
    Canvas canvas,
    Offset tip,
    double angle, {
    double length = _headLength,
    double halfWidth = 0.185,
  }) {
    const rounding = 0.05;
    final direction = _direction(angle);
    final normal = Offset(-direction.dy, direction.dx);
    final top = tip - direction * rounding;
    final base = tip - direction * (length - rounding / 2);
    final path = Path()
      ..addPolygon([
        top,
        base + normal * (halfWidth - rounding / 2),
        base - normal * (halfWidth - rounding / 2),
      ], true);
    canvas
      ..drawPath(path, Paint()..color = color)
      ..drawPath(path, _stroke(width: rounding));
  }

  /// Anneau dont seul l'arc parcouru est plein, de l'entrée à la sortie.
  void _roundabout(Canvas canvas) {
    const center = Offset(0.5, 0.5);
    const radius = 0.19;
    final ring = _stroke(width: _ringWidth);
    canvas.drawLine(const Offset(0.5, 0.93), const Offset(0.5, 0.69), ring);

    final exitAngle = exitAngleDegrees;
    if (exitAngle == null) {
      canvas.drawCircle(center, radius, ring);
      return;
    }
    var angle = drivesOnLeft ? -exitAngle : exitAngle;
    // Presque revenu sur ses pas : la sortie se dessine à côté de l'entrée,
    // du côté de la première sortie ou, après un tour complet, de l'autre.
    if (angle.abs() > 135) angle = roundaboutExit == 1 ? 135 : -135;

    canvas
      ..drawCircle(center, radius, _stroke(isGhost: true, width: _ringWidth))
      ..drawArc(
        Rect.fromCircle(center: center, radius: radius),
        math.pi / 2,
        (angle - 180) * math.pi / 180,
        false,
        ring,
      );
    const head = 0.2;
    final direction = _direction(angle);
    final tip = center + direction * 0.48;
    canvas.drawLine(
      center + direction * radius,
      tip - direction * (head * 0.6),
      ring,
    );
    _head(canvas, tip, angle, length: head, halfWidth: 0.145);
  }

  void _paintRank(Canvas canvas, double side) {
    final rank = roundaboutExit;
    if (rank == null) return;
    final painter = TextPainter(
      text: TextSpan(
        text: '$rank',
        style: TextStyle(
          color: color,
          fontSize: side * 0.23,
          fontWeight: FontWeight.w800,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter
      ..paint(
        canvas,
        Offset((side - painter.width) / 2, (side - painter.height) / 2),
      )
      ..dispose();
  }

  /// Épingle de destination (goutte pleine percée d'un point), centrée sur
  /// [x].
  void _destinationPin(Canvas canvas, double x) {
    final center = Offset(x, 0.38);
    const radius = 0.26;
    final tip = Offset(x, 0.92);
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx, tip.dy)
        ..quadraticBezierTo(
          center.dx - radius * 1.15,
          center.dy + radius * 1.05,
          center.dx - radius,
          center.dy,
        )
        ..arcToPoint(
          Offset(center.dx + radius, center.dy),
          radius: const Radius.circular(radius),
        )
        ..quadraticBezierTo(
          center.dx + radius * 1.15,
          center.dy + radius * 1.05,
          tip.dx,
          tip.dy,
        )
        ..close()
        ..addOval(Rect.fromCircle(center: center, radius: radius * 0.42))
        ..fillType = PathFillType.evenOdd,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_ManeuverPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.color != color ||
      oldDelegate.roundaboutExit != roundaboutExit ||
      oldDelegate.exitAngleDegrees != exitAngleDegrees ||
      oldDelegate.drivesOnLeft != drivesOnLeft;
}
