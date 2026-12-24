import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/l10n/l10n.dart';
import 'package:parking_app/navigation/maneuver.dart';
import 'package:parking_app/navigation/maneuver_icon.dart';
import 'package:parking_app/navigation/nav_pose_animator.dart';
import 'package:parking_app/navigation/road_sign.dart';
import 'package:parking_app/navigation/turn_lane.dart';
import 'package:parking_app/services/route_progress_tracker.dart';
import 'package:parking_app/services/routing_service.dart';
import 'package:parking_app/services/voice_guidance_service.dart';
import 'package:parking_app/widgets/park_lane_guide.dart';
import 'package:parking_app/widgets/park_nav_banner.dart';
import 'package:parking_app/widgets/park_nav_bottom_bar.dart';
import 'package:parking_app/widgets/park_speedometer.dart';

import 'support/speech.dart';

RouteProgressSnapshot _snapshot(double toManeuver, {int stepIndex = 0}) =>
    RouteProgressSnapshot(
      alongRouteMeters: 100,
      distanceToRouteMeters: 3,
      stepIndex: stepIndex,
      distanceToNextManeuverMeters: toManeuver,
      remainingRouteMeters: 500,
      remainingDurationSeconds: 120,
    );

RouteStep _step(
  String instruction, {
  String? brief,
  String maneuver = 'turn:right',
  double distance = 200,
  String? street,
  int? exit,
}) => RouteStep(
  instruction: instruction,
  brief: brief,
  maneuver: maneuver,
  location: const LatLng(48.8566, 2.3522),
  durationSeconds: 30,
  distanceMeters: distance,
  streetName: street,
  roundaboutExit: exit,
);

/// Itinéraire en L : ~111 m plein nord puis ~73 m plein est.
DrivingRoute _lRoute() => DrivingRoute(
  points: const [
    LatLng(48.8560, 2.3500),
    LatLng(48.8570, 2.3500),
    LatLng(48.8570, 2.3510),
  ],
  durationSeconds: 60,
  distanceMeters: 184,
  steps: [
    RouteStep(
      instruction: 'Démarrez',
      maneuver: 'depart',
      location: const LatLng(48.8560, 2.3500),
      durationSeconds: 40,
      distanceMeters: 111,
    ),
    RouteStep(
      instruction: 'Tournez à droite',
      maneuver: 'turn:right',
      location: const LatLng(48.8570, 2.3500),
      durationSeconds: 20,
      distanceMeters: 73,
    ),
    RouteStep(
      instruction: 'Vous êtes arrivé',
      maneuver: 'arrive',
      location: const LatLng(48.8570, 2.3510),
      durationSeconds: 0,
      distanceMeters: 0,
    ),
  ],
);

