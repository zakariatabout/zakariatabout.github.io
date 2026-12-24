import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/l10n/l10n.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/services/street_portions.dart';
import 'package:parking_app/services/walking.dart';

const origin = LatLng(48.8566, 2.3522);

/// Rangée publiée comme un point, à [east] et [north] mètres de [origin].
ScoredSegment row(
  int id, {
  required double east,
  double north = 0,
  String street = 'Rue Amelot',
  int places = 4,
  double pFree = 0.2,
  bool isPublished = true,
  double length = 0,
}) {
  LatLng at(double x) => LatLng(
    origin.latitude + north / 111320,
    origin.longitude + x / (111320 * math.cos(origin.latitude * math.pi / 180)),
  );
  return ScoredSegment(
    segment: StreetSegment(
      id: id,
      name: street,
      highwayType: 'residential',
      points: [at(east), at(east + length)],
      parkingSourceKey: isPublished ? 'paris:$id' : null,
    ),
    capacity: places,
    occupancy: 0.8,
    probabilityFree: pFree,
  );
}

/// Rangées de chaque portion ; une rangée seule reste elle-même.
List<List<int>> rowsOf(List<ScoredSegment> portions) => [
  for (final portion in portions)
    portion.parts.isEmpty
        ? [portion.segment.id]
        : ([for (final part in portion.parts) part.id]..sort()),
];

void main() {
  test('les rangées d’une rue forment une portion, d’un bout à l’autre', () {
    final portion = streetPortions([
      row(1, east: 0, places: 4),
      row(2, east: 140, places: 6),
      row(3, east: 70, places: 5),
    ]).single;

    expect(portion.capacity, 15);
    expect(portion.segment.name, 'Rue Amelot');
    expect(portion.segment.lengthMeters, closeTo(140, 1));
    expect(
      portion.segment.midpoint.longitude,
      closeTo(row(0, east: 70).segment.midpoint.longitude, 1e-6),
    );
  });

  test('les deux trottoirs ensemble, les deux chaussées séparées', () {
    expect(
      rowsOf(
        streetPortions([
          row(1, east: 0, north: -5),
          row(2, east: 60, north: 5),
        ]),
      ),
      [
        [1, 2],
      ],
    );
    expect(
      rowsOf(
        streetPortions([
          row(1, east: 0),
          row(2, east: 80),
          row(3, east: 0, north: 30),
          row(4, east: 80, north: 30),
        ]),
      ),
      unorderedEquals([
        [1, 2],
        [3, 4],
      ]),
    );
  });

  test('un grand vide ou une longue rue la coupe', () {
    expect(
      rowsOf(streetPortions([row(1, east: 0), row(2, east: 100)])),
      unorderedEquals([
        [1],
        [2],
      ]),
    );
    final long = streetPortions([
      for (var i = 0; i < 6; i++) row(i, east: 60.0 * i),
    ]);
    expect(long, hasLength(2));
    for (final portion in long) {
      expect(portion.segment.lengthMeters, lessThanOrEqualTo(160));
    }
  });

  test('d’autres rues, ou un vrai tracé, ne sont pas touchés', () {
    final rows = [
      row(1, east: 0),
      row(2, east: 40, street: 'Rue Oberkampf'),
      row(3, east: 60, length: 80),
      row(4, east: 20, isPublished: false),
    ];
    expect(streetPortions(rows), unorderedEquals(rows));
  });

  test('ses chances ne s’additionnent pas : les voisines sont décotées', () {
    final portion = streetPortions([
      row(1, east: 0, pFree: 0.5),
      row(2, east: 50, pFree: 0.4),
    ]).single;
    // 1 - (1 - 0,5) × (1 - 0,4 × 0,25)
    expect(portion.probabilityFree, closeTo(0.55, 1e-9));
  });

  test('deux rangées face à face gardent un tracé', () {
    final portion = streetPortions([
      row(1, east: 0, north: -4),
      row(2, east: 1, north: 4),
    ]).single;
    expect(portion.segment.points, hasLength(2));
    expect(portion.capacity, 8);
  });

  test('distance et durée de marche', () {
    expect(formatDistance(4), '0\u00A0m');
    expect(formatDistance(346), '350\u00A0m');
    expect(formatDistance(994), '990\u00A0m');
    expect(formatDistance(996), '1,0\u00A0km');
    expect(formatDistance(1234), '1,2\u00A0km');
    // 300 m à vol d'oiseau, 400 m à pied à 78 m par minute.
    expect(walkMinutes(300), 5);
    expect(walkMinutes(10), 1);
  });
}
