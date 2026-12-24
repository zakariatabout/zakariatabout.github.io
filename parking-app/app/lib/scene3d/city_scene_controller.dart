import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../services/routing_service.dart';
import 'city_tile.dart';
import 'city_tile_store.dart';
import 'drive_camera.dart';
import 'drive_motion.dart';
import 'drive_trip.dart';
import 'flat_view.dart';
import 'local_frame.dart';
import 'route_path.dart';
import 'scene_camera.dart';
import 'scene_frame.dart';
import 'scene_palette.dart';
import 'sun.dart';
import 'triangle_batch.dart';

/// Lignes, pastilles et ondes posées sur la ville.
class SceneContent {
  const SceneContent({
    this.subject,
    this.ribbons = const [],
    this.dots = const [],
    this.beacons = const [],
    this.landmark,
  });

  /// Ce dont il s'agit : un nouveau sujet se dessine sous les yeux, les
  /// retouches du même apparaissent d'un coup.
  final Object? subject;

  final List<SceneRibbon> ribbons;
  final List<SceneDot> dots;
  final List<SceneBeacon> beacons;
  final (double x, double y)? landmark;
}

/// Lieux à cadrer ensemble.
@immutable
class FitGroup {
  const FitGroup(this.points, {this.label = _dot, this.isAdvice = false});

  /// Lieux dont l'étiquette, de la taille de [label], est centrée sur eux.
  FitGroup.around(this.points, Size label)
    : label = _dot.expandToInclude(
        Rect.fromCenter(
          center: Offset.zero,
          width: label.width,
          height: label.height,
        ),
      ),
      isAdvice = false;

  final List<LatLng> points;

  /// Ce que leur repère couvre autour de chacun, en pixels.
  final Rect label;

  /// Leur étiquette ne doit pas se perdre derrière le repère du premier
  /// groupe.
  final bool isAdvice;

  static const _dot = Rect.fromLTRB(-14, -14, 14, 14);
}

typedef _FitPlace = ({double x, double y, Rect label, bool isAdvice});

/// Place que prend la scène à l'écran.
@immutable
class SceneCover {
  const SceneCover({
    this.isShown = false,
    this.needsMap = true,
    this.isBright = true,
    this.isReady = false,
  });

  /// La scène se voit, et reçoit les gestes.
  final bool isShown;

  /// La carte à plat se voit encore, ou va bientôt se voir.
  final bool needsMap;

  /// Il fait jour dans la scène.
  final bool isBright;

  /// La ville est chargée autour du lieu montré.
  final bool isReady;

  @override
  bool operator ==(Object other) =>
      other is SceneCover &&
      other.isShown == isShown &&
      other.needsMap == needsMap &&
      other.isBright == isBright &&
      other.isReady == isReady;

  @override
  int get hashCode => Object.hash(isShown, needsMap, isBright, isReady);
}

/// Conduit la scène : d'où on la regarde, où est la voiture, quelle ville
/// charger autour.
///
/// Hors conduite, la carte à plat reste maîtresse des cadrages : la scène
/// montre la même chose, de biais. De loin, où il n'y a plus d'immeubles à
/// voir, elle se redresse et s'efface devant la carte.
class CitySceneController extends ChangeNotifier {
  CitySceneController({CityTileStore? tiles, DateTime Function()? clock})
    : _store = tiles ?? CityTileStore(),
      _clock = clock ?? DateTime.now {
    _store.addListener(_onTiles);
  }

  final CityTileStore _store;
  final DateTime Function() _clock;

  /// Au-delà, le repère métrique se déformerait : on en prend un autre.
  static const _frameReachMeters = 25000.0;

  /// Version lisible d'un nom de rue écrit dans l'écriture du pays.
  String? readableNameOf(String written) => _store.readableNameOf(written);

  /// Rayon de ville chargé autour de la voiture.
  static const _driveRadius = 760.0;

  LocalFrame? _frame;
  LocalFrame? get frame => _frame;

  SceneContent _content = const SceneContent();
  SceneContent get content => _content;
  set content(SceneContent value) {
    if (identical(value, _content)) return;
    if (value.subject != _content.subject) {
      _drawnAt = _livelyFrom = _seconds;
    }
    _content = value;
    notifyListeners();
  }

  /// Début du dessin du sujet en cours, et des ondes qui le signalent.
  double _drawnAt = double.negativeInfinity;
  double _livelyFrom = double.negativeInfinity;
  static const _drawSeconds = 0.8;

