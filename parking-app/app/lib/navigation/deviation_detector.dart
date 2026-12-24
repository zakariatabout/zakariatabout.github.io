import 'dart:math' as math;

import '../models/course.dart';
import '../services/route_progress_tracker.dart';

/// Ce que disent les dernières mesures de la voiture et de son itinéraire.
enum Deviation {
  /// Elle le suit.
  none,

  /// Elle semble l'avoir quitté : de quoi préparer la suite, sans rien dire.
  suspected,

  /// Elle l'a quitté.
  confirmed,
}

/// Reconnaît vite qu'on a quitté l'itinéraire, sans se laisser prendre au
/// bruit du GPS.
///
/// Un écart seul ne prouve rien : entre deux immeubles, une mesure tombe
/// volontiers à trente mètres. Mais une voiture qui a manqué son virage roule
/// aussi dans une autre direction que la route. Plus les indices concordent,
/// moins il faut de mesures.
class DeviationDetector {
  double _doubt = 0;
  double _last = 0;

  void reset() => _doubt = _last = 0;

  /// À appeler à chaque mesure. [course] : cap et allure, s'ils sont sûrs.
  Deviation read(
    RouteProgressSnapshot progress, {
    double? accuracyMeters,
    Course? course,
  }) {
    final gap = progress.distanceToRouteMeters;
    final accuracy = accuracyMeters ?? 0;
    // Demi-largeur d'un boulevard, plus l'erreur du GPS.
    final reach = math.max(12.0, 6 + accuracy);
    final far = math.max(60.0, 2.5 * accuracy);
    final away = progress.awayDegrees;
    // Vitesse à laquelle on s'éloigne de la route, d'après le cap.
    final parting = course == null || away == null
        ? 0.0
        : course.speedMetersPerSecond *
              math.sin(math.min(away, 90) * math.pi / 180);
    final isGrowing = gap > _last + 0.4 * parting;
    final isDrifting = gap > _last + 2;
    _last = gap;

    final double evidence;
    if (gap >= far || progress.isBackward) {
      evidence = 0.67; // trois mesures
    } else if (gap < reach || progress.isOver) {
      evidence = -1;
    } else if (parting > 1.2 && isGrowing) {
      evidence = away! > 35 ? 1 : 0.5; // deux ; quatre pour une bretelle
    } else if (gap >= 0.6 * far) {
      evidence = 0.34; // six
    } else {
      // Aligné, mais de plus en plus loin : on attend d'en savoir plus.
      evidence = isDrifting ? 0 : -0.34;
    }
    _doubt = (_doubt + evidence).clamp(0.0, 2.0);
    return _doubt >= 2
        ? Deviation.confirmed
        : _doubt >= 1
        ? Deviation.suspected
        : Deviation.none;
  }
}
