import 'dart:math' as math;
import 'dart:ui';

import 'package:latlong2/latlong.dart';

import 'local_frame.dart';
import 'scene_camera.dart';

/// Vue d'une carte à plat : la scène la reprend de biais, et la lui rend.
class FlatView {
  const FlatView({
    required this.center,
    required this.zoom,
    required this.bearing,
    required this.size,
  });

  /// Vue à plat de ce que montre [camera] : même échelle et même lieu au point
  /// visé.
  factory FlatView.of(SceneCamera camera, LocalFrame frame, Size size) {
    final metersPerPixel =
        camera.distance / overlook(camera.pitch) / Projection.focalLength(size);
    final (dx, dy) = _shift(
      Offset(
        (0.5 - camera.anchorX) * size.width,
        (0.5 - camera.anchor) * size.height,
      ),
      metersPerPixel,
      camera.bearing,
    );
    return FlatView(
      center: frame.toLatLng(camera.x + dx, camera.y + dy),
      zoom: frame.zoomFor(metersPerPixel),
      bearing: camera.bearing,
      size: size,
    );
  }

  /// Lieu au milieu de l'écran.
  final LatLng center;
  final double zoom;

  /// Direction du haut de l'écran.
  final double bearing;
  final Size size;

  /// Caméra inclinée de [pitch] qui montre la même chose. [anchor] : point de
  /// l'écran autour duquel la vue bascule, en part de sa taille.
  SceneCamera toCamera(
    LocalFrame frame, {
    required Offset anchor,
    required double pitch,
  }) {
    final metersPerPixel = frame.metersPerPixel(zoom);
    final (dx, dy) = _shift(
      Offset((anchor.dx - 0.5) * size.width, (anchor.dy - 0.5) * size.height),
      metersPerPixel,
      bearing,
    );
    return SceneCamera(
      x: frame.x(center.longitude) + dx,
      y: frame.y(center.latitude) + dy,
      distance: metersPerPixel * Projection.focalLength(size) * overlook(pitch),
      pitch: pitch,
      bearing: bearing % 360,
      anchor: anchor.dy,
      anchorX: anchor.dx,
    );
  }

  /// Recul pour que ce qui est devant ne sorte pas de l'écran en s'inclinant.
  static double overlook(double pitch) => 1 + pitch * 0.0028;

  /// Déplacement au sol, en mètres, de [pixels] à l'écran.
  static (double x, double y) _shift(
    Offset pixels,
    double metersPerPixel,
    double bearing,
  ) {
    final angle = bearing * math.pi / 180;
    final right = pixels.dx * metersPerPixel;
    final up = -pixels.dy * metersPerPixel;
    return (
      right * math.cos(angle) + up * math.sin(angle),
      -right * math.sin(angle) + up * math.cos(angle),
    );
  }
}
