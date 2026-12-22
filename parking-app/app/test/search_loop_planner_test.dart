import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/driving_times.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/services/search_loop_planner.dart';

const dest = LatLng(48.8566, 2.3522);

ScoredSegment scored({
  required int id,
  required double pFree,
  double offsetDegrees = 0.001, // ~110 m
  double east = 0,
}) {
  final seg = StreetSegment(
    id: id,
    name: 'Rue $id',
    highwayType: 'residential',
    points: [
      LatLng(dest.latitude + offsetDegrees, dest.longitude + east),
      LatLng(dest.latitude + offsetDegrees, dest.longitude + east + 0.002),
    ],
  );
  return ScoredSegment(
    segment: seg,
    capacity: 20,
    occupancy: 0.9,
    probabilityFree: pFree,
  );
}

/// Temps de conduite entre la destination (rang 0) et les rues, dans l'ordre
/// de [streets] : [usual] secondes, sauf les trajets de [seconds].
DrivingTimes drivingTimes(
  List<ScoredSegment> streets, {
  double usual = 60,
  Map<(int from, int to), double> seconds = const {},
}) {
  final count = streets.length + 1;
  return DrivingTimes(
    [dest, for (final street in streets) street.segment.midpoint],
    [
      for (var from = 0; from < count; from++)
        [
          for (var to = 0; to < count; to++)
            seconds[(from, to)] ?? (from == to ? 0 : usual),
        ],
    ],
  );
}

List<int> ids(SearchLoop? loop) => [
  for (final step in loop!.orderedSegments) step.segment.id,
];

