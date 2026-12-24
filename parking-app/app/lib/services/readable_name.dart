/// Noms du monde entier, dans l'écriture que l'écran, la voix et le
/// conducteur savent lire.
library;

import '../l10n/l10n.dart';

/// Lettres et signes qui ne sont pas de notre alphabet. Chiffres, ponctuation
/// et signes communs à toutes les écritures n'en font pas partie.
final _foreign = RegExp(
  r'(?:(?!\p{Script=Latin}|\p{Script=Common}|\p{Script=Inherited})[\p{L}\p{M}])+',
  unicode: true,
);

final _latinLetters = RegExp(r'\p{Script=Latin}', unicode: true);
final _arabicLetters = RegExp(r'\p{Script=Arabic}', unicode: true);

/// Vrai si [text] contient une autre écriture que la nôtre : la voix ne
/// saurait pas le lire.
bool hasForeignScript(String text) => _foreign.hasMatch(text);

/// Partie de [name] écrite dans notre alphabet : « 砵典乍街 Pottinger Street »
/// → « Pottinger Street ». Null si elle manque ou ne nomme rien à elle seule
/// (« JR渋谷駅 »).
String? latinPart(String? name) {
  if (name == null || !hasForeignScript(name)) return name;
  var best = '';
  var most = 0;
  for (final piece in name.split(_foreign)) {
    final letters = _latinLetters.allMatches(piece).length;
    if (letters > most) {
      most = letters;
      best = piece;
    }
  }
  if (most < 4) return null;
  // Restes de la coupe : « Soi 11 ( », « / Rue X », « Dogenzaka) ».
  best = best
      .replaceFirst(RegExp(r'^[^\p{L}\p{N}]+', unicode: true), '')
      .replaceFirst(RegExp(r'[\s(\[/,;:·–—-]+$'), '');
  return best.contains('(') ? best : best.replaceAll(RegExp(r'\)+$'), '');
}

/// Nom d'un objet OpenStreetMap : celui de la plaque de rue, dans notre
/// alphabet dès qu'il en existe une version, sinon dans l'écriture du pays.
///
/// [key] vaut `name`, ou `operator` pour un exploitant.
String? readableTag(Map<String, String> tags, [String key = 'name']) {
  String? tag(String name) {
    final value = tags[name]?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  final local = tag(key);
  final own = tag('$key:${appLanguage.code}');
  // Bruxelles : « Rue Neuve - Nieuwstraat » contient déjà son nom français.
  if (own != null && (local == null || local.contains(own))) return own;
  final latin = latinPart(local);
  if (latin != null) return latin;
  if (local == null) return null;
  // Au Maghreb et au Liban, la plaque est en arabe et en français ; dans le
  // Golfe, en arabe et en anglais. Ailleurs, à Tokyo ou à Kiev, le nom français
  // n'est qu'une traduction : la plaque porte le nom anglais ou romanisé.
  final french = _arabicLetters.hasMatch(local) ? tag('$key:fr') : null;
  final romanized = RegExp('^$key:[a-z]+[-_](?:Latn|rm)');
  return (appLanguage == AppLanguage.french ? french : null) ??
      tag('$key:en') ??
      french ??
      tag('int_$key') ??
      tags.entries
          .where((entry) => romanized.hasMatch(entry.key))
          .map((entry) => entry.value.trim())
          .where((value) => value.isNotEmpty)
          .firstOrNull ??
      own ??
      tag('$key:fr') ??
      local;
}