  /// Les ondes attirent l'œil, puis se taisent : rien ne bouge sans fin.
  static const _livelySeconds = 8.0;

  /// L'utilisateur préfère que rien ne bouge sans raison.
  bool reduceMotion = false;

  /// Partie de l'écran que l'interface ne recouvre pas.
  Rect? visible;

  /// Partie de l'écran où la ville se voit ; [visible] si null.
  Rect? shown;
  Size _size = Size.zero;

  double _seconds = 0;
  double _tilesAskedAt = double.negativeInfinity;
  double _sunAskedAt = double.negativeInfinity;
  SunPosition _sun = const SunPosition(45, 200);
  final Map<CityTile, double> _appearedAt = Map.identity();

  LatLng? _next;

  /// Rayon de ville préparé là où l'on sera bientôt.
  static const _nextRadius = 700.0;

  /// Prépare la ville autour de [place], où l'on sera bientôt.
  void warmUp(LatLng place) {
    if (place == _next) return;
    _next = place;
    _tilesAskedAt = double.negativeInfinity;
    notifyListeners();
  }

  /// Ce qu'il faut de ville autour d'un lieu pour s'y poser.
  static const _landingRadius = 260.0;

  /// Attendre plus longtemps ferait croire que rien ne se passe.
  static const _landingPatience = Duration(milliseconds: 900);

  ({LatLng place, VoidCallback go, Timer timeout})? _landing;

  /// Appelle [go] quand la ville sera prête autour de [place] : d'ici là, la
  /// vue reste où elle est plutôt que de survoler du vide. Rend faux, sans rien
  /// attendre, si elle l'est déjà ou si [place] est dans une autre région.
  bool landAt(LatLng place, VoidCallback go) {
    cancelLanding();
    if (!isReady ||
        !_isWithinReach(place) ||
        _store.has(place, radius: _landingRadius)) {
      return false;
    }
    _landing = (place: place, go: go, timeout: Timer(_landingPatience, _land));
    warmUp(place);
    return true;
  }

  void _land() {
    final go = _landing?.go;
    cancelLanding();
    go?.call();
  }

  void cancelLanding() {
    _landing?.timeout.cancel();
    _landing = null;
  }

  /// Vrai si la ville est prête tout le long du chemin de [from] à [to].
  bool isReadyBetween(LatLng from, LatLng to) {
    final frame = _frame;
    if (frame == null) return false;
    final (x, y) = (frame.x(from.longitude), frame.y(from.latitude));
    final dx = frame.x(to.longitude) - x;
    final dy = frame.y(to.latitude) - y;
    final steps = (math.sqrt(dx * dx + dy * dy) / 400).ceil();
    return steps < 60 &&
        Iterable<int>.generate(steps + 1).every((step) {
          final part = steps == 0 ? 0 : step / steps;
          return _store.has(frame.toLatLng(x + dx * part, y + dy * part));
        });
  }

  /// Vrai si [place] se dessine dans le repère en cours.
  bool _isWithinReach(LatLng place) {
    final frame = _frame;
    if (frame == null) return false;
    final x = frame.x(place.longitude);
    final y = frame.y(place.latitude);
    return x * x + y * y < _frameReachMeters * _frameReachMeters;
  }

  // ── Place à l'écran ─────────────────────────────────────────────────────

  /// Au-delà, il n'y a plus d'immeubles à voir : la carte à plat prend le
  /// relais. Entre les deux, chacune garde sa place.
  static const _leavesAt = 4000.0;
  static const _comesAt = 3700.0;
  bool _isNear = false;

  final ValueNotifier<SceneCover> _cover = ValueNotifier(const SceneCover());
  ValueListenable<SceneCover> get cover => _cover;

  /// Part de la ville apparue : la scène n'arrive qu'avec elle.
  double _city = 0;
  double _missingSince = 0;

  /// Vrai quand la ville est là : la scène peut se montrer.
  bool get isReady => _city > 0;

  double get opacity => _city * _presence;

  /// Part prise par la scène sur la carte à plat, selon la distance.
  double _presence = 0;

  // ── Caméra ──────────────────────────────────────────────────────────────

  SceneCamera _camera = const SceneCamera(
    x: 0,
    y: 0,
    distance: 1e6,
    pitch: 0,
    bearing: 0,
  );
  SceneCamera get camera => _camera;

