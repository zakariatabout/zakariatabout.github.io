import '../l10n/l10n.dart';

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
  'PAS': 'Passage',
  'CHEM': 'Chemin',
  'CHAU': 'Chaussée',
  'PTE': 'Porte',
  'SEN': 'Sente',
};

/// Abréviations reconnues où qu'elles soient dans le nom.
const _inlineAbbreviations = <String, String>{
  'FBG': 'Faubourg',
  'FG': 'Faubourg',
  'ST': 'Saint',
  'STE': 'Sainte',
};

/// Accents que les inventaires en capitales ne portent pas : les mots des
/// parkings publics de Paris, et les plus courants des noms de rue.
const _accentedWords = <String, String>{
  'alesia': 'Alésia',
  'ampere': 'Ampère',
  'andre': 'André',
  'asnieres': 'Asnières',
  'bibliotheque': 'Bibliothèque',
  'cevennes': 'Cévennes',
  'charlety': 'Charléty',
  'chateau': 'Château',
  'cite': 'Cité',
  'citroen': 'Citroën',
  'college': 'Collège',
  'damremont': 'Damrémont',
  'eglise': 'Église',
  'elysees': 'Élysées',
  'etoile': 'Étoile',
  'francois': 'François',
  'fremicourt': 'Frémicourt',
  'general': 'Général',
  'hotel': 'Hôtel',
  'ile': 'Île',
  'lariboisiere': 'Lariboisière',
  'marche': 'Marché',
  'mediterranee': 'Méditerranée',
  'odeon': 'Odéon',
  'opera': 'Opéra',
  'orleans': 'Orléans',
  'peres': 'Pères',
  'pres': 'Prés',
  'recollets': 'Récollets',
  'republique': 'République',
  'sebastopol': 'Sébastopol',
  'sevres': 'Sèvres',
  'theatre': 'Théâtre',
  'universite': 'Université',
  'vehicules': 'Véhicules',
  'velostation': 'Vélostation',
  'vendome': 'Vendôme',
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
  // « HENRI IV », « 19EME », « FRANCOIS 1ER ».
  if (RegExp(r'^[ivx]{2,}$').hasMatch(lower)) return word;
  final ordinal = RegExp(r'^(\d+)(er|e|eme|ème)$').firstMatch(lower);
  if (ordinal != null) {
    return '${ordinal[1]}${ordinal[2] == 'er' ? 'er' : 'e'}';
  }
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

/// Capitalise chaque partie d'un mot composé (« saint-antoine »), et rend ses
/// accents à celles qu'on connaît.
String _capitalizeParts(String lower) =>
    lower.replaceAllMapped(RegExp('[^-()]+'), (match) {
      final part = match[0]!;
      return _accentedWords[part] ?? part[0].toUpperCase() + part.substring(1);
    });

/// Enseigne écrite en capitales (« SHIBUYA FLAG PARKING », « LAZ PARKING »),
/// sans crier : les sigles, courts ou sans voyelle, restent tels quels.
String calmCapitals(String raw) {
  if (raw != raw.toUpperCase() || !raw.contains(' ')) return raw;
  return raw.replaceAllMapped(RegExp(r'\p{L}+', unicode: true), (match) {
    final word = match[0]!;
    final isAcronym =
        word.length < 4 ||
        !word.toLowerCase().contains(RegExp('[aeiouyàâéèêëîïôöùûü]'));
    return isAcronym ? word : word[0] + word.substring(1).toLowerCase();
  });
}

/// « Indigo » devient « Parking Indigo » ; « NCP Car Park » et « Parkhaus
/// Mitte » le disent déjà, dans leur langue.
String withParkingWord(String name) =>
    _parkingWord.hasMatch(name) ? name : tr('Parking {name}', {'name': name});

final _parkingWord = RegExp(
  'car ?park|parking|garage|parc relais|parkhaus|parkplatz|parkade|parkeer|'
  'parkering|parcheggi|aparcamiento|estacionamiento|estacionamento',
  caseSensitive: false,
);

/// Nom de parking prêt à afficher : « PORTE D ORLEANS », tel que la Ville le
/// publie, devient « Parking Porte d'Orléans ». Un nom déjà en casse normale
/// n'est pas touché.
String prettyGarageName(String raw) {
  if (raw != raw.toUpperCase() || !raw.contains(RegExp('[A-Z]'))) return raw;
  final name = prettyStreetName(
    raw
        // Le « 17 EME » de la source.
        .replaceAllMapped(RegExp(r'\b(\d+) EME\b'), (match) => '${match[1]}EME')
        // Apostrophes perdues : « GARE DE L EST », « JOUFFROY D ABBANS ».
        .replaceAllMapped(
          RegExp(r"(?<=\s)([DL]) (?=[A-Z])"),
          (match) => "${match[1]}'",
        ),
  );
  return name.startsWith(RegExp('Parking|Parc |Garage |Vélostation'))
      ? name
      : 'Parking $name';
}
