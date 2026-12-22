import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/services/readable_name.dart';

void main() {
  test('la partie latine d’un nom bilingue', () {
    for (final (name, expected) in const [
      ('Rue de Rivoli', 'Rue de Rivoli'),
      ('Đường Nguyễn Huệ', 'Đường Nguyễn Huệ'),
      ('Kalākaua Avenue', 'Kalākaua Avenue'),
      ('Kapiʻolani Boulevard', 'Kapiʻolani Boulevard'),
      ('5th Avenue', '5th Avenue'),
      ('砵典乍街 Pottinger Street', 'Pottinger Street'),
      ('中環 Central', 'Central'),
      ('Boulevard Mohammed V شارع محمد الخامس', 'Boulevard Mohammed V'),
      ('Sukhumvit 11 (สุขุมวิท 11)', 'Sukhumvit 11'),
      ('道玄坂 (Dogenzaka)', 'Dogenzaka'),
      ('第2停車場 Car Park 2', 'Car Park 2'),
      // Le reste ne nommerait rien.
      ('JR渋谷駅', null),
      ('道玄坂', null),
      ('улица Тверская', null),
      ('Ερμού', null),
      ('12', '12'),
      (null, null),
    ]) {
      expect(latinPart(name), expected, reason: '$name');
    }
  });

  test('le nom de la plaque, dans notre alphabet si possible', () {
    expect(readableTag(const {'name': 'Oranienstraße'}), 'Oranienstraße');
    // Le nom français d'une rue de Berlin n'est pas sur la plaque.
    expect(
      readableTag(const {'name': 'Pariser Platz', 'name:fr': 'Place de Paris'}),
      'Pariser Platz',
    );
    // À Bruxelles, il y est.
    expect(
      readableTag(const {
        'name': 'Rue Neuve - Nieuwstraat',
        'name:fr': 'Rue Neuve',
      }),
      'Rue Neuve',
    );
    expect(
      readableTag(const {'name': '道玄坂', 'name:en': 'Dogenzaka'}),
      'Dogenzaka',
    );
    expect(
      readableTag(const {'name': '道玄坂', 'name:ja-Latn': 'Dōgen-zaka'}),
      'Dōgen-zaka',
    );
    // Sans version lisible, l'écriture du pays : c'est celle de la plaque.
    expect(readableTag(const {'name': '道玄坂'}), '道玄坂');
    expect(readableTag(const {'highway': 'primary'}), isNull);
    expect(
      readableTag(const {
        'operator': 'タイムズ24',
        'operator:en': 'Times24',
      }, 'operator'),
      'Times24',
    );
  });

  test('le nom français seulement là où la plaque le porte', () {
    // Tunis : plaque en arabe et en français.
    expect(
      readableTag(const {
        'name': 'نهج القاهرة',
        'name:fr': 'Rue du Caire',
        'name:en': 'Cairo Street',
      }),
      'Rue du Caire',
    );
    // Tokyo, Kiev : le nom français est une traduction d'OpenStreetMap.
    expect(
      readableTag(const {
        'name': '外苑西通り',
        'name:fr': 'Rue Gaien Nishi',
        'name:en': 'Gaien Nishi dori',
      }),
      'Gaien Nishi dori',
    );
    expect(
      readableTag(const {
        'name': 'вулиця Кропивницького',
        'name:fr': 'Rue Kropyvnytskoho',
        'name:en': 'Kropyvnytskoho Street',
      }),
      'Kropyvnytskoho Street',
    );
    // Faute de mieux, une traduction se lit et se dit.
    expect(
      readableTag(const {'name': 'Ερμού', 'name:fr': 'Rue Ermou'}),
      'Rue Ermou',
    );
  });

  test('la voix sait ce qu’elle peut lire', () {
    expect(hasForeignScript('Tournez à droite sur 道玄坂'), isTrue);
    expect(hasForeignScript('Tournez à droite sur Straße 12'), isFalse);
  });
}
