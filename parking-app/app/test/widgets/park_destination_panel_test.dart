import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/destination_view.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/controllers/street_options.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/map/place_layers.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/garage_summary.dart';
import 'package:parking_app/widgets/park_destination_panel.dart';
import 'package:parking_app/widgets/park_place_rows.dart';
import 'package:parking_app/widgets/park_stay_sheet.dart';

import '../support/osm.dart';
import '../support/world.dart';

ParkingGarage _garage(
  String name,
  LatLng around, {
  double meters = 200,
  String? hours,
  String? charge,
}) => ParkingGarage(
  id: name,
  name: name,
  position: LatLng(around.latitude + meters / 111195, around.longitude),
  isPublic: true,
  hoursLabel: hours,
  chargeLabel: charge,
  source: GarageSource.openStreetMap,
);

ChargingStation _station(LatLng around, String address) => ChargingStation(
  address: address,
  position: LatLng(around.latitude + 0.001, around.longitude),
  totalPoints: 2,
  availablePoints: 0,
  occupiedPoints: 0,
  unavailablePoints: 0,
  hasLiveStatus: false,
);

/// Ce que l'utilisateur a touché, dans l'ordre.
final List<String> _taps = [];

Future<void> _pump(
  WidgetTester tester,
  ParkingMapState state, {
  PlaceLens? lens,
  bool canPlan = true,
  Size size = const Size(390, 640),
  double textScale = 1,
  bool dark = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  _taps.clear();
  var chosen = lens;
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? ParkRadarTheme.dark : ParkRadarTheme.light,
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: app!,
      ),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => ParkDestinationPanel(
            state: state,
            view: DestinationView.of(state, now: now, chosenLens: chosen),
            now: now,
            streetColor: (street) =>
                streetColor(street, context.parkRadarColors),
            isFavorite: false,
            onToggleFavorite: () => _taps.add('favori'),
            onLensSelected: (lens) {
              _taps.add('onglet ${lens.name}');
              setState(() => chosen = lens);
            },
            onOpenSection: (section) => _taps.add('section'),
            onOpenStreet: (street) => _taps.add('rue ${street.name}'),
            onOpenGarage: (garage) => _taps.add('fiche ${garage.garage.name}'),
            onGoToGarage: (garage) => _taps.add('vers ${garage.garage.name}'),
            onOpenStation: (station) => _taps.add('fiche ${station.address}'),
            onGoToStation: (station) => _taps.add('vers ${station.address}'),
            onGoToDestination: () => _taps.add('vers l’adresse'),
            onStart: () => _taps.add('tour'),
            onLeaveEarly: () => _taps.add('dès que possible'),
            onPreview: () => _taps.add('aperçu'),
            onClosePreview: () => _taps.add('fermer'),
            onRetry: () => _taps.add('réessayer'),
            onPickArrival: canPlan ? () => _taps.add('heure') : null,
            onPickStay: () => _taps.add('durée'),
            onDemo: () => _taps.add('démo'),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// État d'une vraie ville, lu dans sa réponse enregistrée.
Future<ParkingMapState> _state(
  WidgetTester tester,
  String city,
  LatLng center, {
  CityInsights insights = const CityInsights(),
}) async {
  final map = recordedCity(
    recordedArea(city, center),
    insights: (_) async => insights,
  );
  addTearDown(map.dispose);
  await tester.runAsync(() => map.selectDestination(at(city, center)));
  return map.state;
}

void main() {
  testWidgets('rues encore en chargement : on peut déjà partir', (
    tester,
  ) async {
    _taps.clear();
    await _pump(
      tester,
      const ParkingMapState(
        phase: ParkingMapPhase.loading,
        query: 'Rue de Test',
        destination: LatLng(48.8674, 2.3636),
        destinationLabel: 'Rue de Test, Paris',
        streetStatus: DataLayerStatus.loading,
        legalStatus: DataLayerStatus.loading,
      ),
    );
    await tester.tap(find.text('Y aller'));
    expect(_taps, ['dès que possible']);
  });

  testWidgets('Berlin : le tour, ses rues et leur règle', (tester) async {
    final state = await _state(tester, 'berlin', berlin);
    await _pump(tester, state);

    expect(find.textContaining('rues où se garer'), findsOneWidget);
    expect(find.textContaining('Tour conseillé'), findsOneWidget);
    final rows = tester.widgetList<ParkStreetRow>(find.byType(ParkStreetRow));
    final expected = listedStreets(DestinationView.of(state, now: now).streets);
    expect(rows.length, expected.length <= 4 ? expected.length : 3);
    expect(rows.first.option.name, expected.first.name);
    // Chaque ligne dit combien de places, et à quelle distance à pied.
    expect(find.textContaining('min à pied'), findsWidgets);
    expect(
      find.textContaining('contributeurs d’OpenStreetMap'),
      findsOneWidget,
    );
    // Rien d'estimé hors de Paris : aucun temps de recherche.
    expect(find.textContaining('de recherche'), findsNothing);

    await tester.tap(find.byType(ParkStreetRow).first);
    await tester.tap(find.byTooltip('Changer l’heure d’arrivée'));
    await tester.tap(find.byTooltip('Ajouter aux favoris'));
    await tester.tap(find.byTooltip('Prévisualiser la boucle'));
    await tester.tap(find.byTooltip('Voir une démo du guidage'));
    await tester.tap(find.text('Y aller'));
    expect(_taps, [
      'rue ${expected.first.name}',
      'heure',
      'favori',
      'aperçu',
      'démo',
      'tour',
    ]);
  });

  testWidgets('le prix d’un séjour, dans la rue et au parking', (tester) async {
    final priced = await _state(
      tester,
      'berlin',
      berlin,
      insights: CityInsights(
        garages: [_garage('Parkhaus Hof', berlin, charge: '2.50 EUR/hour')],
      ),
    );
    await _pump(tester, priced);
    final line = find.textContaining('parking 5\u00A0€');
    expect(line, findsOneWidget);
    await tester.tap(line);
    expect(_taps, ['durée']);

    // Sans aucun prix, pas de ligne vide.
    final silent = await _state(tester, 'tokyo', tokyo);
    await _pump(tester, silent);
    expect(find.byType(ParkStayLine), findsNothing);
  });

  testWidgets('une longue liste se déplie d’un geste', (tester) async {
    final state = await _state(
      tester,
      'tokyo',
      tokyo,
      insights: CityInsights(
        garages: [
          for (var i = 1; i <= 7; i++)
            _garage('Parking $i', tokyo, meters: i * 100),
        ],
      ),
    );
    await _pump(tester, state);
    expect(find.byType(ParkGarageRow), findsNWidgets(3));
    await tester.tap(find.byKey(const Key('show-all')));
    await tester.pump();
    expect(find.byType(ParkGarageRow), findsNWidgets(7));
    expect(find.byKey(const Key('show-all')), findsNothing);
  });

  testWidgets('une seule ligne de trop ne vaut pas un bouton', (tester) async {
    final state = await _state(
      tester,
      'tokyo',
      tokyo,
      insights: CityInsights(
        garages: [
          for (var i = 1; i <= 4; i++)
            _garage('Parking $i', tokyo, meters: i * 100),
        ],
      ),
    );
    await _pump(tester, state);
    expect(find.byType(ParkGarageRow), findsNWidgets(4));
    expect(find.byKey(const Key('show-all')), findsNothing);
  });

  testWidgets('rue inconnue : le parking d’à côté, à un toucher', (
    tester,
  ) async {
    final state = await _state(
      tester,
      'tokyo',
      tokyo,
      insights: CityInsights(
        garages: [_garage('Shibuya Flag Parking', tokyo)],
        chargingStations: [_station(tokyo, 'Dogen-zaka Street')],
      ),
    );
    await _pump(tester, state, lens: PlaceLens.street);
    expect(find.text('Un parking à proximité'), findsOneWidget);
    expect(
      find.text('Shibuya Flag Parking · 200\u00A0m · 3\u00A0min à pied'),
      findsOne,
    );
    // Sans règle publiée, le tour ne promet rien, et l'adresse reste à un
    // toucher.
    expect(find.text('Explorer ces rues'), findsOneWidget);
    expect(find.textContaining('Tour à explorer'), findsOneWidget);
    expect(find.text('Règle à lire sur place'), findsWidgets);
    expect(find.textContaining('L’app ne sait pas'), findsOneWidget);
    await tester.tap(find.byTooltip('Aller à l’adresse'));

    await tester.tap(find.text('Un parking à proximité'));
    await tester.pump();
    expect(find.text('1 parking à proximité'), findsOneWidget);
    await tester.tap(find.text('Aller à Shibuya Flag Parking'));
    await tester.tap(find.byType(ParkGarageRow));

    await tester.tap(find.byKey(const Key('lens-charging')));
    await tester.pump();
    expect(find.text('1 station de recharge'), findsOneWidget);
    expect(find.textContaining('sans état en direct'), findsOneWidget);
    await tester.tap(find.text('Aller à la borne la plus proche'));
    await tester.tap(find.byType(ParkChargingRow));
    expect(_taps, [
      'vers l’adresse',
      'onglet garages',
      'vers Shibuya Flag Parking',
      'fiche Shibuya Flag Parking',
      'onglet charging',
      'vers Dogen-zaka Street',
      'fiche Dogen-zaka Street',
    ]);
  });

  testWidgets('aucun parking ouvert à cette heure : on va à l’adresse', (
    tester,
  ) async {
    // Il est minuit à Tokyo.
    final state = await _state(
      tester,
      'tokyo',
      tokyo,
      insights: CityInsights(
        garages: [_garage('De jour', tokyo, hours: 'Mo-Su 08:00-20:00')],
      ),
    );
    await _pump(tester, state, lens: PlaceLens.garages);
    expect(find.text('Aucun parking accessible'), findsOneWidget);
    expect(find.textContaining('Fermé à cette heure'), findsOneWidget);
    expect(find.text('Aller à l’adresse'), findsOneWidget);
    // Aucun raccourci vers un parking fermé.
    expect(find.byTooltip('Aller à De jour'), findsNothing);
  });

  testWidgets('en panne : une seule action, réessayer', (tester) async {
    final map = controller(
      streets: (_) async => const [],
      spots: (_) async => throw const FormatException('panne'),
    );
    addTearDown(map.dispose);
    await tester.runAsync(
      () => map.selectDestination(at('Istanbul', const LatLng(41.01, 28.98))),
    );
    await _pump(tester, map.state);
    expect(find.text('Règles de rue non chargées'), findsOneWidget);
    await tester.tap(find.byTooltip('Réessayer'));
    expect(_taps, ['réessayer']);
  });

  testWidgets('heure du lieu inconnue : on ne planifie pas', (tester) async {
    final state = await _state(tester, 'tokyo', tokyo);
    await _pump(tester, state, canPlan: false);
    expect(find.byTooltip('Changer l’heure d’arrivée'), findsNothing);
  });

  testWidgets('Los Angeles : les capteurs, et leur limite', (tester) async {
    final map = controller(
      streets: (_) async => const [],
      spots: (_) async => <ParkingSpot>[
        meters(1, states: const [true, false, false]),
        meters(2, states: const [false, null]),
      ],
    );
    addTearDown(map.dispose);
    await tester.runAsync(
      () => map.selectDestination(at('Los Angeles', losAngeles)),
    );
    await _pump(tester, map.state);
    expect(find.text('1 place libre repérée'), findsOneWidget);
    expect(find.text('1 place libre'), findsOneWidget);
    expect(find.textContaining('aucune vue libre'), findsOneWidget);
    expect(find.textContaining('LADOT'), findsOneWidget);
    expect(
      find.textContaining('peut être prise avant votre arrivée'),
      findsOneWidget,
    );
  });

  for (final dark in [false, true]) {
    testWidgets('petit écran et texte agrandi, ${dark ? 'nuit' : 'jour'} : '
        'chaque onglet tient', (tester) async {
      final state = await _state(
        tester,
        'berlin',
        berlin,
        insights: CityInsights(
          garages: [
            _garage('Parkhaus am Landwehrkanal Kreuzberg Nord', berlin),
          ],
          chargingStations: [_station(berlin, 'Kottbusser Damm 101')],
        ),
      );
      for (final lens in PlaceLens.values) {
        for (final (size, scale) in [
          (const Size(320, 480), 1.3),
          (const Size(320, 480), 2.0),
          (const Size(360, 300), 1.0),
        ]) {
          await _pump(
            tester,
            state,
            lens: lens,
            size: size,
            textScale: scale,
            dark: dark,
          );
          expect(
            tester.takeException(),
            isNull,
            reason: '${lens.name} $size ×$scale',
          );
        }
      }
    });
  }

  testWidgets('très grands caractères : rien d’essentiel n’est coupé', (
    tester,
  ) async {
    const name = 'Parkhaus Landwehrkanal';
    final state = await _state(
      tester,
      'berlin',
      berlin,
      insights: CityInsights(garages: [_garage(name, berlin)]),
    );
    await _pump(
      tester,
      state,
      lens: PlaceLens.garages,
      size: const Size(390, 1600),
      textScale: 2,
    );
    for (final text in [name, 'Y aller']) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(text), matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isFalse, reason: text);
    }
    // Le lecteur d'écran, lui, dit toujours où mène le bouton.
    expect(find.bySemanticsLabel('Aller à $name'), findsOneWidget);
  });

  test('le bouton nomme le parking où il mène', () {
    expect(
      goToGarageLabel(_garage('Parking Bastille', tokyo)),
      'Aller au parking Bastille',
    );
  });
}
