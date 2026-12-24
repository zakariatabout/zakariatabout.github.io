import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/location_service.dart';

void main() {
  final now = DateTime.utc(2026, 7, 15, 12);

  LocationSample sample({double accuracy = 5, Duration age = Duration.zero}) =>
      LocationSample(
        position: const LatLng(48.8566, 2.3522),
        timestamp: now.subtract(age),
        accuracyMeters: accuracy,
      );

  test('au volant, une mesure par seconde, même à l’arrêt', () {
    final android = drivingLocationSettings(TargetPlatform.android);
    expect(
      android,
      isA<AndroidSettings>().having(
        (settings) => settings.intervalDuration,
        'intervalle',
        const Duration(seconds: 1),
      ),
    );
    final iphone = drivingLocationSettings(TargetPlatform.iOS);
    expect(
      iphone,
      isA<AppleSettings>()
          .having(
            (settings) => settings.activityType,
            'activité',
            ActivityType.automotiveNavigation,
          )
          .having(
            (settings) => settings.allowBackgroundLocationUpdates,
            'écran verrouillé',
            isTrue,
          )
          .having(
            (settings) => settings.showBackgroundLocationIndicator,
            'pastille bleue',
            isTrue,
          ),
    );
    expect(
      (android as AndroidSettings).foregroundNotificationConfig,
      isNotNull,
      reason: 'Android coupe le GPS d’une app qu’on ne voit plus',
    );
    // Hors trajet, rien n'est lu quand l'app n'est pas à l'écran.
    expect(
      strollingLocationSettings(TargetPlatform.iOS),
      isA<AppleSettings>().having(
        (settings) => settings.allowBackgroundLocationUpdates,
        'écran verrouillé',
        isFalse,
      ),
    );
    expect(
      strollingLocationSettings(TargetPlatform.android),
      isA<AndroidSettings>().having(
        (settings) => settings.foregroundNotificationConfig,
        'notification',
        isNull,
      ),
    );
    expect(iphone.accuracy, LocationAccuracy.bestForNavigation);
    expect(android.distanceFilter, 0);
    expect(iphone.distanceFilter, 0);
  });

  test('accepte seulement une mesure GPS fraîche et précise', () {
    expect(sample().isUsable(now), isTrue);
    expect(sample(accuracy: 80).isUsable(now), isFalse);
    expect(sample(age: const Duration(seconds: 30)).isUsable(now), isFalse);
  });

  group('chemin fait depuis la mesure', () {
    double after(Duration delay, {double speed = 14}) => LocationSample(
      position: const LatLng(48.8566, 2.3522),
      timestamp: now,
      accuracyMeters: 5,
      speedMetersPerSecond: speed,
    ).metersSince(now.add(delay));

    test('le retard du GPS se rattrape', () {
      expect(after(const Duration(milliseconds: 500)), 7);
      expect(after(Duration.zero), 0);
    });

    test('deux horloges en désaccord ne font pas bondir la voiture', () {
      expect(after(const Duration(seconds: 3)), 0);
      expect(after(const Duration(milliseconds: -400)), 0);
    });

    test('une vitesse inconnue ne fait rien avancer', () {
      const delay = Duration(milliseconds: 500);
      expect(after(delay, speed: -1), 0);
      expect(after(delay, speed: double.nan), 0);
    });
  });

  group('locatePrecisely', () {
    LocationResult within(double meters) => LocationResult.success(
      LocationSample(
        position: const LatLng(48.8566, 2.3522),
        timestamp: DateTime.now(),
        accuracyMeters: meters,
      ),
    );
    Future<(double?, int)> ask(List<LocationResult> answers) async {
      final phone = _Phone(answers);
      final result = await locatePrecisely(phone, pause: Duration.zero);
      return (result.sample?.accuracyMeters, phone.asked);
    }

    test('une mesure précise suffit', () async {
      expect(await ask([within(12)]), (12, 1));
    });

    test('la borne Wi-Fi d’abord, le GPS ensuite', () async {
      expect(await ask([within(1400), within(65), within(9)]), (9, 3));
    });

    test('faute de mieux, la meilleure des mesures', () async {
      expect(await ask([within(900), within(65), within(120)]), (65, 5));
    });

    test('un refus ne se redemande pas', () async {
      const refused = LocationResult.failure(LocationFailure.permissionDenied);
      expect(await ask([refused, within(9)]), (null, 1));
    });

    test('une panne passagère se redemande', () async {
      const down = LocationResult.failure(LocationFailure.unavailable);
      expect(await ask([down, within(65), within(9)]), (9, 3));
      expect(await ask([down, within(400), down]), (400, 5));
      expect(await ask([down]), (null, 5));
    });

    test('un téléphone qui ne répond plus ne retient pas la réponse', () {
      fakeAsync((time) {
        double? found;
        final phone = _Phone([within(65)], goesSilent: true);
        unawaited(
          locatePrecisely(
            phone,
          ).then((result) => found = result.sample?.accuracyMeters),
        );
        time.elapse(const Duration(seconds: 4));
        expect(found, isNull);
        time.elapse(const Duration(seconds: 1));
        expect(found, 65);
      });
    });

    test('lire la demande d’autorisation n’use pas la patience', () {
      fakeAsync((time) {
        double? found;
        final phone = _Phone([
          within(1400),
          within(65),
          within(9),
        ], consent: const Duration(seconds: 40));
        unawaited(
          locatePrecisely(
            phone,
          ).then((result) => found = result.sample?.accuracyMeters),
        );
        time.elapse(const Duration(seconds: 50));
        expect(found, 9);
      });
    });

    test('un échec en route ne perd pas ce qu’on savait', () async {
      const late = LocationResult.failure(LocationFailure.timeout);
      expect(await ask([within(65), late]), (65, 5));
    });
  });

  test('rejette une précision absente ou non finie', () {
    expect(sample(accuracy: 0).isUsable(now), isFalse);
    expect(sample(accuracy: double.nan).isUsable(now), isFalse);
  });

  test('rejette les coordonnées hors limites et une mesure trop future', () {
    expect(
      LocationSample(
        position: const LatLng(91, 2.3522),
        timestamp: now,
        accuracyMeters: 5,
      ).isUsable(now),
      isFalse,
    );
    expect(
      LocationSample(
        position: const LatLng(48.8566, -181),
        timestamp: now,
        accuracyMeters: 5,
      ).isUsable(now),
      isFalse,
    );
    expect(sample(age: const Duration(seconds: -6)).isUsable(now), isFalse);
  });

  test('accepte exactement les seuils de fraîcheur et de précision', () {
    expect(
      sample(accuracy: 45, age: const Duration(seconds: 20)).isUsable(now),
      isTrue,
    );
  });
}

class _Phone implements LocationService {
  _Phone(this.answers, {this.goesSilent = false, this.consent = Duration.zero});

  final List<LocationResult> answers;
  final bool goesSilent;

  /// Temps mis à lire et accepter la demande d'autorisation.
  final Duration consent;
  int asked = 0;

  @override
  Future<LocationResult> current() async {
    final call = asked++;
    if (call == 0 && consent > Duration.zero) {
      await Future<void>.delayed(consent);
    }
    if (call < answers.length) return answers[call];
    return goesSilent ? Completer<Never>().future : answers.last;
  }

  @override
  Future<bool> openSettings() async => true;
  @override
  Stream<LocationSample> watch() => const Stream.empty();
}
