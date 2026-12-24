import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/design_system/park_radar_tokens.dart';
import 'package:parking_app/navigation/road_sign.dart';
import 'package:parking_app/navigation/turn_lane.dart';
import 'package:parking_app/services/routing_service.dart';
import 'package:parking_app/widgets/park_nav_banner.dart';

void main() {
  final exit = RouteStep(
    instruction: 'Prenez la sortie 25b à droite, direction Saint-Denis Centre',
    maneuver: 'off ramp:slight right',
    location: const LatLng(48.86, 2.37),
    durationSeconds: 10,
    distanceMeters: 100,
    sign: const RoadSign(
      exit: '25b',
      roads: ['A 1', 'N 412'],
      towards: ['Saint-Denis Centre', 'Aubervilliers', 'Lille'],
    ),
    lanes: const [
      TurnLane([LaneArrow.left], isValid: false),
      TurnLane([LaneArrow.straight], isValid: false),
      TurnLane([LaneArrow.straight], isValid: false),
      TurnLane([LaneArrow.straight], isValid: false),
      TurnLane([LaneArrow.straight, LaneArrow.right], isValid: true),
      TurnLane([LaneArrow.right], isValid: true),
    ],
  );
  final next = RouteStep(
    instruction: 'Tournez à gauche',
    maneuver: 'turn:left',
    location: const LatLng(48.861, 2.371),
    durationSeconds: 10,
    distanceMeters: 100,
  );

  /// Le bandeau comme sur un écran de [size], large de [width].
  Future<double> show(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double? width,
    double textScale = 1,
    bool isExploring = false,
    GpsSignal gps = GpsSignal.good,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(textScale),
          ),
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: 0,
            minHeight: 0,
            maxHeight: double.infinity,
            child: SizedBox(
              width: width ?? size.width - 32,
              child: ParkNavBanner(
                step: exit,
                nextStep: next,
                distanceLabel: '350\u00A0m',
                metersToTurn: 350,
                zoneLabel: 'Étape 2/6 · Rue du Faubourg-Saint-Antoine',
                isExploring: isExploring,
                gps: gps,
              ),
            ),
          ),
        ),
      ),
    );
    return tester.getSize(find.byType(ParkNavBanner)).height;
  }

  testWidgets('chargé au plus, le bandeau laisse voir la route', (
    tester,
  ) async {
    const screens = [
      (Size(320, 568), null),
      (Size(375, 667), null),
      (Size(390, 844), null),
      (Size(844, 390), 368.0),
    ];
    for (final (size, width) in screens) {
      for (final textScale in [1.0, 1.3, 2.0, 3.1]) {
        for (final gps in GpsSignal.values) {
          final reason = '$size × $textScale, $gps';
          final height = await show(
            tester,
            size: size,
            width: width,
            textScale: textScale,
            gps: gps,
          );
          expect(tester.takeException(), isNull, reason: reason);
          expect(find.text('Sortie 25b'), findsOneWidget, reason: reason);
          // La police des tests est plus large que celle de l'app.
          expect(height, lessThan(size.height * 0.8), reason: reason);
        }
      }
    }
  });

  testWidgets('un tour à explorer ne promet pas de places', (tester) async {
    Color? colorOf(IconData icon) =>
        tester.widget<Icon>(find.byIcon(icon)).color;
    await show(tester);
    expect(colorOf(Icons.local_parking), ParkRadarNav.onZoneTab);
    await show(tester, isExploring: true);
    expect(find.byIcon(Icons.local_parking), findsNothing);
    expect(colorOf(Icons.signpost_outlined), ParkRadarNav.onUnknownZoneTab);
  });
}