  FlatView? _map;
  bool _isFollowing = false;
  bool _isHeld = false;

  /// Vrai quand la caméra suit la voiture.
  bool get isFollowing => _isFollowing;

  /// Vrai quand la vue vient de la scène : la carte à plat doit la reprendre.
  bool get leads => _isFollowing || _isHeld;

  /// Point de l'écran autour duquel la vue bascule.
  Offset _anchor = const Offset(0.5, 0.5);
  double _anchorTime = 0;

  /// Passage d'une vue à l'autre quand la carte à plat reprend la main.
  SceneCamera? _leftFrom;
  double _leftFor = 0;
  static const _leaveSeconds = 0.75;

  static const _usualTilt = 48.0;
  static const _mostTilt = 66.0;
  double _tilt = _usualTilt;

  /// De loin, la scène se redresse : à plat, elle se confond avec la carte.
  static double _tiltPart(double distance) =>
      1 - smoothStep(_farthestTilted, 3600, distance);

  /// Vue équivalente sur une carte à plat ; null si la scène n'en a pas.
  FlatView? get flatView {
    final frame = _frame;
    return frame == null || _size.isEmpty
        ? null
        : FlatView.of(_camera, frame, _size);
  }

  /// La carte à plat montre maintenant [view].
  void look(FlatView view) {
    _map = view;
    _anchorTime = 1;
    if (_isFollowing) return;
    release();
    _frameAround(view.center);
    notifyListeners();
  }

  /// L'interface posée sur la ville a bougé : la scène la mesure à nouveau.
  void refresh() => notifyListeners();

  /// Rend la main à la carte à plat ; la vue la rejoint en douceur.
  void release() {
    if (!leads) return;
    _isFollowing = _isHeld = false;
    _leftFrom = _camera;
    _leftFor = 0;
    notifyListeners();
  }

  /// Arrivée sur un lieu : la vue part à plat et s'incline, la ville se dresse.
  double _arrival = 1;
  static const _arrivalSeconds = 1.5;

  /// La vue vient de sauter ailleurs : la ville s'y dresse.
  void arrive() {
    // Sans attendre le prochain tour : c'est une autre ville qu'il faut.
    _tilesAskedAt = double.negativeInfinity;
    if (reduceMotion || _isFollowing) return;
    _arrival = 0;
    _livelyFrom = _seconds;
    notifyListeners();
  }

  SceneCamera _overMap(FlatView map, LocalFrame frame) {
    final distance =
        frame.metersPerPixel(map.zoom) * Projection.focalLength(map.size);
    return map.toCamera(
      frame,
      anchor: _anchor,
      pitch: _tilt * _tiltPart(distance),
    );
  }

  /// Au-delà, les immeubles ne sont plus qu'une texture.
  static const _closeUp = 1500.0;

  /// Au-delà, la vue se redresse : elle n'en montrerait pas plus.
  static const _farthestTilted = 2700.0;

  /// Vue à plat dont la version inclinée montre, dans la partie [within] de
  /// l'écran, le plus possible de [groups], du plus important au moins
  /// important, sans trop s'éloigner : ceux qui n'y tiennent pas sont laissés
  /// de côté, sauf les deux premiers. Null s'il faudrait pour eux quitter la
  /// ville.
  ///
  /// [free] : ce que l'interface ne recouvre pas.
  FlatView? fit(
    List<FitGroup> groups, {
    required Rect within,
    required Rect free,
    required Size size,
    required double maxZoom,
  }) {
    if (groups.isEmpty || within.width < 40 || within.height < 40) return null;
    final frame = _frameAround(groups.first.points.first);
    final focal = Projection.focalLength(size);
    final anchor = Offset(
      free.center.dx / size.width,
      free.center.dy / size.height,
    );
    var shown = const <_FitPlace>[];
    FlatView? best;
    for (final (index, group) in groups.indexed) {
      final places = [
        ...shown,
        for (final point in group.points)
          (
            x: frame.x(point.longitude),
            y: frame.y(point.latitude),
            label: group.label,
            isAdvice: group.isAdvice,
          ),
      ];
      final view = _closest(
        nearest: maxZoom,
        farthest: frame.zoomFor(
          (index < 2 ? _farthestTilted : _closeUp) / focal,
        ),
        aim: (zoom) => _aim(
          places,
          frame,
          zoom,
          within,
          size,
          anchor,
          // Un lieu de plus ne vaut pas que le conseil se cache.
          keepsAdvice: index >= 2,
        ),
      );
      if (view != null) {
        best = view;
        shown = places;
      } else if (index < 2) {
        return null;
      }
    }
    return best;
  }

