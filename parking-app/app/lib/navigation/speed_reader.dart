import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../services/location_service.dart';

/// Rend sûrs la vitesse et le cap des mesures d'un trajet.
///
/// Un téléphone qui ignore sa vitesse annonce zéro, comme à l'arrêt. S'il l'a
/// déjà donnée depuis le départ, son zéro veut bien dire « arrêté » : sans
/// cela, le tremblement du GPS ferait rouler la voiture au feu rouge. Sinon,
/// vitesse et cap se déduisent du chemin parcouru.
class SpeedReader {
  static const _distance = Distance();

  /// Au-delà, deux mesures ne disent plus la vitesse du moment.
  static const _window = Duration(seconds: 6);

  /// Doublon : trop proche de la mesure d'avant pour en tirer une vitesse.
  static const _shortestGap = Duration(milliseconds: 300);

  final _recent = <LocationSample>[];
  bool _isReported = false;

  LocationSample read(LocationSample sample) {
    _recent.removeWhere((past) {
      final age = sample.timestamp.difference(past.timestamp);
      return age.isNegative || age > _window;
    });
    final reported = sample.speedMetersPerSecond;
    final isKnown = reported.isFinite && reported > 0;
    _isReported |= isKnown;
    final move = isKnown && sample.headingDegrees != 0 ? null : _moveTo(sample);
    _recent.add(sample);
    return LocationSample(
      position: sample.position,
      timestamp: sample.timestamp,
      accuracyMeters: sample.accuracyMeters,
      speedMetersPerSecond: isKnown
          ? reported
          : _isReported
          ? 0
          : move?.speed ?? 0,
      headingDegrees: move?.heading ?? sample.headingDegrees,
    );
  }

  /// Dernier déplacement plus grand que l'erreur du GPS, ou null.
  ({double speed, double heading})? _moveTo(LocationSample sample) {
    for (final past in _recent.reversed) {
      final gap = sample.timestamp.difference(past.timestamp);
      if (gap < _shortestGap) continue;
      final meters = _distance(past.position, sample.position);
      final error = math.max(past.accuracyMeters, sample.accuracyMeters);
      if (meters < 2 * error) continue;
      final bearing = _distance.bearing(past.position, sample.position);
      return (
        speed: math.min(55, meters * 1000 / gap.inMilliseconds),
        heading: (bearing + 360) % 360,
      );
    }
    return null;
  }
}
