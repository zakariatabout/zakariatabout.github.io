import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../navigation/countdown.dart';

/// Distance jusqu'à la manœuvre, qui défile avec la voiture.
///
/// [builder] n'est rappelé que lorsque [labelOf] change : les chiffres suivent
/// la route sans redessiner le bandeau à chaque image.
class NavCountdown extends StatefulWidget {
  const NavCountdown({
    super.key,
    required this.measure,
    required this.maneuver,
    required this.meters,
    required this.speedMetersPerSecond,
    required this.labelOf,
    required this.builder,
  });

  /// Mesure du GPS dont vient [meters] : une autre relance le défilement.
  final Object? measure;

  /// Manœuvre dont on approche.
  final Object? maneuver;

  /// Distance à cette mesure ; null si elle est inconnue.
  final double? meters;
  final double speedMetersPerSecond;
  final String Function(double meters) labelOf;
  final Widget Function(BuildContext context, double? meters, String? label)
  builder;

  @override
  State<NavCountdown> createState() => _NavCountdownState();
}

class _NavCountdownState extends State<NavCountdown>
    with SingleTickerProviderStateMixin {
  final _countdown = ManeuverCountdown();
  late final Ticker _ticker = createTicker(_refresh);
  bool _isStill = false;
  double? _meters;
  String? _label;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isStill = MediaQuery.disableAnimationsOf(context);
    if (isStill == _isStill) return;
    _isStill = isStill;
    if (isStill) _ticker.stop();
  }

  @override
  void didUpdateWidget(NavCountdown old) {
    super.didUpdateWidget(old);
    if (!identical(old.measure, widget.measure) ||
        !identical(old.maneuver, widget.maneuver) ||
        old.meters != widget.meters ||
        old.speedMetersPerSecond != widget.speedMetersPerSecond) {
      _measure();
    }
  }

  void _measure() {
    _ticker.stop();
    final meters = widget.meters;
    if (meters == null) {
      _meters = _label = null;
      return;
    }
    _countdown.measure(
      widget.maneuver,
      meters: meters,
      speed: widget.speedMetersPerSecond,
    );
    _show(_countdown.metersAfter(Duration.zero));
    // À l'arrêt, rien à faire défiler.
    if (widget.speedMetersPerSecond > 0.5 && !_isStill) _ticker.start();
  }

  void _refresh(Duration elapsed) {
    if (elapsed >= ManeuverCountdown.longest) _ticker.stop();
    final meters = _countdown.metersAfter(elapsed);
    if (widget.labelOf(meters) != _label) setState(() => _show(meters));
  }

  void _show(double meters) {
    _meters = meters;
    _label = widget.labelOf(meters);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _meters, _label);
}
