import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/city_insights.dart';
import 'parking_eligibility_service.dart';

/// Type de véhicule choisi par l'utilisateur. Il détermine le tarif affiché
/// et les emplacements jugés compatibles.
enum VehicleProfile {
  car('Voiture'),
  motorbike('Deux-roues motorisé'),
  heavy('Véhicule lourd');

  const VehicleProfile(this.label);

  final String label;

  /// Grille tarifaire correspondante dans le jeu « zones tarifaires ».
  TariffVehicle get tariffVehicle => switch (this) {
    VehicleProfile.car => TariffVehicle.car,
    VehicleProfile.motorbike => TariffVehicle.motorbike,
    VehicleProfile.heavy => TariffVehicle.heavy,
  };

  /// Catégorie utilisée par le garde-fou réglementaire : un véhicule lourd
  /// se gare sur les mêmes emplacements qu'une voiture, à un autre tarif.
  VehicleKind get vehicleKind => switch (this) {
    VehicleProfile.car || VehicleProfile.heavy => VehicleKind.car,
    VehicleProfile.motorbike => VehicleKind.motorcycle,
  };
}

/// Réglages de l'app, conservés uniquement sur l'appareil.
@immutable
class AppSettings {
  const AppSettings({
    this.vehicle = VehicleProfile.car,
    this.hasPmrPermit = false,
    this.voiceMuted = false,
    this.prefersFlatMap = false,
    this.onboardingSeen = false,
  });

  final VehicleProfile vehicle;

  /// Titulaire d'une carte mobilité inclusion « stationnement » : les
  /// emplacements PMR deviennent compatibles.
  final bool hasPmrPermit;
  final bool voiceMuted;

  /// Carte à plat plutôt que ville en relief.
  final bool prefersFlatMap;

  /// Vrai une fois l'écran de bienvenue lu : il ne s'affiche qu'au premier
  /// lancement (et de nouveau après « Effacer mes données locales »).
  final bool onboardingSeen;

  ParkingUserProfile get parkingProfile => ParkingUserProfile(
    vehicleKind: vehicle.vehicleKind,
    hasPmrPermit: hasPmrPermit,
  );

  AppSettings copyWith({
    VehicleProfile? vehicle,
    bool? hasPmrPermit,
    bool? voiceMuted,
    bool? prefersFlatMap,
    bool? onboardingSeen,
  }) => AppSettings(
    vehicle: vehicle ?? this.vehicle,
    hasPmrPermit: hasPmrPermit ?? this.hasPmrPermit,
    voiceMuted: voiceMuted ?? this.voiceMuted,
    prefersFlatMap: prefersFlatMap ?? this.prefersFlatMap,
    onboardingSeen: onboardingSeen ?? this.onboardingSeen,
  );

  Map<String, dynamic> toJson() => {
    'vehicle': vehicle.name,
    'hasPmrPermit': hasPmrPermit,
    'voiceMuted': voiceMuted,
    'prefersFlatMap': prefersFlatMap,
    'onboardingSeen': onboardingSeen,
  };

  /// Jamais d'exception : toute valeur inconnue reprend le défaut.
  static AppSettings fromJson(Object? raw) {
    if (raw is! Map) return const AppSettings();
    final vehicleName = raw['vehicle'];
    return AppSettings(
      vehicle: VehicleProfile.values.firstWhere(
        (value) => value.name == vehicleName,
        orElse: () => VehicleProfile.car,
      ),
      hasPmrPermit: raw['hasPmrPermit'] == true,
      voiceMuted: raw['voiceMuted'] == true,
      prefersFlatMap: raw['prefersFlatMap'] == true,
      onboardingSeen: raw['onboardingSeen'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.vehicle == vehicle &&
      other.hasPmrPermit == hasPmrPermit &&
      other.voiceMuted == voiceMuted &&
      other.prefersFlatMap == prefersFlatMap &&
      other.onboardingSeen == onboardingSeen;

  @override
  int get hashCode => Object.hash(
    vehicle,
    hasPmrPermit,
    voiceMuted,
    prefersFlatMap,
    onboardingSeen,
  );
}

abstract interface class AppSettingsStore {
  Future<AppSettings> load();
  Future<void> save(AppSettings settings);
}

class SharedPreferencesAppSettingsStore implements AppSettingsStore {
  static const _key = 'app_settings_v1';

  @override
  Future<AppSettings> load() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_key);
    if (raw == null) return const AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(raw));
    } catch (_) {
      await preferences.remove(_key);
      return const AppSettings();
    }
  }

  @override
  Future<void> save(AppSettings settings) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_key, jsonEncode(settings.toJson()));
  }
}

/// Réglages en mémoire, pour les tests et l'injection.
class InMemoryAppSettingsStore implements AppSettingsStore {
  InMemoryAppSettingsStore([this.settings = const AppSettings()]);

  AppSettings settings;

  @override
  Future<AppSettings> load() async => settings;

  @override
  Future<void> save(AppSettings settings) async => this.settings = settings;
}
