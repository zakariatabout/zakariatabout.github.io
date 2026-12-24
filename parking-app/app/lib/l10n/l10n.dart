/// Textes de l'app, dans la langue du conducteur.
///
/// Le français est la langue du code : chaque phrase s'écrit telle quelle dans
/// `tr('…')`, et les autres langues la retrouvent dans leur catalogue. Un test
/// relit tout le code et refuse une phrase qui manque à une langue.
library;

import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'distance.dart';
import 'grammar.dart';
import 'texts_de.dart';
import 'texts_en.dart';
import 'texts_es.dart';
import 'texts_it.dart';
import 'texts_pt.dart';

export 'distance.dart';
export 'grammar.dart';
export 'own_names.dart';

/// Langues de l'écran et de la voix.
enum AppLanguage {
  french('fr', 'Français', FrenchGrammar(), {}),
  english('en', 'English', EnglishGrammar(), englishTexts),
  spanish('es', 'Español', SpanishGrammar(), spanishTexts),
  german('de', 'Deutsch', GermanGrammar(), germanTexts),
  italian('it', 'Italiano', ItalianGrammar(), italianTexts),
  portuguese('pt', 'Português', PortugueseGrammar(), portugueseTexts);

  const AppLanguage(this.code, this.label, this.grammar, this.texts);

  /// Code ISO 639-1.
  final String code;

  /// Son nom, tel que ses lecteurs l'écrivent.
  final String label;
  final Grammar grammar;
  final Map<String, String> texts;

  static AppLanguage? withCode(String? code) =>
      values.where((language) => language.code == code).firstOrNull;

  /// La première langue du téléphone que l'app parle ; l'anglais, le plus
  /// souvent lu en voyage, pour toutes les autres.
  static AppLanguage matching(Iterable<Locale> locales) =>
      locales
          .map((locale) => withCode(locale.languageCode))
          .nonNulls
          .firstOrNull ??
      english;
}

AppLanguage _language = AppLanguage.french;

/// Langue en cours.
AppLanguage get appLanguage => _language;

/// Règles de la langue en cours : heures, prix, distances, manœuvres.
Grammar get grammar => _language.grammar;

/// Change de langue. Ce qui est déjà à l'écran la prend en se redessinant.
void useLanguage(AppLanguage language) => _language = language;

/// Règle d'un coup ce que le téléphone dit de son propriétaire : sa langue, ses
/// unités, son horloge.
void useHabitsOf(
  List<Locale> locales, {
  required bool isTwentyFourHours,
  AppLanguage? language,
  DistanceUnits? units,
}) {
  _language = language ?? AppLanguage.matching(locales);
  distanceUnits = units ?? DistanceUnits.of(locales.firstOrNull?.countryCode);
  usesTwelveHours = !isTwentyFourHours;
}

/// Phrases demandées et absentes du catalogue de leur langue.
@visibleForTesting
final Set<String> missingTexts = {};

final _hole = RegExp(r'\{(\w+)\}');

/// [french] dans la langue en cours, où `{nom}` laisse place à `values['nom']`.
String tr(String french, [Map<String, Object?> values = const {}]) {
  var text = french;
  if (_language != AppLanguage.french) {
    final found = _language.texts[french];
    if (found == null) {
      assert(() {
        missingTexts.add('${_language.code}: $french');
        return true;
      }());
    } else {
      text = found;
    }
  }
  if (values.isEmpty) return text;
  return text.replaceAllMapped(
    _hole,
    (hole) => values.containsKey(hole[1]) ? '${values[hole[1]]}' : hole[0]!,
  );
}

/// « 1 rue », « 3 rues » : la forme que [count] demande, où `{count}` est écrit
/// en chiffres.
String trCount(
  int count,
  String one,
  String other, [
  Map<String, Object?> values = const {},
]) => tr(grammar.isOne(count) ? one : other, {'count': count, ...values});

/// « Jusqu’à 20 h » : [text] en tête de phrase.
String capitalized(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
