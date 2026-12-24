// Lieux enregistrés par l'utilisateur : Domicile, Travail, favoris et
// destinations récentes.
//
// Ce fichier ne contient que des modèles immuables et de la logique pure :
// aucun appel réseau, aucun accès au stockage. La persistance locale est
// assurée par `SavedPlacesStore`.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../l10n/own_names.dart';
import '../services/text_fold.dart';

/// Rôle d'un lieu enregistré.
enum SavedPlaceKind {
  /// Le domicile (un seul).
  home,

  /// Le lieu de travail (un seul).
  work,

  /// Un favori choisi par l'utilisateur.
  favorite,

  /// Une destination récente, mémorisée automatiquement.
  recent,
}

/// Un lieu que l'utilisateur peut rejoindre d'un seul geste.
@immutable
class SavedPlace {
  const SavedPlace({
    required this.kind,
    required this.label,
    required this.displayName,
    required this.position,
    this.lastUsedAt,
  });

  /// Lieu issu d'un résultat de recherche : le libellé court est déduit de
  /// l'adresse complète (« Domicile » et « Travail » gardent leur nom).
  factory SavedPlace.fromAddress({
    required String displayName,
    required LatLng position,
    SavedPlaceKind kind = SavedPlaceKind.recent,
    DateTime? lastUsedAt,
  }) {
    return SavedPlace(
      kind: kind,
      label: switch (kind) {
        SavedPlaceKind.home => homeLabel,
        SavedPlaceKind.work => workLabel,
        SavedPlaceKind.favorite ||
        SavedPlaceKind.recent => shortLabel(displayName),
      },
      displayName: displayName,
      position: position,
      lastUsedAt: lastUsedAt,
    );
  }

  static const String homeLabel = OwnNames.home;
  static const String workLabel = OwnNames.work;

  /// Rayon en dessous duquel deux positions désignent le même lieu : la
  /// recherche renvoie parfois le même numéro de rue à quelques mètres près.
  static const double sameSpotMeters = 15;

  final SavedPlaceKind kind;

  /// Libellé court : « Domicile », « Travail » ou « 12 Rue Oberkampf ». À
  /// l'écran, voir [title].
  final String label;

  /// Adresse complète telle que renvoyée par la recherche.
  final String displayName;

  final LatLng position;

  /// Dernière fois où le lieu a servi de destination.
  final DateTime? lastUsedAt;

  /// Identifiant stable, dérivé des coordonnées arrondies à 5 décimales
  /// (environ 1 m) et jamais du libellé : renommer un lieu ne le change pas.
  String get id =>
      '${_fixed5(position.latitude)},${_fixed5(position.longitude)}';

  /// [label] dans la langue du conducteur.
  String get title => shownName(label);

  /// Vrai si les coordonnées sont finies et dans les bornes terrestres.
  bool get hasValidPosition => isValidPosition(position);

  /// Adresse raccourcie pour un sous-titre : « 12 Rue Oberkampf ».
  String get shortAddress => shortLabel(displayName);

  /// Ce que l'adresse complète apprend de plus que le libellé, pour la ligne
  /// secondaire d'une liste : « 75011 Paris » sous « 12 Rue Oberkampf »,
  /// l'adresse entière sous un libellé libre, rien si tout est déjà dit.
  String? get secondaryLine {
    final full = _collapse(displayName);
    final short = _collapse(label);
    if (full.isEmpty || full.toLowerCase() == short.toLowerCase()) return null;
    if (short.isEmpty || !full.toLowerCase().startsWith(short.toLowerCase())) {
      return full;
    }
    // Le libellé doit s'arrêter sur un séparateur, pas au milieu d'un mot
    // (« 12 Rue Ober » devant « 12 Rue Oberkampf ») : sinon on montre
    // l'adresse entière.
    final tail = full.substring(short.length);
    if (!_leadingJunk.hasMatch(tail)) return full;
    final rest = tail.replaceFirst(_leadingJunk, '');
    return rest.isEmpty ? null : rest;
  }

