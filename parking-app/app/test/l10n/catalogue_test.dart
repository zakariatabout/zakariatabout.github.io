import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/l10n/l10n.dart';

import '../support/catalogue.dart';

/// Un nombre et son unité que rien n'empêche de se séparer.
final _glued = RegExp(r'(\d|\}) (min|km|m|h|%|€)(?!\p{L})', unicode: true);

/// Chaque phrase du code existe dans chaque langue, avec ses trous, et rien
/// d'inutile ne traîne dans un catalogue.
void main() {
  final asked = textsInCode();
  final foreign = AppLanguage.values.where((it) => it != AppLanguage.french);

  test('le code demande bien ses phrases au catalogue', () {
    expect(asked.length, greaterThan(800));
    expect(asked, contains('Où voulez-vous vous garer\u00A0?'));
    expect(asked, contains('{count} rues où se garer'));
  });

  for (final language in foreign) {
    group(language.label, () {
      test('aucune phrase ne manque', () {
        final missing = [
          for (final text in asked.keys)
            if (!language.texts.containsKey(text)) text,
        ];
        expect(missing, isEmpty);
      });

      test('aucune phrase ne sert plus à rien', () {
        final useless = [
          for (final text in {...language.texts.keys, ...language.abroad.keys})
            if (!asked.containsKey(text)) text,
        ];
        expect(useless, isEmpty);
      });

      test('chaque pays reçoit les mêmes trous, bien ponctués', () {
        for (final MapEntry(key: french, value: text) in [
          ...language.texts.entries,
          ...language.abroad.entries,
        ]) {
          expect(holesOf(text), holesOf(french), reason: text);
          expect(text, isNot(matches(RegExp('[\'"]'))), reason: text);
          expect(
            text,
            isNot(matches(RegExp('\u00A0[:;?!»]|«\u00A0'))),
            reason: 'Espace à la française\u00A0: $text',
          );
          expect(
            text,
            isNot(matches(_glued)),
            reason: 'Le nombre peut quitter son unité\u00A0: $text',
          );
          // Un morceau de phrase garde l'espace qui le relie au reste.
          expect(
            text.startsWith(' ') || text.startsWith(':'),
            french.startsWith(' '),
            reason: text,
          );
          expect(text, isNot(endsWith(' ')));
          // En allemand, « Min. » s'écrit avec son point.
          final isAbbreviation = text.endsWith('\u00A0Min.');
          expect(
            text.endsWith('.') && !isAbbreviation,
            french.endsWith('.'),
            reason: text,
          );
        }
      });

      test('rien n’est resté en français', () {
        final accents = RegExp('[éèêëàâîïôùûç]', caseSensitive: false);
        // Noms de lieux et de jeux de données, écrits comme à la source.
        final quoted = RegExp('«[^»]*»|“[^”]*”|„[^“]*“');
        final same = [
          for (final MapEntry(key: french, value: text)
              in language.texts.entries)
            if (text == french &&
                accents.hasMatch(french.replaceAll(quoted, '')))
              text,
        ];
        expect(same, isEmpty);
      });
    });
  }

  test('un mot d’ailleurs remplace une phrase que tous comprennent', () {
    for (final language in foreign) {
      for (final MapEntry(key: french, value: text)
          in language.abroad.entries) {
        expect(text, isNot(language.texts[french]), reason: text);
      }
    }
  });

  test('l’anglais de Londres, l’espagnol de Mexico', () {
    String garages() => tr('Parkings');
    useLanguage(AppLanguage.english);
    expect(garages(), 'Garages');
    useLanguage(AppLanguage.english, region: 'GB');
    expect(garages(), 'Car parks');
    useLanguage(AppLanguage.english, region: 'CA');
    expect(garages(), 'Garages');
    useLanguage(AppLanguage.spanish);
    expect(garages(), 'Aparcamientos');
    useLanguage(AppLanguage.spanish, region: 'MX');
    expect(garages(), 'Estacionamientos');
  });
}
