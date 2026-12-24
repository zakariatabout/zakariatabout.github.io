import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:latlong2/latlong.dart';

import 'city_scene_controller.dart';
import 'flat_view.dart';
import 'label_painter.dart';
import 'scene_camera.dart';
import 'scene_frame.dart';
import 'scene_palette.dart';
import 'scene_renderer.dart';
import 'triangle_batch.dart';

/// Repère posé sur la ville : un widget ordinaire, qui reste droit et se touche
/// comme les autres.
class ScenePin {
  const ScenePin({
    required this.point,
    required this.size,
    required this.child,
    this.id,
    this.alignment = Alignment.center,
    this.lift = 0,
  });

  /// Ce qui le désigne d'une image à l'autre s'il se déplace : il glisse alors
  /// jusqu'à sa nouvelle place au lieu d'y surgir.
  final Object? id;
  final LatLng point;
  final Size size;

  /// Côté du point où se tient le repère : `topCenter` le place au-dessus.
  final Alignment alignment;

  /// Hauteur à laquelle il flotte, au bout d'une tige, en mètres.
  final double lift;
  final Widget child;
}

/// La ville en trois dimensions.
class CityScene extends StatefulWidget {
  const CityScene({
    super.key,
    required this.controller,
    this.pins = const [],
    this.insets,
    this.obstacles,
    this.palette,
    this.onCamera,
    this.onTap,
    this.onLongPress,
  });

  final CitySceneController controller;
  final List<ScenePin> pins;

  /// Bords recouverts par l'interface, lus à chaque image : la vue se centre
  /// sur le reste.
  final ValueGetter<EdgeInsets>? insets;

  /// Boutons et bandeaux posés sur la ville : aucun nom de rue ne s'écrit
  /// dessous.
  final ValueGetter<List<Rect>>? obstacles;

  /// Couleurs imposées ; sinon celles de l'heure qu'il est.
  final ScenePalette? palette;

  /// La scène a changé de vue, du doigt ou en suivant la voiture : la carte à
  /// plat doit la reprendre.
  final void Function(FlatView view, {required bool byHand})? onCamera;

  /// Lieu touché, et mètres par pixel à cet endroit.
  final void Function(LatLng point, double metersPerPixel)? onTap;
  final ValueChanged<LatLng>? onLongPress;

  @override
  State<CityScene> createState() => _CitySceneState();
}