  /// Vrai si [other] désigne le même lieu, à [sameSpotMeters] près.
  bool isSameSpot(LatLng other) =>
      _metersBetween(position, other) <= sameSpotMeters;

  SavedPlace copyWith({
    SavedPlaceKind? kind,
    String? label,
    String? displayName,
    LatLng? position,
    DateTime? lastUsedAt,
  }) {
    return SavedPlace(
      kind: kind ?? this.kind,
      label: label ?? this.label,
      displayName: displayName ?? this.displayName,
      position: position ?? this.position,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'label': label,
    'displayName': displayName,
    'latitude': position.latitude,
    'longitude': position.longitude,
    if (lastUsedAt case final usedAt?)
      'lastUsedAt': usedAt.toUtc().toIso8601String(),
  };

  /// Relit un lieu sérialisé par [toJson]. Renvoie null si l'entrée est
  /// malformée (type inattendu, rôle inconnu, aucun texte) ou si ses
  /// coordonnées sont invalides. Une date illisible est simplement oubliée :
  /// le lieu reste utilisable.
  static SavedPlace? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kindName = raw['kind'];
    final rawLabel = raw['label'];
    final rawDisplayName = raw['displayName'];
    final latitude = raw['latitude'];
    final longitude = raw['longitude'];
    if (kindName is! String ||
        rawLabel is! String ||
        rawDisplayName is! String ||
        latitude is! num ||
        longitude is! num) {
      return null;
    }
    final kind = SavedPlaceKind.values.asNameMap()[kindName];
    final position = LatLng(latitude.toDouble(), longitude.toDouble());
    if (kind == null || !isValidPosition(position)) return null;
    final label = _collapse(rawLabel);
    final displayName = _collapse(rawDisplayName);
    if (label.isEmpty && displayName.isEmpty) return null;
    final usedAt = raw['lastUsedAt'];
    return SavedPlace(
      kind: kind,
      label: label.isEmpty ? shortLabel(displayName) : label,
      displayName: displayName.isEmpty ? label : displayName,
      position: position,
      lastUsedAt: usedAt is String
          ? DateTime.tryParse(usedAt)?.toLocal()
          : null,
    );
  }

  /// Vrai si [position] est finie et dans les bornes terrestres.
  static bool isValidPosition(LatLng position) =>
      position.latitude.isFinite &&
      position.longitude.isFinite &&
      position.latitude >= -90 &&
      position.latitude <= 90 &&
      position.longitude >= -180 &&
      position.longitude <= 180;

  /// Raccourcit une adresse de recherche en libellé d'une ligne.
  ///
  /// « 12 Rue Oberkampf 75011 Paris » → « 12 Rue Oberkampf » ;
  /// « Tour Eiffel, 75007 Paris » → « Tour Eiffel » ;
  /// « 12, Rue Oberkampf, Paris, France » → « 12 Rue Oberkampf ».
  /// Une adresse qui ne contient que la commune (« 75011 Paris ») est rendue
  /// telle quelle.
  static String shortLabel(String displayName) {
    final full = _collapse(displayName);
    final parts = full
        .split(',')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return full;
    var short = parts.first;
    if (parts.length > 1 && _houseNumber.hasMatch(short)) {
      short = '$short ${parts[1]}';
    }
    short = short.replaceFirst(_postcodeTail, '').trim();
    return short.isEmpty ? full : short;
  }

  static final RegExp _whitespace = RegExp(r'\s+');
  static final RegExp _leadingJunk = RegExp(r'^[\s,;·–-]+');
  static final RegExp _houseNumber = RegExp(
    r'^\d+\s*(bis|ter|quater|[a-z])?$',
    caseSensitive: false,
  );

  /// Code postal à cinq chiffres suivi de la commune, en fin d'adresse.
  static final RegExp _postcodeTail = RegExp(r'[\s,]+\d{5}(\s.*)?$');

  static String _collapse(String text) =>
      text.replaceAll(_whitespace, ' ').trim();

