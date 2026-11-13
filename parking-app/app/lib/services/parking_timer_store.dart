import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/city_insights.dart';

/// Minuteur de stationnement : heure de fin du ticket choisie par
/// l'utilisateur et repère libre (« 2e sous-sol, place 214 »).
///
/// Tout reste sur l'appareil. L'heure de fin est celle que la personne
/// déclare : ParkRadar ne sait pas ce qui a réellement été payé.
@immutable
class ParkingTimer {
  const ParkingTimer({this.endsAt, this.note, this.tariff});

  static const empty = ParkingTimer();

  /// Fin du ticket (instant absolu), ou null si aucun rappel n'est réglé.
  final DateTime? endsAt;

  /// Repère saisi par l'utilisateur, ou null.
  final String? note;

  /// Grille tarifaire de la zone, relevée au moment de se garer. La garder
  /// ici évite de renvoyer la position de la voiture à un service pour la
  /// retrouver à chaque réouverture de l'app.
  final StreetParkingTariff? tariff;

  bool get isEmpty =>
      endsAt == null && (note == null || note!.isEmpty) && tariff == null;

  /// Temps restant avant la fin du ticket ; négatif une fois dépassé.
  Duration? remainingAt(DateTime now) => endsAt?.difference(now);

  ParkingTimer withEnd(DateTime? endsAt) =>
      ParkingTimer(endsAt: endsAt, note: note, tariff: tariff);

  ParkingTimer withNote(String? note) {
    final cleaned = note?.trim();
    return ParkingTimer(
      endsAt: endsAt,
      note: cleaned == null || cleaned.isEmpty ? null : cleaned,
      tariff: tariff,
    );
  }

  ParkingTimer withTariff(StreetParkingTariff? tariff) =>
      ParkingTimer(endsAt: endsAt, note: note, tariff: tariff);

  Map<String, dynamic> toJson() => {
    if (endsAt != null) 'endsAt': endsAt!.toUtc().toIso8601String(),
    if (note != null) 'note': note,
    if (tariff case final tariff?)
      'tariff': {
        'zone': tariff.zone,
        'car': tariff.hourlyCarWeekday,
        'carSaturday': tariff.hourlyCarSaturday,
        'motorbike': tariff.hourlyMotorbikeWeekday,
        'motorbikeSaturday': tariff.hourlyMotorbikeSaturday,
        'heavy': tariff.hourlyHeavyVehicle,
      },
  };

  static StreetParkingTariff? _tariffFromJson(Object? raw) {
    if (raw is! Map) return null;
    final zone = raw['zone'];
    if (zone is! String || zone.isEmpty) return null;
    List<double> rates(Object? value) => value is List
        ? [
            for (final item in value)
              if (item is num && item.isFinite && item >= 0) item.toDouble(),
          ]
        : const [];
    return StreetParkingTariff(
      zone: zone,
      hourlyCarWeekday: rates(raw['car']),
      hourlyCarSaturday: rates(raw['carSaturday']),
      hourlyMotorbikeWeekday: rates(raw['motorbike']),
      hourlyMotorbikeSaturday: rates(raw['motorbikeSaturday']),
      hourlyHeavyVehicle: rates(raw['heavy']),
    );
  }

  /// Jamais d'exception : une donnée malformée redonne un minuteur vide.
  static ParkingTimer fromJson(Object? raw) {
    if (raw is! Map) return empty;
    final rawEnd = raw['endsAt'];
    final rawNote = raw['note'];
    final end = rawEnd is String ? DateTime.tryParse(rawEnd) : null;
    final note = rawNote is String ? rawNote.trim() : null;
    return ParkingTimer(
      endsAt: end,
      note: note == null || note.isEmpty
          ? null
          : (note.length > maxNoteLength
                ? note.substring(0, maxNoteLength)
                : note),
      tariff: _tariffFromJson(raw['tariff']),
    );
  }

  static const int maxNoteLength = 120;
}

abstract interface class ParkingTimerStore {
  Future<ParkingTimer> load();
  Future<void> save(ParkingTimer timer);
  Future<void> clear();
}

/// Stockage local du minuteur (SharedPreferences). Rien n'est transmis.
class SharedPreferencesParkingTimerStore implements ParkingTimerStore {
  static const _key = 'parking_timer_v1';

  @override
  Future<ParkingTimer> load() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_key);
    if (raw == null) return ParkingTimer.empty;
    try {
      return ParkingTimer.fromJson(jsonDecode(raw));
    } catch (_) {
      await preferences.remove(_key);
      return ParkingTimer.empty;
    }
  }

  @override
  Future<void> save(ParkingTimer timer) async {
    final preferences = await SharedPreferences.getInstance();
    if (timer.isEmpty) {
      await preferences.remove(_key);
      return;
    }
    await preferences.setString(_key, jsonEncode(timer.toJson()));
  }

  @override
  Future<void> clear() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_key);
  }
}

/// Stockage en mémoire, pour les tests et l'injection.
class InMemoryParkingTimerStore implements ParkingTimerStore {
  InMemoryParkingTimerStore([this.timer = ParkingTimer.empty]);

  ParkingTimer timer;

  @override
  Future<ParkingTimer> load() async => timer;

  @override
  Future<void> save(ParkingTimer timer) async => this.timer = timer;

  @override
  Future<void> clear() async => timer = ParkingTimer.empty;
}
