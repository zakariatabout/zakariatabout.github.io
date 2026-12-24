import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../l10n/country_names.dart';
import '../l10n/l10n.dart';
import 'readable_name.dart';
import 'text_fold.dart';
import 'world_cities.dart';

/// Une grande ville que l'app connaît sans réseau.
@immutable
class WorldCity {
  const WorldCity({
    required this.names,
    required this.location,
    required this.population,
    this.countryCode,
    this.exonyms = const {},
  });

  /// Nom français, ou local s'il n'y en a pas, puis noms local et anglais.
  final List<String> names;

  /// Code de langue → nom, là où cette langue a le sien : Munich, Múnich,
  /// Monaco di Baviera.
  final Map<String, String> exonyms;

  /// Centre de la ville.
  final LatLng location;

  /// Milliers d'habitants : sert au classement, jamais affiché.
  final int population;

  /// Code ISO du pays ; `null` si les sources ne s'accordent pas.
  final String? countryCode;

  String get name => appLanguage == AppLanguage.french
      ? names.first
      : exonyms[appLanguage.code] ??
            names
                .skip(1)
                .where((name) => !hasForeignScript(name))
                .firstOrNull ??
            names.first;

  /// « Berlin, Allemagne » ; « Singapour » pour une ville-État.
  String get displayName {
    final country = countryName(countryCode);
    return country == null || foldText(country) == foldText(name)
        ? name
        : '$name, $country';
  }

  @override
  String toString() => 'WorldCity($displayName)';
}

/// Ville citée par une recherche : « 350 5th avenue new york » cite New York.
@immutable
class CityMention {
  const CityMention(this.city, {required this.rest});

  final WorldCity city;

  /// Les autres mots de la recherche ; vide quand elle se limite à la ville.
  final List<String> rest;

  bool get isWholeQuery => rest.isEmpty;
}

/// Ville proposée pendant la saisie.
@immutable
class CitySuggestion {
  const CitySuggestion(this.city, {required this.typed, this.isExact = false});

  final WorldCity city;
  final String typed;

  /// Le nom est complet, pas seulement commencé.
  final bool isExact;

  /// Vrai si la ville mérite la première ligne. « lond » veut dire Londres ;
  /// « riv », à Paris, plutôt la rue de Rivoli que Riverside.
  bool isProminent({String? homeCountry}) =>
      isExact ||
      city.population >= 3000 ||
      (typed.length >= 5 && city.population >= 500) ||
      (homeCountry != null && city.countryCode == homeCountry);
}

/// Annuaire embarqué des grandes villes : suggestions immédiates, contexte
/// d'une recherche et nom du secteur d'un point, sans aucun appel réseau.
class WorldCityIndex {
  WorldCityIndex._(this._cities, this._keys, this._byName, this._longestName);

  factory WorldCityIndex.parse(Map<String, String> data) {
    final cities = <WorldCity>[
      for (final MapEntry(key: country, value: rows) in data.entries)
        for (final row in rows.split(';')) ?_parseCity(country, row),
    ]..sort((a, b) => b.population.compareTo(a.population));

    final keys = <List<String>>[];
    final byName = <String, List<int>>{};
    var longest = 1;
    void learn(int index, Iterable<String> names) {
      for (final name in names) {
        if (keys[index].contains(name)) continue;
        keys[index].add(name);
        byName.putIfAbsent(name, () => []).add(index);
        longest = math.max(longest, name.split(' ').length);
      }
    }

    for (var index = 0; index < cities.length; index++) {
      keys.add([]);
      learn(index, cities[index].names.expand(_searchedAs));
    }
    // « Mailand » trouve Milan. Mais « Londres », c'est Londres, pas l'autre
    // London que les Espagnols, au Canada, nomment aussi ainsi.
    for (var index = 0; index < cities.length; index++) {
      learn(
        index,
        cities[index].exonyms.values
            .expand(_searchedAs)
            .where((name) => !byName.containsKey(name)),
      );
    }
    return WorldCityIndex._(cities, keys, byName, longest);
  }

