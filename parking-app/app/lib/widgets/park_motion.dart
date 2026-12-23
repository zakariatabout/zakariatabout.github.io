import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design_system/design_system.dart';

/// Mouvements communs aux panneaux et aux boutons.
///
/// Tous sont brefs, s'arrêtent d'eux-mêmes et disparaissent quand le téléphone
/// demande moins d'animations.

/// Nombre dont seuls les chiffres qui changent défilent, comme sur un compteur.
class ParkRollingText extends StatefulWidget {
  const ParkRollingText(
    this.text, {
    super.key,
    required this.style,
    this.suffix,
  });

  final String text;

  /// À chasse fixe (`FontFeature.tabularFigures`), sinon le texte tremble.
  final TextStyle style;

  /// Unité : elle suit le nombre sans défiler.
  final TextSpan? suffix;

  @override
  State<ParkRollingText> createState() => _ParkRollingTextState();
}

class _ParkRollingTextState extends State<ParkRollingText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _roll;

  /// Texte qui s'en va ; null au repos.
  String? _before;

  @override
  void initState() {
    super.initState();
    _roll =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 220),
        )..addStatusListener((status) {
          if (status.isCompleted) setState(() => _before = null);
        });
  }

  @override
  void didUpdateWidget(ParkRollingText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text == widget.text) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _before = null;
      return;
    }
    _before = oldWidget.text;
    _roll.forward(from: 0);
  }

  @override
  void dispose() {
    _roll.dispose();
    super.dispose();
  }

  static double? _number(String text) =>
      double.tryParse(text.replaceAll(RegExp('[^0-9]'), ''));

  @override
  Widget build(BuildContext context) {
    final before = _before;
    if (before == null) {
      return Text.rich(
        TextSpan(
          text: widget.text,
          style: widget.style,
          children: [?widget.suffix],
        ),
        maxLines: 1,
      );
    }
    // Un nombre qui baisse descend, un nombre qui monte monte.
    final isFalling = (_number(widget.text) ?? 0) < (_number(before) ?? 0);
    final length = math.max(before.length, widget.text.length);
    final from = before.padLeft(length);
    final to = widget.text.padLeft(length);
    final suffix = widget.suffix;
    return AnimatedBuilder(
      animation: _roll,
      builder: (context, _) {
        final t = ParkRadarMotion.enter.transform(_roll.value);
        final shift = isFalling ? t : -t;
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            for (var index = 0; index < length; index++)
              if (from[index] == to[index])
                Text(to[index], style: widget.style)
              else
                ClipRect(
                  child: Stack(
                    children: [
                      if (from[index] != ' ') _digit(from[index], shift, 1 - t),
                      if (to[index] != ' ')
                        _digit(to[index], shift + (isFalling ? -1 : 1), t),
                    ],
                  ),
                ),
            if (suffix != null)
              Text.rich(TextSpan(style: widget.style, children: [suffix])),
          ],
        );
      },
    );
  }

  Widget _digit(String digit, double shift, double opacity) => Opacity(
    opacity: opacity,
    child: FractionalTranslation(
      translation: Offset(0, shift),
      child: Text(digit, style: widget.style),
    ),
  );
}

/// Fait entrer [child] en glissant, une seule fois, à son tour dans la liste.
class ParkEntrance extends StatefulWidget {
  const ParkEntrance({super.key, this.rank = 0, required this.child});

  /// Rang dans la liste : les suivants attendent un peu plus.
  final int rank;
  final Widget child;

  @override
  State<ParkEntrance> createState() => _ParkEntranceState();
}

class _ParkEntranceState extends State<ParkEntrance>
    with SingleTickerProviderStateMixin {
  static const _step = 45;
  static const _slide = 260;

  AnimationController? _controller;
  late Animation<double> _shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    final wait = _step * math.min<int>(widget.rank, 7);
    final controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: wait + _slide),
    );
    _controller = controller;
    _shown = CurvedAnimation(
      parent: controller,
      curve: Interval(wait / (wait + _slide), 1, curve: ParkRadarMotion.enter),
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.value = 1;
    } else {
      controller.forward();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _shown,
    child: AnimatedBuilder(
      animation: _shown,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, 14 * (1 - _shown.value)),
        child: child,
      ),
      child: widget.child,
    ),
  );
}

/// Enfonce un peu [child] sous le doigt.
class ParkPress extends StatefulWidget {
  const ParkPress({super.key, required this.child, this.depth = 0.035});

  final Widget child;

  /// Part de sa taille que le bouton perd une fois enfoncé.
  final double depth;

