import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/services/search_loop_planner.dart';

const dest = LatLng(48.8566, 2.3522);

ScoredSegment scored({
  required int id,
  required double pFree,
  double offsetDegrees = 0.001, // ~110 m
}) {
  final seg = StreetSegment(
    id: id,
    name: 'Rue $id',
    highwayType: 'residential',
    points: [
      LatLng(dest.latitude + offsetDegrees, dest.longitude),
      LatLng(dest.latitude + offsetDegrees, dest.longitude + 0.002),
    ],
  );
  return ScoredSegment(
    segment: seg,
    capacity: 20,
    occupancy: 0.9,
    probabilityFree: pFree,
  );
}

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
    expect(loop.cumulativeProbability, greaterThan(0.5));
    expect(loop.cumulativeProbability, lessThan(0.75));
  });

  test('temps de recherche espéré positif et borné par la boucle', () {
    final loop = planner.plan([
      for (var i = 0; i < 5; i++) scored(id: i, pFree: 0.4),
    ], dest);
    expect(loop.expectedSearchMinutes, greaterThan(0));
    expect(loop.expectedSearchMinutes, lessThan(30));
  });

  test('la difficulté produit suit les seuils de temps de recherche', () {
    expect(SearchDifficulty.fromMinutes(0), SearchDifficulty.easy);
    expect(SearchDifficulty.fromMinutes(2.9), SearchDifficulty.easy);
    expect(SearchDifficulty.fromMinutes(3), SearchDifficulty.moderate);
    expect(SearchDifficulty.fromMinutes(7.9), SearchDifficulty.moderate);
    expect(SearchDifficulty.fromMinutes(8), SearchDifficulty.hard);
    expect(SearchDifficulty.fromMinutes(14.9), SearchDifficulty.hard);
    expect(SearchDifficulty.fromMinutes(15), SearchDifficulty.veryHard);
  });

  test('une boucle facile expose une difficulté facile', () {
    final loop = planner.plan([scored(id: 1, pFree: 0.9)], dest);
    expect(loop.difficulty, SearchDifficulty.easy);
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

    List<int> ids(SearchLoop? loop) => [
      for (final segment in loop!.orderedSegments) segment.segment.id,
    ];

    test('ni durée, ni difficulté, ni probabilité', () {
      final loop = planner.planByPlaces([street(1), street(2)], dest)!;

      expect(loop.isEstimated, isFalse);
      expect(loop.expectedSearchMinutes, isNull);
      expect(loop.difficulty, isNull);
      expect(loop.cumulativeProbability, 0);
      expect(loop.places, 20);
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
