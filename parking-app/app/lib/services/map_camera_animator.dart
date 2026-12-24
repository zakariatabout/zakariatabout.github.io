import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Ce que montre une carte.
typedef MapView = ({LatLng center, double zoom});

/// Anime les mouvements de caméra de flutter_map (centre, zoom, rotation)
/// au lieu des sauts secs de `MapController.move`.
///
/// Écrit maison car flutter_map_animations est incompatible avec
/// latlong2 ^0.10. La rotation interpole toujours par le chemin le plus
/// court (l'aiguille ne fait jamais un tour complet pour 10° d'écart).
class MapCameraAnimator {
  MapCameraAnimator({required TickerProvider vsync, required this.controller})
    : _animation = AnimationController(vsync: vsync);

  final MapController controller;
  final AnimationController _animation;

  static const defaultDuration = Duration(milliseconds: 600);

  /// Vrai quand l'utilisateur préfère les animations réduites : les
  /// déplacements redeviennent instantanés.
  bool reduceMotion = false;

  /// Au-delà de ce trajet à l'écran, la carte change de ville : la faire
  /// défiler ne montrerait que des tuiles vides, chargées pour rien.
  static const double _longestTravelPixels = 4000;

  /// Vrai s'il n'y a rien à voir entre deux vues : la carte passe de l'une à
  /// l'autre d'un coup, et le dit par [onHop].
  bool Function(MapView from, MapView to)? isHop;
  VoidCallback? onHop;

  int? _pendingJump;

  /// Arrivée du glissement en cours ; null au repos.
  MapView? _arrival;
  bool _isArrivalRequested = false;

  /// À donner au fond de carte. Pendant un glissement, seules les tuiles de
  /// l'arrivée sont demandées, dès le départ : celles des zooms traversés
  /// seraient annulées aussitôt, et retarderaient les bonnes.
  late final TileUpdateTransformer tileUpdates =
      TileUpdateTransformer.fromHandlers(
        handleData: (event, sink) {
          if (event.wasTriggeredByTap()) return;
          final arrival = _arrival;
          if (arrival == null) {
            sink.add(event);
          } else if (!_isArrivalRequested) {
            _isArrivalRequested = true;
            sink.add(
              event.loadOnly(
                loadCenterOverride: arrival.center,
                loadZoomOverride: arrival.zoom,
              ),
            );
          }
        },
      );

  void animateTo({
    LatLng? center,
    double? zoom,
    double? rotation,
    Duration duration = defaultDuration,
    Curve curve = Curves.easeOutCubic,
  }) {
    final camera = controller.camera;
    final fromCenter = camera.center;
    final fromZoom = camera.zoom;
    final fromRotation = camera.rotation;
    final toCenter = center ?? fromCenter;
    final toZoom = zoom ?? fromZoom;
    final toRotation = rotation ?? fromRotation;

    final travelZoom = math.min(fromZoom, toZoom);
    final travel =
        camera.crs.latLngToOffset(toCenter, travelZoom) -
        camera.crs.latLngToOffset(fromCenter, travelZoom);
    stop();
    final hops =
        isHop?.call(
          (center: fromCenter, zoom: fromZoom),
          (center: toCenter, zoom: toZoom),
        ) ??
        false;
    if (hops) onHop?.call();
    if (reduceMotion ||
        hops ||
        duration == Duration.zero ||
        travel.distance > _longestTravelPixels) {
      _jumpTo(toCenter, toZoom, toRotation);
      return;
    }

    // Chemin de rotation le plus court, normalisé dans [-180, 180].
    var rotationDelta = (toRotation - fromRotation) % 360;
    if (rotationDelta > 180) rotationDelta -= 360;
    if (rotationDelta < -180) rotationDelta += 360;

    _animation.duration = duration;
    _arrival = (center: toCenter, zoom: toZoom);
    _isArrivalRequested = false;
    final tween = CurveTween(curve: curve);

    void tick() {
      final t = tween.transform(_animation.value);
      // Arrivée : le fond de carte complète ce qui manque et fait le ménage.
      if (t == 1) _arrival = null;
      controller.moveAndRotate(
        LatLng(
          fromCenter.latitude + (toCenter.latitude - fromCenter.latitude) * t,
          fromCenter.longitude +
              (toCenter.longitude - fromCenter.longitude) * t,
        ),
        fromZoom + (toZoom - fromZoom) * t,
        fromRotation + rotationDelta * t,
      );
    }

    _animation
      ..removeListener(_lastListener ?? () {})
      ..addListener(_lastListener = tick)
      ..forward(from: 0);
  }

  /// Cadre un ensemble de points avec une transition animée : la cible est
  /// calculée par [CameraFit] puis rejointe en douceur.
  void animateFit(CameraFit fit, {Duration duration = defaultDuration}) {
    // Calculé carte au nord, comme elle sera montrée : cadrer une carte encore
    // orientée selon le cap décalerait tout.
    final target = fit.fit(controller.camera.withRotation(0));
    animateTo(
      center: target.center,
      zoom: target.zoom,
      rotation: 0,
      duration: duration,
    );
  }

  /// Va d'un coup à la cible, au début de l'image suivante. Entre deux images,
  /// flutter_map peut encore faire le ménage d'après l'ancien cadrage : il
  /// jetterait les tuiles du lieu d'arrivée sans jamais les redemander, et la
  /// carte resterait vide (vu dans un onglet ouvert en arrière-plan).
  void _jumpTo(LatLng center, double zoom, double rotation) {
    _pendingJump = SchedulerBinding.instance.scheduleFrameCallback((_) {
      _pendingJump = null;
      controller.moveAndRotate(center, zoom, rotation);
    });
  }

  /// Arrête tout mouvement en cours ou prévu.
  void stop() {
    _animation.stop();
    _arrival = null;
    if (_pendingJump case final jump?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(jump);
      _pendingJump = null;
    }
  }

  VoidCallback? _lastListener;

  void dispose() {
    stop();
    _animation.dispose();
  }
}
