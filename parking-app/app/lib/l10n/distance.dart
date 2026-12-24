import 'dart:math' as math;

import 'l10n.dart';

/// Ce qu'on lit sur les panneaux de chez soi.
enum DistanceUnits {
  /// Mètres et kilomètres.
  metric,

  /// Pieds et miles.
  feet,

  /// Yards et miles.
  yards;

  /// Unités du pays [countryCode] (ISO 3166-1) réglé dans le téléphone.
  static DistanceUnits of(String? countryCode) => switch (countryCode) {
    'US' || 'PR' || 'GU' || 'VI' || 'AS' || 'MP' || 'LR' => feet,
    'GB' || 'IM' || 'JE' || 'GG' => yards,
    _ => metric,
  };
}

/// Unités en cours. Elles suivent le téléphone, pas la ville : la vitesse, elle,
/// se lit comme sur les panneaux de la route.
DistanceUnits distanceUnits = DistanceUnits.metric;

/// Vrai si l'horloge du téléphone compte deux fois douze heures.
bool usesTwelveHours = false;

const double metersPerMile = 1609.344;
const double _metersPerFoot = 0.3048;
const double _metersPerYard = 0.9144;

/// En deçà, on compte en pieds ou en yards : un cinquième de mile.
const double _smallMeters = 0.2 * metersPerMile;

/// « 350 m », « 1,2 km », « 24 km » ; « 500 ft », « 300 yd », « 0.3 mi ».
String formatDistance(double meters) {
  if (distanceUnits != DistanceUnits.metric) {
    return _small(meters, 10) ?? _long(meters / metersPerMile, 'mi');
  }
  if (meters < 995) return '${_step(meters, 10)}\u00A0m';
  return _long(meters / 1000, 'km');
}

/// La même au volant, arrondie comme on la lit d'un coup d'œil : aux 10 m près
/// sous 500 m, aux 50 m au-delà, jamais « 347 m ».
String formatRoadDistance(double meters) {
  if (distanceUnits != DistanceUnits.metric || meters >= 975) {
    return formatDistance(meters);
  }
  final step = meters >= 500
      ? 50
      : meters >= 30
      ? 10
      : 5;
  return '${math.max(0, _step(meters, step))}\u00A0m';
}

/// « 200 m », « 1 km » : le premier palier au-dessus de [meters], ou null
/// au-delà du dernier. Un lecteur d'écran ne répète que ce qui change.
String? formatDistanceLimit(double meters) {
  final (steps, unit, label) = switch (distanceUnits) {
    DistanceUnits.metric => (const [50, 100, 200, 500], 1.0, 'm'),
    DistanceUnits.feet => (const [200, 500, 1000], _metersPerFoot, 'ft'),
    DistanceUnits.yards => (const [50, 100, 200, 300], _metersPerYard, 'yd'),
  };
  for (final step in steps) {
    if (meters <= step * unit) return '$step\u00A0$label';
  }
  final (long, longLabel) = distanceUnits == DistanceUnits.metric
      ? (1000.0, 'km')
      : (metersPerMile, 'mi');
  for (final count in const [1, 2]) {
    if (meters <= count * long) return '$count\u00A0$longLabel';
  }
  return null;
}

/// Ordre de grandeur d'une erreur : « 90 m », « 5 km ».
String formatError(double meters) {
  final (unit, label) = distanceUnits == DistanceUnits.metric
      ? (1000.0, 'km')
      : (metersPerMile, 'mi');
  return meters >= unit
      ? '${(meters / unit).round()}\u00A0$label'
      : formatDistance(meters);
}

/// Hauteur d'une barre : « 1,90 m », « 6′ 3″ ».
String formatHeight(int centimeters) {
  if (distanceUnits == DistanceUnits.metric) {
    return '${grammar.decimal(centimeters / 100, 2)}\u00A0m';
  }
  // Arrondie vers le bas : annoncer plus haut coûterait un toit.
  final inches = (centimeters / 2.54).floor();
  return '${inches ~/ 12}′\u00A0${inches % 12}″';
}

String? _small(double meters, int least) {
  if (meters >= _smallMeters) return null;
  final isFeet = distanceUnits == DistanceUnits.feet;
  final count = meters / (isFeet ? _metersPerFoot : _metersPerYard);
  return '${_step(count, count >= 100 ? 50 : least)}\u00A0'
      '${isFeet ? 'ft' : 'yd'}';
}

/// Au-delà de 20, la décimale n'apprend plus rien.
String _long(double units, String label) =>
    '${units >= 20 ? units.round() : grammar.decimal(units, 1)}\u00A0$label';

int _step(double value, int step) => (value / step).round() * step;

/// Ce que la voix annonce, prêt à mettre en mots par la grammaire.
sealed class SpokenDistance {
  const SpokenDistance();

  factory SpokenDistance.of(double meters) {
    if (distanceUnits == DistanceUnits.metric) {
      if (meters >= 950) return SpokenLong((meters / 100).round() / 10, true);
      return SpokenShort(
        _step(
          meters,
          meters >= 300
              ? 100
              : meters >= 100
              ? 50
              : 10,
        ),
        distanceUnits,
      );
    }
    final miles = meters / metersPerMile;
    if (meters < _smallMeters) {
      final count =
          meters /
          (distanceUnits == DistanceUnits.feet
              ? _metersPerFoot
              : _metersPerYard);
      return SpokenShort(
        _step(
          count,
          count >= 300
              ? 100
              : count >= 100
              ? 50
              : 10,
        ),
        distanceUnits,
      );
    }
    for (final quarters in const [1, 2, 3]) {
      if ((miles - quarters / 4).abs() <= 0.04) return SpokenQuarters(quarters);
    }
    return SpokenLong((miles * 10).round() / 10, false);
  }
}

/// Un petit nombre rond de mètres, de pieds ou de yards.
class SpokenShort extends SpokenDistance {
  const SpokenShort(this.count, this.units);

  final int count;
  final DistanceUnits units;
}

/// Des kilomètres ou des miles, au dixième.
class SpokenLong extends SpokenDistance {
  const SpokenLong(this.count, this.isKilometers);

  final double count;
  final bool isKilometers;

  bool get isWhole => count == count.roundToDouble();
}

/// Un, deux ou trois quarts de mile.
class SpokenQuarters extends SpokenDistance {
  const SpokenQuarters(this.quarters);

  final int quarters;
}
