import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/services/street_names.dart';

void main() {
  group('prettyStreetName', () {
    test('développe les abréviations de voie en tête de nom', () {
      expect(prettyStreetName('BD RICHARD LENOIR'), 'Boulevard Richard Lenoir');
      expect(
        prettyStreetName('AV DE LA REPUBLIQUE'),
        'Avenue de la Republique',
      );
      expect(prettyStreetName('PL DE LA BASTILLE'), 'Place de la Bastille');
    });

    test('met les capitales en casse de titre, petits mots en minuscules', () {
      expect(prettyStreetName('RUE OBERKAMPF'), 'Rue Oberkampf');
      expect(prettyStreetName('RUE DU CHEMIN VERT'), 'Rue du Chemin Vert');
      expect(
        prettyStreetName('RUE DU FBG SAINT-ANTOINE'),
        'Rue du Faubourg Saint-Antoine',
      );
    });

    test('gère les élisions et les noms composés', () {
      expect(prettyStreetName("RUE D'ALEMBERT"), "Rue d'Alembert");
      expect(prettyStreetName("RUE D' ARGENTEUIL"), "Rue d'Argenteuil");
      expect(prettyStreetName("PL DE L' OPERA"), "Place de l'Opera");
      expect(
        prettyStreetName('RUE JEAN-PIERRE TIMBAUD'),
        'Rue Jean-Pierre Timbaud',
      );
    });

    test('laisse intacts les noms déjà en casse normale', () {
      expect(prettyStreetName('Rue de Rivoli'), 'Rue de Rivoli');
      expect(prettyStreetName('Boulevard Voltaire'), 'Boulevard Voltaire');
    });

    test('ne développe pas une abréviation isolée ou hors tête', () {
      expect(prettyStreetName('PL'), 'Pl');
      expect(prettyStreetName('RUE DU BD'), 'Rue du Bd');
    });

    test('nettoie les espaces et accepte une chaîne vide', () {
      expect(prettyStreetName('  RUE   OBERKAMPF '), 'Rue Oberkampf');
      expect(prettyStreetName(''), '');
    });
  });
}