  /// Vue la plus proche, entre les zooms [farthest] et [nearest], où tout
  /// tient ; null s'il n'y en a pas.
  static FlatView? _closest({
    required double nearest,
    required double farthest,
    required FlatView? Function(double zoom) aim,
  }) {
    if (farthest > nearest) return null;
    var best = aim(farthest);
    if (best == null) return null;
    var least = farthest;
    var most = nearest;
    for (var step = 0; step < 8; step++) {
      final zoom = (least + most) / 2;
      if (aim(zoom) case final view?) {
        best = view;
        least = zoom;
      } else {
        most = zoom;
      }
    }
    return best;
  }

  /// Vue au zoom [zoom] qui centre [places] dans [within] ; null si elles n'y
  /// tiennent pas.
  FlatView? _aim(
    List<_FitPlace> places,
    LocalFrame frame,
    double zoom,
    Rect within,
    Size size,
    Offset anchor, {
    required bool keepsAdvice,
  }) {
    final distance = frame.metersPerPixel(zoom) * Projection.focalLength(size);
    final pitch = _tilt * _tiltPart(distance);
    var camera = SceneCamera(
      x: places.first.x,
      y: places.first.y,
      distance: distance * FlatView.overlook(pitch),
      pitch: pitch,
      bearing: 0,
      anchor: anchor.dy,
      anchorX: anchor.dx,
    );
    for (var turn = 0; turn < 8; turn++) {
      final projection = Projection(camera, size);
      Rect? box;
      Rect? first;
      var isHidden = false;
      for (final place in places) {
        final at = projection.toScreen(place.x, place.y);
        if (at == null) return null;
        final spot = place.label.shift(at);
        first ??= spot;
        isHidden |= keepsAdvice && place.isAdvice && spot.overlaps(first);
        box = box?.expandToInclude(spot) ?? spot;
      }
      final shift = box!.center - within.center;
      if (shift.distance < 2) {
        final fits =
            box.width <= within.width + 1 && box.height <= within.height + 1;
        return fits && !isHidden ? FlatView.of(camera, frame, size) : null;
      }
      final from = projection.toGround(within.center);
      final to = projection.toGround(within.center + shift);
      if (from == null || to == null) return null;
      camera = camera.copyWith(
        x: camera.x + to.$1 - from.$1,
        y: camera.y + to.$2 - from.$2,
      );
    }
    return null;
  }

  static const _nearest = 60.0;
  static const _farthest = 4e6;

  /// Vue choisie du doigt. [tilt] change l'inclinaison voulue.
  void moveTo(SceneCamera camera, {double? tilt}) {
    if (_isFollowing) {
      // On garde l'inclinaison de la conduite.
      _tilt = _camera.pitch.clamp(0.0, _mostTilt);
    }
    _isFollowing = false;
    _isHeld = true;
    _leftFrom = null;
    if (tilt != null) _tilt = tilt.clamp(0.0, _mostTilt);
    final distance = camera.distance.clamp(_nearest, _farthest);
    _camera = camera.copyWith(
      distance: distance,
      pitch: _tilt * _tiltPart(distance),
      bearing: camera.bearing % 360,
    );
    notifyListeners();
  }

  double get tilt => _tilt;

  /// Reprend l'inclinaison habituelle.
  void resetTilt() {
    _tilt = _usualTilt;
    notifyListeners();
  }

  // ── Conduite ────────────────────────────────────────────────────────────

  DriveTrip? _trip;
  final DriveMotion _motion = DriveMotion();
  final DriveCamera _rig = DriveCamera();
  DriveShot shot = DriveShot.cruise;

  /// Où l'on va, quand ce n'est pas le bout de l'itinéraire : un parking au
  /// bord de la rue.
  LatLng? _target;
  bool _isDriving = false;
  double _flow = 0;
  double _reveal = 1;

  bool get isDriving => _isDriving;

