import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/saved_place.dart';
import 'package:parking_app/services/saved_places_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'saved_places_v1';

SavedPlaces _samplePlaces() {
  final morning = DateTime(2026, 11, 13, 8, 30);
  return SavedPlaces.empty
      .withHome(
        SavedPlace.fromAddress(
          displayName: '12 Rue Oberkampf 75011 Paris',
          position: const LatLng(48.86482, 2.37815),
        ),
      )
      .withWork(
        SavedPlace.fromAddress(
          displayName: '10 rue de Rivoli, 75004 Paris',
          position: const LatLng(48.85550, 2.35720),
        ),
      )
      .addFavorite(
        SavedPlace.fromAddress(
          displayName: 'Tour Eiffel, 75007 Paris',
          position: const LatLng(48.85837, 2.29448),
        ),
      )
      .recordRecent(
        SavedPlace.fromAddress(
          displayName: '3 Place de la Bastille 75004 Paris',
          position: const LatLng(48.85320, 2.36910),
        ),
        at: morning,
      );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('SharedPreferencesSavedPlacesStore', () {
    test('rien d’enregistré : lieux vides', () async {
      final store = SharedPreferencesSavedPlacesStore();

      expect(await store.load(), SavedPlaces.empty);
    });

    test('sauvegarde puis recharge les lieux', () async {
      final places = _samplePlaces();

      await SharedPreferencesSavedPlacesStore().save(places);
      // Une autre instance relit la même donnée : rien n'est gardé en mémoire.
      final restored = await SharedPreferencesSavedPlacesStore().load();

      expect(restored, places);
      expect(restored.home!.label, 'Domicile');
      expect(restored.work!.position, const LatLng(48.85550, 2.35720));
      expect(restored.favorites.single.label, 'Tour Eiffel');
      expect(restored.recents.single.label, '3 Place de la Bastille');
      expect(restored.recents.single.lastUsedAt, DateTime(2026, 11, 13, 8, 30));
    });

    test('écrit du JSON sous la clé versionnée', () async {
      await SharedPreferencesSavedPlacesStore().save(_samplePlaces());

      final preferences = await SharedPreferences.getInstance();
      final decoded = jsonDecode(preferences.getString(_key)!) as Map;
      expect(decoded['home'], containsPair('label', 'Domicile'));
      expect(decoded['favorites'], hasLength(1));
      expect(decoded['recents'], hasLength(1));
    });

    test('une nouvelle sauvegarde remplace la précédente', () async {
      final store = SharedPreferencesSavedPlacesStore();
      final places = _samplePlaces();

      await store.save(places);
      await store.save(places.withHome(null).clearRecents());
      final restored = await store.load();

      expect(restored.home, isNull);
      expect(restored.recents, isEmpty);
      expect(restored.work, places.work);
      expect(restored.favorites, places.favorites);
    });

    test('sauvegarder des lieux vides ne laisse aucune trace', () async {
      final store = SharedPreferencesSavedPlacesStore();
      await store.save(_samplePlaces());

      await store.save(SavedPlaces.empty);

      final preferences = await SharedPreferences.getInstance();
      expect(preferences.containsKey(_key), isFalse);
      expect(await store.load(), SavedPlaces.empty);
    });

    test('JSON corrompu : lieux vides et clé supprimée', () async {
      SharedPreferences.setMockInitialValues({_key: '{json-invalide'});
      final store = SharedPreferencesSavedPlacesStore();

      expect(await store.load(), SavedPlaces.empty);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.containsKey(_key), isFalse);
    });

    test(
      'JSON valide mais d’une autre forme : vide et clé supprimée',
      () async {
        for (final raw in ['[]', '"domicile"', '42', 'null']) {
          SharedPreferences.setMockInitialValues({_key: raw});
          final store = SharedPreferencesSavedPlacesStore();

          expect(await store.load(), SavedPlaces.empty, reason: raw);
          final preferences = await SharedPreferences.getInstance();
          expect(preferences.containsKey(_key), isFalse, reason: raw);
        }
      },
    );

    test('clé occupée par un autre type : vide et clé supprimée', () async {
      SharedPreferences.setMockInitialValues({_key: 42});
      final store = SharedPreferencesSavedPlacesStore();

      expect(await store.load(), SavedPlaces.empty);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.containsKey(_key), isFalse);
    });

    test('une entrée malformée est ignorée, le reste est gardé', () async {
      final json = _samplePlaces().toJson();
      json['favorites'] = [
        ...json['favorites'] as List,
        {'kind': 'favorite', 'label': 'Cassé'},
      ];
      json['recents'] = ['pas un lieu', ...json['recents'] as List];
      json['home'] = {...json['home'] as Map, 'latitude': 512};
      SharedPreferences.setMockInitialValues({_key: jsonEncode(json)});
      final store = SharedPreferencesSavedPlacesStore();

      final restored = await store.load();

      expect(restored.home, isNull);
      expect(restored.work!.label, 'Travail');
      expect(restored.favorites.single.label, 'Tour Eiffel');
      expect(restored.recents.single.label, '3 Place de la Bastille');
      // La donnée reste lisible : elle n'est pas jetée pour une entrée.
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.containsKey(_key), isTrue);
    });
  });

  group('InMemorySavedPlacesStore', () {
    test('vide par défaut, puis rend ce qui a été sauvegardé', () async {
      final store = InMemorySavedPlacesStore();
      expect(await store.load(), SavedPlaces.empty);
      expect(store.saveCount, 0);

      final places = _samplePlaces();
      await store.save(places);

      expect(await store.load(), places);
      expect(store.places, places);
      expect(store.saveCount, 1);
    });

    test('accepte des lieux initiaux et n’écrit pas sur l’appareil', () async {
      final places = _samplePlaces();
      final SavedPlacesStore store = InMemorySavedPlacesStore(places);

      expect(await store.load(), places);
      await store.save(places.clearRecents());

      expect((await store.load()).recents, isEmpty);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getKeys(), isEmpty);
    });
  });
}
