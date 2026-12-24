import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/widgets/park_compass_needle.dart';
import 'package:parking_app/widgets/park_motion.dart';
import 'package:parking_app/widgets/park_user_marker.dart';

/// Les mouvements disent quelque chose, puis s'arrêtent ; sans animations, tout
/// est en place d'un coup.
Widget _app(Widget child, {bool isStill = false}) => MaterialApp(
  theme: ParkRadarTheme.light,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: isStill),
      child: Scaffold(body: Center(child: child)),
    ),
  ),
);

double _scaleOf(WidgetTester tester, Finder child) =>
    tester.renderObject<RenderBox>(child).getTransformTo(null).entry(0, 0);

void main() {
  group('compteur', () {
    Widget number(String text, {bool isStill = false}) => _app(
      ParkRollingText(
        text,
        style: const TextStyle(fontSize: 40),
        suffix: const TextSpan(text: '\u00A0m'),
      ),
      isStill: isStill,
    );

    testWidgets('seuls les chiffres qui changent défilent', (tester) async {
      await tester.pumpWidget(number('250'));
      expect(find.text('250\u00A0m', findRichText: true), findsOneWidget);

      await tester.pumpWidget(number('240'));
      await tester.pump(const Duration(milliseconds: 60));
      // Le 5 s'en va, le 4 arrive ; le 2 et le 0 ne bougent pas.
      expect(find.text('5'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      // Le nombre baisse : le nouveau chiffre vient d'en haut.
      expect(
        tester.getCenter(find.text('4')).dy,
        lessThan(tester.getCenter(find.text('5')).dy),
      );

      await tester.pumpAndSettle();
      expect(find.text('240\u00A0m', findRichText: true), findsOneWidget);
    });

    testWidgets('change de longueur sans se perdre', (tester) async {
      await tester.pumpWidget(number('90'));
      await tester.pumpWidget(number('100'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      expect(find.text('100\u00A0m', findRichText: true), findsOneWidget);
    });

    testWidgets('sans animations, change d’un coup', (tester) async {
      await tester.pumpWidget(number('250', isStill: true));
      await tester.pumpWidget(number('240', isStill: true));
      expect(find.text('240\u00A0m', findRichText: true), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  testWidgets('les lignes d’une liste entrent l’une après l’autre', (
    tester,
  ) async {
    Widget list({bool isStill = false}) => _app(
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var rank = 0; rank < 3; rank++)
            ParkEntrance(rank: rank, child: Text('ligne $rank')),
        ],
      ),
      isStill: isStill,
    );
    double shown(int rank) => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.text('ligne $rank'),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;

    await tester.pumpWidget(list());
    await tester.pump(const Duration(milliseconds: 80));
    expect(shown(0), greaterThan(shown(1)));
    expect(shown(1), greaterThan(shown(2)));
    await tester.pumpAndSettle();
    expect([shown(0), shown(1), shown(2)], [1, 1, 1]);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(list(isStill: true));
    expect(shown(2), 1);
  });

  testWidgets('un bouton s’enfonce sous le doigt', (tester) async {
    await tester.pumpWidget(
      _app(
        const ParkPress(
          child: ColoredBox(
            key: Key('bouton'),
            color: Colors.blue,
            child: SizedBox(width: 80, height: 40),
          ),
        ),
      ),
    );
    final button = find.byKey(const Key('bouton'));
    final finger = await tester.startGesture(tester.getCenter(button));
    await tester.pumpAndSettle();
    expect(_scaleOf(tester, button), closeTo(0.965, 0.001));
    await finger.up();
    await tester.pumpAndSettle();
    expect(_scaleOf(tester, button), closeTo(1, 0.001));
  });

  testWidgets('la flèche donne deux petits coups quand il est temps', (
    tester,
  ) async {
    Widget nudge({required bool isDue}) => _app(
      ParkNudge(isDue: isDue, child: const SizedBox(width: 40, height: 40)),
    );
    final arrow = find.byType(SizedBox).last;
    await tester.pumpWidget(nudge(isDue: false));
    expect(_scaleOf(tester, arrow), closeTo(1, 0.001));

    await tester.pumpWidget(nudge(isDue: true));
    var beats = 0;
    var wasBig = false;
    for (var image = 0; image < 70; image++) {
      await tester.pump(const Duration(milliseconds: 16));
      final isBig = _scaleOf(tester, arrow) > 1.1;
      if (isBig && !wasBig) beats++;
      wasBig = isBig;
    }
    expect(beats, 2);
    await tester.pumpAndSettle();
    expect(_scaleOf(tester, arrow), closeTo(1, 0.001));
  });

  testWidgets('le reflet d’attente s’arrête si l’on ne veut rien qui bouge', (
    tester,
  ) async {
    const shimmer = ParkShimmer(child: SizedBox(width: 100, height: 20));
    await tester.pumpWidget(_app(shimmer));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(_app(shimmer, isStill: true));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('les confettis ne tombent qu’une fois', (tester) async {
    await tester.pumpWidget(_app(const ParkConfetti()));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(const ParkConfetti(), isStill: true));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('« vous êtes ici » fait trois ondes, puis se tait', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const ParkUserMarker()));
    await tester.pump(const Duration(seconds: 5));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    // Une nouvelle position ne le réveille pas.
    await tester.pumpWidget(_app(const ParkUserMarker()));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('la boussole montre le nord', (tester) async {
    await tester.pumpWidget(_app(const ParkCompassNeedle(bearing: 90)));
    final transform = tester
        .renderObject<RenderBox>(find.byType(CustomPaint).last)
        .getTransformTo(null);
    // Carte tournée vers l'est : le nord est à gauche.
    final tip = MatrixUtils.transformPoint(transform, const Offset(12, 0));
    final center = MatrixUtils.transformPoint(transform, const Offset(12, 12));
    expect(tip.dx, lessThan(center.dx - 8));
    expect(tip.dy, closeTo(center.dy, 0.5));
  });
}
