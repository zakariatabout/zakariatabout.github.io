import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'parking_timer_store.dart';

/// Trajet qu'on suit, le temps de le suivre.
@immutable
class OngoingTrip {
  const OngoingTrip({
    required this.target,
    required this.name,
    required this.isTour,
    required this.startedAt,
    this.garage,
  });

  final LatLng target;

  /// Adresse complète, ou nom du parking.
  final String name;

  /// Vrai pour un tour des rues autour de [target].
  final bool isTour;
  final DateTime startedAt;

  /// Parking où il mène, avec son prix ; null s'il mène ailleurs.
  final ParkedGarage? garage;

  Map<String, dynamic> toJson() => {
    'latitude': target.latitude,
    'longitude': target.longitude,
    'name': name,
    'isTour': isTour,
    'startedAt': startedAt.toIso8601String(),
    'garage': ?garage?.toJson(),
  };

  /// `null` si la donnée est malformée.
  static OngoingTrip? fromJson(Object? raw) {
    if (raw case {
      'latitude': final num latitude,
      'longitude': final num longitude,
      'name': final String name,
      'isTour': final bool isTour,
      'startedAt': final String startedAt,
    } when latitude.abs() <= 90 && longitude.abs() <= 180) {
      final date = DateTime.tryParse(startedAt);
      if (date == null || name.isEmpty) return null;
      return OngoingTrip(
        target: LatLng(latitude.toDouble(), longitude.toDouble()),
        name: name,
        isTour: isTour,
        startedAt: date,
        garage: ParkedGarage.fromJson(raw['garage']),
      );
    }
    return null;
  }
}

/// Retient le trajet en cours, pour le reprendre si le téléphone ferme l'app.
abstract interface class TripStore {
  /// Le trajet interrompu ; `null` s'il n'y en a pas, ou plus.
  Future<OngoingTrip?> load();
  Future<void> save(OngoingTrip trip);
  Future<void> clear();
}

/// Rien ne quitte l'appareil, et la fin du trajet efface tout.
class SharedPreferencesTripStore implements TripStore {
  SharedPreferencesTripStore({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const _key = 'ongoing_trip_v1';

  /// Au-delà, on est arrivé, ou l'on a changé d'avis.
  static const maximumAge = Duration(hours: 2);
  final DateTime Function() _clock;

  @override
  Future<OngoingTrip?> load() async {
    final preferences = await SharedPreferences.getInstance();
    OngoingTrip? trip;
    try {
      final raw = preferences.getString(_key);
      if (raw == null) return null;
      trip = OngoingTrip.fromJson(jsonDecode(raw));
    } catch (_) {
      // Illisible : effacé ci-dessous.
    }
    final age = trip == null ? null : _clock().difference(trip.startedAt);
    if (age == null || age.isNegative || age > maximumAge) {
      await preferences.remove(_key);
      return null;
    }
    return trip;
  }

  @override
  Future<void> save(OngoingTrip trip) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_key, jsonEncode(trip.toJson()));
  }

  @override
  Future<void> clear() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_key);
  }
}
