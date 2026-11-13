// Stockage local des lieux enregistrés : Domicile, Travail, favoris et
// destinations récentes.
//
// Ces adresses disent où l'utilisateur vit et travaille. Les coordonnées
// restent sur l'appareil : ce module n'envoie rien, nulle part — ni au
// backend ParkRadar, ni à un service tiers, ni dans un journal.

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/saved_place.dart';

/// Stockage des lieux enregistrés (Domicile, Travail, favoris, récents).
/// Toute implémentation garde ces lieux sur l'appareil.
abstract interface class SavedPlacesStore {
  /// Relit les lieux enregistrés. Ne lève jamais d'exception : une donnée
  /// absente, illisible ou corrompue donne [SavedPlaces.empty].
  Future<SavedPlaces> load();

  /// Remplace les lieux enregistrés par [places].
  Future<void> save(SavedPlaces places);
}

/// Mémorise les lieux dans les préférences locales de l'installation, en
/// JSON sous une clé versionnée. Rien ne quitte l'appareil.
class SharedPreferencesSavedPlacesStore implements SavedPlacesStore {
  static const _key = 'saved_places_v1';

  @override
  Future<SavedPlaces> load() async {
    final SharedPreferences preferences;
    try {
      preferences = await SharedPreferences.getInstance();
    } catch (_) {
      // Stockage indisponible : l'accueil reste utilisable, sans raccourcis.
      return SavedPlaces.empty;
    }
    try {
      // `getString` lève si la clé contient autre chose qu'une chaîne.
      final raw = preferences.getString(_key);
      if (raw == null) return SavedPlaces.empty;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const FormatException('Lieux enregistrés illisibles');
      }
      return SavedPlaces.fromJson(decoded);
    } catch (_) {
      await _discard(preferences);
      return SavedPlaces.empty;
    }
  }

  /// Lève [StateError] si l'écriture locale échoue, comme
  /// `ParkingSessionStore.save` : l'appelant décide quoi dire à l'écran.
  @override
  Future<void> save(SavedPlaces places) async {
    final preferences = await SharedPreferences.getInstance();
    // Plus rien à retenir : on ne laisse pas de coquille vide derrière soi.
    final saved = places.isEmpty
        ? await preferences.remove(_key)
        : await preferences.setString(_key, jsonEncode(places.toJson()));
    if (!saved) throw StateError('Échec de la sauvegarde locale');
  }

  Future<void> _discard(SharedPreferences preferences) async {
    try {
      await preferences.remove(_key);
    } catch (_) {
      // La donnée corrompue sera écrasée à la prochaine sauvegarde.
    }
  }
}

/// Stockage en mémoire, pour les tests et l'injection : rien n'est écrit sur
/// l'appareil et tout disparaît avec l'instance.
class InMemorySavedPlacesStore implements SavedPlacesStore {
  InMemorySavedPlacesStore([SavedPlaces initial = SavedPlaces.empty])
    : _places = initial;

  SavedPlaces _places;
  int _saveCount = 0;

  /// Dernière valeur sauvegardée (ou la valeur initiale).
  SavedPlaces get places => _places;

  /// Nombre d'appels à [save], pour vérifier qu'un geste a bien été retenu.
  int get saveCount => _saveCount;

  @override
  Future<SavedPlaces> load() async => _places;

  @override
  Future<void> save(SavedPlaces places) async {
    _places = places;
    _saveCount++;
  }
}
