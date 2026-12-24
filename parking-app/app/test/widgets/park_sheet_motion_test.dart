import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/widgets/park_responsive_map_panel.dart';

/// La fiche du bas suit le doigt, d'un cran à l'autre.
void main() {
  // Une liste rebondit sur iPhone, et s'arrête net sur Android.
  const phones = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.iOS,
  });
  late ParkSheetExtent extent;
  late int settled;
  final panel = GlobalKey<ParkResponsiveMapPanelState>();

  setUp(() {
    extent = ParkSheetExtent.half;
    settled = 0;
  });

  Future<void> pump(
    WidgetTester tester, {
    int rows = 30,
    Size size = const Size(390, 800),
    bool isStill = false,
    double text = 1,
    double titleHeight = 60,
    String place = 'Bastille',
    bool canLower = true,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        // Le thème, construit une fois, garderait le système du premier test.
        theme: ParkRadarTheme.light.copyWith(platform: defaultTargetPlatform),
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            disableAnimations: isStill,
            textScaler: TextScaler.linear(text),
          ),
          child: StatefulBuilder(
            builder: (context, setState) => ParkResponsiveMapPanel(
              key: panel,
              extent: extent,
              onExtentChanged: (value) => setState(() => extent = value),
              canLower: canLower,
              onSettled: () => settled++,
              child: ParkSheetContent(
                key: ValueKey(place),
                header: SizedBox(
                  height: titleHeight,
                  child: const Text('Titre'),
                ),
                body: Column(
                  children: [
                    for (var row = 0; row < rows; row++)
                      SizedBox(height: 50, child: Text('Rue $row')),
                  ],
                ),
                footer: const SizedBox(height: 50, child: Text('Y aller')),
              ),
            ),
          ),
        ),
      ),
    );
  }

  double top(WidgetTester tester) =>
      tester.getTopLeft(find.byType(ParkMapPanelSurface)).dy;
  double listOffset(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;

  /// Pose le doigt sur [finder], le déplace de [dy] et le laisse posé.
  Future<TestGesture> pull(
    WidgetTester tester,
    Finder finder,
    double dy,
  ) async {
    final isInList = find
        .ancestor(of: finder, matching: find.byType(Scrollable))
        .evaluate()
        .isNotEmpty;
    final gesture = await tester.startGesture(tester.getCenter(finder));
    // Le geste est reconnu au-delà de 18 px, qui ne comptent pas.
    await gesture.moveBy(Offset(0, dy.sign * (kTouchSlop + 1)));
    var left = dy;
    if (isInList && defaultTargetPlatform == TargetPlatform.iOS) {
      // Une liste d'iPhone attend 3,5 px de plus, puis part du tiers.
      await gesture.moveBy(Offset(0, dy.sign * 3.6));
      left -= dy.sign * 3.5 / 3;
    }
    for (var step = 0; step < 10; step++) {
      await gesture.moveBy(Offset(0, left / 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    return gesture;
  }

  /// Lâche sans élan.
  Future<void> letGo(WidgetTester tester, TestGesture gesture) async {
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.moveBy(Offset.zero);
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('défiler agrandit d’abord la fiche, sous le doigt', (
    tester,
  ) async {
    await pump(tester);
    final half = top(tester);
    final gesture = await pull(tester, find.text('Rue 2'), -80);
    expect(top(tester), closeTo(half - 80, 1));
    expect(listOffset(tester), 0);

    await letGo(tester, gesture);
    expect(extent, ParkSheetExtent.tall);
    expect(top(tester), closeTo(half - 800 * 0.18, 1));
    // La carte se cadre dans la bande qui lui reste.
    expect(panel.currentState!.remainingTravel, 0);
    expect(settled, 1);

    // Une fois grande, c'est la liste qui défile.
    await letGo(tester, await pull(tester, find.text('Rue 4'), -120));
    expect(listOffset(tester), closeTo(120, 1));
    expect(top(tester), closeTo(half - 800 * 0.18, 1));
  }, variant: phones);

  testWidgets('d’un même geste, la liste revient au début puis se baisse', (
    tester,
  ) async {
    extent = ParkSheetExtent.tall;
    await pump(tester);
    final tall = top(tester);
    await letGo(tester, await pull(tester, find.text('Rue 4'), -50));
    expect(listOffset(tester), closeTo(50, 1));

    final gesture = await pull(tester, find.text('Rue 5'), 110);
    expect(listOffset(tester), 0);
    expect(top(tester), closeTo(tall + 60, 1));
    await letGo(tester, gesture);
    expect(extent, ParkSheetExtent.half);
  }, variant: phones);

  testWidgets(
    'la poignée se tire jusqu’en bas, sans perdre titre ni action',
    (tester) async {
      await pump(tester);
      final half = top(tester);
      final handle = find.byKey(const Key('sheet-handle'));
      final gesture = await pull(tester, handle, 100);
      expect(top(tester), closeTo(half + 100, 1));
      // La carte est déjà attendue là où la fiche s'arrêtera.
      expect(panel.currentState!.remainingTravel, closeTo(100, 1));

      await letGo(tester, gesture);
      expect(extent, ParkSheetExtent.low);
      expect(settled, 1);
      expect(find.text('Titre').hitTestable(), findsOneWidget);
      expect(find.text('Y aller').hitTestable(), findsOneWidget);
      expect(find.text('Rue 0').hitTestable(), findsNothing);
      expect(panel.currentState!.remainingTravel, 0);

      // D'un seul geste, du bas jusqu'en haut.
      final whole = half - top(tester) - 800 * 0.18;
      await letGo(tester, await pull(tester, handle, whole));
      expect(extent, ParkSheetExtent.tall);
      expect(settled, 2);
    },
    variant: phones,
  );

  /// Un coup de pouce : 40 px en 40 ms.
  Future<void> flick(WidgetTester tester, Finder finder, double dy) async {
    final gesture = await tester.startGesture(tester.getCenter(finder));
    for (var step = 1; step <= 4; step++) {
      await gesture.moveBy(
        Offset(0, dy / 4),
        timeStamp: Duration(milliseconds: step * 10),
      );
    }
    await gesture.up(timeStamp: const Duration(milliseconds: 41));
    await tester.pumpAndSettle();
  }

  testWidgets('un petit élan suffit, une hésitation ne change rien', (
    tester,
  ) async {
    await pump(tester);
    final half = top(tester);
    final handle = find.byKey(const Key('sheet-handle'));
    await letGo(tester, await pull(tester, handle, 15));
    expect(extent, ParkSheetExtent.half);
    expect(top(tester), closeTo(half, 0.1));

    await flick(tester, handle, 40);
    expect(extent, ParkSheetExtent.low);
    await flick(tester, handle, -40);
    expect(extent, ParkSheetExtent.half);
    // Lancer la liste agrandit la fiche, sans la faire défiler d'un coup.
    await flick(tester, find.text('Rue 1'), -40);
    expect(extent, ParkSheetExtent.tall);
    expect(listOffset(tester), 0);
  }, variant: phones);

  testWidgets('la liste change sous le doigt : jamais entre deux crans', (
    tester,
  ) async {
    await pump(tester);
    final half = top(tester);
    final gesture = await pull(tester, find.text('Rue 1'), 20);
    expect(top(tester), closeTo(half + 20, 1));
    await pump(tester, place: 'Berlin');
    await tester.pumpAndSettle();
    expect(top(tester), closeTo(half, 0.1));
    await letGo(tester, gesture);
    expect(extent, ParkSheetExtent.half);
  }, variant: phones);

  testWidgets('une fiche qui montre déjà tout ne grandit pas', (tester) async {
    await pump(tester, rows: 3);
    final half = top(tester);
    final gesture = await pull(tester, find.text('Titre'), -80);
    expect(top(tester), closeTo(half, 0.1));
    await letGo(tester, gesture);
    expect(extent, ParkSheetExtent.half);
  }, variant: phones);

  testWidgets('à peine plus longue que l’écran : aucune course à vide', (
    tester,
  ) async {
    // 60 + 50 de titre et d'action, 32 de marges, 22 de poignée : 7 rues
    // dépassent la mi-écran de quelques dizaines de pixels.
    await pump(tester, rows: 7);
    final half = top(tester);
    await letGo(tester, await pull(tester, find.text('Rue 1'), -100));
    expect(extent, ParkSheetExtent.tall);
    final tall = top(tester);
    expect(tall, lessThan(half));
    expect(half - tall, lessThan(800 * 0.18 - 20));

    final handle = find.byKey(const Key('sheet-handle'));
    final gesture = await pull(tester, handle, 20);
    expect(top(tester), closeTo(tall + 20, 1));
    await letGo(tester, gesture);
    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(top(tester), greaterThanOrEqualTo(half - 0.1));
  }, variant: phones);

  testWidgets('voiture garée : elle grandit, sans jamais se baisser', (
    tester,
  ) async {
    await pump(tester, canLower: false);
    final half = top(tester);
    final handle = find.byKey(const Key('sheet-handle'));
    final gesture = await pull(tester, handle, 90);
    expect(top(tester), closeTo(half, 0.1));
    await letGo(tester, gesture);
    expect(extent, ParkSheetExtent.half);

    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(extent, ParkSheetExtent.tall);
    await flick(tester, handle, 40);
    expect(extent, ParkSheetExtent.half);
    await flick(tester, handle, 40);
    expect(extent, ParkSheetExtent.half);
  }, variant: phones);

  testWidgets('la molette agrandit la fiche et parcourt la liste', (
    tester,
  ) async {
    await pump(tester);
    final mouse = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(tester.getCenter(find.text('Rue 2')));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 90)));
    await tester.pumpAndSettle();
    expect(extent, ParkSheetExtent.tall);
    expect(listOffset(tester), closeTo(90, 1));
  }, variant: phones);

  testWidgets('sans animation, elle va droit à son cran', (tester) async {
    await pump(tester, isStill: true);
    final half = top(tester);
    await tester.tap(find.byKey(const Key('sheet-handle')));
    await tester.pump();
    await tester.pump();
    expect(top(tester), greaterThan(half + 100));
    expect(settled, 1);
  }, variant: phones);

  testWidgets('petit écran, texte un peu agrandi : rien n’est coupé', (
    tester,
  ) async {
    await pump(
      tester,
      size: const Size(360, 560),
      text: 1.35,
      titleHeight: 180 * 1.35,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Y aller').hitTestable(), findsOneWidget);
  });

  testWidgets('texte très grand : le titre défile avec la liste', (
    tester,
  ) async {
    await pump(tester, text: 2);
    final half = top(tester);
    await letGo(tester, await pull(tester, find.text('Rue 1'), -90));
    expect(extent, ParkSheetExtent.tall);
    final handle = find.byKey(const Key('sheet-handle'));
    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(top(tester), closeTo(half, 1));
    await letGo(tester, await pull(tester, handle, 120));
    expect(extent, ParkSheetExtent.low);
    expect(find.text('Titre').hitTestable(), findsOneWidget);
    expect(find.text('Rue 0').hitTestable(), findsNothing);
  }, variant: phones);

  testWidgets('sur grand écran, un panneau que rien ne replie', (tester) async {
    extent = ParkSheetExtent.low;
    await pump(tester, size: const Size(1200, 800));
    expect(find.text('Rue 0').hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('sheet-handle')), findsNothing);
    expect(panel.currentState!.remainingTravel, 0);
    await letGo(tester, await pull(tester, find.text('Rue 4'), -90));
    expect(listOffset(tester), greaterThan(80));
    expect(extent, ParkSheetExtent.low);
  }, variant: phones);

  testWidgets('un titre trop haut défile : le contenu et le bouton restent', (
    tester,
  ) async {
    await pump(tester, size: const Size(375, 667), titleHeight: 250);
    await tester.pump();
    final sheet = tester.getRect(find.byType(ParkSheetContent));
    final button = tester.getRect(find.text('Y aller'));
    expect(button.bottom, lessThanOrEqualTo(sheet.bottom));
    // Titre et liste défilent ensemble.
    await tester.drag(find.text('Titre'), const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable), const Offset(0, -260));
    await tester.pumpAndSettle();
    expect(find.text('Titre').hitTestable(), findsNothing);
    expect(find.text('Rue 5').hitTestable(), findsOneWidget);
  }, variant: phones);
}
