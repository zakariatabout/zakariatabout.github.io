import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/services/street_names.dart';

void main() {
  group('prettyStreetName', () {
    test('développe les abréviations de voie en tête de nom', () {
      expect(prettyStreetName('BD RICHARD LENOIR'), 'Boulevard Richard Lenoir');
      expect(
        prettyStreetName('AV DE LA REPUBLIQUE'),
        'Avenue de la République',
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
      expect(prettyStreetName("PL DE L' OPERA"), "Place de l'Opéra");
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

    test('garde les chiffres romains et les rangs', () {
      expect(prettyStreetName('BD HENRI IV'), 'Boulevard Henri IV');
      expect(prettyStreetName('RUE FRANCOIS 1ER'), 'Rue François 1er');
      expect(prettyStreetName('PL DU 19EME BCP'), 'Place du 19e Bcp');
    });

    test('nettoie les espaces et accepte une chaîne vide', () {
      expect(prettyStreetName('  RUE   OBERKAMPF '), 'Rue Oberkampf');
      expect(prettyStreetName(''), '');
    });
  });

  test('noms des parkings de la Ville', () {
    for (final (raw, expected) in const [
      ('BASTILLE', 'Parking Bastille'),
      ('PORTE D ORLEANS', "Parking Porte d'Orléans"),
      ('GARE DE L EST', "Parking Gare de l'Est"),
      ('MAIRIE DU 17 EME', 'Parking Mairie du 17e'),
      ('VELOSTATION VAN GOGH', 'Vélostation Van Gogh'),
      ('MARAIS - LOBAU', 'Parking Marais - Lobau'),
      // Déjà lisible, ou rien à lire.
      ('Parking Pont Marie', 'Parking Pont Marie'),
      ('1234', '1234'),
    ]) {
      expect(prettyGarageName(raw), expected, reason: raw);
    }
  });

  test('une enseigne en capitales, sans toucher aux sigles', () {
    for (final (raw, expected) in const [
      ('SHIBUYA FLAG PARKING', 'Shibuya Flag Parking'),
      ('LAZ PARKING', 'LAZ Parking'),
      ('NPC24H PARKING', 'NPC24H Parking'),
      ('Q-PARK BASTILLE', 'Q-Park Bastille'),
      ('PARKING ÉTOILE', 'Parking Étoile'),
      // Un mot seul peut être une marque ; un nom en minuscules est voulu.
      ('GGMC', 'GGMC'),
      ('Parking FNAC', 'Parking FNAC'),
      ('渋谷 駐車場', '渋谷 駐車場'),
    ]) {
      expect(calmCapitals(raw), expected, reason: raw);
    }
  });
}