  static String _fixed5(double value) {
    final text = value.toStringAsFixed(5);
    return text == '-0.00000' ? '0.00000' : text;
  }

  /// Distance à plat (projection équirectangulaire) : exacte au centimètre à
  /// l'échelle d'une rue et sans cas d'échec, contrairement à Vincenty.
  static double _metersBetween(LatLng a, LatLng b) {
    const metersPerDegree = 111320.0;
    final meanLatitude = (a.latitude + b.latitude) / 2 * math.pi / 180;
    var deltaLongitude = (b.longitude - a.longitude).abs();
    if (deltaLongitude > 180) deltaLongitude = 360 - deltaLongitude;
    final dy = (b.latitude - a.latitude) * metersPerDegree;
    final dx = deltaLongitude * metersPerDegree * math.cos(meanLatitude);
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SavedPlace &&
          other.kind == kind &&
          other.label == label &&
          other.displayName == displayName &&
          other.position == position &&
          other.lastUsedAt?.microsecondsSinceEpoch ==
              lastUsedAt?.microsecondsSinceEpoch;

  @override
  int get hashCode => Object.hash(
    kind,
    label,
    displayName,
    position,
    lastUsedAt?.microsecondsSinceEpoch,
  );
}

/// L'ensemble des lieux enregistrés sur l'appareil.
///
/// Toutes les opérations renvoient une nouvelle valeur ; les listes produites
/// ne sont pas modifiables. Invariants entretenus par ces opérations (et
/// rétablis par [fromJson]) : un seul lieu par emplacement dans chaque liste,
/// listes bornées, et aucun récent qui double Domicile, Travail ou un favori.
@immutable
class SavedPlaces {
  const SavedPlaces({
    this.home,
    this.work,
    this.favorites = const [],
    this.recents = const [],
  });

  static const empty = SavedPlaces();

  static const int maxRecents = 8;
  static const int maxFavorites = 20;

  final SavedPlace? home;
  final SavedPlace? work;

  /// Du favori le plus récemment ajouté au plus ancien.
  final List<SavedPlace> favorites;

  /// De la destination la plus récente à la plus ancienne.
  final List<SavedPlace> recents;

  /// Vrai si rien n'est enregistré.
  bool get isEmpty =>
      home == null && work == null && favorites.isEmpty && recents.isEmpty;

  /// Définit le domicile (rôle et libellé « Domicile » imposés) ou l'efface
  /// avec null. Le lieu quitte les récents : il a désormais sa pastille.
  SavedPlaces withHome(SavedPlace? place) =>
      _withShortcut(SavedPlaceKind.home, place);

  /// Définit le lieu de travail (rôle et libellé « Travail » imposés) ou
  /// l'efface avec null.
  SavedPlaces withWork(SavedPlace? place) =>
      _withShortcut(SavedPlaceKind.work, place);

  /// Ajoute un favori en tête. Un favori déjà présent au même endroit est
  /// remplacé sur place (le dernier libellé gagne) ; au-delà de
  /// [maxFavorites], le plus ancien est abandonné. Le lieu quitte les récents.
  SavedPlaces addFavorite(SavedPlace place) {
    if (!place.hasValidPosition) return this;
    final spot = place.position;
    final index = favorites.indexWhere((saved) => saved.isSameSpot(spot));
    final favorite = place.copyWith(
      kind: SavedPlaceKind.favorite,
      label: _listLabel(place),
      lastUsedAt:
          place.lastUsedAt ?? (index < 0 ? null : favorites[index].lastUsedAt),
    );
    final next = _without(favorites, spot).toList();
    // Les `index` premiers favoris ne sont pas au même endroit : ils sont
    // tous encore dans `next`, l'insertion reste donc dans les bornes.
    next.insert(index < 0 ? 0 : index, favorite);
    return SavedPlaces(
      home: home,
      work: work,
      favorites: List.unmodifiable(next.take(maxFavorites)),
      recents: _without(recents, spot),
    );
  }