  /// Prend la route depuis la vue en cours. Arrivée, la caméra se tourne vers
  /// [target].
  void start({
    required LatLng at,
    required double bearing,
    required DrivingRoute? route,
    LatLng? target,
  }) {
    final frame = _frameAround(at);
    _isDriving = true;
    _isFollowing = true;
    _isHeld = false;
    _leftFrom = null;
    _tilt = _usualTilt;
    shot = DriveShot.cruise;
    _target = target;
    _flow = 0;
    _reveal = 0;
    _trip = route == null ? null : DriveTrip.of(route, frame);
    _motion
      ..follow(_trip?.path)
      ..add(
        DriveFix(
          x: frame.x(at.longitude),
          y: frame.y(at.latitude),
          speed: 0,
          bearing: bearing,
          along: _alongAt(at, 0),
        ),
        jump: true,
      );
    _rig.startFrom(_camera, x: _motion.x, y: _motion.y);
    _tilesAskedAt = _sunAskedAt = double.negativeInfinity;
    notifyListeners();
  }

  /// Change l'itinéraire montré ou suivi.
  void setRoute(DrivingRoute? route) {
    if (identical(route, _trip?.route)) return;
    final frame =
        _frame ?? (route == null ? null : _frameAround(route.points.first));
    if (frame == null) return;
    _trip = route == null ? null : DriveTrip.of(route, frame);
    _reveal = 0;
    if (_isDriving) _motion.follow(_trip?.path);
    notifyListeners();
  }

  /// Nouvelle mesure de position. [routeMeters] : distance faite sur
  /// l'itinéraire, null si l'on n'est pas dessus.
  void addFix(
    LatLng position, {
    required double speed,
    required double bearing,
    double? routeMeters,
  }) {
    final frame = _frame;
    if (frame == null || !_isDriving) return;
    _motion.add(
      DriveFix(
        x: frame.x(position.longitude),
        y: frame.y(position.latitude),
        speed: speed,
        bearing: bearing,
        along: _alongAt(position, routeMeters),
      ),
      jump: reduceMotion,
    );
    notifyListeners();
  }

  /// Vrai si l'itinéraire est sous un tunnel là où il passe par [position],
  /// dans la direction [bearing]. Faux tant que la ville n'est pas chargée.
  bool isCovered(LatLng position, double bearing) {
    final frame = _frame;
    if (frame == null) return false;
    final x = frame.x(position.longitude);
    final y = frame.y(position.latitude);
    final angle = bearing * math.pi / 180;
    final dx = math.sin(angle);
    final dy = math.cos(angle);
    return _store.tiles.any(
      (tile) => tile.blocks.any(
        (block) => block.roads.any(
          (road) => road.isTunnel && road.mesh.runsBy(x, y, dx, dy, 12),
        ),
      ),
    );
  }

  double? _alongAt(LatLng position, double? routeMeters) => routeMeters == null
      ? null
      : _trip?.alongOf(position, _frame!, routeMeters);

  /// La caméra rejoint la voiture et la suit.
  void follow() {
    if (!_isDriving || _isFollowing) return;
    _isFollowing = true;
    _isHeld = false;
    _leftFrom = null;
    _tilt = _usualTilt;
    _rig.startFrom(_camera, x: _motion.x, y: _motion.y);
    notifyListeners();
  }

  /// La ville quitte l'écran.
  void rest() => _store.rest();

  void stop() {
    if (!_isDriving) return;
    _isDriving = false;
    _trip = null;
    _motion.follow(null);
    _tilt = _usualTilt;
    release();
    notifyListeners();
  }

  // ── Image par image ─────────────────────────────────────────────────────

  LocalFrame _frameAround(LatLng place) {
    final frame = _frame;
    if (frame != null && _isWithinReach(place)) return frame;
    final next = LocalFrame(place);
    if (frame != null) {
      // Rien de l'ancien repère ne vaut dans le nouveau.
      _leftFrom = null;
      _content = const SceneContent();
      _appearedAt.clear();
      _city = 0;
      _tilesAskedAt = _sunAskedAt = double.negativeInfinity;
      if (_trip case final trip?) _trip = DriveTrip.of(trip.route, next);
    }
    return _frame = next;
  }

  void _onTiles() {
    final present = Set<CityTile>.identity()..addAll(_store.tiles);
    _appearedAt.removeWhere((tile, _) => !present.contains(tile));
    for (final tile in present) {
      // Sans animation, la ville est là d'un coup.
      _appearedAt.putIfAbsent(tile, () => reduceMotion ? -10 : _seconds);
    }
    if (_landing case (
      :final place,
      go: _,
      timeout: _,
    ) when _store.has(place, radius: _landingRadius)) {
      _land();
    }
    notifyListeners();
  }