void main() {
  group('guidage vocal enrichi', () {
    test('enchaîne deux manœuvres rapprochées avec « puis »', () async {
      final engine = RecordingSpeech();
      final voice = VoiceGuidanceService(engine: engine);
      final first = _step(
        'Tournez à droite sur Rue Oberkampf',
        distance: 60, // la manœuvre suivante arrive 60 m plus loin
      );
      final second = _step(
        'Tournez à gauche sur Rue Saint-Maur',
        brief: 'Tournez à gauche',
        maneuver: 'turn:left',
      );

      await voice.onProgress(_snapshot(110), first, nextStep: second);

      expect(
        engine.spoken.single,
        contains('tournez à droite sur Rue Oberkampf'),
      );
      expect(engine.spoken.single, endsWith(', puis tournez à gauche'));
    });

    test('ne chaîne ni une étape longue ni une arrivée', () async {
      final engine = RecordingSpeech();
      final voice = VoiceGuidanceService(engine: engine);
      final arrival = _step('Vous êtes arrivé', maneuver: 'arrive');

      await voice.onProgress(
        _snapshot(20),
        _step('Tournez à droite', distance: 400),
        nextStep: _step('Tournez à gauche', maneuver: 'turn:left'),
      );
      await voice.onProgress(
        _snapshot(20, stepIndex: 1),
        _step('Tournez à gauche', maneuver: 'turn:left', distance: 40),
        nextStep: arrival,
      );

      expect(engine.spoken, ['Tournez à droite', 'Tournez à gauche']);
    });

    test('annonce une longue ligne droite après une manœuvre', () async {
      final engine = RecordingSpeech();
      final voice = VoiceGuidanceService(engine: engine);

      await voice.onProgress(_snapshot(20), _step('Tournez à droite'));
      await voice.onProgress(
        _snapshot(1240, stepIndex: 1),
        _step('Tournez à gauche', maneuver: 'turn:left'),
      );

      expect(engine.spoken.last, 'Continuez pendant 1,2 kilomètre.');
    });

    test('annonce chaque rue de recherche une seule fois', () async {
      final engine = RecordingSpeech();
      final voice = VoiceGuidanceService(engine: engine);

      await voice.announceSearchZone('Rue Oberkampf', index: 0, total: 4);
      await voice.announceSearchZone('Rue Oberkampf', index: 0, total: 4);
      await voice.announceSearchZone('Rue Saint-Maur', index: 1, total: 4);

      expect(engine.spoken, hasLength(2));
      expect(engine.spoken.first, startsWith('Étape 1 sur 4. Rue Oberkampf.'));
      expect(engine.spoken.first, contains('cherchez une place'));
    });

    test('prononce les distances comme on les lit', () {
      expect(grammar.spokenDistance(400), '400 mètres');
      expect(grammar.spokenDistance(1000), '1 kilomètre');
      expect(grammar.spokenDistance(1240), '1,2 kilomètre');
      expect(grammar.spokenDistance(2600), '2,6 kilomètres');
    });
  });

  group('position recalée sur l’itinéraire', () {
    test('expose le point recalé, le cap et le reste à parcourir', () {
      final tracker = RouteProgressTracker();
      final route = _lRoute();
      // 55 m au nord du départ, décalé de ~7 m à l'est (bruit GPS).
      final snapshot = tracker.update(route, const LatLng(48.8565, 2.3501));

      expect(snapshot.isOnRoute, isTrue);
      expect(snapshot.snappedPosition!.longitude, closeTo(2.3500, 1e-6));
      expect(snapshot.snappedPosition!.latitude, closeTo(48.8565, 1e-5));
      expect(snapshot.routeBearingDegrees, closeTo(0, 1));
      expect(snapshot.segmentIndex, 0);

      final remaining = tracker.remainingPoints(route, snapshot);
      expect(remaining.first, snapshot.snappedPosition);
      expect(remaining.skip(1), route.points.skip(1));
    });

    test('le cap suit le second tronçon après le virage', () {
      final tracker = RouteProgressTracker();
      final route = _lRoute();
      tracker.update(route, const LatLng(48.8560, 2.3500));
      final snapshot = tracker.update(route, const LatLng(48.8570, 2.3505));

      expect(snapshot.routeBearingDegrees, closeTo(90, 1));
      expect(snapshot.segmentIndex, 1);
      expect(tracker.remainingPoints(route, snapshot), hasLength(2));
    });

    test('une mesure loin de l’itinéraire n’est pas « sur la route »', () {
      final tracker = RouteProgressTracker();
      final snapshot = tracker.update(
        _lRoute(),
        const LatLng(48.8565, 2.3515), // ~110 m à l'est du premier tronçon
      );
      expect(snapshot.isOnRoute, isFalse);
    });

    test('les abscisses de manœuvre sont croissantes', () {
      final tracker = RouteProgressTracker();
      tracker.update(_lRoute(), const LatLng(48.8560, 2.3500));
      final offsets = tracker.stepOffsets;
      expect(offsets, hasLength(3));
      expect(offsets[0], closeTo(0, 1));
      expect(offsets[1], closeTo(111, 2));
      expect(offsets[2], greaterThan(offsets[1]));
    });
  });

  group('lissage de pose', () {
    testWidgets('saute à la première pose puis glisse vers la suivante', (
      tester,
    ) async {
      final poses = <NavPose>[];
      final animator = NavPoseAnimator(
        vsync: const TestVSync(),
        onPose: poses.add,
      );
      addTearDown(animator.dispose);

      animator.setTarget(
        const NavPose(
          position: LatLng(48.8560, 2.3500),
          bearingDegrees: 350,
          zoom: 17,
        ),
      );
      expect(poses, hasLength(1), reason: 'première pose : sans animation');

      animator.setTarget(
        const NavPose(
          position: LatLng(48.8562, 2.3500),
          bearingDegrees: 10,
          zoom: 17.5,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final mid = animator.current!;
      expect(mid.position.latitude, greaterThan(48.8560));
      expect(mid.position.latitude, lessThan(48.8562));
      // 350° → 10° passe par le nord (chemin court), jamais par le sud.
      expect(mid.bearingDegrees > 350 || mid.bearingDegrees < 10, isTrue);

      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 16));
      expect(animator.current!.position.latitude, closeTo(48.8562, 1e-9));
      expect(animator.current!.zoom, 17.5);
      // Convergé : plus aucune image demandée.
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('téléporte au lieu d’animer un saut de plus de 250\u00A0m', (
      tester,
    ) async {
      final poses = <NavPose>[];
      final animator = NavPoseAnimator(
        vsync: const TestVSync(),
        onPose: poses.add,
      );
      addTearDown(animator.dispose);

      animator.setTarget(
        const NavPose(
          position: LatLng(48.8560, 2.3500),
          bearingDegrees: 0,
          zoom: 17,
        ),
      );
      animator.setTarget(
        const NavPose(
          position: LatLng(48.8660, 2.3500),
          bearingDegrees: 0,
          zoom: 17,
        ),
      );
      expect(poses.last.position.latitude, 48.8660);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  group('habillage du guidage', () {
    Widget host(Widget child) => MaterialApp(
      home: Scaffold(body: Center(child: child)),
    );

    test('le titre du bandeau privilégie la voie', () {
      expect(
        ParkNavBanner.headline(
          _step('Tournez à droite sur Rue Oberkampf', street: 'Rue Oberkampf'),
        ),
        'Rue Oberkampf',
      );
      expect(
        ParkNavBanner.headline(_step('Tournez à droite')),
        'Tournez à droite',
      );
      expect(
        ParkNavBanner.headline(
          _step(
            'Au rond-point, prenez la 2e sortie sur Avenue Foch',
            maneuver: 'roundabout:straight',
            street: 'Avenue Foch',
            exit: 2,
          ),
        ),
        '2e sortie · Avenue Foch',
      );
      expect(
        ParkNavBanner.headline(_step('Vous êtes arrivé', maneuver: 'arrive')),
        'Fin du tour',
      );
      expect(
        ParkNavBanner.headline(
          _step('Vous êtes arrivé, sur votre gauche', maneuver: 'arrive:left'),
          arrival: 'Indigo Bastille',
        ),
        'Indigo Bastille, à\u00A0gauche',
      );
      expect(ParkNavBanner.headline(null), 'Suivez l’itinéraire');
    });

    testWidgets('le bandeau montre distance, voie, « Puis » et zone', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          ParkNavBanner(
            step: _step(
              'Tournez à droite sur Rue Oberkampf',
              street: 'Rue Oberkampf',
            ),
            nextStep: _step('Tournez à gauche', maneuver: 'turn:left'),
            distanceLabel: '350\u00A0m',
            zoneLabel: 'Étape 2/6 · Rue Saint-Maur',
            demo: true,
          ),
        ),
      );

      expect(find.text('Rue Oberkampf'), findsOneWidget);
      expect(find.text('Puis'), findsOneWidget);
      expect(find.text('Étape 2/6 · Rue Saint-Maur'), findsOneWidget);
      expect(find.text('DÉMO'), findsOneWidget);
      expect(find.byType(ManeuverIcon), findsNWidgets(2));
      expect(
        tester.widget<ManeuverIcon>(find.byType(ManeuverIcon).first).kind,
        ManeuverKind.right,
      );
      expect(
        find.bySemanticsLabel('350\u00A0m, Tournez à droite sur Rue Oberkampf'),
        findsOneWidget,
      );
    });

    testWidgets('un nouvel itinéraire s’annonce sans agrandir le bandeau', (
      tester,
    ) async {
      Future<double> height({
        bool hasNewRoute = false,
        bool rerouting = false,
      }) async {
        await tester.pumpWidget(
          host(
            ParkNavBanner(
              step: _step('Tournez à droite sur Rue Oberkampf'),
              nextStep: _step('Tournez à gauche', maneuver: 'turn:left'),
              distanceLabel: '350\u00A0m',
              zoneLabel: 'Étape 2/6 · Avenue de La Bourdonnais',
              hasNewRoute: hasNewRoute,
              rerouting: rerouting,
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        return tester.getSize(find.byType(ParkNavBanner)).height;
      }

      final zone = find.textContaining('Étape 2/6');
      final before = await height();
      expect(zone, findsOneWidget);
      // Les boutons sont dessous : ils ne bougent pas sous le doigt.
      expect(await height(hasNewRoute: true), closeTo(before, 1));
      expect(find.text('Nouvel itinéraire'), findsOneWidget);
      expect(zone, findsNothing);
      await height(hasNewRoute: true, rerouting: true);
      expect(find.text('Nouvel itinéraire'), findsNothing);
      expect(zone, findsOneWidget);
    });

    testWidgets('les voies apparaissent à l’approche du carrefour', (
      tester,
    ) async {
      final step = RouteStep(
        instruction: 'Tournez à droite sur Rue Oberkampf',
        maneuver: 'turn:right',
        location: const LatLng(48.86, 2.37),
        durationSeconds: 10,
        distanceMeters: 100,
        streetName: 'Rue Oberkampf',
        lanes: const [
          TurnLane([LaneArrow.straight], isValid: false),
          TurnLane([LaneArrow.straight, LaneArrow.right], isValid: true),
        ],
      );
      Future<void> at(double meters, {bool rerouting = false}) async {
        await tester.pumpWidget(
          host(
            ParkNavBanner(
              step: step,
              distanceLabel: '${meters.round()}\u00A0m',
              metersToTurn: meters,
              rerouting: rerouting,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
      }

      await at(900);
      expect(find.byType(ParkLaneGuide), findsNothing);
      await at(300);
      expect(find.byType(ParkLaneGuide), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'à moins de 500\u00A0m, Tournez à droite sur Rue Oberkampf, '
          'voie 2 sur 2, depuis la gauche',
        ),
        findsOneWidget,
      );
      await at(300, rerouting: true);
      expect(find.byType(ParkLaneGuide), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('une sortie se cherche sur les panneaux', (tester) async {
      await tester.pumpWidget(
        host(
          ParkNavBanner(
            step: RouteStep(
              instruction: 'Prenez la sortie 3 à droite, direction Lille',
              maneuver: 'off ramp:slight right',
              location: const LatLng(48.93, 2.36),
              durationSeconds: 10,
              distanceMeters: 100,
              sign: const RoadSign(
                exit: '3',
                roads: ['N 1'],
                towards: ['Lille', 'Saint-Denis', 'Pierrefitte'],
              ),
            ),
            distanceLabel: '600\u00A0m',
          ),
        ),
      );
      expect(find.text('Sortie 3'), findsOneWidget);
      expect(find.text('N 1'), findsOneWidget);
      expect(find.text('Lille, Saint-Denis'), findsOneWidget);
    });

    testWidgets('très grands caractères : la distance garde son unité', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        host(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: ParkNavBanner(
              step: _step('Tournez à gauche', street: 'Admiralstraße'),
              distanceLabel: '140\u00A0m',
              demo: true,
            ),
          ),
        ),
      );
      final distance = find.text('140\u00A0m', findRichText: true);
      expect(
        tester.renderObject<RenderParagraph>(distance).didExceedMaxLines,
        isFalse,
      );
      expect(
        tester.getRect(distance).right,
        lessThanOrEqualTo(tester.getRect(find.text('DÉMO')).left),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('le bandeau signale un recalcul et une perte de GPS', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          ParkNavBanner(
            step: _step('Tournez à droite'),
            distanceLabel: '120\u00A0m',
            rerouting: true,
            gps: GpsSignal.lost,
          ),
        ),
      );

      expect(find.text('Recalcul de l’itinéraire…'), findsOneWidget);
      expect(find.textContaining('Signal GPS perdu'), findsOneWidget);
      expect(find.byType(ManeuverIcon), findsNothing);
    });

    testWidgets('parti sans mesure précise : le bandeau le dit', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          ParkNavBanner(
            step: _step('Tournez à droite'),
            distanceLabel: '120\u00A0m',
            gps: GpsSignal.rough,
          ),
        ),
      );
      expect(find.textContaining('GPS imprécis'), findsOneWidget);
      expect(find.textContaining('perdu'), findsNothing);
    });

    testWidgets('toutes les flèches se dessinent sans erreur', (tester) async {
      await tester.pumpWidget(
        host(
          Wrap(
            children: [
              for (final kind in ManeuverKind.values)
                ManeuverIcon(
                  kind: kind,
                  size: 48,
                  roundaboutExit: kind == ManeuverKind.roundabout ? 3 : null,
                ),
              for (final onLeft in const [false, true])
                for (final angle in const [-170.0, -90.0, 0.0, 90.0, 170.0])
                  ManeuverIcon(
                    kind: ManeuverKind.roundabout,
                    roundaboutExit: 1,
                    exitAngleDegrees: angle,
                    drivesOnLeft: onLeft,
                  ),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        find.byType(ManeuverIcon),
        findsNWidgets(ManeuverKind.values.length + 10),
      );
    });

    testWidgets('le bandeau montre la vraie sortie du rond-point', (
      tester,
    ) async {
      final entry = RouteStep(
        instruction: 'Au rond-point, prenez la 2e sortie',
        maneuver: 'rotary:slight left',
        location: const LatLng(51.5050, -0.2280),
        durationSeconds: 20,
        distanceMeters: 80,
        roundaboutExit: 2,
        roundaboutExitAngle: 52,
        drivesOnLeft: true,
      );
      await tester.pumpWidget(
        host(
          ParkNavBanner(
            step: _step('Tournez à gauche', maneuver: 'turn:left'),
            nextStep: entry,
            distanceLabel: '120\u00A0m',
          ),
        ),
      );
      await tester.pumpWidget(
        host(ParkNavBanner(step: entry, distanceLabel: '40\u00A0m')),
      );
      await tester.pumpAndSettle();

      final icon = tester.widget<ManeuverIcon>(find.byType(ManeuverIcon));
      expect(icon.roundaboutExit, 2);
      expect(icon.exitAngleDegrees, 52);
      expect(icon.drivesOnLeft, isTrue);
    });

    testWidgets('arrivé, le bandeau le dit au lieu de « 0\u00A0m »', (
      tester,
    ) async {
      Widget banner({required String label, bool hasArrived = false}) => host(
        ParkNavBanner(
          step: _step(
            'Vous êtes arrivé, sur votre droite',
            maneuver: 'arrive:right',
          ),
          distanceLabel: label,
          metersToTurn: hasArrived ? 0 : 230,
          arrivalLabel: 'Indigo Bastille',
          hasArrived: hasArrived,
        ),
      );
      await tester.pumpWidget(banner(label: '230\u00A0m'));
      expect(find.text('Indigo Bastille, à\u00A0droite'), findsOneWidget);
      expect(find.textContaining('230', findRichText: true), findsOneWidget);
      expect(find.text('Vous êtes arrivé'), findsNothing);

      await tester.pumpWidget(banner(label: '0\u00A0m', hasArrived: true));
      await tester.pumpAndSettle();
      expect(find.text('Vous êtes arrivé'), findsOneWidget);
      expect(find.text('Indigo Bastille, à\u00A0droite'), findsOneWidget);
      expect(find.textContaining('0', findRichText: true), findsNothing);
      expect(
        find.bySemanticsLabel(
          'Vous êtes arrivé, Indigo Bastille, à\u00A0droite',
        ),
        findsOneWidget,
      );
    });

    testWidgets('la barre basse expose arrivée, actions et issues de fin', (
      tester,
    ) async {
      var stops = 0;
      var mutes = 0;
      var found = 0;
      var again = 0;
      var garage = 0;
      await tester.pumpWidget(
        host(
          ParkNavBottomBar(
            etaLabel: '18\u00A0h\u00A042',
            remainingLabel: '6\u00A0min · 2.4\u00A0km',
            onStop: () => stops++,
            onToggleMute: () => mutes++,
            muted: false,
            caption: 'Fin de la boucle',
            primaryLabel: 'Place trouvée',
            primaryIcon: Icons.local_parking,
            onPrimary: () => found++,
            secondaryLabel: 'Refaire un tour',
            onSecondary: () => again++,
            tertiaryLabel: 'Parking couvert BASTILLE',
            onTertiary: () => garage++,
          ),
        ),
      );

      expect(find.text('18\u00A0h\u00A042'), findsOneWidget);
      expect(find.text('6\u00A0min · 2.4\u00A0km'), findsOneWidget);
      await tester.tap(find.byTooltip('Arrêter le guidage'));
      await tester.tap(find.byTooltip('Couper le guidage vocal'));
      await tester.tap(find.text('Place trouvée'));
      await tester.tap(find.text('Refaire un tour'));
      await tester.tap(find.text('Parking couvert BASTILLE'));
      expect([stops, mutes, found, again, garage], [1, 1, 1, 1, 1]);
    });

    testWidgets('sur un tout petit écran, la barre basse laisse la route', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      Future<void> show(Size size) {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        return tester.pumpWidget(
          host(
            ParkNavBottomBar(
              etaLabel: '18\u00A0h\u00A042',
              remainingLabel: '6\u00A0min · 2,4\u00A0km',
              onStop: () {},
              onToggleMute: () {},
              muted: false,
              caption: 'Gratuit · 3\u00A0min à pied',
              primaryLabel: 'Place trouvée',
              primaryIcon: Icons.local_parking,
              onPrimary: () {},
            ),
          ),
        );
      }

      final caption = find.text('Gratuit · 3\u00a0min à pied');
      await show(const Size(320, 568));
      expect(caption, findsNothing);
      expect(find.text('18\u00A0h\u00A042'), findsOneWidget);
      // Couché, la barre est à côté de la route.
      for (final size in const [Size(390, 844), Size(844, 390)]) {
        await show(size);
        expect(caption, findsOneWidget);
      }
    });

    testWidgets('en grands caractères, la barre basse ne coupe rien', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2.4;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const name = 'Parking Indigo Tour Eiffel – Avenue de Suffren';
      for (final isThere in const [false, true]) {
        await tester.pumpWidget(
          host(
            ParkNavBottomBar(
              arrivalLabel: isThere ? 'Arrivé' : null,
              etaLabel: '18\u00A0h\u00A042',
              remainingLabel: isThere
                  ? name
                  : '1\u00A0h\u00A015\u00A0min · 112\u00A0km',
              onStop: () {},
              onToggleMute: () {},
              muted: false,
              onDetails: isThere ? null : () {},
              primaryLabel: 'Place trouvée',
              primaryIcon: Icons.local_parking,
              onPrimary: () {},
            ),
          ),
        );
        final text = find.text(
          isThere ? name : '1\u00A0h\u00A015\u00A0min · 112\u00A0km',
        );
        final line = tester.renderObject<RenderParagraph>(
          find.descendant(of: text, matching: find.byType(RichText)),
        );
        expect(line.didExceedMaxLines, isThere);
        // Un nom trop long garde sa taille ; une durée se lit en entier.
        final shown = tester.getRect(text);
        final close = tester.getRect(find.byTooltip('Arrêter le guidage'));
        final voice = tester.getRect(find.byTooltip('Couper le guidage vocal'));
        expect(shown.left, greaterThanOrEqualTo(close.right));
        expect(shown.right, lessThanOrEqualTo(voice.left));
        expect(shown.height, greaterThan(isThere ? 60 : 12));
      }
    });

    testWidgets('au bout du trajet, la barre basse dit où l’on est', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          ParkNavBottomBar(
            arrivalLabel: 'Arrivé',
            etaLabel: '18\u00A0h\u00A042',
            remainingLabel: 'Indigo Bastille',
            onStop: () {},
            onToggleMute: () {},
            muted: false,
            primaryLabel: 'Je suis garé',
            primaryIcon: Icons.local_parking,
            onPrimary: () {},
          ),
        ),
      );
      expect(find.text('Arrivé'), findsOneWidget);
      expect(find.text('Indigo Bastille'), findsOneWidget);
      expect(find.text('18\u00A0h\u00A042'), findsNothing);
      expect(find.bySemanticsLabel('Arrivé, Indigo Bastille'), findsOneWidget);
    });

    testWidgets('le compteur convertit en km/h et reste neutre', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(const ParkSpeedometer(speedMetersPerSecond: 8.34)),
      );
      expect(find.text('30'), findsOneWidget);
      expect(find.text('km/h'), findsOneWidget);

      await tester.pumpWidget(
        host(const ParkSpeedometer(speedMetersPerSecond: null)),
      );
      expect(find.text('–'), findsOneWidget);
      expect(find.bySemanticsLabel('Vitesse inconnue'), findsOneWidget);

      await tester.pumpWidget(
        host(const ParkSpeedometer(speedMetersPerSecond: double.nan)),
      );
      expect(find.text('0'), findsOneWidget);
    });
  });
}
