import 'dart:math' as math;
import 'dart:ui';

/// Caméra braquée sur un point du sol.
class SceneCamera {
  const SceneCamera({
    required this.x,
    required this.y,
    required this.distance,
    required this.pitch,
    required this.bearing,
    this.anchor = 0.5,
    this.anchorX = 0.5,
  });

  /// Point visé, en mètres.
  final double x;
  final double y;

  /// Distance entre la caméra et le point visé, en mètres.
  final double distance;

  /// 0 : vue du ciel ; 90 : regard à l'horizontale.
  final double pitch;

  /// Direction du haut de l'écran : 0 vers le nord, 90 vers l'est.
  final double bearing;

  /// Place du point visé sur l'écran : 0 en haut, 1 en bas…
  final double anchor;

  /// … et 0 à gauche, 1 à droite.
  final double anchorX;

  SceneCamera copyWith({
    double? x,
    double? y,
    double? distance,
    double? pitch,
    double? bearing,
    double? anchor,
    double? anchorX,
  }) => SceneCamera(
    x: x ?? this.x,
    y: y ?? this.y,
    distance: distance ?? this.distance,
    pitch: pitch ?? this.pitch,
    bearing: bearing ?? this.bearing,
    anchor: anchor ?? this.anchor,
    anchorX: anchorX ?? this.anchorX,
  );

  static SceneCamera lerp(SceneCamera a, SceneCamera b, double t) {
    return SceneCamera(
      x: a.x + (b.x - a.x) * t,
      y: a.y + (b.y - a.y) * t,
      // Un zoom paraît régulier quand la distance varie en proportion.
      distance: a.distance * math.pow(b.distance / a.distance, t).toDouble(),
      pitch: a.pitch + (b.pitch - a.pitch) * t,
      bearing: (a.bearing + turn(a.bearing, b.bearing) * t) % 360,
      anchor: a.anchor + (b.anchor - a.anchor) * t,
      anchorX: a.anchorX + (b.anchorX - a.anchorX) * t,
    );
  }

  /// Plus court chemin du cap [from] au cap [to], entre -180 et 180.
  static double turn(double from, double to) {
    final delta = (to - from) % 360;
    return delta > 180 ? delta - 360 : delta;
  }
}

/// Passage du sol à l'écran, pour une caméra et une taille d'écran.
///
/// Un point du sol (x, y) à la hauteur z a pour coordonnées de caméra :
/// `right = rightX·x + rightY·y + right0`,
/// `up = upX·x + upY·y + upZ·z + up0`,
/// `depth = depthX·x + depthY·y + depthZ·z + depth0` ;
/// et à l'écran `centerX + focal·right/depth`, `centerY − focal·up/depth`.
class Projection {
  /// [visible] : partie de l'écran que rien ne recouvre ; tout l'écran si null.
  /// [shown] : celle où la ville se voit, même au bord d'une fiche ;
  /// [visible] si null.
  factory Projection(
    SceneCamera camera,
    Size size, {
    Rect? visible,
    Rect? shown,
  }) {
    const radians = math.pi / 180;
    final sinPitch = math.sin(camera.pitch * radians);
    final cosPitch = math.cos(camera.pitch * radians);
    final sinBearing = math.sin(camera.bearing * radians);
    final cosBearing = math.cos(camera.bearing * radians);
    final eyeX = camera.x - camera.distance * sinPitch * sinBearing;
    final eyeY = camera.y - camera.distance * sinPitch * cosBearing;
    final eyeZ = camera.distance * cosPitch;
    final rightX = cosBearing;
    final rightY = -sinBearing;
    final upX = cosPitch * sinBearing;
    final upY = cosPitch * cosBearing;
    final upZ = sinPitch;
    final depthX = sinPitch * sinBearing;
    final depthY = sinPitch * cosBearing;
    final depthZ = -cosPitch;
    return Projection._(
      size: size,
      visible: visible ?? Offset.zero & size,
      shown: shown ?? visible ?? Offset.zero & size,
      focal: focalLength(size),
      centerX: size.width * camera.anchorX,
      centerY: size.height * camera.anchor,
      eyeX: eyeX,
      eyeY: eyeY,
      eyeZ: eyeZ,
      rightX: rightX,
      rightY: rightY,
      right0: -(eyeX * rightX + eyeY * rightY),
      upX: upX,
      upY: upY,
      upZ: upZ,
      up0: -(eyeX * upX + eyeY * upY + eyeZ * upZ),
      depthX: depthX,
      depthY: depthY,
      depthZ: depthZ,
      depth0: -(eyeX * depthX + eyeY * depthY + eyeZ * depthZ),
    );
  }