  /// Avance la scène de [seconds] ; rend faux quand plus rien n'y bouge.
  bool advance(double seconds, Size size) {
    _seconds += seconds;
    _size = size;
    final frame = _frame;
    final map = _map;
    if (frame == null || map == null && !_isDriving) return false;

    var isMoving = false;
    if (_isDriving) isMoving = _drive(seconds, size);
    if (!leads && map != null) {
      isMoving = _glideOverMap(map, frame, seconds) || isMoving;
    }
    if (_reveal < 1) {
      _reveal = reduceMotion ? 1 : math.min(1, _reveal + seconds / 0.9);
      isMoving = true;
    }
    isMoving =
        isMoving ||
        _seconds - _drawnAt < _drawSeconds ||
        _content.beacons.isNotEmpty &&
            _seconds - _livelyFrom < _livelySeconds &&
            !reduceMotion;
    _watchSun(frame);
    final radius = _requestTiles(frame, size);
    isMoving = _revealCity(frame, seconds) || isMoving;
    _reach = _isFollowing ? 0 : radius / 0.7;
    _updateCover(map, frame);
    return isMoving;
  }

  bool _drive(double seconds, Size size) {
    _motion.advance(seconds);
    final along = _motion.along;
    final turn = _nextTurn(along);
    if (_isFollowing) {
      final isWide = size.width > size.height;
      final free = visible ?? Offset.zero & size;
      _camera = _rig.advance(
        // D'un coup si l'utilisateur ne veut pas d'animation.
        reduceMotion ? 20 : seconds,
        motion: _motion,
        size: size,
        path: _trip?.path,
        turnIn: turn == null || along == null
            ? null
            : turn.stageAt(along).start - along,
        shot: shot,
        glance: shot == DriveShot.arrived ? _glanceAtTarget : 0,
        anchorX: free.width < 120 ? 0.5 : free.center.dx / size.width,
        anchor: isWide
            ? 0.74
            // Au-dessus de la barre du bas, avec un peu de rue derrière soi.
            : math.min(0.72, (free.bottom - 70) / size.height),
      );
    }
    if (!reduceMotion && !_motion.isSettled) {
      _flow += seconds * (7 + _motion.speed);
    }
    return !_motion.isSettled || _isFollowing && !_rig.isSettled;
  }

  /// Angle dont tourner la tête, depuis la voiture, pour voir où l'on va.
  double get _glanceAtTarget {
    final target = _target;
    final frame = _frame;
    if (target == null || frame == null) return 0;
    final dx = frame.x(target.longitude) - _motion.x;
    final dy = frame.y(target.latitude) - _motion.y;
    // Tout contre la voiture, la direction ne veut plus rien dire.
    if (dx * dx + dy * dy < 36) return 0;
    final bearing = math.atan2(dx, dy) * 180 / math.pi;
    return SceneCamera.turn(_motion.bearing, bearing).clamp(-35.0, 35.0);
  }

  /// Reprend la vue de la carte à plat, de biais ; rend faux une fois posé.
  bool _glideOverMap(FlatView map, LocalFrame frame, double seconds) {
    var isMoving = false;
    if (_anchorTime > 0) {
      _anchorTime -= seconds;
      final free = visible ?? Offset.zero & map.size;
      final wanted = Offset(
        (free.center.dx / map.size.width).clamp(0.2, 0.8),
        (free.center.dy / map.size.height).clamp(0.2, 0.8),
      );
      // La fiche monte ou descend : la vue se recentre avec elle.
      final isFirst = _city == 0;
      _anchor = reduceMotion || isFirst
          ? wanted
          : Offset.lerp(_anchor, wanted, 1 - math.exp(-seconds / 0.16))!;
      isMoving = (_anchor - wanted).distance > 0.001;
    }
    var target = _overMap(map, frame);
    if (_arrival < 1 && _city > 0) {
      _arrival = math.min(1, _arrival + seconds / _arrivalSeconds);
      final t = 1 - math.pow(1 - _arrival, 3).toDouble();
      target = target.copyWith(
        pitch: target.pitch * t,
        // Un léger mouvement tournant : le relief saute aux yeux.
        bearing: target.bearing - 16 * math.sin(math.pi * t),
      );
      isMoving = true;
    }
    final from = _leftFrom;
    if (from == null || reduceMotion) {
      _leftFrom = null;
      _camera = target;
      return isMoving;
    }
    _leftFor += seconds;
    final t = math.min(1.0, _leftFor / _leaveSeconds);
    _camera = SceneCamera.lerp(from, target, 1 - math.pow(1 - t, 3).toDouble());
    if (t == 1) _leftFrom = null;
    return true;
  }