  @override
  State<ParkPress> createState() => _ParkPressState();
}

class _ParkPressState extends State<ParkPress> {
  bool _isDown = false;

  void _set({required bool isDown}) {
    if (_isDown != isDown) setState(() => _isDown = isDown);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _set(isDown: true),
    onPointerUp: (_) => _set(isDown: false),
    onPointerCancel: (_) => _set(isDown: false),
    child: AnimatedScale(
      scale: _isDown && !MediaQuery.disableAnimationsOf(context)
          ? 1 - widget.depth
          : 1,
      duration: ParkRadarMotion.feedback,
      curve: ParkRadarMotion.enter,
      child: widget.child,
    ),
  );
}

/// Donne deux petits coups quand [isDue] devient vrai : c'est maintenant.
class ParkNudge extends StatefulWidget {
  const ParkNudge({super.key, required this.isDue, required this.child});

  final bool isDue;
  final Widget child;

  @override
  State<ParkNudge> createState() => _ParkNudgeState();
}

class _ParkNudgeState extends State<ParkNudge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _beats = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didUpdateWidget(ParkNudge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isDue &&
        !oldWidget.isDue &&
        !MediaQuery.disableAnimationsOf(context)) {
      _beats.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _beats.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _beats,
    builder: (context, child) => Transform.scale(
      scale: 1 + 0.17 * math.pow(math.sin(2 * math.pi * _beats.value), 2),
      child: child,
    ),
    child: widget.child,
  );
}

/// Reflet qui parcourt [child] pendant un chargement.
class ParkShimmer extends StatefulWidget {
  const ParkShimmer({super.key, required this.child});

  final Widget child;

  @override
  State<ParkShimmer> createState() => _ParkShimmerState();
}

class _ParkShimmerState extends State<ParkShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _sweep.stop();
    } else if (!_sweep.isAnimating) {
      _sweep.repeat();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _sweep,
    builder: (context, child) {
      final at = -1.6 + 3.2 * _sweep.value;
      return ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment(at - 0.6, 0),
          end: Alignment(at + 0.6, 0),
          colors: const [Colors.white, Color(0x59FFFFFF), Colors.white],
        ).createShader(bounds),
        child: child,
      );
    },
    child: widget.child,
  );
}

/// Pluie de confettis, une seule fois : une place est trouvée.
class ParkConfetti extends StatefulWidget {
  const ParkConfetti({super.key});

  @override
  State<ParkConfetti> createState() => _ParkConfettiState();
}

class _ParkConfettiState extends State<ParkConfetti>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fall = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_fall.isDismissed && !MediaQuery.disableAnimationsOf(context)) {
      _fall.forward();
    }
  }

  @override
  void dispose() {
    _fall.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _ConfettiPainter(_fall),
    child: const SizedBox.expand(),
  );
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this._fall) : super(repaint: _fall);

  final Animation<double> _fall;

  static const _pieces = 70;
  static const _colors = [
    Color(0xFF22C55E),
    Color(0xFF3B82F6),
    Color(0xFFFACC15),
    Color(0xFFF97316),
    Color(0xFFEC4899),
    Color(0xFFFFFFFF),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = _fall.value;
    if (t == 0 || t == 1) return;
    final random = math.Random(7);
    final reach = math.min(size.width, 520) * 0.95;
    for (var piece = 0; piece < _pieces; piece++) {
      final angle = -math.pi / 2 + (random.nextDouble() - 0.5) * 2.6;
      final speed = reach * (0.45 + 0.75 * random.nextDouble());
      final spin = random.nextDouble() * 14 - 7;
      final length = 6 + 6 * random.nextDouble();
      final color = _colors[random.nextInt(_colors.length)];
      // Une gerbe freinée par l'air, puis qui retombe.
      final spread = 1 - math.pow(1 - t, 3).toDouble();
      final x = size.width / 2 + math.cos(angle) * speed * spread;
      final y =
          size.height / 2 +
          math.sin(angle) * speed * spread +
          size.height * 0.55 * t * t;
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(angle + spin * t)
        // La bande de papier tourne aussi sur elle-même.
        ..scale(1, math.cos(spin * 1.7 * t + piece).abs() * 0.85 + 0.15);
      canvas
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: length,
              height: length * 0.62,
            ),
            const Radius.circular(1.6),
          ),
          Paint()
            ..color = color.withValues(
              alpha: t < 0.65 ? 1 : 1 - (t - 0.65) / 0.35,
            ),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter oldDelegate) => false;
}
