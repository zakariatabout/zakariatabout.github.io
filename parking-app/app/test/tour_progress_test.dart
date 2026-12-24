import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/navigation/tour_progress.dart';
import 'package:parking_app/services/route_progress_tracker.dart';
import 'package:parking_app/services/routing_service.dart';

/// Point à [east] et [north] mètres du coin sud-ouest d'un quartier en damier.
LatLng at(double east, double north) =>
    LatLng(48.85 + north / 111195, 2.35 + east / (111195 * 0.65798));

StreetSegment street(int id, List<LatLng> points) => StreetSegment(
  id: id,
  name: 'Rue $id',
  highwayType: 'residential',
  points: points,
);

DrivingRoute through(List<LatLng> points) {
  const distance = Distance();
  var meters = 0.0;
  for (var index = 1; index < points.length; index++) {
    meters += distance(points[index - 1], points[index]);
  }
  return DrivingRoute(
    points: points,
    durationSeconds: meters / 6,
    distanceMeters: meters,
  );
}

void main() {
  final tracker = RouteProgressTracker();

  test('la rue commence au virage qui y mène et finit au suivant', () {
    // 100 m vers le nord, 150 m dans la rue, puis encore 100 m au nord.
    final route = through([at(0, 0), at(0, 100), at(150, 100), at(150, 200)]);

    final stretch = tracker.stretchesAlong(route, [
      street(1, [at(0, 100), at(150, 100)]),
    ]).single!;

    expect(stretch.fromMeters, closeTo(80, 6));
    expect(stretch.toMeters, closeTo(270, 6));
  });

  test('croiser une rue du tour n’est pas y chercher', () {
    // La rue 1 est coupée à 100 m, puis parcourue au retour.
    final route = through([
      at(75, 0),
      at(75, 300),
      at(200, 300),
      at(200, 100),
      at(0, 100),
    ]);

    final stretch = tracker.stretchesAlong(route, [
      street(1, [at(0, 100), at(150, 100)]),
    ]).single!;

    expect(stretch.fromMeters, greaterThan(600));
  });

  test('longer une rue parallèle n’est pas y chercher', () {
    final route = through([at(0, 0), at(300, 0), at(300, 45), at(0, 45)]);

    final stretch = tracker.stretchesAlong(route, [
      street(1, [at(100, 45), at(250, 45)]),
    ]).single!;

    expect(stretch.fromMeters, greaterThan(345));
  });

  test('les rues se suivent dans l’ordre du tour, même longées deux fois', () {
    final route = through([
      at(0, 0),
      at(200, 0),
      at(200, 100),
      at(0, 100),
      at(0, 0),
      at(200, 0),
    ]);

    final stretches = tracker.stretchesAlong(route, [
      street(1, [at(0, 100), at(200, 100)]),
      street(2, [at(0, 0), at(200, 0)]),
    ]);

    expect(stretches.first!.fromMeters, closeTo(280, 6));
    // Le premier passage dans la rue 2 précède la rue 1 : on attend le second.
    expect(stretches.last!.fromMeters, greaterThan(500));
  });

  test('des places en retrait d’un boulevard comptent, une rue interdite '
      'non', () {
    final route = through([at(0, 0), at(400, 0)]);

    final [beside, away] = tracker.stretchesAlong(route, [
      street(1, [at(100, 35), at(200, 35)]),
      street(2, [at(300, 200), at(350, 200)]),
    ]);

    expect(beside!.fromMeters, closeTo(100, 6));
    expect(beside.toMeters, closeTo(200, 6));
    expect(away, isNull);
  });

  test('avance de rue en rue, et saute celle que l’on ne peut atteindre', () {
    final tour = TourProgress(const [
      RouteStretch(100, 200),
      null,
      RouteStretch(300, 380),
    ]);
    expect((tour.index, tour.isSearching, tour.searched), (0, false, 0));
    expect(tour.nextMeters, 100);

    expect(tour.advance(60), isFalse);
    expect(tour.advance(120), isTrue, reason: 'on entre dans la première');
    expect(tour.advance(150), isFalse, reason: 'on y est déjà');
    expect((tour.index, tour.isSearching, tour.searched), (0, true, 1));
    expect(tour.nextMeters, 300);

    expect(tour.advance(230), isFalse);
    expect((tour.index, tour.isSearching, tour.searched), (2, false, 2));

    expect(tour.advance(310), isTrue);
    expect(tour.advance(400), isFalse);
    expect((tour.index, tour.isSearching, tour.searched), (3, false, 3));
    expect(tour.nextMeters, isNull);
  });

  test('sans tour, rien à suivre', () {
    final tour = TourProgress.none();
    expect(tour.advance(500), isFalse);
    expect(tour.searched, 0);
  });
}
