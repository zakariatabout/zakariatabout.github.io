import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../navigation/route_options.dart';

/// Écart de durée entre deux itinéraires : « +3 min ».
String extraTimeLabel(double seconds) {
  final minutes = (seconds / 60).round();
  if (minutes == 0) return 'Même durée';
  final sign = minutes < 0 ? '−' : '+';
  final total = minutes.abs();
  if (total < 60) return '$sign$total\u00A0min';
  final rest = total % 60;
  return '$sign${total ~/ 60}\u00A0h${rest == 0 ? '' : ' ${'$rest'.padLeft(2, '0')}'}';
}

String _spokenExtra(double seconds) {
  final minutes = (seconds / 60).round();
  if (minutes == 0) return 'aussi long';
  final total = minutes.abs();
  final hours = total ~/ 60;
  final rest = total % 60;
  final duration = [
    if (hours > 0) '$hours heure${hours > 1 ? 's' : ''}',
    if (rest > 0) '$rest minute${rest > 1 ? 's' : ''}',
  ].join(' ');
  return '$duration de ${minutes < 0 ? 'moins' : 'plus'}';
}

/// Étiquette d'un autre itinéraire, posée dessus : la toucher le choisit.
class ParkRouteTag extends StatelessWidget {
  const ParkRouteTag({super.key, required this.option, required this.onTap});

  final RouteOption option;
  final VoidCallback onTap;

  /// Place réservée sur la carte : un doigt doit pouvoir la toucher.
  static const Size size = Size(132, 56);

  /// Ce qu'on en voit, au plus : le reste n'est que place pour le doigt.
  static const Size pill = Size(100, 44);

  @override
  Widget build(BuildContext context) {
    final toll = switch (option.hasToll) {
      true => 'péage',
      false => 'sans péage',
      null => null,
    };
    final isShorter = option.extraSeconds <= -30;
    return Semantics(
      container: true,
      button: true,
      label: [
        'Autre itinéraire, ${_spokenExtra(option.extraSeconds)}',
        ?toll,
      ].join(', '),
      hint: 'Toucher pour le prendre',
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: ParkRadarNav.maxTextScale,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: ParkRadarNav.bar,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: ParkRadarNav.otherRoute, width: 2),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x59000000),
                    blurRadius: 10,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        extraTimeLabel(option.extraSeconds),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 16,
                          height: 1.15,
                          fontWeight: FontWeight.w800,
                          color: isShorter
                              ? ParkRadarNav.found
                              : ParkRadarNav.onBar,
                        ),
                      ),
                      if (toll != null)
                        Text(
                          toll,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.15,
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
        ),
      ),
    );
  }
}

/// Dans la vue d'ensemble : où en est la recherche d'autres itinéraires, puis
/// quoi en faire.
class ParkRouteChoicesNote extends StatelessWidget {
  const ParkRouteChoicesNote({super.key, required this.choices});

  final RouteChoices choices;

  @override
  Widget build(BuildContext context) {
    final isSearching = choices.options.isEmpty && !choices.isComplete;
    final text = isSearching
        ? 'Autres itinéraires…'
        : choices.options.isEmpty && choices.hasFailed
        ? 'Autres itinéraires indisponibles'
        : choices.options.isEmpty
        ? 'Pas d’autre itinéraire utile'
        : 'Touchez un trait gris pour changer';
    return Semantics(
      liveRegion: true,
      container: true,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: ParkRadarNav.maxTextScale,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: ParkRadarNav.bar,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: ParkRadarNav.barRim),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isSearching)
                  const SizedBox.square(
                    dimension: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: ParkRadarNav.barMuted,
                    ),
                  )
                else
                  const Icon(
                    Icons.alt_route,
                    size: 17,
                    color: ParkRadarNav.barMuted,
                  ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    text,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                      color: ParkRadarNav.onBar,
                    ),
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
