import 'dart:ui';

import 'building_painter.dart';
import 'car_painter.dart';
import 'ground_painter.dart';
import 'label_painter.dart';
import 'route_painter.dart';
import 'scene_brush.dart';
import 'scene_frame.dart';

/// Dessine la ville en perspective, avec les seuls triangles colorés que
/// Flutter sait dessiner partout : téléphone et navigateur montrent la même
/// scène.
class SceneRenderer {
  final SceneBrush _brush = SceneBrush();
  late final _ground = GroundPainter(_brush);
  late final _buildings = BuildingPainter(_brush);
  late final _route = RoutePainter(_brush);
  late final _car = CarPainter(_brush);
  late final _labels = LabelPainter(_brush);

  /// Vrai si l'image suivante sera différente, même caméra immobile.
  bool get isAnimating => _buildings.isRising || _labels.isFading;

  /// Triangles de la dernière image : sert à mesurer.
  int get triangles => _brush.batch.drawn;

  void paint(Canvas canvas, Size size, SceneFrame frame) {
    if (size.isEmpty || frame.opacity <= 0) return;
    if (frame.opacity < 1) {
      canvas.saveLayer(
        Offset.zero & size,
        Paint()
          ..color = Color.from(alpha: frame.opacity, red: 0, green: 0, blue: 0),
      );
    } else {
      canvas.save();
    }
    canvas.clipRect(Offset.zero & size);
    _brush.begin(canvas, size, frame);
    _buildings.prepare();
    _ground
      ..paint()
      ..paintMarkings();
    _buildings.paintShadows();
    _route
      ..paint()
      ..paintBeacons();
    _buildings.paint();
    _ground.paintCurtains();
    _route
      ..paintGhost()
      ..paintStems()
      ..paintTurn();
    _labels.paint();
    _car.paint();
    canvas.restore();
  }

  void dispose() => _labels.dispose();
}
