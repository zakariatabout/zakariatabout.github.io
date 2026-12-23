import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Place du soleil dans le ciel.
class SunPosition {
  const SunPosition(this.elevation, this.azimuth);

  /// Calcul simplifié de la NOAA : à mieux qu'un degré, largement assez pour
  /// une ombre.
  factory SunPosition.at(DateTime instant, LatLng place) {
    const radians = math.pi / 180;
    final utc = instant.toUtc();
    final days = utc.difference(DateTime.utc(2000, 1, 1, 12)).inSeconds / 86400;
    final meanLongitude = 280.460 + 0.9856474 * days;
    final anomaly = (357.528 + 0.9856003 * days) * radians;
    final longitude =
        (meanLongitude +
            1.915 * math.sin(anomaly) +
            0.020 * math.sin(2 * anomaly)) *
        radians;
    const tilt = 23.439 * radians;
    final declination = math.asin(math.sin(tilt) * math.sin(longitude));
    final ascension = math.atan2(
      math.cos(tilt) * math.sin(longitude),
      math.cos(longitude),
    );
    final sidereal =
        (280.46061837 + 360.98564736629 * days + place.longitude) * radians;
    final hour = sidereal - ascension;
    final latitude = place.latitude * radians;
    final elevation = math.asin(
      math.sin(latitude) * math.sin(declination) +
          math.cos(latitude) * math.cos(declination) * math.cos(hour),
    );
    final azimuth = math.atan2(
      -math.sin(hour),
      math.tan(declination) * math.cos(latitude) -
          math.sin(latitude) * math.cos(hour),
    );
    return SunPosition(elevation / radians, (azimuth / radians) % 360);
  }

  /// Degrés au-dessus de l'horizon ; négatif la nuit.
  final double elevation;

  /// Direction, 0 au nord, 90 à l'est.
  final double azimuth;
}
