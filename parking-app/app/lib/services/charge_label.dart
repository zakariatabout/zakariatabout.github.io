import 'dart:math' as math;

import '../l10n/l10n.dart';

/// Tarif tel que la source l'écrit (« 3 EUR/hour »), rendu lisible sans rien
/// convertir : montants et monnaie restent ceux de la source. Seules les
/// unités de temps sont traduites, et la monnaie, écrite par son symbole quand
/// il ne prête pas à confusion, se place comme la langue le veut.
///
/// Ce qui infléchit un tarif officiel se lit à part, par [chargeNote].
String chargeLabel(String raw) {
  var text = _split(
    raw,
  ).price.trim().replaceAll(RegExp(r'\s*;\s*'), ' · ').replaceAll(r'US$', r'$');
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

/// Un prix au temps passé : « $1.50 /h », « 0.85 EUR/15 min ».
///
/// Les règles officielles y ajoutent, après « ; », ce qui l'infléchit : des
/// minutes gratuites (« 15 minutes free »), un plafond (« max $13.75 »), ou le
/// prix de séjours entiers quand il monte avec la durée (« 3 h €4.00 »).
class TimedRate {
  const TimedRate({
    required this.amount,
    required this.currency,
    required this.minutes,
    this.freeMinutes = 0,
    this.cap,
    this.tiers = const {},
  });

  /// Ce que coûtent [minutes].
  final double amount;

  /// Symbole de la monnaie quand il ne désigne qu'elle, sinon son code.
  final String currency;
  final int minutes;
  final int freeMinutes;
  final double? cap;

  /// Prix de séjours entiers, par durée en minutes, du plus court au plus long.
  final Map<int, double> tiers;

  /// Prix de [stay] minutes ; null si la ville ne le dit pas : rien ne
  /// s'interpole entre deux paliers, ni autour de minutes gratuites.
  double? priceOf(int stay) {
    if (stay <= freeMinutes) return 0;
    if (tiers[stay] case final price?) return price;
    if (freeMinutes > 0) return null;
    double linear(int span) => amount * span / minutes;
    if (tiers.isNotEmpty) {
      // Le prix de l'heure vaut jusqu'au dernier palier qui le suit.
      final steady = tiers.entries
          .takeWhile((tier) => (tier.value - linear(tier.key)).abs() < 0.005)
          .lastOrNull;
      return stay <= (steady?.key ?? 0) ? linear(stay) : null;
    }
    return math.min(linear(stay), cap ?? double.infinity);
  }
}

/// Le tarif que dit [raw] ; null pour tout ce qui ne se calcule pas sûrement :
/// un intervalle, un forfait à la journée, une condition.
TimedRate? timedRate(String raw) {
  final (:price, :terms) = _split(raw);
  final match = _timedRate.firstMatch(price.replaceAll(r'US$', r'$'));
  if (match == null) return null;
  final [before, amount, after, count, unit] = match.groups([1, 2, 3, 4, 5]);
  final currency = before ?? after;
  if (currency == null || before != null && after != null) return null;
  final value = double.parse(amount!.replaceAll(',', '.'));
  final minutes =
      int.parse(count ?? '1') * (unit!.toLowerCase().startsWith('m') ? 1 : 60);
  if (value <= 0 || minutes == 0) return null;
  return TimedRate(
    amount: value,
    currency: _symbols[currency] ?? currency,
    minutes: minutes,
    freeMinutes: terms.map((term) => term.freeMinutes ?? 0).fold(0, math.max),
    cap: terms.where((term) => term.isMost).firstOrNull?.amount,
    tiers: {
      for (final term in terms)
        if (term.hours case final hours?) hours * 60: term.amount,
    },
  );
}

/// Ce qui infléchit le prix [raw], en clair : « 15 min gratuites, 1 h : 1 €,
/// 2 h : 2 €, 30 € au plus » ; null si rien ne l'infléchit.
String? chargeNote(String raw) {
  final notes = [
    for (final term in _split(raw).terms)
      if (term.freeMinutes case final minutes?)
        tr('{stay} gratuites', {'stay': grammar.duration(minutes)})
      else if (term.hours case final hours?)
        tr('{stay}\u00A0: {offers}', {
          'stay': grammar.duration(hours * 60),
          'offers': chargeLabel(term.money),
        })
      else
        tr('{stay} au plus', {'stay': chargeLabel(term.money)}),
  ];
  return notes.isEmpty ? null : notes.join(', ');
}

/// Ce qui infléchit un prix : des minutes gratuites, le prix d'un séjour de
/// quelques heures, ou, sans l'un ni l'autre, un plafond.
typedef _PriceTerm = ({
  int? freeMinutes,
  int? hours,
  bool isMost,
  String money,
  double amount,
});

/// Sépare un prix de ce qui l'infléchit. Un ajout inconnu laisse le texte
/// entier : la source a voulu dire autre chose.
({String price, List<_PriceTerm> terms}) _split(String raw) {
  final [price, ...others] = raw.split('; ');
  final terms = <_PriceTerm>[];
  for (final other in others) {
    final match = _priceTerm.firstMatch(other);
    if (match == null) return (price: raw, terms: const []);
    terms.add((
      freeMinutes: int.tryParse(match[1] ?? ''),
      hours: int.tryParse(match[2] ?? ''),
      isMost: match[3] != null,
      money: match[4] ?? '',
      amount: double.parse(match[5] ?? '0'),
    ));
  }
  return (price: price, terms: terms);
}

final _priceTerm = RegExp(
  r'^(?:(\d+) minutes free|(?:(\d+) h|(max)) '
  '((?:$_sign)?(\\d+(?:\\.\\d{1,2})?)(?: [A-Z]{3})?))\$',
);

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
