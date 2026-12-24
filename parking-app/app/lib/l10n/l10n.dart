/// Textes de l'app, dans la langue du conducteur.
///
/// Le français est la langue du code : chaque phrase s'écrit telle quelle dans
/// `tr('…')`, et les autres langues la retrouvent dans leur catalogue. Un test
/// relit tout le code et refuse une phrase qui manque à une langue.
library;

import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'country_names.dart';
import 'distance.dart';
import 'grammar.dart';
import 'texts_de.dart';
import 'texts_en.dart';
import 'texts_en_gb.dart';
import 'texts_es.dart';
import 'texts_es_419.dart';
import 'texts_it.dart';
import 'texts_pt.dart';

export 'distance.dart';
export 'grammar.dart';
export 'own_names.dart';

/// Langues de l'écran et de la voix.
enum AppLanguage {
  french('fr', 'FR', 'Français', FrenchGrammar(), {}),
  english(
    'en',
    'US',
    'English',
    EnglishGrammar(),
    englishTexts,
    home: {'US', 'CA', 'PH', 'PR'},
    abroad: britishTexts,
  ),
  spanish(
    'es',
    'ES',
    'Español',
    SpanishGrammar(),
    spanishTexts,
    home: {'ES'},
    abroad: latinAmericanTexts,
  ),
  german('de', 'DE', 'Deutsch', GermanGrammar(), germanTexts),
  italian('it', 'IT', 'Italiano', ItalianGrammar(), italianTexts),
  portuguese('pt', 'BR', 'Português', PortugueseGrammar(), portugueseTexts);

  const AppLanguage(
    this.code,
    this.region,
    this.label,
    this.grammar,
    this.texts, {
    this.home = const {},
    this.abroad = const {},
  });

  /// Code ISO 639-1.
  final String code;

  /// Pays dont la voix prend l'accent quand le téléphone n'en dit rien.
  final String region;

  /// Son nom, tel que ses lecteurs l'écrivent.
  final String label;
  final Grammar grammar;
  final Map<String, String> texts;

  /// Pays qui parlent comme [texts] ; les autres prennent d'abord leurs mots
  /// dans [abroad] : « car park » à Londres, « estacionar » à Mexico.
  final Set<String> home;
  final Map<String, String> abroad;

  /// [french] comme on le dit dans le pays [region].
  String? textIn(String region, String french) =>
      (home.contains(region) ? null : abroad[french]) ?? texts[french];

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
String? _region;

/// Langue en cours.
AppLanguage get appLanguage => _language;

/// Pays où l'on parle la langue en cours comme le propriétaire du téléphone :
/// un téléphone britannique attend l'anglais de Londres.
String get appRegion => _region ?? _language.region;

/// Règles de la langue en cours : heures, prix, distances, manœuvres.
Grammar get grammar => _language.grammar;

/// Change de langue. Ce qui est déjà à l'écran la prend en se redessinant.
void useLanguage(AppLanguage language, {String? region}) {
  _language = language;
  _region = region;
}

/// Règle d'un coup ce que le téléphone dit de son propriétaire : sa langue, ses
/// unités, son horloge. Vrai si l'une d'elles a changé.
bool useHabitsOf(
  List<Locale> locales, {
  required bool isTwentyFourHours,
  AppLanguage? language,
  DistanceUnits? units,
}) {
  final before = (_language, _region, distanceUnits, usesTwelveHours);
  final chosen = language ?? AppLanguage.matching(locales);
  useLanguage(
    chosen,
    region: locales
        .where((locale) => locale.languageCode == chosen.code)
        .map((locale) => locale.countryCode)
        .nonNulls
        .firstOrNull,
  );
  distanceUnits = units ?? DistanceUnits.of(locales.firstOrNull?.countryCode);
  usesTwelveHours = !isTwentyFourHours;
  return before != (_language, _region, distanceUnits, usesTwelveHours);
}

/// Nom du pays [code] (ISO 3166-1) dans la langue en cours.
String? countryName(String? code) =>
    countryNames[_language.code]?[code?.toUpperCase()];

/// Phrases demandées et absentes du catalogue de leur langue.
@visibleForTesting
final Set<String> missingTexts = {};

final _hole = RegExp(r'\{(\w+)\}');

/// [french] dans la langue en cours, où `{nom}` laisse place à `values['nom']`.
String tr(String french, [Map<String, Object?> values = const {}]) {
  assert(
    _hole.allMatches(french).every((hole) => values.containsKey(hole[1])),
    'Il manque une valeur à « $french »\u00A0: $values',
  );
  var text = french;
  if (_language != AppLanguage.french) {
    final found = _language.textIn(appRegion, french);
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
