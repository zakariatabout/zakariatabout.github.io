import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/saved_place.dart';

const _oberkampf = LatLng(48.86482, 2.37815);
const _rivoli = LatLng(48.85550, 2.35720);
const _eiffel = LatLng(48.85837, 2.29448);

/// Emplacements distincts, espacés d'environ 110 m.
LatLng _spot(int index) => LatLng(48.80 + index * 0.001, 2.30);

SavedPlace _place(
  String displayName,
  LatLng position, {
  SavedPlaceKind kind = SavedPlaceKind.recent,
  String? label,
  DateTime? lastUsedAt,
}) {
  return SavedPlace(
    kind: kind,
    label: label ?? SavedPlace.shortLabel(displayName),
    displayName: displayName,
    position: position,
    lastUsedAt: lastUsedAt,
  );
}

SavedPlace _numbered(int index) =>
    _place('$index Rue du Test 75011 Paris', _spot(index));

Map<String, dynamic> _json(
  String label,
  LatLng position, {
  String kind = 'recent',
}) => {
  'kind': kind,
  'label': label,
  'displayName': '$label 75011 Paris',
  'latitude': position.latitude,
  'longitude': position.longitude,
};

void main() {
  final morning = DateTime(2026, 11, 13, 8, 30);

  group('SavedPlace', () {
    test('identifiant stable : coordonnées à 5 décimales, pas le libellé', () {
      final place = _place('12 Rue Oberkampf 75011 Paris', _oberkampf);

      expect(place.id, '48.86482,2.37815');
      expect(place.copyWith(label: 'Chez Mamie').id, place.id);
      expect(
        place.copyWith(position: const LatLng(48.864824, 2.378146)).id,
        place.id,
      );
      expect(place.copyWith(position: _rivoli).id, isNot(place.id));
      expect(
        place.copyWith(position: const LatLng(-0.000001, 0)).id,
        '0.00000,0.00000',
      );
    });

    test('isSameSpot reconnaît le même lieu à ~15\u00A0m près', () {
      final place = _place('12 Rue Oberkampf 75011 Paris', _oberkampf);

      expect(place.isSameSpot(_oberkampf), isTrue);
      // 0,0001° de latitude ≈ 11 m ; 0,0002° ≈ 22 m.
      expect(place.isSameSpot(const LatLng(48.86492, 2.37815)), isTrue);
      expect(place.isSameSpot(const LatLng(48.86502, 2.37815)), isFalse);
      // À Paris, 0,0001° de longitude ≈ 7 m ; 0,0003° ≈ 22 m.
      expect(place.isSameSpot(const LatLng(48.86482, 2.37825)), isTrue);
      expect(place.isSameSpot(const LatLng(48.86482, 2.37845)), isFalse);
      expect(place.isSameSpot(const LatLng(double.nan, 2.37815)), isFalse);
    });

    test('aller-retour JSON', () {
      final place = _place(
        '12 Rue Oberkampf 75011 Paris',
        _oberkampf,
        kind: SavedPlaceKind.favorite,
        label: 'Chez Mamie',
        lastUsedAt: morning,
      );

      final restored = SavedPlace.fromJson(
        jsonDecode(jsonEncode(place.toJson())),
      );

      expect(restored, place);
      expect(restored!.kind, SavedPlaceKind.favorite);
      expect(restored.label, 'Chez Mamie');
      expect(restored.displayName, '12 Rue Oberkampf 75011 Paris');
      expect(restored.position, _oberkampf);
      expect(restored.lastUsedAt, morning);
    });

    test('aller-retour JSON sans date ni fuseau imposé', () {
      final never = _place('Tour Eiffel, 75007 Paris', _eiffel);
      expect(never.toJson().containsKey('lastUsedAt'), isFalse);
      expect(SavedPlace.fromJson(never.toJson()), never);

      final utc = never.copyWith(lastUsedAt: DateTime.utc(2026, 11, 13, 7));
      final restored = SavedPlace.fromJson(utc.toJson());
      expect(restored, utc);
      expect(restored!.lastUsedAt!.isAtSameMomentAs(utc.lastUsedAt!), isTrue);
    });

    test('fromJson refuse une entrée malformée', () {
      final valid = _json('12 Rue Oberkampf', _oberkampf);

      expect(SavedPlace.fromJson(valid), isNotNull);
      expect(SavedPlace.fromJson(null), isNull);
      expect(SavedPlace.fromJson('12 Rue Oberkampf'), isNull);
      expect(SavedPlace.fromJson(42), isNull);
      expect(SavedPlace.fromJson([valid]), isNull);
      expect(SavedPlace.fromJson(<int, String>{1: 'kind'}), isNull);
      expect(SavedPlace.fromJson({...valid}..remove('kind')), isNull);
      expect(SavedPlace.fromJson({...valid, 'kind': 'garage'}), isNull);
      expect(SavedPlace.fromJson({...valid, 'label': 12}), isNull);
      expect(SavedPlace.fromJson({...valid, 'displayName': null}), isNull);
      expect(SavedPlace.fromJson({...valid}..remove('latitude')), isNull);
      expect(SavedPlace.fromJson({...valid, 'longitude': '2.37'}), isNull);
      expect(
        SavedPlace.fromJson({...valid, 'label': ' ', 'displayName': ''}),
        isNull,
      );
    });

    test('fromJson refuse des coordonnées invalides', () {
      final valid = _json('12 Rue Oberkampf', _oberkampf);

      expect(SavedPlace.fromJson({...valid, 'latitude': 90.5}), isNull);
      expect(SavedPlace.fromJson({...valid, 'latitude': -91}), isNull);
      expect(SavedPlace.fromJson({...valid, 'longitude': 180.1}), isNull);
      expect(SavedPlace.fromJson({...valid, 'longitude': -200}), isNull);
      expect(SavedPlace.fromJson({...valid, 'latitude': double.nan}), isNull);
      expect(
        SavedPlace.fromJson({...valid, 'longitude': double.infinity}),
        isNull,
      );
      // Les bornes elles-mêmes sont des coordonnées valides.
      expect(
        SavedPlace.fromJson({...valid, 'latitude': 90, 'longitude': -180}),
        isNotNull,
      );
    });

    test('fromJson tolère une date illisible et un texte manquant', () {
      final valid = _json('12 Rue Oberkampf', _oberkampf);

      final noDate = SavedPlace.fromJson({...valid, 'lastUsedAt': 'hier'});
      expect(noDate, isNotNull);
      expect(noDate!.lastUsedAt, isNull);
      expect(
        SavedPlace.fromJson({...valid, 'lastUsedAt': 12})!.lastUsedAt,
        isNull,
      );

      final noLabel = SavedPlace.fromJson({...valid, 'label': ''});
      expect(noLabel!.label, '12 Rue Oberkampf');
      final noAddress = SavedPlace.fromJson({...valid, 'displayName': ''});
      expect(noAddress!.displayName, '12 Rue Oberkampf');
    });

    test('shortLabel raccourcit une adresse de recherche', () {
      expect(
        SavedPlace.shortLabel('12 Rue Oberkampf 75011 Paris'),
        '12 Rue Oberkampf',
      );
      expect(SavedPlace.shortLabel('Tour Eiffel, 75007 Paris'), 'Tour Eiffel');
      expect(
        SavedPlace.shortLabel('10 rue de Rivoli, 75004 Paris'),
        '10 rue de Rivoli',
      );
      expect(
        SavedPlace.shortLabel('12, Rue Oberkampf, Paris, France'),
        '12 Rue Oberkampf',
      );
      expect(
        SavedPlace.shortLabel('12 bis, Rue Oberkampf, Paris'),
        '12 bis Rue Oberkampf',
      );
      expect(
        SavedPlace.shortLabel('  Place  du 11 Novembre 1918   75010 Paris '),
        'Place du 11 Novembre 1918',
      );
      expect(SavedPlace.shortLabel('Paris, France'), 'Paris');
      expect(SavedPlace.shortLabel('75011 Paris'), '75011 Paris');
      expect(SavedPlace.shortLabel(''), '');
    });

    test('secondaryLine ne répète pas le libellé', () {
      expect(
        _place('12 Rue Oberkampf 75011 Paris', _oberkampf).secondaryLine,
        '75011 Paris',
      );
      expect(
        _place('Tour Eiffel, 75007 Paris', _eiffel).secondaryLine,
        '75007 Paris',
      );
      expect(_place('Tour Eiffel', _eiffel).secondaryLine, isNull);
      expect(
        _place(
          '12 Rue Oberkampf 75011 Paris',
          _oberkampf,
          label: 'Chez Mamie',
        ).secondaryLine,
        '12 Rue Oberkampf 75011 Paris',
      );
      expect(
        _place(
          '12 Rue Oberkampf 75011 Paris',
          _oberkampf,
          label: '12 Rue Ober',
        ).secondaryLine,
        '12 Rue Oberkampf 75011 Paris',
      );
    });

    test('fromAddress déduit le libellé du rôle et de l’adresse', () {
      final recent = SavedPlace.fromAddress(
        displayName: '12 Rue Oberkampf 75011 Paris',
        position: _oberkampf,
      );
      expect(recent.kind, SavedPlaceKind.recent);
      expect(recent.label, '12 Rue Oberkampf');
      expect(recent.shortAddress, '12 Rue Oberkampf');

      final home = SavedPlace.fromAddress(
        displayName: '12 Rue Oberkampf 75011 Paris',
        position: _oberkampf,
        kind: SavedPlaceKind.home,
      );
      expect(home.label, 'Domicile');
      expect(home.displayName, '12 Rue Oberkampf 75011 Paris');
    });

    test('copyWith ne change que ce qui est demandé', () {
      final place = _place(
        '12 Rue Oberkampf 75011 Paris',
        _oberkampf,
        lastUsedAt: morning,
      );

      expect(place.copyWith(), place);
      final moved = place.copyWith(
        kind: SavedPlaceKind.work,
        label: 'Travail',
        position: _rivoli,
      );
      expect(moved.kind, SavedPlaceKind.work);
      expect(moved.label, 'Travail');
      expect(moved.position, _rivoli);
      expect(moved.displayName, place.displayName);
      expect(moved.lastUsedAt, morning);
      expect(moved, isNot(place));
    });
  });

  group('SavedPlaces', () {
    test('vide par défaut', () {
      expect(SavedPlaces.empty.isEmpty, isTrue);
      expect(SavedPlaces.empty.home, isNull);
      expect(SavedPlaces.empty.work, isNull);
      expect(SavedPlaces.empty.favorites, isEmpty);
      expect(SavedPlaces.empty.recents, isEmpty);
    });

    test('withHome impose rôle et libellé, withHome(null) efface', () {
      final searched = _place(
        '12 Rue Oberkampf 75011 Paris',
        _oberkampf,
        kind: SavedPlaceKind.favorite,
        label: 'Chez moi',
      );

      final places = SavedPlaces.empty.withHome(searched);

      expect(places.home!.kind, SavedPlaceKind.home);
      expect(places.home!.label, 'Domicile');
      expect(places.home!.displayName, '12 Rue Oberkampf 75011 Paris');
      expect(places.home!.position, _oberkampf);
      expect(places.work, isNull);
      expect(places.isEmpty, isFalse);

      final cleared = places.withHome(null);
      expect(cleared.home, isNull);
      expect(cleared, SavedPlaces.empty);
    });

    test('withWork impose rôle et libellé sans toucher au domicile', () {
      final places = SavedPlaces.empty
          .withHome(_place('12 Rue Oberkampf 75011 Paris', _oberkampf))
          .withWork(_place('10 rue de Rivoli, 75004 Paris', _rivoli));

      expect(places.work!.kind, SavedPlaceKind.work);
      expect(places.work!.label, 'Travail');
      expect(places.work!.position, _rivoli);
      expect(places.home!.position, _oberkampf);

      final cleared = places.withWork(null);
      expect(cleared.work, isNull);
      expect(cleared.home, places.home);
    });

    test('deux libellés au même endroit ne font qu’un favori', () {
      final first = _place('12 Rue Oberkampf 75011 Paris', _oberkampf);
      final sameSpot = _place(
        'Café Charbon, 75011 Paris',
        // ~6 m plus loin : le même pas de porte.
        const LatLng(48.86487, 2.37818),
      );

      final places = SavedPlaces.empty
          .addFavorite(first)
          .addFavorite(_place('Tour Eiffel, 75007 Paris', _eiffel))
          .addFavorite(sameSpot);

      expect(places.favorites, hasLength(2));
      // Le plus récent en tête ; le doublon remplace l'ancien sur place.
      expect(places.favorites.first.label, 'Tour Eiffel');
      expect(places.favorites.last.label, 'Café Charbon');
      expect(
        places.favorites.every((p) => p.kind == SavedPlaceKind.favorite),
        isTrue,
      );
    });

    test('favoris bornés, le plus récent en tête', () {
      var places = SavedPlaces.empty;
      for (var index = 0; index < SavedPlaces.maxFavorites + 3; index++) {
        places = places.addFavorite(_numbered(index));
      }

      expect(places.favorites, hasLength(SavedPlaces.maxFavorites));
      expect(places.favorites.first.label, '22 Rue du Test');
      expect(places.favorites.last.label, '3 Rue du Test');
    });

    test('retrouve un lieu par quelques lettres, sans accents', () {
      final places = SavedPlaces.empty
          .withHome(
            _place(
              '12 Rue Oberkampf, 75011 Paris',
              const LatLng(48.8650, 2.3700),
            ),
          )
          .withWork(
            _place(
              '4 Rue de Lille, 75007 Paris',
              const LatLng(48.8590, 2.3300),
            ),
          )
          .addFavorite(
            _place(
              'Marché d’Aligre, 75012 Paris',
              const LatLng(48.8490, 2.3790),
            ),
          )
          .recordRecent(
            _place(
              'Place de la République, 75011 Paris',
              const LatLng(48.8674, 2.3636),
            ),
            at: DateTime(2026, 12, 24),
          );
      List<String> found(String query) => [
        for (final place in places.matching(query)) place.label,
      ];
      expect(found('rep'), ['Place de la République']);
      expect(found('république pl'), ['Place de la République']);
      expect(found('marche'), ['Marché d’Aligre']);
      expect(found('dom'), ['Domicile']);
      expect(found('maison'), ['Domicile']);
      expect(found('bureau'), ['Travail']);
      expect(found('lille'), ['Travail']);
      expect(found('75011'), ['Domicile', 'Place de la République']);
      expect(found('paris'), hasLength(3), reason: 'les premiers seulement');
      expect(found('lyon'), isEmpty);
      expect(found('  '), isEmpty);
    });

    test('isFavorite et removeFavorite raisonnent par lieu', () {
      final places = SavedPlaces.empty
          .addFavorite(_place('12 Rue Oberkampf 75011 Paris', _oberkampf))
          .addFavorite(_place('Tour Eiffel, 75007 Paris', _eiffel));

      expect(places.isFavorite(_oberkampf), isTrue);
      expect(places.isFavorite(const LatLng(48.86487, 2.37818)), isTrue);
      expect(places.isFavorite(_rivoli), isFalse);

      final removed = places.removeFavorite(
        _place('Un autre nom', const LatLng(48.86487, 2.37818)),
      );
      expect(removed.favorites.single.label, 'Tour Eiffel');
      expect(removed.isFavorite(_oberkampf), isFalse);
      expect(removed.removeFavorite(_place('Rivoli', _rivoli)), removed);
    });

    test('un favori reprend son adresse courte, pas « Domicile »', () {
      final home = SavedPlaces.empty
          .withHome(_place('12 Rue Oberkampf 75011 Paris', _oberkampf))
          .home!;

      final places = SavedPlaces.empty.addFavorite(home);

      expect(places.favorites.single.label, '12 Rue Oberkampf');
      expect(places.favorites.single.kind, SavedPlaceKind.favorite);
    });

    test('récents : dernier utilisé en tête, sans doublon, bornés', () {
      var places = SavedPlaces.empty;
      for (var index = 0; index < SavedPlaces.maxRecents + 2; index++) {
        places = places.recordRecent(
          _numbered(index),
          at: morning.add(Duration(minutes: index)),
        );
      }

      expect(places.recents, hasLength(SavedPlaces.maxRecents));
      expect(places.recents.first.label, '9 Rue du Test');
      expect(places.recents.last.label, '2 Rue du Test');
      expect(
        places.recents.first.lastUsedAt,
        morning.add(const Duration(minutes: 9)),
      );
      expect(
        places.recents.every((p) => p.kind == SavedPlaceKind.recent),
        isTrue,
      );

      // Réutiliser un lieu le remonte en tête sans le dupliquer.
      final evening = morning.add(const Duration(hours: 10));
      final again = places.recordRecent(_numbered(5), at: evening);
      expect(again.recents, hasLength(SavedPlaces.maxRecents));
      expect(again.recents.first.label, '5 Rue du Test');
      expect(again.recents.first.lastUsedAt, evening);
      expect(again.recents.where((p) => p.label == '5 Rue du Test').length, 1);
      expect(again.recents[1].label, '9 Rue du Test');
    });

    test('deux libellés au même endroit ne font qu’un récent', () {
      final places = SavedPlaces.empty
          .recordRecent(
            _place('12 Rue Oberkampf 75011 Paris', _oberkampf),
            at: morning,
          )
          .recordRecent(
            _place(
              'Café Charbon, 75011 Paris',
              const LatLng(48.86487, 2.37818),
            ),
            at: morning.add(const Duration(hours: 1)),
          );

      expect(places.recents.single.label, 'Café Charbon');
    });

    test('Domicile, Travail et favoris n’entrent pas dans les récents', () {
      final places = SavedPlaces.empty
          .withHome(_place('12 Rue Oberkampf 75011 Paris', _oberkampf))
          .withWork(_place('10 rue de Rivoli, 75004 Paris', _rivoli))
          .addFavorite(_place('Tour Eiffel, 75007 Paris', _eiffel));

      final used = places
          .recordRecent(places.home!, at: morning)
          .recordRecent(
            _place('Bureau, 75004 Paris', const LatLng(48.85553, 2.35722)),
            at: morning,
          )
          .recordRecent(_place('Tour Eiffel', _eiffel), at: morning);

      expect(used.recents, isEmpty);
      // Le passage est tout de même retenu sur le lieu enregistré.
      expect(used.home!.lastUsedAt, morning);
      expect(used.work!.lastUsedAt, morning);
      expect(used.favorites.single.lastUsedAt, morning);
      expect(used.home!.label, 'Domicile');
      expect(used.work!.label, 'Travail');
    });

    test('un récent qui devient Domicile ou favori quitte les récents', () {
      final visited = SavedPlaces.empty
          .recordRecent(
            _place('12 Rue Oberkampf 75011 Paris', _oberkampf),
            at: morning,
          )
          .recordRecent(
            _place('Tour Eiffel, 75007 Paris', _eiffel),
            at: morning,
          )
          .recordRecent(
            _place('10 rue de Rivoli, 75004 Paris', _rivoli),
            at: morning,
          );
      expect(visited.recents, hasLength(3));

      final pinned = visited
          .withHome(visited.recents[2])
          .addFavorite(visited.recents[1]);

      expect(pinned.home!.position, _oberkampf);
      expect(pinned.favorites.single.position, _eiffel);
      expect(pinned.recents.single.position, _rivoli);
    });

    test('withoutRecentAt, remove et clearRecents', () {
      final places = SavedPlaces.empty
          .withHome(_place('12 Rue Oberkampf 75011 Paris', _oberkampf))
          .addFavorite(_place('Tour Eiffel, 75007 Paris', _eiffel))
          .recordRecent(_numbered(1), at: morning)
          .recordRecent(_numbered(2), at: morning);

      final oneLess = places.withoutRecentAt(_numbered(1).position);
      expect(oneLess.recents.single.label, '2 Rue du Test');
      expect(oneLess.withoutRecentAt(_numbered(7).position), oneLess);

      expect(places.remove(places.recents.first).recents, hasLength(1));
      expect(places.remove(places.favorites.single).favorites, isEmpty);
      expect(places.remove(places.home!).home, isNull);

      final cleared = places.clearRecents();
      expect(cleared.recents, isEmpty);
      expect(cleared.home, places.home);
      expect(cleared.favorites, places.favorites);
      expect(cleared.clearRecents(), cleared);
    });

    test('une position invalide n’est jamais enregistrée', () {
      final nowhere = _place('Nulle part', const LatLng(120, 2.35));
      final unknown = _place('Inconnu', const LatLng(double.nan, 2.35));

      final places = SavedPlaces.empty
          .withHome(nowhere)
          .withWork(unknown)
          .addFavorite(nowhere)
          .recordRecent(unknown, at: morning);

      expect(places, SavedPlaces.empty);
    });

    test('les listes produites ne sont pas modifiables', () {
      final places = SavedPlaces.empty
          .addFavorite(_numbered(1))
          .recordRecent(_numbered(2), at: morning);

      expect(() => places.favorites.add(_numbered(3)), throwsUnsupportedError);
      expect(() => places.recents.clear(), throwsUnsupportedError);
    });

    test('aller-retour JSON', () {
      final places = SavedPlaces.empty
          .withHome(_place('12 Rue Oberkampf 75011 Paris', _oberkampf))
          .withWork(_place('10 rue de Rivoli, 75004 Paris', _rivoli))
          .addFavorite(_place('Tour Eiffel, 75007 Paris', _eiffel))
          .addFavorite(_numbered(1))
          .recordRecent(_numbered(2), at: morning)
          .recordRecent(
            _numbered(3),
            at: morning.add(const Duration(minutes: 5)),
          );

      final restored = SavedPlaces.fromJson(
        jsonDecode(jsonEncode(places.toJson())),
      );

      expect(restored, places);
      expect(restored.home!.label, 'Domicile');
      expect(restored.work!.label, 'Travail');
      expect(restored.favorites.map((p) => p.label), [
        '1 Rue du Test',
        'Tour Eiffel',
      ]);
      expect(restored.recents.map((p) => p.label), [
        '3 Rue du Test',
        '2 Rue du Test',
      ]);
      expect(
        SavedPlaces.fromJson(SavedPlaces.empty.toJson()),
        SavedPlaces.empty,
      );
    });

    test('toJson écarte un lieu aux coordonnées invalides', () {
      final places = SavedPlaces(
        home: _place('Nulle part', const LatLng(double.nan, 2.35)),
        favorites: [
          _place('Nulle part', const LatLng(120, 2.35)),
          _place('Tour Eiffel, 75007 Paris', _eiffel),
        ],
      );

      final restored = SavedPlaces.fromJson(
        jsonDecode(jsonEncode(places.toJson())),
      );

      expect(restored.home, isNull);
      expect(restored.favorites.single.label, 'Tour Eiffel');
    });

    test('fromJson ne lève jamais et ignore ce qui est malformé', () {
      for (final raw in <Object?>[
        null,
        42,
        'lieux',
        <Object?>[],
        <String, Object?>{},
        {
          'home': 'chez moi',
          'work': 12,
          'favorites': 'aucun',
          'recents': {'a': 1},
        },
      ]) {
        expect(SavedPlaces.fromJson(raw), SavedPlaces.empty, reason: '$raw');
      }

      final places = SavedPlaces.fromJson({
        'home': {..._json('12 Rue Oberkampf', _oberkampf), 'latitude': 'x'},
        'work': _json('10 rue de Rivoli', _rivoli, kind: 'work'),
        'favorites': [
          null,
          3,
          'Tour Eiffel',
          _json('Tour Eiffel', _eiffel, kind: 'favorite'),
          {..._json('Trop au nord', _spot(1)), 'latitude': 123},
          {..._json('Sans rôle', _spot(2))}..remove('kind'),
        ],
        'recents': [
          [_json('Dans une liste', _spot(3))],
          {..._json('Rôle inconnu', _spot(4)), 'kind': 'garage'},
          _json('4 Rue du Test', _spot(5)),
        ],
      });

      expect(places.home, isNull);
      expect(places.work!.label, 'Travail');
      expect(places.favorites.single.label, 'Tour Eiffel');
      expect(places.recents.single.label, '4 Rue du Test');
    });

    test('fromJson rétablit doublons, bornes et rôles', () {
      final places = SavedPlaces.fromJson({
        // Un rôle incohérent avec son emplacement est réaligné.
        'home': _json('12 Rue Oberkampf', _oberkampf, kind: 'recent'),
        'favorites': [
          _json('Tour Eiffel', _eiffel, kind: 'favorite'),
          _json('Tour Eiffel bis', _eiffel, kind: 'favorite'),
          for (var index = 0; index < 30; index++)
            _json('$index Rue du Test', _spot(index), kind: 'favorite'),
        ],
        'recents': [
          // Déjà Domicile, déjà favori : pas de doublon dans les récents.
          _json('12 Rue Oberkampf', _oberkampf),
          _json('Tour Eiffel', _eiffel),
          for (var index = 40; index < 60; index++)
            _json('$index Rue du Test', _spot(index)),
          _json('40 Rue du Test', _spot(40)),
        ],
      });

      expect(places.home!.kind, SavedPlaceKind.home);
      expect(places.home!.label, 'Domicile');
      expect(places.favorites, hasLength(SavedPlaces.maxFavorites));
      expect(places.favorites.first.label, 'Tour Eiffel');
      expect(places.favorites[1].label, '0 Rue du Test');
      expect(places.recents, hasLength(SavedPlaces.maxRecents));
      expect(places.recents.first.label, '40 Rue du Test');
      expect(places.recents.last.label, '47 Rue du Test');
      expect(
        places.recents.every((p) => p.kind == SavedPlaceKind.recent),
        isTrue,
      );
    });

    test('égalité par valeur', () {
      SavedPlaces build() => SavedPlaces.empty
          .withHome(_place('12 Rue Oberkampf 75011 Paris', _oberkampf))
          .addFavorite(_place('Tour Eiffel, 75007 Paris', _eiffel))
          .recordRecent(_numbered(1), at: morning);

      expect(build(), build());
      expect(build().hashCode, build().hashCode);
      expect(build().clearRecents(), isNot(build()));
    });
  });
}
