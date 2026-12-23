import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/scene3d/scene_palette.dart';
import 'package:parking_app/scene3d/sun.dart';

void main() {
  const paris = LatLng(48.8566, 2.3522);

  test('à midi solaire, le soleil culmine au sud à Paris', () {
    // Solstice d'hiver : 90° − 48,86° − 23,44°.
    final winter = SunPosition.at(DateTime.utc(2026, 12, 21, 11, 49), paris);
    expect(winter.elevation, closeTo(17.7, 0.5));
    expect(winter.azimuth, closeTo(180, 1.5));

    // Solstice d'été : 90° − 48,86° + 23,44°.
    final summer = SunPosition.at(DateTime.utc(2026, 6, 21, 11, 52), paris);
    expect(summer.elevation, closeTo(64.6, 0.5));
    expect(summer.azimuth, closeTo(180, 2.5));
  });

  test('à Sydney, il est au nord', () {
    final sun = SunPosition.at(
      DateTime.utc(2026, 12, 22, 1, 53),
      const LatLng(-33.8688, 151.2093),
    );
    expect(sun.elevation, closeTo(79.6, 0.6));
    final fromNorth = sun.azimuth > 180 ? 360 - sun.azimuth : sun.azimuth;
    expect(fromNorth, lessThan(12));
  });

  test('le matin à l’est, le soir à l’ouest, la nuit sous l’horizon', () {
    final morning = SunPosition.at(DateTime.utc(2026, 3, 20, 7), paris);
    final evening = SunPosition.at(DateTime.utc(2026, 3, 20, 17), paris);
    final night = SunPosition.at(DateTime.utc(2026, 3, 20, 0), paris);
    expect(morning.azimuth, inInclusiveRange(80, 115));
    expect(evening.azimuth, inInclusiveRange(250, 280));
    expect(night.elevation, lessThan(-30));
  });

  test('la ville s’assombrit à mesure que le soleil se couche', () {
    double light(double elevation) =>
        ScenePalette.forSun(elevation).ground.computeLuminance();

    expect(light(40), greaterThan(0.7));
    expect(light(-20), lessThan(0.1));
    expect(light(-3), lessThan(light(3)));
    expect(light(-9), lessThanOrEqualTo(light(-3)));
    // Un nom reste lisible sur son liseré à toute heure.
    for (final elevation in const [40.0, 6.0, 0.0, -4.0, -8.0, -20.0]) {
      final palette = ScenePalette.forSun(elevation);
      final contrast = _contrast(palette.label, palette.labelHalo);
      expect(contrast, greaterThan(4.5), reason: 'soleil à $elevation°');
    }
  });
}

double _contrast(Color a, Color b) {
  final (first, second) = (a.computeLuminance(), b.computeLuminance());
  final (light, dark) = first > second ? (first, second) : (second, first);
  return (light + 0.05) / (dark + 0.05);
}