class _CitySceneState extends State<CityScene>
    with SingleTickerProviderStateMixin {
  final _renderer = SceneRenderer();
  final _repaint = ValueNotifier<int>(0);
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  Size _size = Size.zero;
  List<Rect> _obstacles = const [];

  CitySceneController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _controller.addListener(_wake);
    _welcomePins();
    _wake();
  }

  @override
  void didUpdateWidget(CityScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.pins, widget.pins)) _welcomePins();
    if (!identical(oldWidget.palette, widget.palette)) {
      _oldPalette = oldWidget.palette ?? _controller.sunPalette;
      _paletteAge = _controller.reduceMotion ? _paletteSeconds : 0;
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_wake);
      widget.controller.addListener(_wake);
    }
    _wake();
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_wake)
      ..rest();
    _ticker.dispose();
    _repaint.dispose();
    _renderer.dispose();
    super.dispose();
  }

  // ── Temps ───────────────────────────────────────────────────────────────

  void _wake() {
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final seconds =
        (elapsed - _last).inMicroseconds / Duration.microsecondsPerSecond;
    _last = elapsed;
    if (_size.isEmpty) return;
    _watchPace(seconds);
    final insets = widget.insets?.call() ?? EdgeInsets.zero;
    final free = insets.deflateRect(Offset.zero & _size);
    final visible = free.width > 40 && free.height > 40 ? free : null;
    // Pendant qu'une image se peint, l'interface ne se mesure plus.
    final obstacles = widget.obstacles?.call() ?? const <Rect>[];
    if (visible != _controller.visible || !listEquals(obstacles, _obstacles)) {
      _namesSettleAt = _seconds + LabelPainter.choosePeriod + 0.05;
    }
    _controller
      ..visible = visible
      // Sur un écran large, la ville se voit tout autour de la fiche. Un
      // téléphone tenu droit ne dessine pas ce qu'elle lui cache.
      ..shown = _size.shortestSide < 500 && _size.height > _size.width
          ? visible
          : Offset.zero & _size;
    _obstacles = obstacles;
    final isGliding = _glide(seconds);
    final step = seconds.clamp(0.0, 0.1);
    final isMoving = _controller.advance(step, _size);
    if (_controller.opacity > 0) _seconds += step;
    if (_paletteAge < _paletteSeconds) _paletteAge += step;
    _repaint.value++;
    _shareCamera(seconds, isLast: !isGliding && _grabbedCamera == null);
    // Rien ne bouge plus : la dernière image reste, sans rien consommer. Cachée,
    // la scène n'avance plus ce qui s'y dessine : elle ne l'attend pas. Le
    // premier battement après un réveil ne dure rien : il ne prouve rien.
    final isDrawnAtRest =
        _seconds >= _pinsSettleAt &&
        _seconds >= _namesSettleAt &&
        !_renderer.isAnimating;
    final isAtRest =
        seconds > 0 &&
        !isMoving &&
        !isGliding &&
        (_controller.opacity == 0 || isDrawnAtRest) &&
        _paletteAge >= _paletteSeconds;
    if (isAtRest) _ticker.stop();
    _announcedAge += seconds;
    _mustAnnouncePins = isAtRest || _announcedAge >= 0.5;
    if (_mustAnnouncePins) _announcedAge = 0;
  }

  /// Un lecteur d'écran n'a pas besoin de soixante places par seconde.
  bool _mustAnnouncePins = false;
  double _announcedAge = 0;

  // ── Apparitions ─────────────────────────────────────────────────────────

  /// Temps écoulé pendant que la scène se voyait.
  double _seconds = 0;

  /// L'interface vient de bouger : jusque-là, la scène reste éveillée pour
  /// rechoisir où écrire ses noms.
  double _namesSettleAt = 0;

  /// Moment où chaque repère sort du sol.
  final Map<Object, double> _pinsAt = {};
  double _pinsSettleAt = 0;
  static const _popSeconds = 0.42;

  /// Repères qui se déplacent : d'où, vers où, et depuis quand.
  final Map<Object, ({LatLng from, LatLng to, double at})> _strolls = {};
  static const _strollSeconds = 1.0;

  /// Plus loin, ce n'est plus un pas : le repère surgit à sa nouvelle place.
  static const _longestStroll = 400.0;

  static Object _idOf(ScenePin pin) => pin.id ?? pin.point;

  /// Les nouveaux repères surgissent l'un après l'autre ; ceux qui se
  /// déplacent glissent.
  void _welcomePins() {
    final ids = {for (final pin in widget.pins) _idOf(pin)};
    _pinsAt.removeWhere((id, _) => !ids.contains(id));
    _strolls.removeWhere((id, _) => !ids.contains(id));
    var wait = 0.0;
    // Les plus utiles se dessinent par-dessus, donc en dernier : ils
    // surgissent les premiers.
    for (final pin in widget.pins.reversed) {
      final id = _idOf(pin);
      if (pin.id != null && !_stroll(id, pin.point)) _pinsAt.remove(id);
      if (_pinsAt.containsKey(id)) continue;
      final at = _controller.reduceMotion ? -_popSeconds : _seconds + wait;
      _pinsAt[id] = at;
      _pinsSettleAt = math.max(_pinsSettleAt, at + _popSeconds);
      wait = math.min(0.6, wait + 0.055);
    }
  }

  /// Emmène le repère [id] jusqu'à [to] ; faux s'il doit y surgir.
  bool _stroll(Object id, LatLng to) {
    final last = _strolls[id];
    if (last?.to == to) return true;
    final from = last == null ? to : _along(last);
    final isNear = const Distance()(from, to) <= _longestStroll;
    final glides = last != null && isNear && !_controller.reduceMotion;
    _strolls[id] = (from: glides ? from : to, to: to, at: _seconds);
    if (glides) {
      _pinsSettleAt = math.max(_pinsSettleAt, _seconds + _strollSeconds);
    }
    return last != null && isNear;
  }

  LatLng _along(({LatLng from, LatLng to, double at}) stroll) {
    final t = clampDouble((_seconds - stroll.at) / _strollSeconds, 0, 1);
    final (:from, :to, at: _) = stroll;
    return LatLng(
      from.latitude + (to.latitude - from.latitude) * t,
      from.longitude + (to.longitude - from.longitude) * t,
    );
  }

  /// Où se tient [pin] en ce moment.
  LatLng _placeOf(ScenePin pin) {
    final stroll = _strolls[pin.id];
    return stroll == null ? pin.point : _along(stroll);
  }

  /// Taille d'un repère qui surgit : un peu trop grand, puis à sa place.
  double _poppedSize(ScenePin pin) {
    final age = (_seconds - (_pinsAt[_idOf(pin)] ?? 0)) / _popSeconds;
    if (age <= 0) return 0;
    if (age >= 1) return 1;
    final left = age - 1;
    return 1 + 2.7 * left * left * left + 1.7 * left * left;
  }

  static const _paletteSeconds = 0.7;
  double _paletteAge = _paletteSeconds;
  ScenePalette? _oldPalette;

  /// Couleurs du moment, qui passent en douceur du jour à la nuit.
  ScenePalette get _palette {
    final palette = widget.palette ?? _controller.sunPalette;
    final old = _oldPalette;
    return old == null || _paletteAge >= _paletteSeconds
        ? palette
        : ScenePalette.lerp(old, palette, _paletteAge / _paletteSeconds);
  }

  double _sharedFor = 0;
  bool _isTouched = false;

  /// Rend la vue à la carte à plat : à chaque image si elle se voit, sinon de
  /// temps en temps, et toujours à la fin d'un geste.
  void _shareCamera(double seconds, {required bool isLast}) {
    if (!_controller.leads) {
      _isTouched = false;
      return;
    }
    _sharedFor += seconds;
    final isHeld = !_controller.isFollowing;
    final isDue =
        _controller.cover.value.needsMap && _controller.opacity > 0 ||
        isHeld && _isTouched && (isLast || _sharedFor > 0.12);
    if (!isDue) return;
    _sharedFor = 0;
    if (_controller.flatView case final view?) {
      widget.onCamera?.call(view, byHand: isHeld && _isTouched);
    }
    if (isLast) _isTouched = false;
  }

  // ── Aisance de l'appareil ───────────────────────────────────────────────

  static const _reaches = [CitySceneController.fullReach, 430.0, 300.0];
  int _detail = 0;
  int _slowImages = 0;
  int _images = 0;

  /// Sur un appareil qui peine, la ville s'arrête plus près : mieux vaut moins
  /// d'immeubles qu'une image saccadée.
  void _watchPace(double seconds) {
    if (kDebugMode || _detail == _reaches.length - 1) return;
    _images++;
    if (seconds > 0.028) _slowImages++;
    if (_images < 90) return;
    if (_slowImages > 35) _detail++;
    _images = _slowImages = 0;
  }

  // ── Gestes ──────────────────────────────────────────────────────────────

  static const _radians = math.pi / 180;

  SceneCamera? _grabbedCamera;
  double _grabbedTilt = 0;
  Offset _grabbedAt = Offset.zero;
  (double, double)? _grabbedGround;
  bool _isTilting = false;
  bool _isPinching = false;
  double _turned = 0;
  Offset _slide = Offset.zero;
  double _zoomLeft = 0;
  Offset _zoomAt = Offset.zero;
  Offset _pressedAt = Offset.zero;

  void _onScaleStart(ScaleStartDetails details) {
    _slide = Offset.zero;
    _zoomLeft = 0;
    _isTilting = _isPinching = false;
    _turned = 0;
    _grab(details.localFocalPoint);
  }

  void _grab(Offset at) {
    _grabbedCamera = _controller.camera;
    _grabbedTilt = _controller.isFollowing
        ? _controller.camera.pitch
        : _controller.tilt;
    _grabbedAt = at;
    _grabbedGround = _groundUnder(_controller.camera, at);
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final start = _grabbedCamera;
    if (start == null) return;
    final moved = details.localFocalPoint - _grabbedAt;
    if (details.pointerCount >= 2 && !_isTilting && !_isPinching) {
      final isTurning = details.rotation.abs() > 0.1;
      if ((details.scale - 1).abs() > 0.06 || isTurning) {
        _isPinching = true;
      } else if (moved.dy.abs() > 14 && moved.dy.abs() > 2 * moved.dx.abs()) {
        // Deux doigts qui glissent ensemble : la ville s'incline.
        _isTilting = true;
      } else {
        return;
      }
    }
    _isTouched = true;
    if (_isTilting) {
      _controller.moveTo(start, tilt: _grabbedTilt - moved.dy * 0.22);
      return;
    }
    // Un léger pivotement des doigts pendant un zoom n'est pas voulu.
    if (details.rotation.abs() > 0.14 || _turned != 0) {
      _turned = details.rotation;
    }
    _moveGrabbed(
      start.copyWith(
        distance: start.distance / math.max(0.02, details.scale),
        bearing: start.bearing - _turned / _radians,
      ),
      details.localFocalPoint,
    );
  }

  void _onScaleEnd(ScaleEndDetails details) {
    if (!_isTilting && !_isPinching) {
      final speed = details.velocity.pixelsPerSecond;
      if (speed.distance > 120) {
        _slide = speed.distance > 3000 ? speed / speed.distance * 3000 : speed;
      }
    }
    _grabbedCamera = null;
    _wake();
  }

  void _onDoubleTap() {
    _slide = Offset.zero;
    _zoomLeft = math.ln2;
    _zoomAt = _pressedAt;
    _wake();
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    // Seul celui qui est dessus défile : la fiche garde sa propre molette.
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final scroll = (event as PointerScrollEvent).scrollDelta.dy;
      _zoomBy(-scroll / 320, event.localPosition);
    });
  }

  void _zoomBy(double amount, Offset at) {
    _isTouched = true;
    _grab(at);
    final start = _grabbedCamera!;
    _moveGrabbed(
      start.copyWith(distance: start.distance * math.exp(-amount)),
      at,
    );
    _grabbedCamera = null;
  }

  /// Place [camera] pour que le point du sol saisi reste sous le doigt.
  void _moveGrabbed(SceneCamera camera, Offset at) {
    _controller.moveTo(camera);
    final limited = _controller.camera;
    final ground = _grabbedGround;
    final now = _groundUnder(limited, at);
    if (ground == null || now == null) return;
    _controller.moveTo(
      limited.copyWith(
        x: limited.x + ground.$1 - now.$1,
        y: limited.y + ground.$2 - now.$2,
      ),
    );
  }

  /// Sol sous le doigt ; près de l'horizon, celui d'un peu plus bas.
  (double, double)? _groundUnder(SceneCamera camera, Offset at) {
    final projection = Projection(camera, _size);
    final highest = projection.horizon + _size.height * 0.14;
    return projection.toGround(Offset(at.dx, math.max(at.dy, highest)));
  }

  /// Élan après un geste ; rend faux quand il est épuisé.
  bool _glide(double seconds) {
    if (_zoomLeft > 0.001) {
      final step = _zoomLeft * (1 - math.exp(-seconds / 0.09));
      _zoomLeft -= step;
      _zoomBy(step, _zoomAt);
      return true;
    }
    if (_slide.distance < 12) return false;
    final from = _size.center(Offset.zero);
    _isTouched = true;
    _grab(from);
    _moveGrabbed(_controller.camera, from + _slide * seconds);
    _grabbedCamera = null;
    _slide *= math.exp(-seconds / 0.24);
    return true;
  }

  void _onTapUp(TapUpDetails details) {
    final onTap = widget.onTap;
    final frame = _controller.frame;
    if (onTap == null || frame == null) return;
    final projection = Projection(_controller.camera, _size);
    if (projection.toGround(details.localPosition) case (final x, final y)) {
      onTap(frame.toLatLng(x, y), 1 / projection.scaleAt(x, y));
    }
  }

  void _onLongPress(LongPressStartDetails details) {
    final frame = _controller.frame;
    if (frame == null) return;
    final projection = Projection(_controller.camera, _size);
    if (projection.toGround(details.localPosition) case (final x, final y)) {
      widget.onLongPress?.call(frame.toLatLng(x, y));
    }
  }

  // ── Image ───────────────────────────────────────────────────────────────

  void _paint(Canvas canvas, Size size) {
    final frame = _controller.frame;
    if (frame == null) return;
    _renderer.paint(
      canvas,
      size,
      _controller.frameFor(
        reach: _reaches[_detail],
        fontFamily: kIsWeb ? 'Roboto' : null,
        palette: _palette,
        isExploring: widget.palette != null,
        obstacles: [
          ..._obstacles,
          for (final pin in _placePins(size)) _boxOf(pin).inflate(2),
        ],
        stems: [
          for (final pin in widget.pins)
            if (pin.lift > 0)
              SceneStem(
                frame.x(pin.point.longitude),
                frame.y(pin.point.latitude),
                pin.lift,
              ),
        ],
      ),
    );
  }

  /// Repères de la dernière image.
  List<_PlacedPin> _placed = const [];

  /// Repères visibles, du plus lointain au plus proche.
  List<_PlacedPin> _placePins(Size size) {
    final frame = _controller.frame;
    final shown = _controller.opacity;
    if (frame == null || size.isEmpty || shown == 0) return const [];
    final camera = _controller.camera;
    final projection = Projection(camera, size);
    final farthest = camera.distance + math.max(1500, camera.distance);
    final placed = <_PlacedPin>[];
    for (final (index, pin) in widget.pins.indexed) {
      final place = _placeOf(pin);
      final x = frame.x(place.longitude);
      final y = frame.y(place.latitude);
      final at = projection.toScreen(x, y, pin.lift);
      if (at == null) continue;
      final depth = projection.depthAt(x, y);
      final opacity = shown * (1 - smoothStep(farthest * 0.7, farthest, depth));
      final size = _poppedSize(pin);
      if (opacity < 0.02 || size < 0.02) continue;
      final near = (0.5 + 0.5 * camera.distance / depth).clamp(0.62, 1.04);
      placed.add((
        index: index,
        at: at,
        depth: depth,
        scale: near * size,
        opacity: opacity,
      ));
    }
    return placed..sort((a, b) => b.depth.compareTo(a.depth));
  }

  Rect _boxOf(_PlacedPin placed) {
    final pin = widget.pins[placed.index];
    final size = pin.size * placed.scale;
    return Rect.fromLTWH(
      placed.at.dx - size.width * (1 - pin.alignment.x) / 2,
      placed.at.dy - size.height * (1 - pin.alignment.y) / 2,
      size.width,
      size.height,
    );
  }

  Matrix4 _transformOf(_PlacedPin placed) {
    final corner = _boxOf(placed).topLeft;
    return Matrix4.identity()
      ..translateByDouble(corner.dx, corner.dy, 0, 1)
      ..scaleByDouble(placed.scale, placed.scale, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        return Stack(
          fit: StackFit.expand,
          children: [
            Listener(
              onPointerSignal: _onPointerSignal,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onScaleStart: _onScaleStart,
                onScaleUpdate: _onScaleUpdate,
                onScaleEnd: _onScaleEnd,
                onDoubleTapDown: (details) =>
                    _pressedAt = details.localPosition,
                onDoubleTap: _onDoubleTap,
                onTapUp: widget.onTap == null ? null : _onTapUp,
                onLongPressStart: widget.onLongPress == null
                    ? null
                    : _onLongPress,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _ScenePainter(this),
                    size: Size.infinite,
                  ),
                ),
              ),
            ),
            if (widget.pins.isNotEmpty)
              _Pins(this, children: [for (final pin in widget.pins) pin.child]),
          ],
        );
      },
    );
  }
}

