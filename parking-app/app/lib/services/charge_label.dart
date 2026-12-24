/// Tarif tel que la source l'écrit (« 3 EUR/hour »), rendu lisible sans rien
/// convertir : montants et monnaie restent ceux de la source. Seules les
/// unités de temps sont traduites, et la monnaie, écrite par son symbole quand
/// il ne prête pas à confusion, passe derrière le montant.
String chargeLabel(String raw) {
  var text = raw.trim().replaceAll(RegExp(r'\s*;\s*'), ' · ');
  // « 1.20 EUR/30 minutes » → « 1.20 EUR les 30 min ».
  text = text.replaceAllMapped(_per, (match) {
    final unit = _unit(match.group(2)!);
    final count = match.group(1);
    return count == null ? '/$unit' : ' les $count $unit';
  });
  // Virgule décimale, sauf pour « 1.200 » : ce point-là sépare les milliers.
  return text
      .replaceAllMapped(_decimal, (m) => '${m[1]},${m[2]}')
      .replaceAllMapped(_code, (m) => _symbols[m[0]]!)
      // « $1,50 - $7,00 » → « 1,50 $ à 7 $ ».
      .replaceAllMapped(_leadingSymbol, (m) => '${m[2]} ${m[1]}')
      .replaceAll(RegExp(r',00(?!\d)'), '')
      .replaceAll(RegExp('(?<=[$_signs])\\s*[-–]\\s*(?=\\d)'), ' à ')
      .replaceAll(RegExp(r'\s+'), ' ')
      // Un montant ne quitte ni sa monnaie ni son unité en fin de ligne.
      .replaceAllMapped(_amount, (m) => '${m[1]}\u00A0');
}

final _per = RegExp(
  r'\s*(?:/|\bper\b)\s*(\d+)?\s*'
  r'(hours?|hrs?|h|minutes?|mins?|days?|d|weeks?|months?)\b',
  caseSensitive: false,
);

final _decimal = RegExp(r'(\d+)\.(\d{1,2})(?!\d)');

/// Codes dont le symbole ne désigne qu'une monnaie. Les dollars autres que
/// l'américain gardent leur code.
const _symbols = {
  'EUR': '€',
  'GBP': '£',
  'USD': r'$',
  'JPY': '¥',
  'INR': '₹',
  'KRW': '₩',
  'TRY': '₺',
  'UAH': '₴',
  'ILS': '₪',
  'VND': '₫',
};

final _code = RegExp('\\b(?:${_symbols.keys.join('|')})\\b');

const _signs = r'$€£¥₹₩₺₴₪₫';

final _leadingSymbol = RegExp('([$_signs])\\s?(\\d+(?:[.,]\\d+)*)');

final _amount = RegExp(
  '(\\d) (?=[$_signs]|(?:[A-Z]{3}|min|h|jours?|semaines?|mois)\\b)',
);

String _unit(String word) => switch (word.toLowerCase()) {
  final unit when unit.startsWith('min') => 'min',
  final unit when unit.startsWith('mon') => 'mois',
  final unit when unit.startsWith('d') => 'jour',
  final unit when unit.startsWith('w') => 'semaine',
  _ => 'h',
};