  void _watchSun(LocalFrame frame) {
    if (_seconds - _sunAskedAt < 30) return;
    _sunAskedAt = _seconds;
    _sun = SunPosition.at(_clock(), frame.toLatLng(_camera.x, _camera.y));
  }

  double _reach = 0;

  /// Demande la ville qui se voit ou va se voir ; rend le rayon montré.
  double _requestTiles(LocalFrame frame, Size size) {
    if (_isFollowing) {
      if (_seconds - _tilesAskedAt < 0.5) return _driveRadius;
      _tilesAskedAt = _seconds;
      final along = _motion.along;
      _store.request(frame, [
        for (final (x, y) in [
          (_motion.x, _motion.y),
          // La ville est prête avant qu'on y arrive.
          if (_trip?.path case final path? when along != null)
            for (final ahead in const [500.0, 1100.0])
              path.at(math.min(path.length, along + ahead)),
        ])
          (place: frame.toLatLng(x, y), radius: _driveRadius),
      ]);
      return _driveRadius;
    }
    final next = switch (_next) {
      final next? when _isWithinReach(next) => (
        place: next,
        radius: _nextRadius,
      ),
      _ => null,
    };
    // De si loin, on ne verra pas les immeubles : seulement ceux de bientôt.
    if (_camera.distance > _leavesAt * 1.15) {
      if (next != null && _seconds - _tilesAskedAt >= 0.35) {
        _tilesAskedAt = _seconds;
        _store.request(frame, [next]);
      }
      return 0;
    }
    final projection = Projection(
      _camera,
      size,
      visible: visible,
      shown: shown,
    );
    final region = projection.shown;
    var radius = 300.0;
    for (final corner in [
      region.topLeft,
      region.topRight,
      region.bottomLeft,
      region.bottomRight,
    ]) {
      final ground = projection.toGround(corner);
      if (ground == null) {
        radius = 1400;
        break;
      }
      final (x, y) = ground;
      final dx = x - _camera.x;
      final dy = y - _camera.y;
      radius = math.max(radius, math.sqrt(dx * dx + dy * dy));
    }
    radius = math.min(radius, 1400);
    if (_seconds - _tilesAskedAt >= 0.35) {
      _tilesAskedAt = _seconds;
      _store.request(frame, [
        (place: frame.toLatLng(_camera.x, _camera.y), radius: radius),
        ?next,
      ]);
    }
    return radius;
  }

  /// La scène n'apparaît qu'avec la ville, et s'efface si elle manque.
  bool _revealCity(LocalFrame frame, double seconds) {
    final isThere = _store.has(frame.toLatLng(_camera.x, _camera.y));
    if (isThere) {
      _missingSince = 0;
    } else {
      _missingSince += seconds;
    }
    final isWanted = isThere || _city > 0 && _missingSince < 6;
    if (_city == 0 && isWanted && _isFollowing) {
      // La voiture roulait sur la carte à plat : on part de cette vue-là.
      if (_map case final map?) {
        _camera = map.toCamera(frame, anchor: _anchor, pitch: 0);
        _rig.startFrom(_camera, x: _motion.x, y: _motion.y);
      }
    }
    final before = _city;
    if (before == 0 && isWanted && !reduceMotion) {
      _arrival = 0;
      _livelyFrom = _seconds;
    }
    final step = reduceMotion ? 1.0 : seconds / 0.35;
    _city = (_city + (isWanted ? step : -step)).clamp(0.0, 1.0);
    _isNear =
        _isFollowing || _camera.distance < (_isNear ? _leavesAt : _comesAt);
    final wasPresent = _presence;
    // Rien ne se voyait encore : la scène est déjà à sa place.
    _presence = before == 0
        ? (_isNear ? 1 : 0)
        : (_presence + (_isNear ? step : -step)).clamp(0.0, 1.0);
    return _city != before || _presence != wasPresent || _city > 0 && !isThere;
  }

