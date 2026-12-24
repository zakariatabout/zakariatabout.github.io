import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/community_service.dart';
import 'package:parking_app/services/curb_spot_rules.dart';
import 'package:parking_app/services/geocoding_service.dart';
import 'package:parking_app/services/location_service.dart';
import 'package:parking_app/services/parking_session_store.dart';
import 'package:parking_app/services/routing_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:parking_app/widgets/park_curb_spots.dart';
import 'package:parking_app/widgets/widgets.dart';

import 'support/speech.dart';

const position = LatLng(48.8566, 2.3522);

class _FakeLocationService implements LocationService {
  _FakeLocationService({
    List<LocationResult>? results,
    this.samples = const Stream.empty(),
    this.goesSilent = false,
  }) : _results =
           results ??
           [
             LocationResult.success(
               LocationSample(
                 position: position,
                 timestamp: DateTime.now(),
                 accuracyMeters: 5,
               ),
             ),
           ];

  final List<LocationResult> _results;
  final Stream<LocationSample> samples;

  /// Une fois ses réponses données, le téléphone ne répond plus.
  final bool goesSilent;
  var _currentCalls = 0;

  @override
  Future<LocationResult> current() async {
    final call = _currentCalls++;
    if (call >= _results.length && goesSilent) return Completer<Never>().future;
    return _results[call.clamp(0, _results.length - 1)];
  }

  @override
  Future<bool> openSettings() async => true;

  @override
  Stream<LocationSample> watch() => samples;
}

class _FakeSessionStore implements ParkingSessionStore {
  _FakeSessionStore(this.session);

  ParkedSession? session;
  bool cleared = false;

  @override
  Future<void> clear() async {
    cleared = true;
    session = null;
  }

  @override
  Future<ParkedSession?> load() async => session;

  @override
  Future<void> save(
    LatLng position,
    DateTime parkedAt, {
    bool sharedWithCommunity = false,
  }) async {
    session = ParkedSession(
      position: position,
      parkedAt: parkedAt,
      sharedWithCommunity: sharedWithCommunity,
    );
  }
}

class _DelayedSharedSessionStore extends _FakeSessionStore {
  _DelayedSharedSessionStore() : super(null);

  final sharedSaveStarted = Completer<void>();
  final completeSharedSave = Completer<void>();

  @override
  Future<void> save(
    LatLng position,
    DateTime parkedAt, {
    bool sharedWithCommunity = false,
  }) async {
    if (sharedWithCommunity) {
      if (!sharedSaveStarted.isCompleted) sharedSaveStarted.complete();
      await completeSharedSave.future;
    }
    await super.save(
      position,
      parkedAt,
      sharedWithCommunity: sharedWithCommunity,
    );
  }
}

ParkingMapController _controller({
  Future<bool> Function(String type, LatLng position)? report,
}) {
  return ParkingMapController(
    searchAddresses: (_) async => const [],
    fetchSegments: (_) async => const <StreetSegment>[],
    fetchSpots: (_) async => const <ParkingSpot>[],
    fetchEvents: (_) async => const <ParkingEvent>[],
    fetchRoute: (_, {course}) async => null,
    reportEvent: report ?? (_, _) async => true,
    communityPollInterval: Duration.zero,
  );
}

Future<ParkingMapController> _readyController({
  Future<bool> Function(String type, LatLng position)? report,
}) async {
  final segment = StreetSegment(
    id: 7,
    name: 'Rue de Test',
    highwayType: 'residential',
    knownCapacity: 5,
    points: const [position, LatLng(48.8566, 2.3530)],
  );
  final controller = ParkingMapController(
    searchAddresses: (_) async => const [],
    fetchSegments: (_) async => [segment],
    fetchSpots: (_) async => [
      ParkingSpot(
        regime: ParkingRegime.payant,
        points: segment.points,
        capacity: 12,
      ),
    ],
    fetchEvents: (_) async => const [],
    fetchRoute: (waypoints, {course}) async => DrivingRoute(
      points: waypoints,
      durationSeconds: 180,
      distanceMeters: 700,
      steps: [
        RouteStep(
          instruction: 'Démarrez sur Rue de Test',
          maneuver: 'depart',
          location: position,
          durationSeconds: 20,
          distanceMeters: 100,
        ),
      ],
    ),
    reportEvent: report ?? (_, _) async => true,
    communityPollInterval: Duration.zero,
  );
  await controller.selectDestination(
    GeocodingResult(displayName: 'Rue de Test, Paris', location: position),
  );
  expect(await controller.previewRoute(), isTrue);
  return controller;
}

