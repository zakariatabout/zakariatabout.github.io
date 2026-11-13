import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'maneuver.dart';

/// Angle de sortie d'une manœuvre OSRM, en degrés par rapport à « tout
/// droit » (négatif = gauche). Sert à orienter la flèche d'un rond-point.
double? maneuverExitAngle(String? maneuver) {
  if (maneuver == null) return null;
  final separator = maneuver.indexOf(':');
  if (separator == -1) return null;
  return switch (maneuver.substring(separator + 1)) {
    'sharp left' => -135,
    'left' => -90,
    'slight left' => -40,
    'straight' => 0,
    'slight right' => 40,
    'right' => 90,
    'sharp right' => 135,
    'uturn' => 180,
    _ => null,
  };
}

/// Flèche de manœuvre dessinée, lisible d'un coup d'œil au volant : trait
/// épais à bouts ronds, pointe pleine, mêmes proportions à toutes les
/// tailles (tuile du bandeau comme pastille « Puis »).
class ManeuverIcon extends StatelessWidget {
  const ManeuverIcon({
    super.key,
    required this.kind,
    this.size = 56,
    this.color = Colors.white,
    this.roundaboutExit,
    this.exitAngleDegrees,
  });

  final ManeuverKind kind;
  final double size;
  final Color color;

  /// Rang de sortie affiché au centre de l'anneau d'un rond-point.
  final int? roundaboutExit;

  /// Direction de sortie d'un rond-point (voir [maneuverExitAngle]).
  final double? exitAngleDegrees;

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
        ),
      ),
    );
  }
}

class _ManeuverPainter extends CustomPainter {
  const _ManeuverPainter({
    required this.kind,
    required this.color,
    this.roundaboutExit,
    this.exitAngleDegrees,
  });

  final ManeuverKind kind;
  final Color color;
  final int? roundaboutExit;
  final double? exitAngleDegrees;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.135
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final ghost = Paint()
      ..color = color.withValues(alpha: color.a * 0.38)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.135
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    // Les manœuvres vers la gauche sont le miroir exact de celles de droite.
    if (kind.isLeftward) {
      canvas
        ..translate(s, 0)
        ..scale(-1, 1);
    }

