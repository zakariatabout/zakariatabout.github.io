import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/destination_view.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/curb_rules.dart';

import 'support/osm.dart';
import 'support/world.dart';

ParkingGarage _garage(
  String name,
  LatLng around, {
  double meters = 200,
  LiveOccupancy? live,
  String? hours,
  bool isPublic = true,
  bool isSubscribersOnly = false,
}) => ParkingGarage(
  id: name,
  name: name,
  position: LatLng(around.latitude + meters / 111195, around.longitude),
  isPublic: isPublic,
  live: live,
  hoursLabel: hours,
  isSubscribersOnly: isSubscribersOnly,
  source: GarageSource.openStreetMap,
);

ChargingStation _station(
  LatLng around, {
  double meters = 100,
  bool live = false,
  int available = 0,
  int occupied = 0,
}) => ChargingStation(
  address: 'Station $meters',
  position: LatLng(around.latitude + meters / 111195, around.longitude),
  totalPoints: available + occupied,
  availablePoints: available,
  occupiedPoints: occupied,
  unavailablePoints: 0,
  hasLiveStatus: live,
);

DestinationView _view(ParkingMapState state, {PlaceLens? lens}) =>
    DestinationView.of(state, now: now, chosenLens: lens);

void main() {
  test('Berlin : le tour devant, compté en rues, sans temps promis', () async {
    final map = recordedCity(recordedArea('berlin', berlin));
    addTearDown(map.dispose);
    await map.selectDestination(at('Kreuzberg, Berlin', berlin));
    final view = _view(map.state);
    expect(view.advice, StreetAdvice.loop);
    expect(view.lens, PlaceLens.street);
    expect(view.title, matches(RegExp(r'^\d rues où se garer$')));
    expect(view.subtitle, endsWith('laces permises, pas forcément libres'));
    expect(view.subtitle, isNot(contains('min')));
  });

  test('Tokyo : rues inconnues, les parkings passent devant', () async {
    final map = recordedCity(
      recordedArea('tokyo', tokyo),
      insights: (_) async =>
          CityInsights(garages: [_garage('Shibuya Flag Parking', tokyo)]),
    );
    addTearDown(map.dispose);
    await map.selectDestination(at('Shibuya, Tokyo', tokyo));
    final view = _view(map.state);
    expect(view.advice, StreetAdvice.exploring);
    expect(view.lens, PlaceLens.garages);
    expect(view.title, '1 parking à proximité');
    expect(view.subtitle, 'Dès 200\u00A0m · places libres non publiées ici');
    expect(view.bestGarage!.garage.name, 'Shibuya Flag Parking');

    // Le choix de l'utilisateur l'emporte.
    final street = _view(map.state, lens: PlaceLens.street);
    expect(street.lens, PlaceLens.street);
    expect(street.title, matches(RegExp(r'^\d rues à explorer$')));
    expect(street.subtitle, endsWith('lisez les panneaux'));
  });

  test(
    'un parking d’accès inconnu se propose, il ne se conseille pas',
    () async {
      Future<ParkingMapState> around(List<ParkingGarage> garages) async {
        final map = recordedCity(
          recordedArea('tokyo', tokyo),
          insights: (_) async => CityInsights(garages: garages),
        );
        addTearDown(map.dispose);
        await map.selectDestination(at('Shibuya, Tokyo', tokyo));
        return map.state;
      }

      final unsure = _garage('Barrière ?', tokyo, meters: 120, isPublic: false);
      // Rien de sûr à pied d'ici : on mène à l'adresse.
      for (final garages in [
        [unsure],
        [unsure, _garage('Trop loin', tokyo, meters: 700)],
      ]) {
        final view = _view(await around(garages));
        expect(view.lens, PlaceLens.street);
        expect(view.targetGarage, isNull);
        // L'onglet, lui, le montre toujours, et l'on peut y aller.
        expect(view.bestGarage!.garage.name, 'Barrière ?');
        final chosen = _view(await around(garages), lens: PlaceLens.garages);
        expect(chosen.targetGarage!.garage.name, 'Barrière ?');
      }

      // Ouvert à tous, un peu plus loin : la liste et le bouton commencent par
      // lui.
      final view = _view(
        await around([unsure, _garage('Ouvert à tous', tokyo, meters: 480)]),
      );
      expect(view.lens, PlaceLens.garages);
      expect(view.targetGarage!.garage.name, 'Ouvert à tous');
      expect(
        [for (final garage in view.garages) garage.garage.name],
        ['Ouvert à tous', 'Barrière ?'],
      );
      expect(view.subtitle, startsWith('Dès 120\u00A0m'));
    },
  );

  test(
    'déjà sur place, un parking d’accès inconnu vaut mieux que rien',
    () async {
      final map = recordedCity(
        recordedArea('tokyo', tokyo),
        insights: (_) async => CityInsights(
          garages: [_garage('Barrière ?', tokyo, meters: 120, isPublic: false)],
        ),
      );
      addTearDown(map.dispose);
      map.updateUserPosition(tokyo);
      await map.selectDestination(at('Autour de moi', tokyo));
      final view = _view(map.state);
      expect(view.lens, PlaceLens.garages);
      expect(view.targetGarage!.garage.name, 'Barrière ?');
    },
  );

  test('New York : la part renseignée est dite, jamais 0 %', () async {
    final map = recordedCity(recordedArea('new_york', newYork));
    addTearDown(map.dispose);
    await map.selectDestination(at('Times Square', newYork));
    final view = _view(map.state);
    expect(view.advice, StreetAdvice.exploring);
    // Aucun parking chargé : la rue reste devant, et le dit.
    expect(view.lens, PlaceLens.street);
    final share = RegExp(
      '^Règles publiées à (\\d+) %\u00A0:',
    ).firstMatch(view.subtitle)!;
    expect(int.parse(share.group(1)!), inInclusiveRange(1, 34));
  });

  test('Los Angeles : les places vues libres font le titre', () async {
    final map = controller(
      streets: (_) async => const [],
      spots: (_) async => [
        meters(1, states: const [true, true, false]),
      ],
    );
    addTearDown(map.dispose);
    await map.selectDestination(at('Los Angeles', losAngeles));
    expect(_view(map.state).title, '2 places libres repérées');
    expect(_view(map.state).subtitle, 'Vues par capteur à l’instant');

    // Pour ce soir, un capteur ne dit plus rien.
    map.setArrivalHour(20);
    final tonight = _view(map.state);
    expect(tonight.title, '1 rue où se garer');
    expect(tonight.subtitle, 'Places permises, pas forcément libres');
  });

  test('parkings : le nombre où l’on peut entrer, et le direct', () async {
    final live = LiveOccupancy(
      asOf: now.subtract(const Duration(minutes: 3)),
      provider: 'Ville de Gand',
      freeSpaces: 87,
    );
    final map = recordedCity(
      recordedArea('tokyo', tokyo),
      insights: (_) async => CityInsights(
        garages: [
          _garage('Ouvert', tokyo, meters: 300, live: live),
          _garage('Abonnés', tokyo, meters: 50, isSubscribersOnly: true),
          _garage('De nuit', tokyo, meters: 100, hours: 'Mo-Su 02:00-05:00'),
        ],
      ),
    );
    addTearDown(map.dispose);
    await map.selectDestination(at('Tokyo', tokyo));
    // 15 h UTC : minuit à Tokyo, le parking « de nuit » est fermé.
    final view = _view(map.state, lens: PlaceLens.garages);
    expect(view.title, '1 parking à proximité');
    expect(view.subtitle, 'Dès 300\u00A0m · places libres en direct pour 1');
    expect(view.bestGarage!.garage.name, 'Ouvert');

    // Arrivée à 3 h : il est ouvert, et le direct ne compte plus.
    map.setArrivalHour(3);
    final night = _view(map.state, lens: PlaceLens.garages);
    expect(night.title, '2 parkings à proximité');
    expect(night.subtitle, 'Dès 100\u00A0m · places libres non publiées ici');
    expect(night.bestGarage!.garage.name, 'De nuit');
  });

  test('parkings : aucun, en panne ou en cours ne se confondent pas', () async {
    final answer = Completer<CityInsights>();
    final map = recordedCity(
      recordedArea('tokyo', tokyo),
      insights: (_) => answer.future,
    );
    addTearDown(map.dispose);
    await map.selectDestination(at('Tokyo', tokyo));
    expect(
      _view(map.state, lens: PlaceLens.garages).title,
      'Recherche des parkings…',
    );
    expect(_view(map.state).arePlacesLoading, isTrue);
    expect(_view(map.state).isGarageCountKnown, isFalse);

    answer.complete(const CityInsights());
    await pumpEventQueue();
    final none = _view(map.state, lens: PlaceLens.garages);
    expect(none.title, 'Aucun parking recensé');
    expect(none.isGarageCountKnown, isTrue);
    expect(none.bestGarage, isNull);

    final down = recordedCity(
      recordedArea('tokyo', tokyo),
      insights: (_) async =>
          const CityInsights(unavailableSources: {CityDataSource.osmGarages}),
    );
    addTearDown(down.dispose);
    await down.selectDestination(at('Tokyo', tokyo));
    final unknown = _view(down.state, lens: PlaceLens.garages);
    expect(unknown.title, 'Parkings non chargés');
    expect(unknown.isGarageCountKnown, isFalse);
  });

  test('bornes : l’état en direct quand il est publié', () async {
    final map = recordedCity(
      recordedArea('tokyo', tokyo),
      insights: (_) async => CityInsights(
        chargingStations: [
          _station(tokyo, meters: 300, live: true, available: 2, occupied: 2),
          _station(tokyo, meters: 100, live: true, occupied: 4),
        ],
      ),
    );
    addTearDown(map.dispose);
    await map.selectDestination(at('Tokyo', tokyo));
    final view = _view(map.state, lens: PlaceLens.charging);
    expect(view.title, '2 bornes libres');
    expect(view.subtitle, 'Dès 100\u00A0m · disponibilité en direct');
    expect(view.stations.first.address, 'Station 100.0');
    // La plus proche est prise : la suivante est proposée.
    expect(view.bestStation!.address, 'Station 300.0');
  });

  test('bornes sans état, puis toutes occupées, puis absentes', () async {
    Future<DestinationView> charging(List<ChargingStation> stations) async {
      final map = recordedCity(
        recordedArea('tokyo', tokyo),
        insights: (_) async => CityInsights(chargingStations: stations),
      );
      addTearDown(map.dispose);
      await map.selectDestination(at('Tokyo', tokyo));
      return _view(map.state, lens: PlaceLens.charging);
    }

    final unknown = await charging([_station(tokyo)]);
    expect(unknown.title, '1 station de recharge');
    expect(unknown.subtitle, 'Dès 100\u00A0m · disponibilité non publiée ici');
    expect(unknown.bestStation, isNotNull);

    final busy = await charging([_station(tokyo, live: true, occupied: 3)]);
    expect(busy.title, 'Bornes toutes occupées');
    expect(busy.bestStation, isNull);

    // Plus de bornes ici : l'onglet disparaît, la fiche retombe ailleurs.
    final none = await charging(const []);
    expect(none.lens, isNot(PlaceLens.charging));
  });

  test('panne des règles de rue : dite comme une panne', () async {
    final map = controller(
      streets: (_) async => const [],
      spots: (_) async => throw const FormatException('panne'),
    );
    addTearDown(map.dispose);
    await map.selectDestination(at('Istanbul', const LatLng(41.0082, 28.9784)));
    final view = _view(map.state);
    expect(view.advice, StreetAdvice.failed);
    expect(view.title, 'Règles de rue non chargées');
  });

  test('toutes les places prises ne veut pas dire interdit', () async {
    final map = controller(
      streets: (_) async => const [],
      spots: (_) async => [
        meters(1, states: const [false, false]),
      ],
    );
    addTearDown(map.dispose);
    await map.selectDestination(at('Los Angeles', losAngeles));
    final view = _view(map.state);
    expect(view.advice, StreetAdvice.nothingNow);
    expect(view.title, 'Aucune place libre repérée');
    expect(view.subtitle, 'Toutes prises d’après les capteurs, à l’instant');
    expect(view.streets.single.vacantPlaces, 0);
  });

  test('rien de permis à l’heure voulue', () async {
    // La seule rue du quartier interdit l'arrêt.
    final street = meters(1);
    final map = controller(
      streets: (_) async => const [],
      spots: (_) async => [
        ParkingSpot(
          origin: street.origin,
          regime: street.regime,
          points: street.points,
          streetName: street.streetName,
          capacity: street.capacity,
          sourceId: street.sourceId,
          timeZoneId: street.timeZoneId,
          block: street.block,
          rules: const CurbRules(
            fee: TimedValue(base: 'yes'),
            restriction: TimedValue(base: 'no_stopping'),
          ),
        ),
      ],
    );
    addTearDown(map.dispose);
    await map.selectDestination(at('Los Angeles', losAngeles));
    final view = _view(map.state);
    expect(view.advice, StreetAdvice.nothingNow);
    expect(view.title, 'Aucune rue à conseiller');
    expect(view.subtitle, startsWith('Rien de permis à cette heure'));
    expect(view.streets, isEmpty);

    map.setArrivalHour(20);
    expect(
      _view(map.state).subtitle,
      startsWith('Rien de permis à l’heure choisie'),
    );
  });
}