void main() {
  // Un téléphone où l'accueil a déjà été lu.
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'app_settings_v1': jsonEncode(
        const AppSettings(onboardingSeen: true).toJson(),
      ),
    }),
  );

  testWidgets('présente une promesse honnête avant toute recherche', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await _pumpMap(
      tester,
      controller: controller,
      store: _FakeSessionStore(null),
    );

    expect(find.text('Où voulez-vous vous garer\u00A0?'), findsOneWidget);
    expect(find.textContaining('dans n’importe quelle ville'), findsOneWidget);
    expect(find.text('Destination'), findsOneWidget);
    expect(find.byTooltip('Afficher ma position'), findsOneWidget);
    expect(
      tester.getSize(find.byTooltip('Afficher ma position')).width,
      ParkRadarSizes.minimumTouchTarget,
    );
    expect(
      tester
          .getSize(
            find
                .ancestor(
                  of: find.textContaining('OpenStreetMap'),
                  matching: find.byType(InkWell),
                )
                .first,
          )
          .height,
      greaterThanOrEqualTo(ParkRadarSizes.minimumTouchTarget),
    );
  });

  testWidgets('anti-voile : l’attribution reste une pilule et la carte '
      'visible reste atteignable', (tester) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await _pumpMap(
      tester,
      controller: controller,
      store: _FakeSessionStore(null),
    );
    // La carte se construit une fois connu l'endroit où l'ouvrir.
    await tester.pump();

    // 1. La surface tactile de l'attribution reste shrink-wrappée. Le bug
    // « voile » (Align interne sans widthFactor/heightFactor) l'étirait sur
    // toute la largeur/hauteur disponible.
    final attributionSurface = tester.getSize(
      find
          .ancestor(
            of: find.textContaining('OpenStreetMap'),
            matching: find.byType(InkWell),
          )
          .first,
    );
    expect(attributionSurface.width, lessThanOrEqualTo(380));
    expect(
      attributionSurface.height,
      lessThan(80),
      reason:
          'Attribution étirée : régression « voile » (widthFactor perdu '
          'sur l’Align interne de _AttributionPill).',
    );

    // 2. Au milieu de la carte visible, entre la recherche et la fiche, le
    // hit-test doit atteindre FlutterMap : aucun overlay ne doit absorber les
    // gestes.
    final top = tester.getBottomLeft(find.byType(ParkSearchShell)).dy;
    final bottom = tester.getTopLeft(find.byType(ParkMapPanelSurface)).dy;
    expect(bottom - top, greaterThan(150), reason: 'carte trop recouverte');
    final result = HitTestResult();
    tester.binding.hitTestInView(
      result,
      Offset(tester.getCenter(find.byType(FlutterMap)).dx, (top + bottom) / 2),
      tester.view.viewId,
    );
    final mapRender = tester.renderObject(find.byType(FlutterMap));
    expect(
      result.path.any((entry) => entry.target == mapRender),
      isTrue,
      reason:
          'Un widget invisible posé au-dessus de la carte capte le '
          'hit-test : voile de hit-test.',
    );
  });

  testWidgets('anti-voile : fiche sur le côté, la carte répond partout', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await _pumpMap(
      tester,
      controller: controller,
      store: _FakeSessionStore(null),
      size: const Size(844, 390),
    );
    await tester.pump();

    final mention = tester.getRect(
      find
          .ancestor(
            of: find.textContaining('OpenStreetMap'),
            matching: find.byType(InkWell),
          )
          .first,
    );
    expect(mention.height, lessThan(80));

    final search = tester.getRect(find.byType(ParkSearchShell));
    final mapRender = tester.renderObject(find.byType(FlutterMap));
    for (var y = search.bottom + 12; y < mention.top; y += 24) {
      final result = HitTestResult();
      tester.binding.hitTestInView(
        result,
        Offset(mention.center.dx, y),
        tester.view.viewId,
      );
      expect(
        result.path.any((entry) => entry.target == mapRender),
        isTrue,
        reason: 'La carte ne répond pas à ${y.round()} px du haut.',
      );
    }
  });

  testWidgets('restaure une place garée et permet seulement de la libérer', (
    tester,
  ) async {
    String? reportedType;
    final controller = _controller(
      report: (type, _) async {
        reportedType = type;
        return true;
      },
    );
    addTearDown(controller.dispose);
    final store = _FakeSessionStore(
      ParkedSession(
        position: position,
        parkedAt: DateTime.now().subtract(const Duration(minutes: 10)),
        sharedWithCommunity: true,
      ),
    );
    await _pumpMap(tester, controller: controller, store: store);
    await tester.pump();

    expect(find.text('Stationnement enregistré'), findsOneWidget);
    expect(find.text('Je libère ma place'), findsOneWidget);
    expect(find.text('Place trouvée'), findsNothing);

    await _tapRelease(tester);
    await tester.pump();
    await tester.pump();

    expect(reportedType, 'freed');
    expect(store.cleared, isTrue);
    expect(controller.state.parkedPosition, isNull);
  });

  testWidgets('reste utilisable sur petit écran avec le texte agrandi', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);

    await _pumpMap(
      tester,
      controller: controller,
      store: _FakeSessionStore(null),
      size: const Size(360, 640),
      textScaleFactor: 2,
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Destination'), findsOneWidget);
    expect(find.byTooltip('Afficher ma position'), findsOneWidget);
  });

  testWidgets(
    'carte « Places » : une pastille par emplacement, filtres et fiche',
    (tester) async {
      ParkingSpot spot(
        int index,
        ParkingRegime regime,
        String primary,
        String detail,
        // À l'écart de la destination : son repère ne doit pas couvrir les
        // pastilles.
      ) => ParkingSpot(
        regime: regime,
        points: [
          LatLng(48.8564 + index * 0.00012, 2.3529),
          LatLng(48.8564 + index * 0.00012, 2.35291),
        ],
        position: LatLng(48.8564 + index * 0.00012, 2.3529),
        streetName: 'RUE DE TEST',
        houseNumber: '${index + 1}',
        capacity: index + 2,
        capacitySource: ParkingCapacitySource.actual,
        primaryRegime: primary,
        detailedRegime: detail,
        layout: 'Longitudinal',
        arrondissement: 4,
        surveyedAt: DateTime.utc(2022, 8, 31),
      );
      final spots = [
        spot(0, ParkingRegime.payant, 'PAYANT MIXTE', 'Mixte'),
        spot(1, ParkingRegime.gratuit, 'GRATUIT', 'Gratuit'),
        spot(2, ParkingRegime.handicap, 'GIG/GIC', 'GIG/GIC Standard'),
        spot(3, ParkingRegime.livraison, 'LIVRAISON', 'ZL permanente'),
        spot(4, ParkingRegime.velo, '2 ROUES', 'Vélos'),
      ];
      final controller = ParkingMapController(
        searchAddresses: (_) async => const [],
        fetchSegments: (_) async => const <StreetSegment>[],
        fetchSpots: (_) async => spots,
        fetchEvents: (_) async => const [],
        fetchRoute: (_, {course}) async => null,
        reportEvent: (_, _) async => true,
        communityPollInterval: Duration.zero,
      );
      addTearDown(controller.dispose);
      await controller.selectDestination(
        GeocodingResult(displayName: 'Paris', location: position),
      );
      controller.toggleLegalLayer();
      await _pumpMap(
        tester,
        controller: controller,
        store: _FakeSessionStore(null),
      );

      // « Toutes » ne montre que ce qui concerne une voiture : ni les vélos
      // ni la zone de livraison permanente.
      expect(find.byType(ParkSpotFilterBar), findsOneWidget);
      expect(find.byType(ParkSpotBadge), findsNWidgets(3));
      // 2 (mixte) + 3 (gratuit) + 4 (PMR) places publiées.
      expect(find.text('Toutes · 9'), findsOneWidget);
      expect(find.text('PMR · 4'), findsOneWidget);
      expect(find.text('Livraison · 5'), findsOneWidget);
      // Une voiture n'a pas de filtre « Motos ».
      expect(find.textContaining('Motos'), findsNothing);

      await tester.ensureVisible(find.text('Livraison · 5'));
      await tester.pump();
      await tester.tap(find.text('Livraison · 5'));
      await tester.pump();
      expect(find.byType(ParkSpotBadge), findsOneWidget);

      await tester.ensureVisible(find.text('PMR · 4'));
      await tester.pump();
      await tester.tap(find.text('PMR · 4'));
      await tester.pump();
      final badge = tester.widget<ParkSpotBadge>(find.byType(ParkSpotBadge));
      expect(badge.kind, CurbSpotKind.disabled);
      expect(badge.access, CurbSpotAccess.reserved);
      expect(badge.places, 4);

      // Toucher la pastille ouvre la fiche de l'emplacement.
      await tester.tap(find.byType(ParkSpotBadge));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('curb-spot-sheet')), findsOneWidget);
      expect(
        find.text('Réservé aux titulaires d’une carte de stationnement'),
        findsOneWidget,
      );
      expect(find.text('Au niveau du 3 rue de Test'), findsOneWidget);
      expect(find.textContaining('relevé du 31/08/2022'), findsOneWidget);
      // Réservé à d'autres : pas de guidage proposé.
      expect(
        find.descendant(
          of: find.byKey(const Key('curb-spot-sheet')),
          matching: find.text('Y aller'),
        ),
        findsNothing,
      );
    },
  );

  testWidgets('passe de l’aperçu au GPS puis à la session garée', (
    tester,
  ) async {
    var communityReports = 0;
    final segment = StreetSegment(
      id: 7,
      name: 'Rue de Test',
      highwayType: 'residential',
      knownCapacity: 5,
      points: const [position, LatLng(48.8566, 2.3530)],
    );
    final controller = ParkingMapController(
      searchAddresses: (_) async => const [],
      fetchSegments: (_) async => [segment],
      fetchSpots: (_) async => [
        ParkingSpot(
          regime: ParkingRegime.payant,
          points: segment.points,
          capacity: 12,
        ),
      ],
      fetchEvents: (_) async => const [],
      fetchRoute: (waypoints, {course}) async => DrivingRoute(
        points: waypoints,
        durationSeconds: 180,
        distanceMeters: 700,
        steps: [
          RouteStep(
            instruction: 'Démarrez sur Rue de Test',
            maneuver: 'depart',
            location: position,
            durationSeconds: 20,
            distanceMeters: 100,
          ),
        ],
      ),
      reportEvent: (_, _) async {
        communityReports++;
        return true;
      },
      communityPollInterval: const Duration(days: 1),
    );
    await controller.selectDestination(
      GeocodingResult(displayName: 'Rue de Test, Paris', location: position),
    );
    expect(await controller.previewRoute(), isTrue);
    final store = _FakeSessionStore(null);
    await _pumpMap(tester, controller: controller, store: store);

    expect(find.text('Trajet de 3\u00A0min'), findsOneWidget);
    expect(find.text('700\u00A0m, par 1 rue où se garer'), findsOneWidget);
    // D'où vient la liste, et ce qu'elle ne garantit pas.
    expect(find.text('Tour conseillé · 3\u00A0min environ'), findsOneWidget);
    expect(
      find.text(
        'Places relevées par la Ville de Paris\u00A0: le panneau sur place fait '
        'foi.',
      ),
      findsOneWidget,
    );
    expect(find.text('Démarrer avec le GPS'), findsOneWidget);
    await tester.ensureVisible(find.text('Démarrer avec le GPS'));
    await tester.pump();
    await tester.tap(find.text('Démarrer avec le GPS'));
    await tester.pump();
    await tester.pump();
    expect(controller.state.phase, ParkingMapPhase.guiding);
    expect(find.text('Place trouvée'), findsOneWidget);

    await tester.ensureVisible(find.text('Place trouvée'));
    await tester.pump();
    await tester.tap(find.text('Place trouvée'));
    await tester.pump();
    expect(find.text('Mémoriser votre stationnement'), findsOneWidget);
    await tester.tap(find.text('Sur cet appareil'));
    await tester.pump();
    await tester.pump();
    expect(controller.state.parkedPosition, position);
    expect(store.session, isNotNull);
    expect(store.session?.sharedWithCommunity, isFalse);
    expect(communityReports, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await tester.pump();
  });

  group('GPS imprécis', () {
    LocationResult within(double meters, {Duration age = Duration.zero}) =>
        LocationResult.success(
          LocationSample(
            position: position,
            timestamp: DateTime.now().subtract(age),
            accuracyMeters: meters,
          ),
        );

    Future<(ParkingMapController, _FakeSessionStore)> pumpWith(
      WidgetTester tester,
      List<LocationResult> results, {
      Stream<LocationSample> samples = const Stream.empty(),
      bool goesSilent = false,
    }) async {
      final controller = await _readyController();
      addTearDown(controller.dispose);
      final store = _FakeSessionStore(null);
      await _pumpMap(
        tester,
        controller: controller,
        store: store,
        locationService: _FakeLocationService(
          results: results,
          samples: samples,
          goesSilent: goesSilent,
        ),
      );
      return (controller, store);
    }

    Future<void> leave(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Démarrer avec le GPS'));
      await tester.tap(find.text('Démarrer avec le GPS'));
      await tester.pump();
    }

    /// Le temps des nouvelles tentatives.
    Future<void> insist(WidgetTester tester) async {
      for (var attempt = 0; attempt < 4; attempt++) {
        await tester.pump(const Duration(milliseconds: 600));
      }
      await tester.pump();
    }

    final rough = find.text('GPS imprécis, le trajet s’ajuste');

    testWidgets('on attend mieux, puis on part en le disant', (tester) async {
      final (controller, _) = await pumpWith(tester, [within(90)]);
      await leave(tester);
      expect(controller.state.phase, ParkingMapPhase.preview);
      expect(find.text('Départ imminent…'), findsOneWidget);

      await insist(tester);
      expect(controller.state.phase, ParkingMapPhase.guiding);
      expect(rough, findsOneWidget);
      expect(find.text('–'), findsOneWidget, reason: 'vitesse inconnue');
    });

    testWidgets('il se précise à temps : rien à signaler', (tester) async {
      final (controller, _) = await pumpWith(tester, [within(90), within(8)]);
      await leave(tester);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(controller.state.phase, ParkingMapPhase.guiding);
      expect(rough, findsNothing);
    });

    testWidgets('on peut renoncer pendant qu’il cherche', (tester) async {
      final (controller, _) = await pumpWith(tester, [within(90)]);
      await leave(tester);
      await tester.tap(find.byTooltip('Ne pas partir tout de suite'));
      await insist(tester);
      expect(controller.state.phase, ParkingMapPhase.preview);
      expect(find.text('Démarrer avec le GPS'), findsOneWidget);
    });

    testWidgets('à 5\u00A0km près, on ne part pas et on dit pourquoi', (
      tester,
    ) async {
      final (controller, _) = await pumpWith(tester, [within(5000)]);
      await leave(tester);
      await insist(tester);
      expect(controller.state.phase, ParkingMapPhase.preview);
      expect(
        find.textContaining('Position connue à 5\u00A0km près seulement'),
        findsOneWidget,
      );
    });

    for (final (name, fix, message) in [
      ('vague', within(400), 'Votre position est connue à 400\u00A0m près.'),
      (
        'ancienne',
        within(5, age: const Duration(minutes: 3)),
        'Dernière position connue\u00A0: le GPS cherche encore.',
      ),
    ]) {
      testWidgets('« Afficher ma position » $name : on le dit', (tester) async {
        await pumpWith(tester, [fix]);
        await tester.tap(find.byTooltip('Afficher ma position'));
        await insist(tester);
        expect(find.text(message), findsOneWidget);
      });
    }

    testWidgets('« Place trouvée » : la voiture est notée, l’écart est dit', (
      tester,
    ) async {
      final (controller, store) = await pumpWith(tester, [
        within(5),
        within(90),
      ]);
      await leave(tester);
      expect(controller.state.phase, ParkingMapPhase.guiding);
      await tester.ensureVisible(find.text('Place trouvée'));
      await tester.tap(find.text('Place trouvée'));
      await tester.pump();
      expect(controller.state.phase, ParkingMapPhase.guiding);
      await insist(tester);
      await tester.tap(find.text('Sur cet appareil'));
      await tester.pump();
      await tester.pump();
      expect(store.session?.position, position);
      expect(
        find.textContaining('Voiture notée à 90\u00A0m près'),
        findsOneWidget,
      );
    });

    testWidgets('une seconde mesure qui tarde ne retient pas le départ', (
      tester,
    ) async {
      final (controller, _) = await pumpWith(tester, [
        within(90),
      ], goesSilent: true);
      await leave(tester);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(seconds: 4));
      expect(controller.state.phase, ParkingMapPhase.preview);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(controller.state.phase, ParkingMapPhase.guiding);
    });

    group('sous terre', () {
      const entrance = LatLng(48.8602, 2.3488);
      LocationSample lastPoint(Duration age) => LocationSample(
        position: entrance,
        timestamp: DateTime.now().subtract(age),
        accuracyMeters: 6,
      );
      LocationResult at(LatLng place, double meters) => LocationResult.success(
        LocationSample(
          position: place,
          timestamp: DateTime.now(),
          accuracyMeters: meters,
        ),
      );

      /// Se gare [silence] après un dernier point vieux de [age].
      Future<ParkedSession?> parkAfter(
        WidgetTester tester,
        Duration age, {
        LocationResult? then,
        Duration silence = Duration.zero,
      }) async {
        final samples = StreamController<LocationSample>();
        addTearDown(samples.close);
        final (_, store) = await pumpWith(
          tester,
          [within(5), ?then],
          samples: samples.stream,
          goesSilent: then == null,
        );
        await leave(tester);
        await tester.pump();
        // Daté au dernier moment : monter l'écran peut prendre du temps.
        samples.add(lastPoint(age));
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(silence));
        await tester.ensureVisible(find.text('Place trouvée'));
        await tester.tap(find.text('Place trouvée'));
        // Jamais plus de quatre secondes d'attente.
        await tester.pump(const Duration(seconds: 4));
        await tester.pump();
        await tester.tap(find.text('Sur cet appareil'));
        await tester.pump();
        await tester.pump();
        return store.session;
      }

      testWidgets('la voiture est notée là où le signal s’est arrêté', (
        tester,
      ) async {
        final session = await parkAfter(
          tester,
          const Duration(milliseconds: 19500),
          silence: const Duration(milliseconds: 600),
        );
        expect(session?.position, entrance);
        expect(find.textContaining('au dernier point connu'), findsOneWidget);
      });

      testWidgets('une mesure vague tout près confirme ce point', (
        tester,
      ) async {
        final session = await parkAfter(
          tester,
          const Duration(seconds: 8),
          then: at(const LatLng(48.8608, 2.3490), 120),
        );
        expect(session?.position, entrance);
        expect(find.textContaining('Voiture notée'), findsNothing);
      });

      testWidgets('une mesure vague plus loin le remplace, et on le dit', (
        tester,
      ) async {
        const beyond = LatLng(48.8690, 2.3488);
        final session = await parkAfter(
          tester,
          const Duration(seconds: 8),
          then: at(beyond, 120),
        );
        expect(session?.position, beyond);
        expect(find.textContaining('notée à 120\u00A0m près'), findsOneWidget);
      });
    });

    testWidgets('« Place trouvée » à 400\u00A0m près : le guidage continue', (
      tester,
    ) async {
      final (controller, store) = await pumpWith(tester, [
        within(5),
        within(400),
      ]);
      await leave(tester);
      await tester.ensureVisible(find.text('Place trouvée'));
      await tester.tap(find.text('Place trouvée'));
      await insist(tester);
      expect(controller.state.phase, ParkingMapPhase.guiding);
      expect(find.textContaining('trop vague pour noter'), findsOneWidget);
      expect(store.session, isNull);
    });
  });

  testWidgets('annuler le consentement conserve le guidage sans partage', (
    tester,
  ) async {
    var reports = 0;
    final controller = await _readyController(
      report: (_, _) async {
        reports++;
        return true;
      },
    );
    expect(await controller.startGuidance(position), isTrue);
    addTearDown(controller.dispose);
    final store = _FakeSessionStore(null);
    await _pumpMap(tester, controller: controller, store: store);

    await tester.ensureVisible(find.text('Place trouvée'));
    await tester.tap(find.text('Place trouvée'));
    await tester.pump();
    await tester.tap(find.text('Annuler'));
    await tester.pump();

    expect(controller.state.phase, ParkingMapPhase.guiding);
    expect(controller.state.parkedPosition, isNull);
    expect(store.session, isNull);
    expect(reports, 0);
  });

  testWidgets('une panne du partage conserve la session locale', (
    tester,
  ) async {
    var reports = 0;
    final controller = await _readyController(
      report: (_, _) async {
        reports++;
        throw StateError('backend indisponible');
      },
    );
    expect(await controller.startGuidance(position), isTrue);
    addTearDown(controller.dispose);
    final store = _FakeSessionStore(null);
    await _pumpMap(tester, controller: controller, store: store);

    await tester.ensureVisible(find.text('Place trouvée'));
    await tester.tap(find.text('Place trouvée'));
    await tester.pump();
    await tester.tap(find.text('Partager la zone'));
    await tester.pump();
    await tester.pump();

    expect(controller.state.parkedPosition, position);
    expect(controller.state.phase, ParkingMapPhase.ready);
    expect(store.session?.sharedWithCommunity, isFalse);
    expect(reports, 1);

    await _tapRelease(tester);
    await tester.pump();
    await tester.pump();

    expect(store.cleared, isTrue);
    expect(controller.state.parkedPosition, isNull);
    expect(reports, 1);
  });

  testWidgets('un partage confirmé est persisté puis libéré sur le réseau', (
    tester,
  ) async {
    final reportedTypes = <String>[];
    final parkedReport = Completer<bool>();
    final controller = await _readyController(
      report: (type, _) {
        reportedTypes.add(type);
        return type == 'parked'
            ? parkedReport.future
            : Future<bool>.value(true);
      },
    );
    expect(await controller.startGuidance(position), isTrue);
    addTearDown(controller.dispose);
    final store = _FakeSessionStore(null);
    await _pumpMap(tester, controller: controller, store: store);

    await tester.ensureVisible(find.text('Place trouvée'));
    await tester.tap(find.text('Place trouvée'));
    await tester.pump();
    await tester.tap(find.text('Partager la zone'));
    await tester.pump();

    expect(store.session?.sharedWithCommunity, isFalse);
    expect(reportedTypes, ['parked']);

    parkedReport.complete(true);
    await tester.pump();

    expect(store.session?.sharedWithCommunity, isTrue);
    expect(reportedTypes, ['parked']);

    await _tapRelease(tester);
    await tester.pump();
    await tester.pump();

    expect(store.cleared, isTrue);
    expect(controller.state.parkedPosition, isNull);
    expect(reportedTypes, ['parked', 'freed']);
  });

  testWidgets('une session restaurée non partagée se libère sans réseau', (
    tester,
  ) async {
    var reports = 0;
    final controller = _controller(
      report: (_, _) async {
        reports++;
        return true;
      },
    );
    addTearDown(controller.dispose);
    final store = _FakeSessionStore(
      ParkedSession(
        position: position,
        parkedAt: DateTime.now().subtract(const Duration(minutes: 5)),
      ),
    );
    await _pumpMap(tester, controller: controller, store: store);
    await tester.pump();

    await _tapRelease(tester);
    await tester.pump();

    expect(store.cleared, isTrue);
    expect(controller.state.parkedPosition, isNull);
    expect(reports, 0);
  });

  testWidgets(
    'libérer pendant la confirmation locale ne ressuscite pas la session',
    (tester) async {
      final reportedTypes = <String>[];
      final controller = await _readyController(
        report: (type, _) async {
          reportedTypes.add(type);
          return true;
        },
      );
      expect(await controller.startGuidance(position), isTrue);
      addTearDown(controller.dispose);
      final store = _DelayedSharedSessionStore();
      await _pumpMap(tester, controller: controller, store: store);

      await tester.ensureVisible(find.text('Place trouvée'));
      await tester.tap(find.text('Place trouvée'));
      await tester.pump();
      await tester.tap(find.text('Partager la zone'));
      await tester.pump();
      await store.sharedSaveStarted.future;

      expect(reportedTypes, ['parked']);
      expect(find.text('Je libère ma place'), findsOneWidget);
      await _tapRelease(tester);
      await tester.pump();
      expect(controller.state.parkedPosition, isNull);

      store.completeSharedSave.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(store.session, isNull);
      expect(reportedTypes, ['parked', 'freed']);
    },
  );

  testWidgets('une seconde mesure GPS invalide bloque Place trouvée', (
    tester,
  ) async {
    final controller = await _readyController();
    addTearDown(controller.dispose);
    final store = _FakeSessionStore(null);
    final location = _FakeLocationService(
      results: [
        LocationResult.success(
          LocationSample(
            position: position,
            timestamp: DateTime.now(),
            accuracyMeters: 5,
          ),
        ),
        LocationResult.success(
          LocationSample(
            position: position,
            timestamp: DateTime.now().subtract(const Duration(minutes: 1)),
            accuracyMeters: 5,
          ),
        ),
      ],
    );
    await _pumpMap(
      tester,
      controller: controller,
      store: store,
      locationService: location,
    );
    await tester.ensureVisible(find.text('Démarrer avec le GPS'));
    await tester.tap(find.text('Démarrer avec le GPS'));
    await tester.pump();
    expect(controller.state.phase, ParkingMapPhase.guiding);

    await tester.ensureVisible(find.text('Place trouvée'));
    await tester.tap(find.text('Place trouvée'));
    for (var attempt = 0; attempt < 5; attempt++) {
      await tester.pump(const Duration(milliseconds: 600));
    }

    expect(find.text('Mémoriser votre stationnement'), findsNothing);
    expect(find.textContaining('Position GPS trop ancienne'), findsOneWidget);
    expect(controller.state.phase, ParkingMapPhase.guiding);
    expect(store.session, isNull);
  });
}

/// La fiche « voiture garée » est défilante (minuteur, repère, retour à
/// pied) : avec la police de test, plus large que la police réelle, le
/// bouton de libération peut se trouver sous la ligne de flottaison.
Future<void> _tapRelease(WidgetTester tester) async {
  final button = find.text('Je libère ma place');
  // La fiche de la voiture se déplie.
  await tester.pump(const Duration(milliseconds: 500));
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
}

Future<void> _pumpMap(
  WidgetTester tester, {
  required ParkingMapController controller,
  required ParkingSessionStore store,
  LocationService? locationService,
  Size size = const Size(390, 844),
  double textScaleFactor = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ParkRadarTheme.light,
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScaleFactor),
        ),
        child: MapScreen(
          speechEngine: RecordingSpeech(),
          controller: controller,
          locationService: locationService ?? _FakeLocationService(),
          parkingSessionStore: store,
        ),
      ),
    ),
  );
  await tester.pump();
}
