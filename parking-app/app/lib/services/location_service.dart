import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../l10n/l10n.dart';
import '../models/course.dart';

enum LocationFailure {
  servicesDisabled,
  permissionDenied,
  permissionDeniedForever,
  timeout,
  unavailable,
}

class LocationResult {
  const LocationResult.success(this.sample) : failure = null;
  const LocationResult.failure(this.failure) : sample = null;

  final LocationSample? sample;
  final LocationFailure? failure;

  LatLng? get position => sample?.position;
  bool get isSuccess => sample != null;

  String get userMessage => switch (failure) {
    LocationFailure.servicesDisabled => tr(
      'Activez la localisation du téléphone\u00A0: elle vous situe et vous guide.',
    ),
    LocationFailure.permissionDenied => tr(
      'Sans votre position, ParkRadar ne peut ni vous situer ni vous guider.',
    ),
    LocationFailure.permissionDeniedForever =>
      kIsWeb
          ? tr(
              'Autorisez la localisation de ce site dans les réglages du '
              'navigateur.',
            )
          : tr('Autorisez la localisation de ParkRadar dans les réglages.'),
    LocationFailure.timeout => tr(
      'La position GPS tarde à arriver. Réessayez à ciel ouvert.',
    ),
    LocationFailure.unavailable => tr('Position indisponible pour le moment.'),
    null => '',
  };
}

/// Mesure GPS conservant les métadonnées indispensables pour distinguer une
/// vraie position de guidage d'un point ancien ou trop imprécis.
class LocationSample {
  const LocationSample({
    required this.position,
    required this.timestamp,
    required this.accuracyMeters,
    this.speedMetersPerSecond = 0,
    this.headingDegrees = 0,
  });

  final LatLng position;
  final DateTime timestamp;
  final double accuracyMeters;
  final double speedMetersPerSecond;
  final double headingDegrees;

  /// Cap et allure de la voiture ; `null` à l'arrêt ou au pas, où le cap d'un
  /// GPS ne veut rien dire, et quand le téléphone ne le donne pas (zéro).
  Course? get course =>
      speedMetersPerSecond > 3 && headingDegrees > 0 && headingDegrees <= 360
      ? Course(
          headingDegrees: headingDegrees,
          speedMetersPerSecond: speedMetersPerSecond,
        )
      : null;

  /// Au-delà, ce n'est plus un retard : l'horloge du téléphone et celle du GPS
  /// ne s'accordent pas.
  static const _longestDelay = Duration(seconds: 2);

  /// Chemin fait à [now] depuis la mesure, qui arrive toujours en retard.
  double metersSince(DateTime now) {
    final delay = now.toUtc().difference(timestamp.toUtc());
    if (delay.isNegative || delay > _longestDelay) return 0;
    if (!speedMetersPerSecond.isFinite || speedMetersPerSecond < 0) return 0;
    return speedMetersPerSecond * delay.inMicroseconds / 1e6;
  }

  bool isUsable(
    DateTime now, {
    Duration maxAge = const Duration(seconds: 20),
    double maxAccuracyMeters = 45,
  }) {
    final age = now.toUtc().difference(timestamp.toUtc());
    return position.latitude.isFinite &&
        position.longitude.isFinite &&
        position.latitude >= -90 &&
        position.latitude <= 90 &&
        position.longitude >= -180 &&
        position.longitude <= 180 &&
        accuracyMeters.isFinite &&
        accuracyMeters > 0 &&
        accuracyMeters <= maxAccuracyMeters &&
        age >= const Duration(seconds: -5) &&
        age <= maxAge;
  }
}

abstract interface class LocationService {
  /// Première mesure que rend le téléphone, bonne ou mauvaise.
  Future<LocationResult> current();
  Stream<LocationSample> watch();
  Future<bool> openSettings();
}

