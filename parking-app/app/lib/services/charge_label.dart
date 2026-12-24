import '../l10n/l10n.dart';

/// Tarif tel que la source l'écrit (« 3 EUR/hour »), rendu lisible sans rien
/// convertir : montants et monnaie restent ceux de la source. Seules les
/// unités de temps sont traduites, et la monnaie, écrite par son symbole quand
/// il ne prête pas à confusion, se place comme la langue le veut.
String chargeLabel(String raw) {
  var text = raw
      .trim()
      .replaceAll(RegExp(r'\s*;\s*'), ' · ')
      .replaceAll(r'US$', r'$');
  // « 1.20 EUR/30 minutes » → « 1.20 EUR les 30 min ».
  text = text.replaceAllMapped(_per, (match) {
    final unit = _unit(match.group(2)!);
    final count = match.group(1);
    return count == null
        ? '/$unit'
        : ' ${tr('les {count}\u00A0{unit}', {'count': count, 'unit': unit})}';
  });
  final point = grammar.decimalPoint;
  text = text
      // « 1.200 » n'a pas de décimales : ce point-là sépare les milliers.
      .replaceAllMapped(
        _thousands,
        (m) => '${m[1]}${point == '.' ? ',' : '.'}${m[2]}',
      )
      .replaceAllMapped(_decimal, (m) => '${m[1]}$point${m[2]}')
      .replaceAllMapped(_code, (m) => _symbols[m[0]]!);
  text = grammar.writesSymbolFirst
      // « 1.50 € - 7.00 € » → « €1.50 - €7.00 ».
      ? text
            .replaceAllMapped(_trailingSymbol, (m) => '${m[2]}${m[1]}')
            .replaceAllMapped(RegExp('($_sign) (?=\\d)'), (m) => m[1]!)
      // « $1,50 - $7,00 » → « 1,50 $ à 7 $ ».
      : text.replaceAllMapped(_leadingSymbol, (m) => '${m[2]} ${m[1]}');
  final range = appLanguage == AppLanguage.french ? ' à ' : '–';
  return text
      .replaceAll(RegExp('${RegExp.escape(point)}00(?!\\d)'), '')
      .replaceAll(
        RegExp('(?<=[\\d$_signs])\\s*[-–]\\s*(?=(?:$_sign)?\\d)'),
        range,
      )
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      // Un montant ne quitte ni sa monnaie ni son unité en fin de ligne.
      .replaceAllMapped(_amount, (m) => '${m[1]}\u00A0');
}

/// « $1.50 /h », « 0.85 EUR/15 min » : un prix au temps passé, sa monnaie
/// écrite par son symbole quand il ne désigne qu'elle. Null pour tout ce qui
/// ne se calcule pas sûrement : un intervalle, plusieurs paliers, un forfait à
/// la journée.
({double amount, String currency, int minutes})? timedRate(String raw) {
  final match = _timedRate.firstMatch(raw.replaceAll(r'US$', r'$'));
  if (match == null) return null;
  final [before, amount, after, count, unit] = match.groups([1, 2, 3, 4, 5]);
  final currency = before ?? after;
  if (currency == null || before != null && after != null) return null;
  final value = double.parse(amount!.replaceAll(',', '.'));
  final minutes =
      int.parse(count ?? '1') * (unit!.toLowerCase().startsWith('m') ? 1 : 60);
  return value <= 0 || minutes == 0
      ? null
      : (
          amount: value,
          currency: _symbols[currency] ?? currency,
          minutes: minutes,
        );
}

final _timedRate = RegExp(
  '^\\s*($_sign|[A-Z]{3})?\\s*(\\d+(?:[.,]\\d{1,2})?)\\s*($_sign|[A-Z]{3})?'
  r'\s*(?:/|\bper\b)\s*(\d+)?\s*'
  r'(hours?|hrs?|h|minutes?|mins?)\s*$',
);

final _per = RegExp(
  r'\s*(?:/|\bper\b)\s*(\d+)?\s*'
  r'(hours?|hrs?|h|minutes?|mins?|days?|d|weeks?|months?)\b',
  caseSensitive: false,
);

final _decimal = RegExp(r'(\d+)\.(\d{1,2})(?!\d)');
final _thousands = RegExp(r'(\d)\.(\d{3})(?!\d)');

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

/// Avec les lettres qui disent de quel dollar il s'agit : « HK$ ».
const _sign = '(?:[A-Z]{1,2})?[$_signs]';

final _leadingSymbol = RegExp('($_sign)\\s?(\\d+(?:[.,]\\d+)*)');
final _trailingSymbol = RegExp('(\\d+(?:[.,]\\d+)*)\\s?($_sign)');

final _amount = RegExp('(\\d) (?=$_sign|[A-Z]{3}\\b)');

String _unit(String word) => switch (word.toLowerCase()) {
  final unit when unit.startsWith('min') => 'min',
  final unit when unit.startsWith('mon') => tr('mois'),
  final unit when unit.startsWith('d') => tr('jour'),
  final unit when unit.startsWith('w') => tr('semaine'),
  _ => grammar.hourUnit,
};
