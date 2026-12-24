import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/services/street_photos.dart';
import 'package:parking_app/widgets/park_street_photo.dart';

const _place = LatLng(48.8595, 2.3405);

/// Le plus petit PNG qui soit.
final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY'
  '42YAAAAASUVORK5CYII=',
);

class _Photos implements StreetPhotos {
  _Photos({this.isPhotographed = true, this.canOpen = true});

  final bool isPhotographed;
  final bool canOpen;
  final asked = <LatLng>[];
  final sizes = <Size>[];
  final opened = <LatLng>[];
  Completer<bool>? opening;

  @override
  Future<bool> sees(LatLng place) async {
    asked.add(place);
    return isPhotographed;
  }

  @override
  Future<Uint8List?> photoAt(
    LatLng place, {
    required Size size,
    required double pixelRatio,
  }) async {
    asked.add(place);
    sizes.add(size * pixelRatio);
    return isPhotographed ? _pixel : null;
  }

  @override
  Future<bool> lookAround(LatLng place) {
    opened.add(place);
    return opening?.future ?? Future.value(canOpen);
  }
}

void main() {
  Future<void> show(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(390, 844),
  }) async {
    tester.view
      ..physicalSize = size * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ParkRadarTheme.light,
        home: Scaffold(
          body: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              child,
              const SizedBox(height: 50, child: Text('Y aller')),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('un parking en photo', () {
    testWidgets('elle paraît sans bouger les boutons, et s’ouvre en grand', (
      tester,
    ) async {
      final photos = _Photos();
      await show(
        tester,
        ParkStreetPhoto(photos: photos, place: _place, name: 'Parking Harlay'),
      );
      expect(photos.asked, [_place]);
      final shown = tester.getSize(find.byType(Image));
      expect(shown.width, 390);
      expect(photos.sizes.single, shown * 3);
      expect(tester.getRect(find.text('Y aller')).bottom, lessThan(845));
      // Une place vide sur l'image l'était ce jour-là.
      expect(find.textContaining('Photo d’archive'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Parking Harlay, photo d’archive depuis la rue'),
        findsOneWidget,
      );

      await tester.tap(find.byType(ParkStreetPhoto));
      await tester.pumpAndSettle();
      expect(photos.opened, [_place]);
      expect(photos.asked, hasLength(1), reason: 'une seule demande');
    });

    testWidgets('sans photo, rien', (tester) async {
      await show(
        tester,
        ParkStreetPhoto(
          photos: _Photos(isPhotographed: false),
          place: _place,
          name: 'Parking Harlay',
        ),
      );
      expect(tester.getSize(find.byType(ParkStreetPhoto)).height, 0);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('téléphone couché : elle prend moins de place', (tester) async {
      await show(
        tester,
        ParkStreetPhoto(photos: _Photos(), place: _place, name: 'Parking'),
        size: const Size(844, 390),
      );
      expect(tester.getSize(find.byType(Image)).height, 88);
    });

    testWidgets('si elle ne s’ouvre pas, elle le dit', (tester) async {
      final photos = _Photos(canOpen: false);
      await show(
        tester,
        ParkStreetPhoto(photos: photos, place: _place, name: 'Parking Harlay'),
      );
      await tester.tap(find.byType(ParkStreetPhoto));
      await tester.pumpAndSettle();
      expect(find.textContaining('indisponible'), findsOneWidget);
      // Un nouvel appui l'oublie tout de suite.
      photos.opening = Completer();
      await tester.tap(find.byType(ParkStreetPhoto));
      await tester.pump();
      expect(find.textContaining('indisponible'), findsNothing);
      photos.opening!.complete(true);
      await tester.pumpAndSettle();
      expect(find.textContaining('indisponible'), findsNothing);
    });
  });

  group('une rue en photo', () {
    testWidgets('une ligne, là où il y en a une', (tester) async {
      final photos = _Photos()..opening = Completer();
      await show(tester, ParkStreetLink(photos: photos, place: _place));
      final link = find.text('Voir la rue et ses panneaux en photo');
      expect(
        tester.getSize(find.byType(ParkStreetLink)).height,
        greaterThanOrEqualTo(ParkRadarSizes.minimumTouchTarget),
      );
      await tester.tap(link);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      // Deux appuis ne l'ouvrent pas deux fois.
      await tester.tap(link);
      photos.opening!.complete(true);
      await tester.pumpAndSettle();
      expect(photos.opened, [_place]);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('ailleurs, rien', (tester) async {
      await show(
        tester,
        ParkStreetLink(photos: _Photos(isPhotographed: false), place: _place),
      );
      expect(tester.getSize(find.byType(ParkStreetLink)).height, 0);
    });
  });

  group('l’iPhone', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('parkradar/street');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('reçoit le lieu, et rien d’autre que la taille', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'photo' ? _pixel : true;
      });
      const photos = AppleStreetPhotos();
      expect(await photos.sees(_place), isTrue);
      expect(
        await photos.photoAt(_place, size: const Size(358, 160), pixelRatio: 3),
        _pixel,
      );
      expect(await photos.lookAround(_place), isTrue);
      expect(
        [for (final call in calls) (call.method, call.arguments)].toString(),
        [
          (
            'sees',
            {
              'at': [48.8595, 2.3405],
            },
          ),
          (
            'photo',
            {
              'at': [48.8595, 2.3405],
              'size': [358.0, 160.0],
              'scale': 3.0,
            },
          ),
          (
            'open',
            {
              'at': [48.8595, 2.3405],
            },
          ),
        ].toString(),
      );
    });

    test('sans réponse, il n’y a pas de photo', () async {
      const photos = AppleStreetPhotos();
      expect(await photos.sees(_place), isFalse);
      expect(
        await photos.photoAt(_place, size: const Size(358, 160), pixelRatio: 3),
        isNull,
      );
      messenger.setMockMethodCallHandler(
        channel,
        (call) => throw PlatformException(code: 'bad_arguments'),
      );
      expect(await photos.lookAround(_place), isFalse);
    });

    test('lui seul en a', () {
      expect(StreetPhotos.device(), isA<NoStreetPhotos>());
    });
  });
}
