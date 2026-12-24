import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:latlong2/latlong.dart';
import 'package:web/web.dart' as web;

import 'compass.dart';

Compass createCompass() => const BrowserCompass();

/// Boussole prêtée par le navigateur : Safari donne le cap, Chrome les angles
/// du téléphone.
class BrowserCompass implements Compass {
  const BrowserCompass();

  /// Le second ne vient que sur Android ; le premier y tourne sans connaître le
  /// nord.
  static const _events = ['deviceorientation', 'deviceorientationabsolute'];

  @override
  bool get needsTap => true;

  @override
  Stream<double> headings({LatLng? around}) {
    late final StreamController<double> headings;
    late final JSFunction listener;
    listener = ((web.DeviceOrientationEvent event) {
      final heading = _headingOf(event);
      if (heading != null && !headings.isClosed) headings.add(heading);
    }).toJS;
    headings = StreamController(
      onListen: () async {
        if (!await _isAllowed() || !headings.hasListener) return;
        for (final event in _events) {
          web.window.addEventListener(event, listener);
        }
      },
      onCancel: () {
        for (final event in _events) {
          web.window.removeEventListener(event, listener);
        }
      },
    );
    return headings.stream;
  }

  /// Safari demande l'accord, et seulement pendant un appui.
  static Future<bool> _isAllowed() async {
    try {
      final type = globalContext['DeviceOrientationEvent'] as JSObject?;
      if (type == null) return false;
      if (!type.has('requestPermission')) return true;
      final answer = await type
          .callMethod<JSPromise<JSString>>('requestPermission'.toJS)
          .toDart;
      return answer.toDart == 'granted';
    } catch (_) {
      return false;
    }
  }

  static double? _headingOf(web.DeviceOrientationEvent event) {
    final angles = event as JSObject;
    double? read(String name) {
      final value = angles[name];
      return value.isA<JSNumber>() ? (value as JSNumber).toDartDouble : null;
    }

    if (read('webkitCompassHeading') case final heading?) {
      final error = read('webkitCompassAccuracy') ?? 0;
      return error < 0 ? null : (heading + _screenTurn()) % 360;
    }
    final (alpha, beta, gamma) = (read('alpha'), read('beta'), read('gamma'));
    if (alpha == null || beta == null || gamma == null || !event.absolute) {
      return null;
    }
    return headingOfAngles(alpha, beta, gamma, screenAngle: _screenTurn());
  }

  /// Écran couché : son haut n'est plus celui du téléphone.
  static int _screenTurn() {
    try {
      return web.window.screen.orientation.angle;
    } catch (_) {
      return 0;
    }
  }
}