  /// Retire le favori situé au même endroit que [place].
  SavedPlaces removeFavorite(SavedPlace place) {
    if (!isFavorite(place.position)) return this;
    return SavedPlaces(
      home: home,
      work: work,
      favorites: _without(favorites, place.position),
      recents: recents,
    );
  }

  /// Mémorise [place] comme destination utilisée à l'instant [at] : il remonte
  /// en tête des récents, sans doublon, la liste restant bornée à
  /// [maxRecents]. Un lieu déjà Domicile, Travail ou favori n'entre pas dans
  /// les récents : seule sa date de dernier usage est mise à jour.
  SavedPlaces recordRecent(SavedPlace place, {required DateTime at}) {
    if (!place.hasValidPosition) return this;
    final spot = place.position;
    if (_isPinned(spot)) {
      return SavedPlaces(
        home: _usedAt(home, spot, at),
        work: _usedAt(work, spot, at),
        favorites: List.unmodifiable([
          for (final favorite in favorites) _usedAt(favorite, spot, at)!,
        ]),
        recents: _without(recents, spot),
      );
    }
    final recent = SavedPlace(
      kind: SavedPlaceKind.recent,
      label: _listLabel(place),
      displayName: place.displayName,
      position: spot,
      lastUsedAt: at,
    );
    return SavedPlaces(
      home: home,
      work: work,
      favorites: favorites,
      recents: List.unmodifiable(
        [recent, ..._without(recents, spot)].take(maxRecents),
      ),
    );
  }

  /// Retire la destination récente située en [spot].
  SavedPlaces withoutRecentAt(LatLng spot) {
    if (!recents.any((recent) => recent.isSameSpot(spot))) return this;
    return SavedPlaces(
      home: home,
      work: work,
      favorites: favorites,
      recents: _without(recents, spot),
    );
  }

  /// Retire [place] de l'endroit que désigne son rôle : efface le domicile ou
  /// le travail, retire le favori ou la destination récente.
  SavedPlaces remove(SavedPlace place) => switch (place.kind) {
    SavedPlaceKind.home => withHome(null),
    SavedPlaceKind.work => withWork(null),
    SavedPlaceKind.favorite => removeFavorite(place),
    SavedPlaceKind.recent => withoutRecentAt(place.position),
  };

  SavedPlaces clearRecents() {
    if (recents.isEmpty) return this;
    return SavedPlaces(home: home, work: work, favorites: favorites);
  }

  /// Tout, du plus utile au moins utile : domicile, travail, favoris, récents.
  List<SavedPlace> get all => [?home, ?work, ...favorites, ...recents];

  /// Lieux dont le nom ou l'adresse répond à [query], accents et ordre des
  /// mots mis à part : « rep » trouve « Place de la République ».
  List<SavedPlace> matching(String query, {int limit = 3}) {
    final words = foldedWords(query);
    return [
      for (final place in all)
        if (containsAllWords(words, [
          ...foldedWords(place.label),
          ...foldedWords(place.title),
          ...foldedWords(place.displayName),
          ...switch (place.kind) {
            SavedPlaceKind.home => const [
              'maison', 'home', 'casa', 'zuhause', 'hause', //
            ],
            SavedPlaceKind.work => const [
              'bureau', 'boulot', 'office', 'work', 'trabajo', 'oficina', //
              'arbeit', 'buro', 'lavoro', 'ufficio', 'trabalho', 'escritorio',
            ],
            _ => const <String>[],
          },
        ]))
          place,
    ].take(limit).toList();
  }

  /// Vrai si un favori se trouve à [position] (à ~15 m près).
  bool isFavorite(LatLng position) =>
      favorites.any((favorite) => favorite.isSameSpot(position));

  Map<String, dynamic> toJson() => {
    if (home case final place? when place.hasValidPosition)
      'home': place.toJson(),
    if (work case final place? when place.hasValidPosition)
      'work': place.toJson(),
    'favorites': [
      for (final place in favorites)
        if (place.hasValidPosition) place.toJson(),
    ],
    'recents': [
      for (final place in recents)
        if (place.hasValidPosition) place.toJson(),
    ],
  };