/// La première mesure précise ; à défaut, la meilleure de quelques-unes.
///
/// Un téléphone qui se réveille rend d'abord ce qu'il sait : la borne Wi-Fi, à
/// 65 m près, ou l'antenne, à un kilomètre. Le GPS suit en quelques secondes.
/// Un navigateur, lui, répond parfois « indisponible » avant de trouver : cela
/// passe, contrairement à un refus.
///
/// [patience] court à partir de la première réponse : lire et accepter la
/// demande d'autorisation prend le temps qu'il faut.
Future<LocationResult> locatePrecisely(
  LocationService service, {
  int attempts = 5,
  Duration pause = const Duration(milliseconds: 600),
  Duration patience = const Duration(seconds: 5),
}) async {
  var best = await service.current();
  // Sans signal, le téléphone peut mettre longtemps à répondre : ce qu'on sait
  // déjà n'attend pas.
  final tooLate = Completer<LocationResult?>();
  final limit = Timer(patience, () => tooLate.complete(null));
  for (var attempt = 1; attempt < attempts; attempt++) {
    final sample = best.sample;
    final isDone = sample == null
        ? best.failure != LocationFailure.unavailable
        : sample.isUsable(DateTime.now());
    if (isDone) break;
    await Future<void>.delayed(pause);
    if (tooLate.isCompleted) break;
    final next = await Future.any([tooLate.future, service.current()]);
    if (next == null) break;
    if (next.sample case final other?
        when sample == null ||
            other.isUsable(DateTime.now()) ||
            other.accuracyMeters < sample.accuracyMeters) {
      best = next;
    }
  }
  limit.cancel();
  return best;
}

/// Position lisible sans rien demander à l'utilisateur.
abstract interface class QuietLocation {
  /// Dernière mesure que garde le téléphone, parfois ancienne, si l'app est
  /// déjà autorisée à la lire ; sinon null.
  Future<LocationSample?> lastKnown();

  /// Suit le téléphone pas à pas, hors trajet. Se tait et se termine si l'app
  /// n'y est pas déjà autorisée. [closely] : à chaque pas, le temps d'une
  /// marche guidée.
  Stream<LocationSample> follow({bool closely = false});

  /// Vrai si une mesure peut se demander pendant [follow]. Un navigateur n'y
  /// répond qu'au déplacement suivant : sur un ordinateur posé, jamais.
  bool get measuresWhileFollowing;
}

/// Réglages du GPS pendant le guidage : une mesure par seconde, même à
/// l'arrêt.
///
/// Android n'en livre sinon qu'une toutes les cinq secondes, soit 70 m à
/// 50 km/h : un virage serait annoncé trop tard. Et sans mesure à l'arrêt, le
/// compteur garderait la vitesse d'avant le feu rouge.
///
/// Écran verrouillé ou autre app devant, le trajet continue : l'iPhone le
/// montre par sa pastille bleue, Android par une notification.
@visibleForTesting
LocationSettings drivingLocationSettings(TargetPlatform platform) {
  return switch (platform) {
    TargetPlatform.android => AndroidSettings(
      accuracy: LocationAccuracy.high,
      intervalDuration: const Duration(seconds: 1),
      foregroundNotificationConfig: ForegroundNotificationConfig(
        notificationTitle: tr('Trajet en cours'),
        notificationText: tr('ParkRadar vous guide jusqu’à l’arrivée.'),
        notificationChannelName: tr('Guidage'),
        notificationIcon: const AndroidResource(name: 'ic_guidage'),
        enableWakeLock: true,
        setOngoing: true,
      ),
    ),
    TargetPlatform.iOS || TargetPlatform.macOS => AppleSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      activityType: ActivityType.automotiveNavigation,
      showBackgroundLocationIndicator: true,
    ),
    _ => const LocationSettings(accuracy: LocationAccuracy.high),
  };
}