void main() {
  const planner = SearchLoopPlanner();

  test('décote les rues proches au lieu de les supposer indépendantes', () {
    final loop = planner.plan([
      for (var i = 0; i < 20; i++) scored(id: i, pFree: 0.7),
    ], dest);
    expect(loop.orderedSegments.length, greaterThan(2));
    expect(loop.cumulativeProbability, lessThan(0.99));
    expect(loop.isCalibrated, isFalse);
  });

  test('respecte le nombre maximal de tronçons', () {
    final loop = planner.plan([
      for (var i = 0; i < 30; i++) scored(id: i, pFree: 0.1),
    ], dest);
    expect(loop.orderedSegments.length, lessThanOrEqualTo(6));
  });

  test('exclut les rues trop loin pour marcher', () {
    final near = scored(id: 1, pFree: 0.5, offsetDegrees: 0.001);
    final far = scored(id: 2, pFree: 0.99, offsetDegrees: 0.02); // ~2,2 km
    final loop = planner.plan([near, far], dest);
    expect(loop.orderedSegments.map((s) => s.segment.id), contains(1));
    expect(loop.orderedSegments.map((s) => s.segment.id), isNot(contains(2)));
  });

  test('privilégie les rues proches à probabilité égale', () {
    final near = scored(id: 1, pFree: 0.5, offsetDegrees: 0.001);
    final farther = scored(id: 2, pFree: 0.5, offsetDegrees: 0.004);
    final loop = planner.plan([near, farther], dest);
    expect(loop.orderedSegments.first.segment.id, 1);
  });

  test('la deuxième rue proche apporte un gain décoté', () {
    final loop = planner.plan([
      scored(id: 1, pFree: 0.5),
      scored(id: 2, pFree: 0.5),
    ], dest);
    // Le modèle n'est pas étalonné : ses chances sont ramenées à 40 %, puis la
    // rue voisine n'en garde qu'un quart. 1 - (1 - 0,20) × (1 - 0,05).
    expect(loop.cumulativeProbability, closeTo(0.24, 1e-9));
  });

  test('la difficulté produit suit les seuils de temps de recherche', () {
    expect(SearchDifficulty.fromMinutes(0), SearchDifficulty.easy);
    expect(SearchDifficulty.fromMinutes(4.9), SearchDifficulty.easy);
    expect(SearchDifficulty.fromMinutes(5), SearchDifficulty.moderate);
    expect(SearchDifficulty.fromMinutes(9.9), SearchDifficulty.moderate);
    expect(SearchDifficulty.fromMinutes(10), SearchDifficulty.hard);
    expect(SearchDifficulty.fromMinutes(19.9), SearchDifficulty.hard);
    expect(SearchDifficulty.fromMinutes(20), SearchDifficulty.veryHard);
  });

  group('avec les temps de conduite', () {
    test('sans eux, aucune durée n’est annoncée', () {
      final loop = planner.plan([
        for (var i = 0; i < 5; i++) scored(id: i, pFree: 0.4),
      ], dest);
      expect(loop.searchMinutes, isNull);
      expect(loop.difficulty, isNull);
      expect(loop.tourDuration, isNull);
      // De quoi les demander.
      expect(loop.contenders, hasLength(5));
    });

    test('une seule rue : la durée se vérifie à la main', () {
      final street = [scored(id: 1, pFree: 0.9)];
      final loop = planner.plan(street, dest, times: drivingTimes(street));
      // Trouvé au premier passage, à 60 s, avec 36 % de chances. Sinon un
      // tour de pâté de maisons, 120 s, autant de fois qu'il faut : la rue a
      // alors retrouvé 39 % de ses chances, soit 16 % par passage.
      // 60 + 0,64 × 120 / 0,161 = 537 s.
      expect(loop.searchMinutes, closeTo(8.95, 0.01));
      expect(loop.difficulty, SearchDifficulty.moderate);
      expect(loop.tourDuration, const Duration(minutes: 2));
    });

    test('un quartier saturé demande bien plus qu’un tour', () {
      List<ScoredSegment> streets(double pFree) => [
        for (var i = 0; i < 6; i++)
          scored(id: i, pFree: pFree, offsetDegrees: 0.0005 * i),
      ];
      double minutes(double pFree) => planner
          .plan(streets(pFree), dest, times: drivingTimes(streets(pFree)))
          .searchMinutes!;
      expect(minutes(0.9), lessThan(minutes(0.4)));
      expect(minutes(0.4), lessThan(minutes(0.1)));
      expect(
        SearchDifficulty.fromMinutes(minutes(0.05)),
        SearchDifficulty.veryHard,
      );
    });

    test('un sens unique renverse l’ordre du tour', () {
      final streets = [
        scored(id: 1, pFree: 0.5),
        scored(id: 2, pFree: 0.5, offsetDegrees: 0.003),
      ];
      expect(ids(planner.plan(streets, dest)), [1, 2]);
      // La rue 1 est la plus proche, mais il faut cinq minutes pour y entrer.
      final times = drivingTimes(streets, seconds: {(0, 1): 300});
      final loop = planner.plan(streets, dest, times: times);
      expect(ids(loop), [2, 1]);
      // Destination, rue 2, rue 1, destination.
      expect(loop.tourDuration, const Duration(minutes: 3));
    });

    test('une rue qu’aucune route ne dessert est laissée de côté', () {
      final streets = [
        scored(id: 1, pFree: 0.9),
        scored(id: 2, pFree: 0.3, offsetDegrees: 0.003),
      ];
      final loop = planner.plan(
        streets,
        dest,
        times: drivingTimes(
          streets,
          seconds: {(0, 1): double.infinity, (2, 1): double.infinity},
        ),
      );
      expect(ids(loop), [2]);
    });

    test('des temps qui ne couvrent pas les rues ne servent pas', () {
      final loop = planner.plan(
        [scored(id: 1, pFree: 0.5), scored(id: 2, pFree: 0.5, east: 0.004)],
        dest,
        times: drivingTimes([scored(id: 1, pFree: 0.5)]),
      );
      expect(loop.searchMinutes, isNull);
      expect(loop.orderedSegments, hasLength(2));
    });

    test('un tour affiché ne change que pour gagner nettement', () {
      final streets = [
        scored(id: 1, pFree: 0.5),
        scored(id: 2, pFree: 0.5, offsetDegrees: 0.003),
      ];
      SearchLoop plan(double toFirst, {SearchLoop? current}) => planner.plan(
        streets,
        dest,
        times: drivingTimes(streets, seconds: {(0, 1): toFirst}),
        current: current,
      );
      final shown = plan(30);
      expect(ids(shown), [1, 2]);
      // Un léger mieux dans l'autre sens : l'affichage ne bouge pas.
      expect(ids(plan(170)), [2, 1]);
      expect(ids(plan(170, current: shown)), [1, 2]);
      // Sept minutes pour entrer dans la première : il change.
      expect(ids(plan(420, current: shown)), [2, 1]);
    });

    test('seize rues au plus entrent en lice', () {
      final loop = planner.plan([
        for (var i = 0; i < 40; i++)
          scored(id: i, pFree: 0.5, offsetDegrees: 0.0001 * i),
      ], dest);
      expect(loop.contenders, hasLength(16));
      expect(loop.orderedSegments, hasLength(6));
    });
  });

  group('tour sans modèle de disponibilité', () {
    LoopCandidate street(
      int id, {
      int places = 10,
      int occupied = 0,
      int vacant = 0,
      double offsetDegrees = 0.001,
    }) => LoopCandidate(
      segment: scored(id: id, pFree: 0, offsetDegrees: offsetDegrees).segment,
      places: places,
      occupiedPlaces: occupied,
      vacantPlaces: vacant,
    );

    test('ni durée, ni difficulté, ni probabilité', () {
      final loop = planner.planByPlaces([street(1), street(2)], dest)!;

      expect(loop.isEstimated, isFalse);
      expect(loop.searchMinutes, isNull);
      expect(loop.difficulty, isNull);
      expect(loop.cumulativeProbability, 0);
      expect(loop.places, 20);
    });

    test('les temps de conduite donnent sa durée, jamais celle de la '
        'recherche', () {
      final streets = [street(1), street(2, offsetDegrees: 0.003)];
      final loop = planner.planByPlaces(
        streets,
        dest,
        times: drivingTimes([
          for (final candidate in streets)
            scored(
              id: candidate.segment.id,
              pFree: 0,
              offsetDegrees:
                  candidate.segment.midpoint.latitude - dest.latitude,
            ),
        ], usual: 45),
      )!;

      expect(loop.tourDuration, const Duration(seconds: 135));
      expect(loop.searchMinutes, isNull);
      expect(loop.difficulty, isNull);
      expect(loop.cumulativeProbability, 0);
    });

    test('six rues au plus, les plus fournies et les plus proches', () {
      final loop = planner.planByPlaces([
        for (var i = 0; i < 10; i++) street(i, places: i < 6 ? 12 : 1),
        street(20, places: 200, offsetDegrees: 0.02),
      ], dest);

      expect(ids(loop).toSet(), {0, 1, 2, 3, 4, 5});
    });

    test('une place vue libre par un capteur passe devant', () {
      final loop = const SearchLoopPlanner(maxSegments: 1).planByPlaces([
        street(1, places: 15),
        street(2, places: 3, occupied: 2, vacant: 1),
      ], dest);

      expect(ids(loop), [2]);
    });

    test('tout occupé d après les capteurs : rue écartée', () {
      expect(planner.planByPlaces([street(1, occupied: 10)], dest), isNull);
      expect(planner.planByPlaces(const [], dest), isNull);
    });
  });
}