  const Projection._({
    required this.size,
    required this.visible,
    required this.shown,
    required this.focal,
    required this.centerX,
    required this.centerY,
    required this.eyeX,
    required this.eyeY,
    required this.eyeZ,
    required this.rightX,
    required this.rightY,
    required this.right0,
    required this.upX,
    required this.upY,
    required this.upZ,
    required this.up0,
    required this.depthX,
    required this.depthY,
    required this.depthZ,
    required this.depth0,
  });

  /// Plus près, on ne dessine plus : tout y est déjà hors de l'écran.
  static const near = 4.0;

  /// Distance focale, en pixels : environ 50° d'ouverture dans la hauteur.
  static double focalLength(Size size) =>
      1.08 * math.max(size.height, size.width * 0.8);

  final Size size;
  final Rect visible;
  final Rect shown;
  final double focal;
  final double centerX;
  final double centerY;
  final double eyeX;
  final double eyeY;
  final double eyeZ;
  final double rightX;
  final double rightY;
  final double right0;
  final double upX;
  final double upY;
  final double upZ;
  final double up0;
  final double depthX;
  final double depthY;
  final double depthZ;
  final double depth0;

  /// Hauteur de l'horizon à l'écran ; infinie vers le haut vue du ciel.
  double get horizon => depthZ >= 0
      ? 0
      : upZ <= 1e-6
      ? double.negativeInfinity
      : centerY + focal * depthZ / upZ;

  double depthAt(double x, double y, [double z = 0]) =>
      depthX * x + depthY * y + depthZ * z + depth0;

  /// Place à l'écran, ou null derrière la caméra.
  Offset? toScreen(double x, double y, [double z = 0]) {
    final depth = depthAt(x, y, z);
    if (depth < near) return null;
    return Offset(
      centerX + focal * (rightX * x + rightY * y + right0) / depth,
      centerY - focal * (upX * x + upY * y + upZ * z + up0) / depth,
    );
  }

  /// Pixels par mètre à cet endroit.
  double scaleAt(double x, double y) => focal / math.max(near, depthAt(x, y));

  /// Point du sol sous [offset], ou null au-dessus de l'horizon.
  (double x, double y)? toGround(Offset offset) {
    final right = (offset.dx - centerX) / focal;
    final up = (centerY - offset.dy) / focal;
    // Rayon = depth + right·droite + up·haut.
    final rayX = depthX + right * rightX + up * upX;
    final rayY = depthY + right * rightY + up * upY;
    final rayZ = depthZ + up * upZ;
    if (rayZ > -1e-4) return null;
    final reach = -eyeZ / rayZ;
    return (eyeX + rayX * reach, eyeY + rayY * reach);
  }

  /// Vrai si le cercle ([x], [y], [radius]), ou ce qui s'y dresse jusqu'à
  /// [height] mètres, peut apparaître là où la ville se voit.
  bool canSee(double x, double y, double radius, [double height = 0]) {
    final depth = depthAt(x, y);
    if (depth < near - radius) return false;
    final side = rightX * x + rightY * y + right0;
    final wide = math.max(depth, 0) + radius;
    if (side + radius < wide * (shown.left - centerX) / focal ||
        side - radius > wide * (shown.right - centerX) / focal) {
      return false;
    }
    final nearest = depth - upZ * radius + depthZ * height;
    // Il passe près de la caméra : trop déformé pour en juger.
    if (nearest < near) return true;
    final farthest = depth + upZ * radius;
    final up = upX * x + upY * y + up0;
    final reach = -depthZ * radius;
    final highest = up + reach + upZ * height;
    final lowest = up - reach;
    final top = focal * highest / (highest > 0 ? nearest : farthest);
    final bottom = focal * lowest / (lowest > 0 ? farthest : nearest);
    return centerY - top <= shown.bottom && centerY - bottom >= shown.top;
  }
}