  void _updateCover(FlatView? map, LocalFrame frame) {
    final shown = opacity;
    var farthest = _camera.distance;
    if (!leads && map != null) {
      farthest = math.max(farthest, _overMap(map, frame).distance);
    }
    _cover.value = SceneCover(
      isShown: shown > 0,
      needsMap: shown < 1 || farthest > 3200,
      isBright: _sun.elevation > -3,
      isReady: isReady,
    );
  }

  /// Prochaine manœuvre ; elle le reste jusqu'à ce qu'on en soit sorti.
  DriveTurn? _nextTurn(double? along) => along == null
      ? null
      : _trip?.turns.where((turn) => turn.end + 12 > along).firstOrNull;

  /// Flèche à peindre sur la chaussée ; null de trop loin.
  static SceneTurn? _arrow(DriveTurn turn, double along, RoutePath path) {
    final opacity = turn.arrowAt(along);
    if (opacity == 0) return null;
    final (:from, :to, start: _) = turn.stageAt(along);
    return SceneTurn(
      from: from,
      to: math.min(to, path.length),
      opacity: opacity,
    );
  }

  /// Distance à laquelle s'arrêtent les immeubles sur un appareil à l'aise.
  static const fullReach = 620.0;

  static const _exploringSun = SunPosition(42, 218);

  /// Couleurs de l'heure qu'il est.
  ScenePalette get sunPalette => ScenePalette.forSun(_sun.elevation);

  /// Ce qu'il faut dessiner maintenant. [reach] : distance à laquelle
  /// s'arrêtent les immeubles en conduite ; [isExploring] : la carte n'a pas à
  /// montrer l'heure qu'il est.
  SceneFrame frameFor({
    required double reach,
    String? fontFamily,
    ScenePalette? palette,
    bool isExploring = false,
    List<SceneStem> stems = const [],
    List<Rect> obstacles = const [],
  }) {
    final along = _isDriving ? _motion.along : null;
    final turn = _nextTurn(along);
    final trip = _trip;
    return SceneFrame(
      camera: _camera,
      palette: palette ?? sunPalette,
      // Couleurs imposées : la lumière va avec.
      sun: !isExploring || _sun.elevation > 14 ? _sun : _exploringSun,
      tiles: [
        for (final MapEntry(key: tile, value: at) in _appearedAt.entries)
          (tile: tile, appearedAt: at),
      ],
      seconds: _seconds,
      // La ville sort du sol à mesure que la caméra s'incline.
      rise: smoothStep(3, 30, _camera.pitch),
      // En promenade, la vue porte plus loin ; elle se réduit d'autant sur un
      // appareil qui peine.
      reach: _isFollowing ? reach : math.max(reach, _reach * reach / fullReach),
      clearsView: _isFollowing,
      landmark: _content.landmark,
      visible: visible,
      shown: shown,
      opacity: opacity,
      fontFamily: fontFamily,
      ribbons: _content.ribbons,
      dots: _content.dots,
      beacons: _content.beacons,
      drawn: reduceMotion
          ? 1
          : smoothStep(0, _drawSeconds, _seconds - _drawnAt),
      pulse: reduceMotion || _isDriving
          ? 1
          : 1 -
                smoothStep(
                  _livelySeconds - 1.5,
                  _livelySeconds,
                  _seconds - _livelyFrom,
                ),
      stems: stems,
      obstacles: obstacles,
      route: trip == null
          ? null
          : SceneRoute(
              path: trip.path,
              from: along ?? 0,
              flow: _flow,
              reveal: _revealed(trip, along ?? 0),
              turn: turn == null ? null : _arrow(turn, along!, trip.path),
            ),
      car: _isDriving
          ? SceneCar(
              x: _motion.x,
              y: _motion.y,
              bearing: _motion.bearing,
              isBraking: _motion.isBraking,
              blinker: turn == null || reduceMotion
                  ? Blinker.none
                  : turn.blinkerAt(along!),
            )
          : null,
    );
  }

  /// Le tracé se déroule depuis la voiture, d'abord ce qui se voit.
  double _revealed(DriveTrip trip, double along) {
    if (_reveal >= 1) return 1;
    final t = 1 - math.pow(1 - _reveal, 3).toDouble();
    final visible = _isDriving
        ? math.min(trip.path.length - along, 1400.0)
        : trip.path.length;
    return (along + visible * t) / trip.path.length;
  }

  @override
  void dispose() {
    cancelLanding();
    _store
      ..removeListener(_onTiles)
      ..dispose();
    _cover.dispose();
    super.dispose();
  }
}