    switch (kind) {
      case ManeuverKind.depart:
      case ManeuverKind.straight:
        _arrow(canvas, s, stroke, fill, stemX: 0.5, angle: 0);
      case ManeuverKind.slightLeft:
      case ManeuverKind.slightRight:
        _arrow(canvas, s, stroke, fill, stemX: 0.40, angle: 42);
      case ManeuverKind.left:
      case ManeuverKind.right:
        _arrow(canvas, s, stroke, fill, stemX: 0.34, angle: 90);
      case ManeuverKind.sharpLeft:
      case ManeuverKind.sharpRight:
        _arrow(canvas, s, stroke, fill, stemX: 0.36, angle: 135);
      case ManeuverKind.rampLeft:
      case ManeuverKind.rampRight:
        // La voie principale continue (fantôme), on la quitte en biais.
        canvas.drawLine(
          Offset(s * 0.40, s * 0.90),
          Offset(s * 0.40, s * 0.14),
          ghost,
        );
        _arrow(canvas, s, stroke, fill, stemX: 0.40, angle: 42);
      case ManeuverKind.forkLeft:
      case ManeuverKind.forkRight:
        // Branche non retenue en fantôme, branche retenue pleine.
        final junction = Offset(s * 0.5, s * 0.58);
        final ghostPath = Path()
          ..moveTo(s * 0.5, s * 0.90)
          ..lineTo(junction.dx, junction.dy)
          ..lineTo(s * 0.26, s * 0.24);
        canvas.drawPath(ghostPath, ghost);
        _arrow(
          canvas,
          s,
          stroke,
          fill,
          stemX: 0.5,
          angle: 34,
          junctionY: 0.58,
          reach: 0.42,
        );
      case ManeuverKind.merge:
        // Voie rejointe en fantôme, notre voie pleine.
        final ghostPath = Path()
          ..moveTo(s * 0.24, s * 0.90)
          ..quadraticBezierTo(s * 0.24, s * 0.56, s * 0.5, s * 0.46);
        canvas.drawPath(ghostPath, ghost);
        _arrow(canvas, s, stroke, fill, stemX: 0.5, angle: 0);
      case ManeuverKind.uTurn:
        _uTurn(canvas, s, stroke, fill);
      case ManeuverKind.roundabout:
        _roundabout(canvas, s, stroke, fill);
      case ManeuverKind.arrive:
      case ManeuverKind.arriveLeft:
      case ManeuverKind.arriveRight:
        // Le drapeau ne se retourne pas : on annule le miroir éventuel.
        if (kind.isLeftward) {
          canvas
            ..translate(s, 0)
            ..scale(-1, 1);
        }
        _destinationPin(canvas, s, fill);
    }
  }

  /// Tige montante depuis le bas, coude arrondi, puis branche à [angle]
  /// degrés (0 = tout droit, 90 = à droite) terminée par une pointe pleine.
  void _arrow(
    Canvas canvas,
    double s,
    Paint stroke,
    Paint fill, {
    required double stemX,
    required double angle,
    double junctionY = 0.56,
    double reach = 0.40,
  }) {
    final radians = angle * math.pi / 180;
    final direction = Offset(math.sin(radians), -math.cos(radians));
    final head = s * 0.30;

    if (angle == 0) {
      final tip = Offset(s * stemX, s * 0.10);
      canvas.drawLine(
        Offset(s * stemX, s * 0.90),
        tip - direction * (head * 0.55),
        stroke,
      );
      _head(canvas, tip, direction, head, fill);
      return;
    }

    final junction = Offset(s * stemX, s * junctionY);
    final tip = junction + direction * (s * reach);
    final corner = s * 0.13;
    final path = Path()
      ..moveTo(s * stemX, s * 0.90)
      ..lineTo(junction.dx, junction.dy + corner)
      ..quadraticBezierTo(
        junction.dx,
        junction.dy,
        junction.dx + direction.dx * corner,
        junction.dy + direction.dy * corner,
      )
      ..lineTo(
        tip.dx - direction.dx * head * 0.55,
        tip.dy - direction.dy * head * 0.55,
      );
    canvas.drawPath(path, stroke);
    _head(canvas, tip, direction, head, fill);
  }

  /// Pointe triangulaire pleine, sommet en [tip], orientée selon [direction].
  void _head(
    Canvas canvas,
    Offset tip,
    Offset direction,
    double length,
    Paint fill,
  ) {
    final normal = Offset(-direction.dy, direction.dx);
    final base = tip - direction * length;
    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(
        base.dx + normal.dx * length * 0.62,
        base.dy + normal.dy * length * 0.62,
      )
      ..lineTo(
        base.dx - normal.dx * length * 0.62,
        base.dy - normal.dy * length * 0.62,
      )
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = fill.color
        ..style = PaintingStyle.fill
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _uTurn(Canvas canvas, double s, Paint stroke, Paint fill) {
    final radius = s * 0.17;
    final rightX = s * 0.67;
    final leftX = rightX - radius * 2;
    final top = s * 0.36;
    final head = s * 0.30;
    final tip = Offset(leftX, s * 0.80);
    final path = Path()
      ..moveTo(rightX, s * 0.90)
      ..lineTo(rightX, top)
      ..arcToPoint(
        Offset(leftX, top),
        radius: Radius.circular(radius),
        clockwise: false,
      )
      ..lineTo(leftX, tip.dy - head * 0.55);
    canvas.drawPath(path, stroke);
    _head(canvas, tip, const Offset(0, 1), head, fill);
  }

  void _roundabout(Canvas canvas, double s, Paint stroke, Paint fill) {
    final center = Offset(s * 0.5, s * 0.47);
    final radius = s * 0.20;
    final ring = Paint()
      ..color = stroke.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.105
      ..strokeCap = StrokeCap.round;
    // Entrée par le bas.
    canvas.drawLine(
      Offset(center.dx, s * 0.93),
      Offset(center.dx, center.dy + radius),
      ring,
    );
    canvas.drawCircle(center, radius, ring);

    // Sortie : direction fournie par OSRM, sinon déduite du rang.
    final angle =
        exitAngleDegrees ??
        switch (roundaboutExit) {
          1 => 90.0,
          2 => 0.0,
          3 => -90.0,
          final int rank when rank >= 4 => -135.0,
          _ => 60.0,
        };
    final radians = angle * math.pi / 180;
    final direction = Offset(math.sin(radians), -math.cos(radians));
    final head = s * 0.24;
    final start = center + direction * radius;
    final tip = center + direction * (radius + s * 0.27);
    canvas.drawLine(start, tip - direction * (head * 0.55), ring);
    _head(canvas, tip, direction, head, fill);

    final exit = roundaboutExit;
    if (exit != null) {
      final painter = TextPainter(
        text: TextSpan(
          text: '$exit',
          style: TextStyle(
            color: stroke.color,
            fontSize: s * 0.22,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        canvas,
        center - Offset(painter.width / 2, painter.height / 2),
      );
    }
  }

  /// Épingle de destination (goutte pleine percée d'un point).
  void _destinationPin(Canvas canvas, double s, Paint fill) {
    final center = Offset(s * 0.5, s * 0.40);
    final radius = s * 0.25;
    final tip = Offset(s * 0.5, s * 0.90);
    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..quadraticBezierTo(
        center.dx - radius * 1.15,
        center.dy + radius * 1.05,
        center.dx - radius,
        center.dy,
      )
      ..arcToPoint(
        Offset(center.dx + radius, center.dy),
        radius: Radius.circular(radius),
      )
      ..quadraticBezierTo(
        center.dx + radius * 1.15,
        center.dy + radius * 1.05,
        tip.dx,
        tip.dy,
      )
      ..close()
      ..addOval(Rect.fromCircle(center: center, radius: radius * 0.42))
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, fill);
  }

  @override
  bool shouldRepaint(_ManeuverPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.color != color ||
      oldDelegate.roundaboutExit != roundaboutExit ||
      oldDelegate.exitAngleDegrees != exitAngleDegrees;
}
