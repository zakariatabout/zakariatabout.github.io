import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  // Dans Safari et Firefox, un `User-Agent` ajouté à la main fait refuser la
  // demande par Paris Data, OSRM, Los Angeles… : `kIdentity` le retire dans un
  // navigateur, et rien d'autre ne doit le nommer.
  test('User-Agent n’est nommé que dans kIdentity', () {
    expect(
      [
        for (final file in Directory('lib').listSync(recursive: true))
          if (file is File &&
              file.path.endsWith('.dart') &&
              file.readAsStringSync().toLowerCase().contains("'user-agent'"))
            file.path,
      ],
      ['lib/config.dart'],
    );
  });
}
