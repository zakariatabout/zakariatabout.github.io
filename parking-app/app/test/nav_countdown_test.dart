import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/navigation/countdown.dart';
import 'package:parking_app/widgets/nav_countdown.dart';

void main() {
  const turn = 'virage';

  double after(ManeuverCountdown countdown, int milliseconds) =>
      countdown.metersAfter(Duration(milliseconds: milliseconds));

  group('compte à rebours', () {
    test('la distance fond comme on roule', () {
      final countdown = ManeuverCountdown()
        ..measure(turn, meters: 200, speed: 14);
      expect(after(countdown, 0), 200);
      expect(after(countdown, 500), closeTo(193, 0.01));
      expect(after(countdown, 1000), closeTo(186, 0.01));
      // Sans nouvelle mesure, on ne suppose pas plus loin.
      expect(after(countdown, 9000), closeTo(177.6, 0.01));
    });

    test('une mesure un peu en arrière ne fait pas remonter les chiffres', () {
      final countdown = ManeuverCountdown()
        ..measure(turn, meters: 200, speed: 14);
      after(countdown, 1000);
      countdown.measure(turn, meters: 192, speed: 14);
      expect(after(countdown, 0), closeTo(186, 0.01));
      expect(after(countdown, 1000), closeTo(178, 0.01));
    });

    test('au sortir d’un tunnel, une vraie correction se voit', () {
      final countdown = ManeuverCountdown()
        ..measure(turn, meters: 200, speed: 14);
      after(countdown, 1000);
      countdown.measure(turn, meters: 420, speed: 14);
      expect(after(countdown, 0), 420);
    });

    test('une autre manœuvre repart de sa propre distance', () {
      final countdown = ManeuverCountdown()..measure(turn, meters: 5, speed: 9);
      expect(after(countdown, 1000), 0);
      countdown.measure('autre', meters: 12, speed: 9);
      expect(after(countdown, 0), 12);
    });

    test('une vitesse inconnue ne fait rien défiler', () {
      final countdown = ManeuverCountdown()
        ..measure(turn, meters: 80, speed: double.nan);
      expect(after(countdown, 1000), 80);
    });
  });

  group('à l’écran', () {
    var builds = 0;

    Widget banner(
      Object measure,
      double? meters, {
      double speed = 20,
      bool still = false,
    }) => MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: NavCountdown(
          measure: measure,
          maneuver: turn,
          meters: meters,
          speedMetersPerSecond: speed,
          labelOf: (meters) => '${(meters / 10).round() * 10}\u00A0m',
          builder: (_, _, label) {
            builds++;
            return Text(label ?? '–');
          },
        ),
      ),
    );

    setUp(() => builds = 0);

    testWidgets('les chiffres descendent entre deux mesures', (tester) async {
      await tester.pumpWidget(banner(1, 300));
      expect(find.text('300\u00A0m'), findsOneWidget);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('290\u00A0m'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('290\u00A0m'), findsNothing);
      // Le bandeau ne se redessine que lorsque ses chiffres changent.
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(builds, lessThan(6));
      // Puis plus rien ne tourne en attendant la mesure suivante.
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('sans animation, la distance de la mesure', (tester) async {
      await tester.pumpWidget(banner(1, 300, still: true));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('300\u00A0m'), findsOneWidget);
      await tester.pumpWidget(banner(2, 285, still: true));
      expect(find.text('290\u00A0m'), findsOneWidget);
    });

    testWidgets('distance inconnue, puis connue', (tester) async {
      await tester.pumpWidget(banner(1, null));
      expect(find.text('–'), findsOneWidget);
      await tester.pumpWidget(banner(2, 120, speed: 0));
      expect(find.text('120\u00A0m'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('120\u00A0m'), findsOneWidget);
    });
  });
}
