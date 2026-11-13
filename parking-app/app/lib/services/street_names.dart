/// Mise en forme des noms de voies pour l'affichage et la voix.
///
/// L'inventaire de la Ville de Paris publie ses voies en capitales abrégées
/// (« BD RICHARD LENOIR », « R DU FBG SAINT-ANTOINE »). Lues telles quelles,
/// elles crient à l'écran et la synthèse vocale épelle « B D ». Cette
/// fonction ne touche pas aux noms déjà en casse normale (OpenStreetMap).
String prettyStreetName(String raw) {
  final trimmed = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (trimmed.isEmpty) return trimmed;
  // Déjà en casse mixte : on ne réécrit pas un nom propre correct.
  if (trimmed != trimmed.toUpperCase()) return trimmed;

  // La source écrit parfois l'élision avec une espace (« D' ARGENTEUIL ») :
  // on recolle l'article à son nom avant de découper.
  final words = trimmed
      .replaceAllMapped(
        RegExp(r"\b([DL])['’]\s+"),
        (match) => "${match.group(1)}'",
      )
      .split(' ');
  final result = <String>[];
  for (var index = 0; index < words.length; index++) {
    final word = words[index];
    final expanded = index == 0 && words.length > 1
        ? _leadingAbbreviations[word]
        : _inlineAbbreviations[word];
    if (expanded != null) {
      result.add(expanded);
      continue;
    }
    result.add(_titleCase(word, isFirst: index == 0));
  }
  return result.join(' ');
}

/// Abréviations de type de voie, valables uniquement en tête de nom.
const _leadingAbbreviations = <String, String>{
  'BD': 'Boulevard',
  'BLD': 'Boulevard',
  'AV': 'Avenue',
  'AVE': 'Avenue',
  'PL': 'Place',
  'R': 'Rue',
  'SQ': 'Square',
  'IMP': 'Impasse',
  'ALL': 'Allée',
  'CRS': 'Cours',
  'RTE': 'Route',
  'QU': 'Quai',
  'CHE': 'Chemin',
  'PASS': 'Passage',
  'VLA': 'Villa',
  'CITE': 'Cité',
  'CHEE': 'Chaussée',
  'ESP': 'Esplanade',
  'PROM': 'Promenade',
  'CAR': 'Carrefour',
};

/// Abréviations reconnues où qu'elles soient dans le nom.
const _inlineAbbreviations = <String, String>{
  'FBG': 'Faubourg',
  'FG': 'Faubourg',
  'ST': 'Saint',
  'STE': 'Sainte',
};

/// Petits mots français qui restent en minuscules à l'intérieur d'un nom.
const _lowercaseWords = <String>{
  'de',
  'du',
  'des',
  'la',
  'le',
  'les',
  'et',
  'en',
  'au',
  'aux',
  'à',
  'sur',
  'sous',
};

String _titleCase(String word, {required bool isFirst}) {
  final lower = word.toLowerCase();
  if (!isFirst && _lowercaseWords.contains(lower)) return lower;
  // Élision : « D'ALEMBERT » → « d'Alembert », « L'YVETTE » → « l'Yvette ».
  final elision = RegExp(r"^([dl])['’](.+)$").firstMatch(lower);
  if (elision != null) {
    final article = isFirst
        ? elision.group(1)!.toUpperCase()
        : elision.group(1)!;
    return "$article'${_capitalizeParts(elision.group(2)!)}";
  }
  return _capitalizeParts(lower);
}

/// Capitalise chaque partie d'un mot composé (« saint-antoine »).
String _capitalizeParts(String lower) => lower
    .split('-')
    .map(
      (part) => part.isEmpty ? part : part[0].toUpperCase() + part.substring(1),
    )
    .join('-');
