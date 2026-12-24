import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:parking_app/map/vector_base_map.dart';

/// Le fond vectoriel ferme l'app sur les Android sans Vulkan : il ne doit s'y
/// allumer par aucun chemin.
void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('sur Android, le fond vectoriel reste éteint', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    var requests = 0;
    await http.runWithClient(
      ensureVectorStylesLoaded,
      () => MockClient((_) async {
        requests++;
        return http.Response('{}', 200);
      }),
    );
    expect(vectorRendererAvailable, isFalse);
    expect(requests, 0, reason: 'rien à demander pour un fond jamais dessiné');
    expect(vectorStylesReady, isFalse);
    expect(buildVectorBaseLayer(dark: false), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  test('sur iPhone, il reste disponible', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(vectorRendererAvailable, isTrue);
  });
}
