import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/services/text_fold.dart';

void main() {
  test('casse, accents et ponctuation ne comptent pas', () {
    expect(foldText("L’Haÿ-les-Roses"), "l hay les roses");
    expect(foldText("l'hay les roses"), foldText("L’HAŸ-LES-ROSES"));
    expect(foldText('  Straße des 17. Juni '), 'strasse des 17 juni');
    expect(foldText('Plaza de España'), 'plaza de espana');
    expect(foldText('Øresund, Łódź, İstanbul'), 'oresund lodz istanbul');
    expect(foldText('Thành phố Hồ Chí Minh'), 'thanh pho ho chi minh');
    expect(foldText('Cœur Défense'), 'coeur defense');
    expect(foldText('Nuku’alofa'), 'nuku alofa');
  });

  test('les écritures non latines restent cherchables', () {
    expect(foldText('東京都'), '東京都');
    expect(foldText('Москва'), 'москва');
    expect(foldText('« ! »'), isEmpty);
    expect(foldedWords('  …  '), isEmpty);
  });

  test('tous les mots, le dernier parfois seulement commencé', () {
    final street = foldedWords('Rue de Rivoli 75004 Paris');
    expect(containsAllWords(foldedWords('rivoli paris'), street), isTrue);
    expect(containsAllWords(foldedWords('rue de riv'), street), isTrue);
    expect(containsAllWords(foldedWords('riv paris'), street), isFalse);
    expect(containsAllWords(foldedWords('rue de rome'), street), isFalse);
    expect(containsAllWords(const [], street), isFalse);
  });
}
