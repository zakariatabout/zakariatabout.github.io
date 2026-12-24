import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

/// La rue en photo : on reconnaît l'entrée d'un parking avant d'y être.
abstract interface class StreetPhotos {
  /// Seul l'iPhone en a, dans Plans.
  factory StreetPhotos.device() =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
      ? const AppleStreetPhotos()
      : const NoStreetPhotos();

  /// Vrai si la rue à [place] a été photographiée.
  Future<bool> sees(LatLng place);

  /// La rue à [place], dans une image de [size] ; `null` là où il n'y a pas de
  /// photo.
  Future<Uint8List?> photoAt(
    LatLng place, {
    required Size size,
    required double pixelRatio,
  });

  /// La montre en plein écran, où l'on regarde autour de soi ; faux si elle n'a
  /// pas pu s'ouvrir.
  Future<bool> lookAround(LatLng place);
}

class NoStreetPhotos implements StreetPhotos {
  const NoStreetPhotos();

  @override
  Future<bool> sees(LatLng place) async => false;

  @override
  Future<Uint8List?> photoAt(
    LatLng place, {
    required Size size,
    required double pixelRatio,
  }) async => null;

  @override
  Future<bool> lookAround(LatLng place) async => false;
}

/// « Explorer » de Plans (`ios/Runner/StreetPhotos.swift`).
class AppleStreetPhotos implements StreetPhotos {
  const AppleStreetPhotos();

  static const _channel = MethodChannel('parkradar/street');

  @override
  Future<bool> sees(LatLng place) async =>
      await _ask<bool>('sees', place) ?? false;

  @override
  Future<Uint8List?> photoAt(
    LatLng place, {
    required Size size,
    required double pixelRatio,
  }) => _ask<Uint8List>('photo', place, {
    'size': [size.width, size.height],
    'scale': pixelRatio,
  });

  @override
  Future<bool> lookAround(LatLng place) async =>
      await _ask<bool>('open', place) ?? false;

  Future<T?> _ask<T>(
    String method,
    LatLng place, [
    Map<String, Object> details = const {},
  ]) async {
    try {
      return await _channel.invokeMethod<T>(method, {
        'at': [place.latitude, place.longitude],
        ...details,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