  /// Formes sous lesquelles on cherche [name] : « Le Caire » se cherche aussi
  /// « caire ».
  static Iterable<String> _searchedAs(String name) {
    final folded = foldText(name);
    final bare = folded.replaceFirst(_leadingArticle, '');
    return [if (folded.isNotEmpty) folded, if (bare.length >= 3) bare];
  }

  /// Annuaire de l'app, lu à la première recherche.
  static final WorldCityIndex shared = WorldCityIndex.parse(worldCities);

  /// De la plus peuplée à la moins peuplée.
  final List<WorldCity> _cities;
  final List<List<String>> _keys;
  final Map<String, List<int>> _byName;
  final int _longestName;

  int get length => _cities.length;

  /// Ville la plus peuplée d'un pays, d'après son code ISO.
  WorldCity? largestIn(String countryCode) {
    final code = countryCode.toUpperCase();
    return _cities.where((city) => city.countryCode == code).firstOrNull;
  }

  /// Noms des villes dans la langue de l'app, même portés ailleurs par une
  /// autre : « Parigi » est aussi une ville d'Indonésie.
  Map<String, List<int>> get _spoken => _spokenIn.putIfAbsent(appLanguage, () {
    final spoken = <String, List<int>>{};
    for (final (index, city) in _cities.indexed) {
      final name = city.exonyms[appLanguage.code];
      for (final form in name == null ? const <String>[] : _searchedAs(name)) {
        spoken.putIfAbsent(form, () => []).add(index);
      }
    }
    return spoken;
  });
  final Map<AppLanguage, Map<String, List<int>>> _spokenIn = {};

  /// Villes nommées [text]. Entre homonymes, celle du pays du conducteur
  /// d'abord : pour un Canadien, « London » est en Ontario. Puis la plus
  /// peuplée, ou la plus proche de [near] : de Paris, « Valence » est en
  /// Espagne avant d'être au Venezuela.
  List<int> _named(String text, {LatLng? near}) {
    double weight(int index) {
      final city = _cities[index];
      return (city.countryCode == appRegion ? 1e6 : 1) *
          city.population /
          (near == null ? 1 : 1 + _kilometersBetween(city, near) / 2000);
    }

    return {...?_byName[text], ...?_spoken[text]}.toList()..sort((a, b) {
      final byWeight = weight(b).compareTo(weight(a));
      return byWeight != 0 ? byWeight : a.compareTo(b);
    });
  }

  /// Villes dont le nom est [query] ou commence par lui, les plus peuplées
  /// d'abord ; un nom exact passe toujours devant un nom commencé.
  List<CitySuggestion> suggest(String query, {LatLng? near, int limit = 3}) {
    final text = foldText(query);
    if (text.length < 2 || limit <= 0) return const [];
    final exact = _named(text, near: near);
    final spoken = {
      for (final MapEntry(key: name, value: cities) in _spoken.entries)
        if (name.startsWith(text)) ...cities,
    };
    final found = [
      for (final index in exact.take(limit))
        CitySuggestion(_cities[index], typed: text, isExact: true),
    ];
    for (
      var index = 0;
      index < _cities.length && found.length < limit;
      index++
    ) {
      if (exact.contains(index)) continue;
      if (spoken.contains(index) ||
          _keys[index].any((name) => name.startsWith(text))) {
        found.add(CitySuggestion(_cities[index], typed: text));
      }
    }
    return found;
  }

  /// Ville citée à la fin ou au début de [query].
  ///
  /// « rue de Londres » ne cite pas Londres : un nom précédé (ou suivi) d'un
  /// mot de liaison fait partie d'un autre nom.
  CityMention? mentionedIn(String query) {
    final words = foldedWords(query);
    final atEnd = _mention(words, fromEnd: true);
    if (atEnd != null) return atEnd;
    // « oxford street london uk » : le pays termine souvent l'adresse.
    for (var length = math.min(4, words.length - 1); length > 0; length--) {
      final tail = words.sublist(words.length - length).join(' ');
      if (!_countryWords.contains(tail)) continue;
      final address = words.sublist(0, words.length - length);
      return _mention(address, fromEnd: true) ??
          _mention(address, fromEnd: false);
    }
    return _mention(words, fromEnd: false);
  }

