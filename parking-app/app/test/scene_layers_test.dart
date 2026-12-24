import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/map/scene_layers.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/scene3d/local_frame.dart';

const _here = LatLng(48.8566, 2.3522);
const _green = Color(0xFF16A34A);

void main() {
  final frame = LocalFrame(_here);

  Polyline<ParkingSpot> curb(
    List<(double, double)> line, {
    String name = 'RUE DE TEST',
    double border = 2,
    double stroke = 5,
    StrokePattern pattern = const StrokePattern.solid(),
  }) {
    final points = [for (final (x, y) in line) frame.toLatLng(x, y)];
    return Polyline(
      points: points,
      color: _green,
      strokeWidth: stroke,
      borderStrokeWidth: border,
      borderColor: Colors.white,
      pattern: pattern,
      hitValue: ParkingSpot(
        regime: ParkingRegime.gratuit,
        points: points,
        streetName: name,
      ),
    );
  }

  test('un trottoir devient un trait bordé, une place seule un point', () {
    final content = sceneContent(
      frame,
      curbs: [
        curb([(0, 0), (40, 0)]),
        curb([(0, 20), (1, 20)]),
      ],
    );

    final [casing, line] = content.ribbons;
    expect(casing.color, Colors.white.toARGB32());
    expect(line.color, _green.toARGB32());
    expect(casing.width, greaterThan(line.width));
    final dot = content.dots.single;
    expect(dot.y, closeTo(20, 0.01));
    expect(dot.color, _green.toARGB32());
    expect(content.beacons, isEmpty);
    expect(content.landmark, isNull);
  });

  test('un trottoir interdit est plus discret, un prix inconnu pointillé', () {
    final closed = sceneContent(
      frame,
      curbs: [
        curb([(0, 0), (40, 0)], border: 0),
      ],
    ).ribbons.single;
    final open = sceneContent(
      frame,
      curbs: [
        curb([(0, 0), (40, 0)]),
      ],
    ).ribbons.last;
    final dashed = sceneContent(
      frame,
      curbs: [
        curb([
          (0, 0),
          (40, 0),
        ], pattern: StrokePattern.dashed(segments: const [6, 4])),
      ],
    ).ribbons.last;

    expect(closed.width, lessThan(open.width));
    expect(
      dashed.mesh.indices.length,
      greaterThan(2 * open.mesh.indices.length),
    );
  });

  test('les rues du tour sont une bande large, sous les trottoirs', () {
    final content = sceneContent(
      frame,
      bands: [
        Polyline(points: [_here, frame.toLatLng(0, 80)], color: Colors.orange),
      ],
      curbs: [
        curb([(0, 0), (0, 80)]),
      ],
      destination: _here,
    );

    expect(content.ribbons.first.width, greaterThan(8));
    // Vu de loin, le trottoir du tour s'élève pour rester visible.
    expect(content.ribbons.last.curtain, greaterThan(0));
    expect(content.beacons.single.x, closeTo(0, 1e-6));
    expect(content.landmark, isNotNull);
  });

  test('toucher près d’un trottoir choisit le plus proche', () {
    final curbs = [
      curb([(-50, 0), (50, 0)], name: 'SUD'),
      curb([(-50, 12), (50, 12)], name: 'NORD'),
    ];
    String? touched(double x, double y) =>
        touchedAt(curbs, frame.toLatLng(x, y), reach: 8)?.streetName;

    expect(touched(10, 2), 'SUD');
    expect(touched(10, 10), 'NORD');
    expect(touched(10, -20), isNull);
    expect(touched(80, 0), isNull, reason: 'au-delà du bout de la rue');
  });

  test('les repères gardent leur place et leur taille', () {
    final pins = scenePins(const [
      Marker(
        point: _here,
        width: 120,
        height: 40,
        alignment: Alignment.topCenter,
        child: SizedBox(),
      ),
    ]);

    expect(pins.single.size, const Size(120, 40));
    expect(pins.single.alignment, Alignment.topCenter);
    expect(pins.single.point, _here);
    expect(pins.single.lift, 0);
  });

  test('le parking où l’on va flotte au-dessus de la voiture', () {
    final beyond = frame.toLatLng(0, 60);
    final pins = scenePins([
      for (final point in [_here, beyond])
        Marker(point: point, child: const SizedBox()),
    ], raised: beyond);

    expect(pins.first.lift, 0);
    expect(pins.last.lift, greaterThan(5));
  });
}