/// Réglages du GPS hors trajet : une mesure tous les cinq mètres suffit à un
/// piéton, et un téléphone posé ne consomme presque rien.
@visibleForTesting
LocationSettings strollingLocationSettings(
  TargetPlatform platform, {
  bool closely = false,
}) {
  final step = closely ? 1 : 5;
  return switch (platform) {
    TargetPlatform.android => AndroidSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: step,
      intervalDuration: Duration(seconds: closely ? 1 : 2),
    ),
    TargetPlatform.iOS || TargetPlatform.macOS => AppleSettings(
      accuracy: closely ? LocationAccuracy.best : LocationAccuracy.high,
      activityType: closely ? ActivityType.fitness : ActivityType.other,
      distanceFilter: step,
      // Hors trajet, la position n'est lue que l'app à l'écran.
      allowBackgroundLocationUpdates: false,
    ),
    _ => LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: step,
    ),
  };
}

class DeviceLocationService implements LocationService, QuietLocation {
  const DeviceLocationService();

  static const _measureLimit = Duration(seconds: 12);

  /// La demande d'autorisation reste à l'écran tant qu'on n'a pas répondu :
  /// renoncer avant obligerait à tout redemander.
  static const _answerLimit = Duration(minutes: 3);

  @override
  bool get measuresWhileFollowing => !kIsWeb;

  /// Vrai si la position se lit sans rien demander.
  static Future<bool> _isAllowed() async {
    final permission = await Geolocator.checkPermission().timeout(
      const Duration(seconds: 3),
    );
    return permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;
  }

  static LocationSample _sampleOf(Position position) => LocationSample(
    position: LatLng(position.latitude, position.longitude),
    timestamp: position.timestamp,
    accuracyMeters: position.accuracy,
    speedMetersPerSecond: position.speed,
    headingDegrees: position.heading,
  );

  @override
  Future<LocationSample?> lastKnown() async {
    try {
      if (!await _isAllowed()) return null;
      final position = await Geolocator.getLastKnownPosition().timeout(
        const Duration(seconds: 3),
      );
      return position == null ? null : _sampleOf(position);
    } catch (_) {
      // Non disponible (web, simulateur sans position) : la carte s'ouvre
      // ailleurs, sans message.
      return null;
    }
  }

  @override
  Stream<LocationSample> follow({bool closely = false}) async* {
    try {
      if (!await _isAllowed()) return;
    } catch (_) {
      return;
    }
    yield* Geolocator.getPositionStream(
      locationSettings: strollingLocationSettings(
        kIsWeb ? TargetPlatform.fuchsia : defaultTargetPlatform,
        closely: closely,
      ),
    ).map(_sampleOf);
  }

  @override
  Future<LocationResult> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled().timeout(
        const Duration(seconds: 5),
      )) {
        return const LocationResult.failure(LocationFailure.servicesDisabled);
      }

      var permission = await Geolocator.checkPermission().timeout(
        const Duration(seconds: 5),
      );
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission().timeout(_answerLimit);
      }
      if (permission == LocationPermission.deniedForever) {
        return const LocationResult.failure(
          LocationFailure.permissionDeniedForever,
        );
      }
      if (permission == LocationPermission.denied) {
        return const LocationResult.failure(LocationFailure.permissionDenied);
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: _measureLimit,
        ),
        // Le navigateur, lui, reçoit cette limite mille fois trop longue.
      ).timeout(_measureLimit);
      return LocationResult.success(_sampleOf(position));
    } on TimeoutException {
      return const LocationResult.failure(LocationFailure.timeout);
    } catch (_) {
      return const LocationResult.failure(LocationFailure.unavailable);
    }
  }

  @override
  Stream<LocationSample> watch() {
    return Geolocator.getPositionStream(
      // Un navigateur donne déjà ses mesures dès qu'il les a.
      locationSettings: kIsWeb
          ? const LocationSettings(accuracy: LocationAccuracy.high)
          : drivingLocationSettings(defaultTargetPlatform),
    ).map(_sampleOf);
  }

  @override
  Future<bool> openSettings() => Geolocator.openAppSettings();
}