  /// Relit des lieux sérialisés par [toJson] sans jamais lever d'exception :
  /// une entrée malformée est ignorée, les doublons et les débordements sont
  /// écartés, et tout ce qui n'est pas un objet JSON donne [empty].
  static SavedPlaces fromJson(Object? raw) {
    if (raw is! Map) return empty;
    final home = SavedPlace.fromJson(
      raw['home'],
    )?.copyWith(kind: SavedPlaceKind.home, label: SavedPlace.homeLabel);
    final work = SavedPlace.fromJson(
      raw['work'],
    )?.copyWith(kind: SavedPlaceKind.work, label: SavedPlace.workLabel);
    final favorites = _readList(
      raw['favorites'],
      kind: SavedPlaceKind.favorite,
      limit: maxFavorites,
    );
    final pinned = SavedPlaces(home: home, work: work, favorites: favorites);
    return SavedPlaces(
      home: home,
      work: work,
      favorites: favorites,
      recents: _readList(
        raw['recents'],
        kind: SavedPlaceKind.recent,
        limit: maxRecents,
        skip: pinned._isPinned,
      ),
    );
  }

  SavedPlaces _withShortcut(SavedPlaceKind kind, SavedPlace? place) {
    final isHome = kind == SavedPlaceKind.home;
    if (place == null) {
      return SavedPlaces(
        home: isHome ? null : home,
        work: isHome ? work : null,
        favorites: favorites,
        recents: recents,
      );
    }
    if (!place.hasValidPosition) return this;
    final shortcut = place.copyWith(
      kind: kind,
      label: isHome ? SavedPlace.homeLabel : SavedPlace.workLabel,
    );
    return SavedPlaces(
      home: isHome ? shortcut : home,
      work: isHome ? work : shortcut,
      favorites: favorites,
      recents: _without(recents, shortcut.position),
    );
  }

  /// Vrai si [spot] est déjà Domicile, Travail ou un favori.
  bool _isPinned(LatLng spot) =>
      (home?.isSameSpot(spot) ?? false) ||
      (work?.isSameSpot(spot) ?? false) ||
      isFavorite(spot);

  /// Libellé d'une ligne de liste : « Domicile » et « Travail » ne décrivent
  /// qu'une pastille, on revient alors à l'adresse courte.
  static String _listLabel(SavedPlace place) {
    final pinnedName =
        place.kind == SavedPlaceKind.home || place.kind == SavedPlaceKind.work;
    final label = place.label.trim();
    return pinnedName || label.isEmpty ? place.shortAddress : label;
  }

  static SavedPlace? _usedAt(SavedPlace? place, LatLng spot, DateTime at) =>
      place != null && place.isSameSpot(spot)
      ? place.copyWith(lastUsedAt: at)
      : place;

  static List<SavedPlace> _without(List<SavedPlace> places, LatLng spot) {
    if (!places.any((place) => place.isSameSpot(spot))) return places;
    return List.unmodifiable(places.where((place) => !place.isSameSpot(spot)));
  }

  static List<SavedPlace> _readList(
    Object? raw, {
    required SavedPlaceKind kind,
    required int limit,
    bool Function(LatLng spot)? skip,
  }) {
    if (raw is! List) return const [];
    final kept = <SavedPlace>[];
    for (final entry in raw) {
      if (kept.length >= limit) break;
      final place = SavedPlace.fromJson(entry);
      if (place == null) continue;
      final spot = place.position;
      if (skip != null && skip(spot)) continue;
      if (kept.any((other) => other.isSameSpot(spot))) continue;
      kept.add(place.copyWith(kind: kind));
    }
    return List.unmodifiable(kept);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SavedPlaces &&
          other.home == home &&
          other.work == work &&
          listEquals(other.favorites, favorites) &&
          listEquals(other.recents, recents);

  @override
  int get hashCode => Object.hash(
    home,
    work,
    Object.hashAll(favorites),
    Object.hashAll(recents),
  );
}
