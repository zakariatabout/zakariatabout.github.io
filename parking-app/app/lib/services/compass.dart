import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'compass_native.dart'
    if (dart.library.js_interop) 'compass_web.dart'
    as device;

/// Boussole du téléphone.
abstract interface class Compass {
  factory Compass.device() => device.createCompass();

  /// Vrai s'il faut un appui pour la lire : un navigateur demande d'abord
  /// l'accord de l'utilisateur.
  bool get needsTap;

  /// Direction du haut de l'écran, en degrés depuis le nord. Se tait si le
  /// téléphone n'a pas de boussole, ou la refuse.
  ///
  /// [around] : où l'on est, le nord des aimants n'étant pas partout le vrai.
  Stream<double> headings({LatLng? around});
}

/// Aiguille qui ne tremble pas : elle suit la boussole par le plus court, en
/// oubliant ses hésitations.
class SteadyNeedle {
  double? _heading;

  /// Direction à montrer après la mesure [measured], en degrés.
  double read(double measured) {
    final before = _heading;
    if (before == null) return _heading = measured % 360;
    final change = shortestTurn(before, measured);
    if (change.abs() < 1.5) return before;
    // Un grand geste se suit de près ; un petit se lisse.
    return _heading = (before + change * (change.abs() > 30 ? 0.7 : 0.4)) % 360;
  }
}

/// De combien tourner pour passer de [from] à [to], entre -180 et 180 degrés.
double shortestTurn(double from, double to) => (to - from + 180) % 360 - 180;

/// Direction du haut de l'écran, d'après les angles qu'un navigateur donne du
/// téléphone (« Device Orientation » du W3C) et l'angle de son écran.
///
/// À plat, le haut de l'écran montre le chemin ; tenu droit, c'est son dos. Leur
/// somme passe de l'un à l'autre sans à-coup.
double headingOfAngles(
  double alpha,
  double beta,
  double gamma, {
  int screenAngle = 0,
}) {
  double radians(num degrees) => degrees * math.pi / 180;
  final (sinA, cosA) = (math.sin(radians(alpha)), math.cos(radians(alpha)));
  final (sinB, cosB) = (math.sin(radians(beta)), math.cos(radians(beta)));
  final (sinG, cosG) = (math.sin(radians(gamma)), math.cos(radians(gamma)));
  // Vers l'est et vers le nord : la droite du téléphone, son haut, sa face.
  final right = (
    cosA * cosG - sinA * sinB * sinG,
    cosG * sinA + cosA * sinB * sinG,
  );
  final top = (-cosB * sinA, cosA * cosB);
  final face = (
    cosA * sinG + cosG * sinA * sinB,
    sinA * sinG - cosA * cosG * sinB,
  );
  final (sinS, cosS) = (
    math.sin(radians(screenAngle)),
    math.cos(radians(screenAngle)),
  );
  final east = right.$1 * sinS + top.$1 * cosS - face.$1;
  final north = right.$2 * sinS + top.$2 * cosS - face.$2;
  return math.atan2(east, north) * 180 / math.pi % 360;
}

/// Aucune boussole.
class NoCompass implements Compass {
  const NoCompass();

  @override
  bool get needsTap => false;

  @override
  Stream<double> headings({LatLng? around}) => const Stream.empty();
}