  CityMention? _mention(List<String> words, {required bool fromEnd}) {
    for (
      var length = math.min(_longestName, words.length);
      length > 0;
      length--
    ) {
      final start = fromEnd ? words.length - length : 0;
      final end = start + length;
      final cities = _named(words.sublist(start, end).join(' '));
      if (cities.isEmpty) continue;
      // « avenue de new york » ne cite ni New York, ni York.
      if (start > 0 && _linkingWords.contains(words[start - 1])) return null;
      if (end < words.length && _linkingWords.contains(words[end])) return null;
      return CityMention(
        _cities[cities.first],
        rest: List.unmodifiable([...words.take(start), ...words.skip(end)]),
      );
    }
    return null;
  }

  /// Grande ville dont [point] dépend le plus probablement : l'attraction
  /// croît avec la population et décroît avec la distance. Un point de
  /// Boulogne-Billancourt reste à Boulogne, un point de Neuilly va à Paris.
  /// `null` loin de toute ville connue.
  WorldCity? areaOf(LatLng point) {
    WorldCity? best;
    var bestPull = 0.0;
    for (final city in _cities) {
      if ((city.location.latitude - point.latitude).abs() > 0.6) continue;
      final kilometers = math.max(0.5, _kilometersBetween(city, point));
      if (kilometers > _areaRadiusKilometers) continue;
      final pull = city.population / (kilometers * kilometers);
      if (pull > bestPull) {
        best = city;
        bestPull = pull;
      }
    }
    return best;
  }

  static const _areaRadiusKilometers = 60.0;

  static double _kilometersBetween(WorldCity city, LatLng point) {
    const kilometersPerDegree = 111.32;
    final latitude =
        (city.location.latitude + point.latitude) / 2 * math.pi / 180;
    var dLon = (city.location.longitude - point.longitude).abs();
    if (dLon > 180) dLon = 360 - dLon;
    final dy = (city.location.latitude - point.latitude) * kilometersPerDegree;
    final dx = dLon * kilometersPerDegree * math.cos(latitude);
    return math.sqrt(dx * dx + dy * dy);
  }

  static WorldCity? _parseCity(String country, String row) {
    final split = row.lastIndexOf('@');
    if (split <= 0) return null;
    final numbers = row.substring(split + 1).split(',');
    if (numbers.length != 3) return null;
    final latitude = int.tryParse(numbers[0]);
    final longitude = int.tryParse(numbers[1]);
    final population = int.tryParse(numbers[2]);
    if (latitude == null || longitude == null || population == null) {
      return null;
    }
    final names = <String>[];
    final exonyms = <String, String>{};
    for (final name in row.substring(0, split).split('|')) {
      if (name.length > 3 && name[2] == ':') {
        exonyms[name.substring(0, 2)] = name.substring(3);
      } else {
        names.add(name);
      }
    }
    return WorldCity(
      names: List.unmodifiable(names),
      exonyms: Map.unmodifiable(exonyms),
      location: LatLng(latitude / 10000, longitude / 10000),
      population: population,
      countryCode: country.isEmpty ? null : country,
    );
  }

  static final RegExp _leadingArticle = RegExp(
    r'^(le|la|les|l|el|al|los|las|the) ',
  );

  static const _linkingWords = {
    'de',
    'du',
    'des',
    'd',
    'la',
    'le',
    'les',
    'l',
    'of',
    'the',
    'di',
    'da',
    'do',
    'dos',
    'del',
    'della',
    'von',
    'van',
  };

  static final Set<String> _countryWords = {
    for (final names in countryNames.values)
      for (final name in names.values) foldText(name),
    'uk',
    'england',
    'angleterre',
    'inglaterra',
    'inghilterra',
    'scotland',
    'ecosse',
    'usa',
    'us',
    'eeuu',
    'uae',
  };
}
