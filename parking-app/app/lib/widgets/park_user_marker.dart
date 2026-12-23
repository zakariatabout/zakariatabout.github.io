import 'package:flutter/material.dart';

import '../design_system/design_system.dart';

/// Repère « vous êtes ici » : une pastille, et quelques ondes à son arrivée.
///
/// Elles attirent l'œil puis se taisent : une onde sans fin ferait redessiner
/// toute la ville à chaque image, pour rien.
class ParkUserMarker extends StatefulWidget {
  const ParkUserMarker({super.key});

  @override
  State<ParkUserMarker> createState() => _ParkUserMarkerState();
}

class _ParkUserMarkerState extends State<ParkUserMarker>
    with SingleTickerProviderStateMixin {
  static const _waves = 3;

  late final AnimationController _pulse;
  bool _hasWaved = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.value = 1;
    } else if (!_hasWaved) {
      _hasWaved = true;
      _pulse.repeat(count: _waves);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.parkRadarColors;
    return Stack(
      alignment: Alignment.center,
      children: [
        AnimatedBuilder(
          animation: _pulse,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.route, width: 3),
            ),
            child: const SizedBox.square(dimension: 44),
          ),
          builder: (context, ring) {
            // L'onde s'élargit pendant 65 % du temps, puis une pause.
            final t = const Interval(
              0,
              0.65,
              curve: Curves.easeOut,
            ).transform(_pulse.value);
            return Opacity(
              opacity: (1 - t) * 0.35,
              child: Transform.scale(scale: 0.6 + t * 1.4, child: ring),
            );
          },
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.route,
            shape: BoxShape.circle,
            border: Border.all(color: colors.routeCasing, width: 4),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 5)],
          ),
          child: const SizedBox.square(dimension: 26),
        ),
      ],
    );
  }
}