typedef _PlacedPin = ({
  int index,
  Offset at,
  double depth,
  double scale,
  double opacity,
});

class _ScenePainter extends CustomPainter {
  _ScenePainter(this._scene) : super(repaint: _scene._repaint);

  final _CitySceneState _scene;

  @override
  void paint(Canvas canvas, Size size) => _scene._paint(canvas, size);

  @override
  bool shouldRepaint(_ScenePainter oldDelegate) => true;
}

class _Pins extends Flow {
  _Pins(this._scene, {super.children})
    : super(delegate: _PinLayout(_scene, _scene.widget.pins));

  final _CitySceneState _scene;

  @override
  RenderFlow createRenderObject(BuildContext context) =>
      _RenderPins(_scene, delegate: delegate);
}

class _RenderPins extends RenderFlow {
  _RenderPins(this._scene, {required super.delegate});

  final _CitySceneState _scene;

  /// Les zones sensibles se chevauchent : c'est le repère visé qui répond, pas
  /// celui du dessus.
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final children = getChildrenAsList();
    final aimed = <({_PlacedPin pin, double miss})>[
      for (final pin in _scene._placed.reversed)
        if (_scene._boxOf(pin) case final box when box.contains(position))
          (pin: pin, miss: _missBy(box, position)),
    ];
    mergeSort(aimed, compare: (a, b) => a.miss.compareTo(b.miss));
    for (final (:pin, miss: _) in aimed) {
      final isHit = result.addWithPaintTransform(
        transform: _scene._transformOf(pin),
        position: position,
        hitTest: (result, position) =>
            children[pin.index].hitTest(result, position: position),
      );
      if (isHit) return true;
    }
    return false;
  }

  /// De combien [position] manque le dessin d'un repère : un disque ou une
  /// pilule, au milieu d'une zone sensible plus large.
  static double _missBy(Rect box, Offset position) {
    final axis = box.deflate(box.shortestSide / 2);
    final gap = Offset(
      position.dx - clampDouble(position.dx, axis.left, axis.right),
      position.dy - clampDouble(position.dy, axis.top, axis.bottom),
    );
    return math.max(0, gap.distance - box.shortestSide * 0.3);
  }

  Set<int> _announced = const {};

  /// Dit aux lecteurs d'écran où sont les repères. Flutter ne le fait pas quand
  /// la caméra bouge : le doigt qui explore l'écran tomberait à côté.
  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final shown = {for (final pin in _scene._placed) pin.index};
    if (_scene._mustAnnouncePins || !setEquals(_announced, shown)) {
      _announced = shown;
      markNeedsSemanticsUpdate();
    }
  }

  /// Un repère hors de vue n'a pas de place : il ne s'annonce pas.
  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    var index = 0;
    for (var pin = firstChild; pin != null; pin = childAfter(pin)) {
      if (_announced.contains(index++)) visitor(pin);
    }
  }
}

/// Pose chaque repère à sa place dans la scène, le plus lointain d'abord.
class _PinLayout extends FlowDelegate {
  _PinLayout(this._scene, this._pins) : super(repaint: _scene._repaint);

  final _CitySceneState _scene;
  final List<ScenePin> _pins;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(_pins[i].size);

  @override
  void paintChildren(FlowPaintingContext context) {
    _scene._placed = _scene._placePins(context.size);
    for (final pin in _scene._placed) {
      context.paintChild(
        pin.index,
        opacity: pin.opacity,
        transform: _scene._transformOf(pin),
      );
    }
  }

  @override
  bool shouldRepaint(_PinLayout oldDelegate) => true;

  @override
  bool shouldRelayout(_PinLayout oldDelegate) {
    if (oldDelegate._pins.length != _pins.length) return true;
    for (var index = 0; index < _pins.length; index++) {
      if (_pins[index].size != oldDelegate._pins[index].size) return true;
    }
    return false;
  }
}
