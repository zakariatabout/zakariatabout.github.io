import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/navigation/foot_guide.dart';
import 'package:parking_app/services/walking_route_service.dart';

void main() {
  const distance = Distance(roundResult: false);
  const car = LatLng(48.8606, 2.3376);

  /// À [north] et [east] mètres de la voiture.
  LatLng at(double north, double east) =>
      distance.offset(distance.offset(car, north, 0), east, 90);

  /// On part de 200 m au sud et 100 m à l'ouest : la rue monte, puis tourne à
  /// droite vers la voiture.
  final corner = at(0, -100);
  final street = WalkingRoute(
    points: [at(-200, -100), corner, at(0, -4)],
    meters: 296,
    seconds: 230,
    turns: const [
      WalkingTurn(along: 200, move: WalkingMove.right, street: 'Rue Castex'),
    ],
  );

  FootGuide guide({bool knowsStreets = true}) =>
      FootGuide(car)..route = knowsStreets ? street : null;

  test('sans connaître les rues, la flèche vise la voiture', () {
    final seen = guide(knowsStreets: false).read(at(-200, -100));
    expect(seen.meters, closeTo(223.6, 2));
    expect(seen.bearing, closeTo(26.6, 1));
    expect(seen.turn, isNull);
    expect(seen.isAstray, isFalse);
  });

  test('sinon elle suit la rue, jamais à travers les immeubles', () {
    final seen = guide().read(at(-150, -97));
    expect(seen.bearing, anyOf(greaterThan(350), lessThan(3)));
    expect(seen.meters, closeTo(250, 3));
    expect(seen.turn!.street, 'Rue Castex');
    expect(seen.metersToTurn, closeTo(150, 2));
    expect(seen.isAstray, isFalse);
  });

  test('un écart de trottoir n’est pas un virage, un vrai coin en est un', () {
    final walk = FootGuide(car)
      ..route = WalkingRoute(
        points: [
          at(-200, -100),
          at(-150, -100),
          // Le trottoir contourne un passage piéton.
          at(-145, -105),
          at(-130, -105),
          at(-125, -100),
          at(-60, -100),
          at(-60, 0),
          at(-4, 0),
        ],
        meters: 310,
        seconds: 240,
        turns: const [
          WalkingTurn(along: 50, move: WalkingMove.left),
          WalkingTurn(along: 57, move: WalkingMove.right),
          WalkingTurn(along: 100, move: WalkingMove.stairs),
          WalkingTurn(along: 146, move: WalkingMove.right, street: 'Quai'),
        ],
      );
    final first = walk.read(at(-198, -100)).turn!;
    expect(first.move, WalkingMove.stairs);
    final corner = walk.read(at(-80, -100));
    expect(corner.turn!.move, WalkingMove.right);
    expect(corner.turn!.street, 'Quai');
    expect(corner.metersToTurn, closeTo(20, 1));
    final last = walk.read(at(-60, -40)).turn!;
    expect(last.move, WalkingMove.left);
    expect(last.street, isNull);
    expect(walk.read(at(-40, 0)).turn, isNull);
  });

  test('dans les derniers pas, plus de virage à annoncer', () {
    final walk = FootGuide(car)
      ..route = WalkingRoute(
        points: [at(-100, -12), at(0, -12), at(0, -2)],
        meters: 110,
        seconds: 85,
        turns: const [WalkingTurn(along: 100, move: WalkingMove.right)],
      );
    expect(walk.read(at(-60, -12)).turn, isNull);
  });

  test('au coin, elle tourne', () {
    final before = guide().read(at(-30, -100));
    final after = guide().read(at(2, -92));
    expect(before.bearing, anyOf(greaterThan(350), lessThan(10)));
    expect(after.bearing, closeTo(95, 8));
    expect(after.turn, isNull);
  });

  test('tout près, elle montre la voiture elle-même', () {
    // De l'autre côté de la rue : le trait passe devant, pas la voiture.
    final seen = guide().read(at(-20, -20));
    expect(seen.bearing, closeTo(45, 2));
    expect(seen.isThere, isFalse);
  });

  test('on y est, même si le GPS tremble', () {
    final walk = guide();
    expect(walk.read(at(0, -16)).isThere, isFalse);
    expect(walk.read(at(0, -11)).isThere, isTrue);
    expect(walk.read(at(8, -20)).isThere, isTrue);
    expect(walk.read(at(0, -30)).isThere, isFalse);
  });

  test('un GPS imprécis dit plus tôt qu’on y est', () {
    expect(guide().read(at(0, -20), accuracy: 40).isThere, isTrue);
    expect(guide().read(at(0, -24), accuracy: 40).isThere, isFalse);
  });

  test('loin du chemin, il en faut un autre', () {
    expect(guide().read(at(-150, -150)).isAstray, isTrue);
    expect(guide().read(at(-150, -150), accuracy: 30).isAstray, isFalse);
    expect(guide().read(at(-150, -120)).isAstray, isFalse);
  });

  test('un chemin réduit à un point ne trompe pas la flèche', () {
    final walk = FootGuide(car)
      ..route = WalkingRoute(points: [car, car], meters: 0, seconds: 0);
    final seen = walk.read(at(-50, 0));
    expect(seen.meters, closeTo(50, 1));
    expect(seen.bearing, anyOf(greaterThan(359), lessThan(1)));
  });
}
