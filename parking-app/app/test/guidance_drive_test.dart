import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/route_progress_tracker.dart';
import 'package:parking_app/services/routing_service.dart';
import 'package:parking_app/services/voice_guidance_service.dart';

import 'support/speech.dart';

const _start = LatLng(48.8500, 2.3500);
const _firstCorner = LatLng(48.8518, 2.3500);
const _secondCorner = LatLng(48.8518, 2.35274);
const _end = LatLng(48.8527, 2.35274);

/// 200 m vers le nord, 201 m vers l'est, 100 m vers le nord.
final _route = DrivingRoute(
  points: const [_start, _firstCorner, _secondCorner, _end],
  durationSeconds: 90,
  distanceMeters: 501,
  steps: [
    _step('Démarrez sur Rue A', 'depart', _start, 200),
    _step('Tournez à droite sur Rue B', 'turn:right', _firstCorner, 201),
    _step('Tournez à gauche sur Rue C', 'turn:left', _secondCorner, 100),
    _step('Vous êtes arrivé', 'arrive', _end, 0),
  ],
);

RouteStep _step(
  String instruction,
  String maneuver,
  LatLng location,
  double distance,
) => RouteStep(
  instruction: instruction,
  maneuver: maneuver,
  location: location,
  durationSeconds: distance / 6,
  distanceMeters: distance,
);

LatLng _between(LatLng a, LatLng b, double fraction) => LatLng(
  a.latitude + (b.latitude - a.latitude) * fraction,
  a.longitude + (b.longitude - a.longitude) * fraction,
);

LatLng _at(double meters) => switch (meters) {
  <= 200 => _between(_start, _firstCorner, meters / 200),
  <= 401 => _between(_firstCorner, _secondCorner, (meters - 200) / 201),
  _ => _between(_secondCorner, _end, (meters - 401) / 100),
};

void main() {
  test('le bandeau garde un virage jusqu’au carrefour', () {
    final tracker = RouteProgressTracker();
    String shownAt(double meters) =>
        _route.steps[tracker.update(_route, _at(meters)).stepIndex].instruction;

    expect(shownAt(0), 'Tournez à droite sur Rue B');
    expect(shownAt(165), 'Tournez à droite sur Rue B');
    expect(shownAt(188), 'Tournez à droite sur Rue B');
    expect(shownAt(203), 'Tournez à gauche sur Rue C');
    expect(shownAt(389), 'Tournez à gauche sur Rue C');
    expect(shownAt(404), 'Vous êtes arrivé');
  });

  test('après un demi-tour au fond d’une impasse, le trajet avance', () {
    final tracker = RouteProgressTracker();
    final back = DrivingRoute(
      points: const [_start, _firstCorner, _start],
      durationSeconds: 60,
      distanceMeters: 400,
    );

    // Une mesure par seconde : aucune ne tombe au fond exactement.
    for (var meters = 3.0; meters <= 400; meters += 8) {
      final position = _at(meters <= 200 ? meters : 400 - meters);
      final along = tracker.update(back, position).alongRouteMeters;
      // Au fond, l'aller et le retour se confondent le temps d'une mesure.
      expect(along, closeTo(meters, meters > 195 && meters < 210 ? 12 : 1));
    }
  });

  test('un trajet entier : ce que la voix dit, et où', () async {
    final tracker = RouteProgressTracker();
    final engine = RecordingSpeech();
    final voice = VoiceGuidanceService(engine: engine)..startTrip();
    final heard = <(int, String)>[];

    // 30 km/h, une mesure GPS par seconde.
    const speed = 8.3;
    for (var meters = 0.0; meters <= 501; meters += speed) {
      final snapshot = tracker.update(_route, _at(meters));
      final before = engine.spoken.length;
      await voice.onProgress(
        snapshot,
        _route.steps[snapshot.stepIndex],
        nextStep: _route.steps.elementAtOrNull(snapshot.stepIndex + 1),
        speedMetersPerSecond: speed,
      );
      if (snapshot.remainingRouteMeters <= 25) await voice.announceArrival();
      for (final sentence in engine.spoken.skip(before)) {
        heard.add((meters.round(), sentence));
      }
    }

    expect(heard, const [
      (0, 'Le guidage démarre. Dans 200 mètres, tournez à droite sur Rue B'),
      (83, 'Dans 100 mètres, tournez à droite sur Rue B'),
      // L'ordre tombe trois à quatre secondes avant chaque virage.
      (174, 'Tournez à droite sur Rue B'),
      (199, 'Dans 200 mètres, tournez à gauche sur Rue C'),
      (282, 'Dans 100 mètres, tournez à gauche sur Rue C'),
      (374, 'Tournez à gauche sur Rue C'),
      (398, 'Dans 100 mètres, vous arrivez à destination'),
      (481, 'Vous êtes arrivé.'),
    ]);
  });
}
