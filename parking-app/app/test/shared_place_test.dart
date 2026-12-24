import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/config.dart';
import 'package:parking_app/models/shared_place.dart';
import 'package:parking_app/services/share_sheet.dart';
import 'package:parking_app/services/share_sheet_native.dart';
import 'package:parking_app/services/shared_links.dart';

void main() {
  const car = SharedPlace(LatLng(48.856061, 2.360124), isCar: true);

  group('lien', () {
    test('le lieu ne part jamais avec la demande de la page', () {
      final address = Uri.parse(car.link);
      expect(address.fragment, 'voiture=48.85606,2.36012');
      // Ce qui suit le « # » reste dans le navigateur.
      expect(address.removeFragment().toString(), kWebAppUrl);
      expect(address.hasQuery, isFalse);
    });

    test('celui qui l’ouvre retrouve le même lieu', () {
      for (final place in const [
        car,
        SharedPlace(LatLng(-33.86882, 151.20929), name: 'Sydney'),
        SharedPlace(LatLng(48.87378, 2.29504), name: 'Place de l’Étoile'),
        SharedPlace(LatLng(48.5, 2), name: "Parking (P1) - L'Orée 50 %"),
        SharedPlace(LatLng(35.65858, 139.74543), name: '東京タワー'),
        SharedPlace(LatLng(0, 0)),
      ]) {
        final read = SharedPlace.read(Uri.parse(place.link).fragment)!;
        expect(read.position.latitude, closeTo(place.position.latitude, 1e-5));
        expect(
          read.position.longitude,
          closeTo(place.position.longitude, 1e-5),
        );
        expect(read.name, place.name);
        expect(read.isCar, place.isCar);
      }
    });

    test('rien n’y arrête une messagerie', () {
      const place = SharedPlace(
        LatLng(48.5, 2),
        name: "Parking (P1), l'Orée ! *1*",
      );
      expect(
        place.link.substring(kWebAppUrl.length),
        matches(RegExp(r'^#lieu=[A-Za-z0-9%\-_.]+,[\d.]+,[\d.]+$')),
      );
      // Une virgule séparerait le nom du reste.
      expect(
        SharedPlace.read(Uri.parse(place.link).fragment)!.name,
        "Parking (P1) l'Orée ! *1*",
      );
    });

    test('même récrit par une messagerie, il se lit', () {
      final read = SharedPlace.read('voiture%3D48.85606%2C2.36012');
      expect(read!.isCar, isTrue);
      expect(read.position, const LatLng(48.85606, 2.36012));
      // Flutter y voit le nom d'une page.
      expect(SharedPlace.read('/lieu=Gare,48.8,2.3')!.name, 'Gare');
    });

    test('ce qui n’est pas un lieu est ignoré', () {
      for (final fragment in const [
        '',
        '/',
        'voiture=',
        'voiture=48.8',
        'voiture=98.8,2.3',
        'voiture=48.8,182.3',
        'voiture=48.8,2.3,5',
        'voiture=abc,def',
        'autre=48.8,2.3',
        'lieu=%E0%A4%A,48.8,2.3',
        'lieu=%FF,48.8,2.3',
      ]) {
        expect(SharedPlace.read(fragment), isNull, reason: fragment);
      }
    });

    test('un nom reçu tient sur un écran', () {
      final long = Uri.encodeComponent('a' * 5000);
      final read = SharedPlace.read('lieu=$long,48.8,2.3')!;
      expect(read.name, hasLength(80));
      final odd = Uri.encodeComponent('Gare\n\n\u202Ede\u0000 Lyon  ');
      expect(SharedPlace.read('lieu=$odd,48.8,2.3')!.name, 'Gare de Lyon');
    });
  });

  group('réception', () {
    late List<SharedPlace> heard;
    late List<String> pages;

    Future<void> open(WidgetTester tester, String address) async {
      tester.platformDispatcher.defaultRouteNameTestValue = address;
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
      final links = SharedLinks.watch();
      addTearDown(() => WidgetsBinding.instance.removeObserver(links));
      heard = [];
      pages = [];
      links.received.listen(heard.add);
      await tester.pumpWidget(
        MaterialApp(
          home: const Text('Carte'),
          onGenerateRoute: (settings) {
            pages.add(settings.name!);
            return null;
          },
          onUnknownRoute: (_) =>
              MaterialPageRoute<void>(builder: (_) => const Text('Perdu')),
        ),
      );
      await tester.pump();
    }

    testWidgets('le lien qui a ouvert l’app', (tester) async {
      await open(tester, 'voiture=48.85606,2.36012');
      expect(heard.single.isCar, isTrue);
      expect(find.text('Carte'), findsOneWidget);
    });

    testWidgets('puis un autre, dans le même onglet', (tester) async {
      await open(tester, '/');
      expect(heard, isEmpty);
      pages.clear();
      await tester.binding.handlePushRoute('lieu=Gare,48.8,2.3');
      await tester.pumpAndSettle();
      expect(heard.single.name, 'Gare');
      // Flutter n'y a pas cherché une page.
      expect(pages, isEmpty);
      expect(find.text('Carte'), findsOneWidget);
    });
  });

  group('feuille de partage', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('parkradar/share');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<ShareOutcome> share() => const NativeShareSheet().share(
      'Bonjour',
      title: 'Sujet',
      from: const Rect.fromLTWH(1, 2, 3, 4),
    );

    test('reçoit le texte, le sujet et d’où elle sort', () async {
      Object? asked;
      messenger.setMockMethodCallHandler(channel, (call) async {
        asked = call.arguments;
        return true;
      });
      expect(await share(), ShareOutcome.shown);
      expect(asked, {
        'text': 'Bonjour',
        'title': 'Sujet',
        'from': [1.0, 2.0, 3.0, 4.0],
      });
    });

    test('dit quand elle n’a pas pu s’ouvrir', () async {
      expect(await share(), ShareOutcome.failed);
      messenger.setMockMethodCallHandler(channel, (_) async => false);
      expect(await share(), ShareOutcome.failed);
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'x'),
      );
      expect(await share(), ShareOutcome.failed);
    });
  });
}
