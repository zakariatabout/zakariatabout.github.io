import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';
import '../models/city_insights.dart';
import 'parking_eligibility_service.dart';
import 'speech_voice.dart';

/// Type de véhicule choisi par l'utilisateur. Il détermine le tarif affiché
/// et les emplacements jugés compatibles.
enum VehicleProfile {
  car,
  motorbike,
  heavy;

  String get label => switch (this) {
    car => tr('Voiture'),
    motorbike => tr('Deux-roues motorisé'),
    heavy => tr('Véhicule lourd'),
  };

  /// Le même, pour une petite case.
  String get shortLabel => switch (this) {
    motorbike => tr('Moto, scooter'),
    _ => label,
  };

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
    this.voiceId,
    this.voicePace = SpeechPace.normal,
    this.prefersFlatMap = false,
    this.language,
    this.units,
    this.onboardingSeen = false,
  });

  final VehicleProfile vehicle;

  /// Titulaire d'une carte mobilité inclusion « stationnement » : les
  /// emplacements PMR deviennent compatibles.
  final bool hasPmrPermit;
  final bool voiceMuted;

  /// Voix choisie pour le guidage ; `null` : la plus naturelle de l'appareil.
  final String? voiceId;
  final SpeechPace voicePace;

  /// Carte à plat plutôt que ville en relief.
  final bool prefersFlatMap;

  /// Langue et distances choisies ; `null` : celles du téléphone.
  final AppLanguage? language;
  final DistanceUnits? units;

  /// Vrai une fois l'écran de bienvenue lu : il ne s'affiche qu'au premier
  /// lancement (et de nouveau après « Effacer mes données locales »).
  final bool onboardingSeen;

  ParkingUserProfile get parkingProfile => ParkingUserProfile(
    vehicleKind: vehicle.vehicleKind,
    hasPmrPermit: hasPmrPermit,
  );

  /// La voix, la langue et les distances se donnent par une fonction : `null`
  /// y est un choix, « automatique ».
  AppSettings copyWith({
    VehicleProfile? vehicle,
    bool? hasPmrPermit,
    bool? voiceMuted,
    ValueGetter<String?>? voiceId,
    SpeechPace? voicePace,
    bool? prefersFlatMap,
    ValueGetter<AppLanguage?>? language,
    ValueGetter<DistanceUnits?>? units,
    bool? onboardingSeen,
  }) => AppSettings(
    vehicle: vehicle ?? this.vehicle,
    hasPmrPermit: hasPmrPermit ?? this.hasPmrPermit,
    voiceMuted: voiceMuted ?? this.voiceMuted,
    voiceId: voiceId == null ? this.voiceId : voiceId(),
    voicePace: voicePace ?? this.voicePace,
    prefersFlatMap: prefersFlatMap ?? this.prefersFlatMap,
    language: language == null ? this.language : language(),
    units: units == null ? this.units : units(),
    onboardingSeen: onboardingSeen ?? this.onboardingSeen,
  );

  Map<String, dynamic> toJson() => {
    'vehicle': vehicle.name,
    'hasPmrPermit': hasPmrPermit,
    'voiceMuted': voiceMuted,
    'voiceId': ?voiceId,
    'voicePace': voicePace.name,
    'prefersFlatMap': prefersFlatMap,
    'language': ?language?.code,
    'units': ?units?.name,
    'onboardingSeen': onboardingSeen,
  };

  /// Jamais d'exception : toute valeur inconnue reprend le défaut.
  static AppSettings fromJson(Object? raw) {
    if (raw is! Map) return const AppSettings();
    final vehicleName = raw['vehicle'];
    final voiceId = raw['voiceId'];
    final language = raw['language'];
    return AppSettings(
      vehicle: VehicleProfile.values.firstWhere(
        (value) => value.name == vehicleName,
        orElse: () => VehicleProfile.car,
      ),
      hasPmrPermit: raw['hasPmrPermit'] == true,
      voiceMuted: raw['voiceMuted'] == true,
      voiceId: voiceId is String ? voiceId : null,
      voicePace: SpeechPace.values.firstWhere(
        (value) => value.name == raw['voicePace'],
        orElse: () => SpeechPace.normal,
      ),
      prefersFlatMap: raw['prefersFlatMap'] == true,
      language: language is String ? AppLanguage.withCode(language) : null,
      units: DistanceUnits.values
          .where((value) => value.name == raw['units'])
          .firstOrNull,
      onboardingSeen: raw['onboardingSeen'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.vehicle == vehicle &&
      other.hasPmrPermit == hasPmrPermit &&
      other.voiceMuted == voiceMuted &&
      other.voiceId == voiceId &&
      other.voicePace == voicePace &&
      other.prefersFlatMap == prefersFlatMap &&
      other.language == language &&
      other.units == units &&
      other.onboardingSeen == onboardingSeen;

  @override
  int get hashCode => Object.hash(
    vehicle,
    hasPmrPermit,
    voiceMuted,
    voiceId,
    voicePace,
    prefersFlatMap,
    language,
    units,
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
