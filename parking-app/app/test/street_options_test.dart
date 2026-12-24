import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/controllers/destination_view.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/controllers/street_options.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/services/curb_spot_rules.dart';

import 'support/osm.dart';
import 'support/world.dart';

const _paid = CurbSpotStatus(
  access: CurbSpotAccess.paid,
  headline: 'Payant jusqu’à 22\u00A0h',
);
const _free = CurbSpotStatus(access: CurbSpotAccess.free, headline: 'Gratuit');

StreetOption _street(
  String name, {
  int? step,
  double meters = 100,
  CurbSpotStatus status = _paid,
  int places = 10,
  String? side,
  int? vacant,
  bool estimated = false,
}) => StreetOption(
  name: name,
  step: step,
  distanceMeters: meters,
  status: status,
  places: places,
  side: side,
  vacantPlaces: vacant,
  arePlacesEstimated: estimated,
);

StreetVisit get _visit =>
    (now: now, vehicle: TariffVehicle.car, hasDisabledPermit: false);

void main() {
  group('lignes de la liste', () {
    test('deux portions qui se suivent n’en font qu’une', () {
      final rows = listedStreets([
        _street('Oranienstraße', step: 1, meters: 220, places: 12),
        _street('Oranienstraße', step: 2, meters: 90, places: 8, vacant: 2),
        _street('Naunynstraße', step: 3),
      ]);
      expect(rows, hasLength(2));
      final joined = rows.first;
      expect((joined.step, joined.lastStep), (1, 2));
      expect(joined.places, 20);
      expect(joined.vacantPlaces, 2);
      expect(joined.distanceMeters, 90, reason: 'la portion la plus proche');
      expect(rows.last.lastStep, isNull);
    });

    test('dans un tour, l’ordre du trajet n’est jamais cassé', () {
      final rows = listedStreets([
        _street('Oranienstraße', step: 1),
        _street('Naunynstraße', step: 2),
        _street('Oranienstraße', step: 3),
      ]);
      expect([for (final row in rows) row.step], [1, 2, 3]);
    });

    test('hors tour, une même rue est réunie où qu’elle soit', () {
      final rows = listedStreets([
        _street('West 45th Street'),
        _street('Broadway'),
        _street('West 45th Street', meters: 300),
      ]);
      expect(
        [for (final row in rows) row.name],
        ['West 45th Street', 'Broadway'],
      );
      expect(rows.first.places, 20);
    });

    test('une règle, un côté ou un nom inconnu différents séparent', () {
      expect(
        listedStreets([
          _street('Rue A', step: 1),
          _street('Rue A', step: 2, status: _free),
          _street('Rue A', step: 3, status: _free, side: 'côté sud'),
          _street(StreetSegment.unnamed, step: 4),
          _street(StreetSegment.unnamed, step: 5),
        ]),
        hasLength(5),
      );
    });
  });

  test('nombre de rues : chaque nom une fois, chaque anonyme pour une', () {
    expect(
      countStreets([
        _street('Rue A'),
        _street('Rue A', status: _free),
        _street('Rue B'),
        _street(StreetSegment.unnamed),
        _street(StreetSegment.unnamed),
      ]),
      4,
    );
    expect(countStreets(const []), 0);
  });

  test('Berlin : la liste suit le tour, avec les règles de la rue', () async {
    final map = recordedCity(recordedArea('berlin', berlin));
    addTearDown(map.dispose);
    await map.selectDestination(at('Kreuzberg, Berlin', berlin));
    final state = map.state;

    final streets = loopStreets(state, _visit);
    final steps = state.loop!.orderedSegments;
    expect(streets, hasLength(steps.length));
    for (final (index, street) in streets.indexed) {
      expect(street.step, index + 1);
      expect(street.name, steps[index].segment.name);
      expect(street.status!.access.isOpen, isTrue, reason: street.name);
      expect(street.places, greaterThan(0), reason: street.name);
      expect(street.spot, isNotNull, reason: 'touchable');
      // Aucun capteur à Berlin.
      expect(street.vacantPlaces, isNull);
    }
    // Les mêmes emplacements que ceux dessinés pour le tour.
    expect(
      tourSpots(state).toSet(),
      containsAll([for (final street in streets) street.spot]),
    );

    // Ce qu'on connaît aux alentours, du plus proche au plus éloigné.
    final known = knownStreets(state, _visit);
    expect(known.length, greaterThan(streets.length));
    expect(known.every((street) => street.status!.access.isOpen), isTrue);
    expect(known.every((street) => street.step == null), isTrue);
    for (var i = 1; i < known.length; i++) {
      expect(
        known[i].distanceMeters,
        greaterThanOrEqualTo(known[i - 1].distanceMeters),
      );
    }
  });

  test('Los Angeles : les places que les capteurs disent libres, sauf pour '
      'plus tard', () async {
    final map = controller(
      streets: (_) async => const [],
      spots: (_) async => [
        meters(1, states: const [true, true, false, null]),
        meters(3, states: const [false, false]),
      ],
    );
    addTearDown(map.dispose);
    await map.selectDestination(at('Los Angeles', losAngeles));

    final now_ = loopStreets(map.state, _visit).first;
    expect(now_.name, 'Block 1');
    expect(now_.vacantPlaces, 2);
    expect(now_.places, 4);
    expect(now_.arePlacesEstimated, isFalse, reason: 'places publiées');

    map.setArrivalHour(20);
    final tonight = loopStreets(map.state, _visit);
    expect(tonight.every((street) => street.vacantPlaces == null), isTrue);
  });

  test('sans destination, aucune rue', () {
    const state = ParkingMapState();
    expect(loopStreets(state, _visit), isEmpty);
    expect(knownStreets(state, _visit), isEmpty);
    expect(tourSpots(state), isEmpty);
    expect(
      DestinationView.of(state, now: now).advice,
      isNot(StreetAdvice.loop),
    );
  });
}
