import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/map/tilejson.dart';

void main() {
  group('parseTileJsonTemplate', () {
    test('lit le gabarit versionné publié par OpenFreeMap', () {
      const body =
          '{"tilejson":"3.0.0","tiles":'
          '["https://tiles.openfreemap.org/planet/20261101_080013_pt/{z}/{x}/{y}.pbf"]}';
      expect(
        parseTileJsonTemplate(body),
        'https://tiles.openfreemap.org/planet/20261101_080013_pt/{z}/{x}/{y}.pbf',
      );
    });

    test('ignore un gabarit sans jetons ou non HTTPS', () {
      expect(
        parseTileJsonTemplate('{"tiles":["https://example.org/planet.pbf"]}'),
        isNull,
      );
      expect(
        parseTileJsonTemplate(
          '{"tiles":["http://example.org/{z}/{x}/{y}.pbf"]}',
        ),
        isNull,
      );
    });

    test('prend le premier gabarit valide de la liste', () {
      expect(
        parseTileJsonTemplate(
          '{"tiles":[42,"ftp://x/{z}/{x}/{y}","https://b.example/{z}/{x}/{y}.pbf"]}',
        ),
        'https://b.example/{z}/{x}/{y}.pbf',
      );
    });

    test('retourne null sur un document invalide', () {
      expect(parseTileJsonTemplate('pas du json'), isNull);
      expect(parseTileJsonTemplate('[]'), isNull);
      expect(parseTileJsonTemplate('{"tiles":"x"}'), isNull);
      expect(parseTileJsonTemplate('{}'), isNull);
    });
  });
}
