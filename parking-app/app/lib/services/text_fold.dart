/// Comparaison de textes saisis et publiés : sans casse, sans accents, sans
/// ponctuation. « L’Haÿ-les-Roses », « l'hay les roses » et « L HAY LES
/// ROSES » deviennent identiques.
library;

// Lettres latines accentuées et leur lettre de base, alignées une à une
// (décomposition Unicode NFD, plus ø, ł, đ, ı… qui ne se décomposent pas).
const String _accented =
    'àáâãäåçèéêëìíîïðñòóôõöøùúûüýÿāăąćĉċčďđēĕėęěĝğġģĥħĩīĭįıĵķĸĺļľłńņňŋōŏőŕŗř'
    'śŝşšţťŧũūŭůűųŵŷźżžƒơưǎǐǒǔǖǘǚǜǟǡǧǩǫǭǰǵǹǻȁȃȅȇȉȋȍȏȑȓȕȗșțȟȧȩȫȭȯȱȳəḁḃḅḇḉḋḍḏ'
    'ḑḓḕḗḙḛḝḟḡḣḥḧḩḫḭḯḱḳḵḷḹḻḽḿṁṃṅṇṉṋṍṏṑṓṕṗṙṛṝṟṡṣṥṧṩṫṭṯṱṳṵṷṹṻṽṿẁẃẅẇẉẋẍẏẑẓẕẖẗẘ'
    'ẙạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ';
const String _plain =
    'aaaaaaceeeeiiiidnoooooouuuuyyaaaccccddeeeeegggghhiiiiijkkllllnnnnooorrr'
    'sssstttuuuuuuwyzzzfouaiouuuuuaagkoojgnaaaeeiioorruusthaeooooyeabbbcddd'
    'ddeeeeefghhhhhiikkkllllmmmnnnnoooopprrrrsssssttttuuuuuvvwwwwwxxyzzzhtw'
    'yaaaaaaaaaaaaeeeeeeeeiioooooooooooouuuuuuuyyyy';

const Map<int, String> _expansions = {
  0x00DF: 'ss', // ß
  0x00E6: 'ae', // æ
  0x00FE: 'th', // þ
  0x0133: 'ij', // ĳ
  0x0153: 'oe', // œ
};

final Map<int, int> _bases = {
  for (var index = 0; index < _accented.length; index++)
    _accented.codeUnitAt(index): _plain.codeUnitAt(index),
};

/// Minuscules sans accents ; toute ponctuation devient une espace simple.
String foldText(String value) {
  final buffer = StringBuffer();
  var gap = false;
  for (final unit in value.toLowerCase().codeUnits) {
    if (unit >= 0x0300 && unit <= 0x036F) continue; // accents combinants
    if (!_isWordUnit(unit)) {
      gap = true;
      continue;
    }
    if (gap && buffer.isNotEmpty) buffer.writeCharCode(0x20);
    gap = false;
    final expansion = _expansions[unit];
    if (expansion != null) {
      buffer.write(expansion);
    } else {
      buffer.writeCharCode(_bases[unit] ?? unit);
    }
  }
  return buffer.toString();
}

/// Mots de [foldText] ; vide si le texte ne contient ni lettre ni chiffre.
List<String> foldedWords(String value) {
  final folded = foldText(value);
  return folded.isEmpty ? const [] : folded.split(' ');
}

/// Vrai si chaque mot de [query] figure dans [candidate]. Le dernier peut
/// n'être que commencé (« rue de riv » trouve « Rue de Rivoli »).
bool containsAllWords(List<String> query, List<String> candidate) {
  if (query.isEmpty) return false;
  final words = candidate.toSet();
  for (var index = 0; index < query.length; index++) {
    final word = query[index];
    if (words.contains(word)) continue;
    if (index == query.length - 1 &&
        words.any((candidateWord) => candidateWord.startsWith(word))) {
      continue;
    }
    return false;
  }
  return true;
}

bool _isWordUnit(int unit) {
  if (unit < 0x80) {
    return (unit >= 0x30 && unit <= 0x39) || (unit >= 0x61 && unit <= 0x7A);
  }
  // Signes de Latin-1 (guillemets, degrés, symboles), × et ÷.
  if (unit < 0xC0) return unit == 0xAA || unit == 0xBA || unit == 0xB5;
  if (unit == 0xD7 || unit == 0xF7) return false;
  // Apostrophes modificatives (ʻ ʼ), ponctuation générale, monnaies, flèches
  // et ponctuation idéographique.
  if (unit >= 0x02B0 && unit <= 0x02FF) return false;
  if (unit >= 0x2000 && unit <= 0x2BFF) return false;
  if (unit >= 0x3000 && unit <= 0x3004) return false;
  if (unit >= 0x3008 && unit <= 0x3020) return false;
  if (unit >= 0xFF00 && unit <= 0xFF0F) return false;
  return true;
}
