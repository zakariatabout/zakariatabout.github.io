import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import 'compass.dart';

Compass createCompass() => const NativeCompass();

/// Boussole lue par iOS (`ios/Runner/AppDelegate.swift`) ou par Android
/// (`MainActivity.kt`).
class NativeCompass implements Compass {
  const NativeCompass();

  static const _channel = EventChannel('parkradar/compass');

  @override
  bool get needsTap => false;

  @override
  Stream<double> headings({LatLng? around}) => _channel
      .receiveBroadcastStream(
        around == null ? null : [around.latitude, around.longitude],
      )
      .handleError((Object _) {})
      .where((heading) => heading is double && heading.isFinite)
      .map((heading) => (heading as double) % 360);
}
