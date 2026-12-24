import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/osm_area.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/street_source.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/cities/city_streets.dart';
import 'package:parking_app/services/cities/geo_box.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/osm_curb_parser.dart';

import '../support/cities.dart';

const _center = LatLng(45, 5);

/// Point à [east] et [north] mètres du centre.
LatLng _p(double east, double north) => LatLng(
  _center.latitude + north / 111195,
  _center.longitude + east / (111195 * 0.70711),
);

OsmFeature _street(int id, String name, List<LatLng> points) => OsmFeature(
  type: 'way',
  id: id,
  tags: {
    'highway': 'residential',
    'name': name,
    'parking:both': 'lane',
    'parking:both:fee': 'no',
  },
  lines: [points],
);

/// Main Street va d'ouest en est ; Oak Street la croise, vers le nord.
final _area = OsmArea(
  center: _center,
  features: [
    _street(1, 'Main Street', [_p(-100, 0), _p(100, 0)]),
    _street(2, 'Oak Street', [_p(0, 0), _p(0, 100)]),
  ],
);

CityCurb _curb(
  String id,
  List<LatLng> points, {
  List<CurbTerm> terms = const [CurbTerm.free()],
  int? capacity = 2,
  String? street,
  String? stretch,
}) => CityCurb.of(
  terms,
  id: id,
  points: points,
  capacity: capacity,
  streetName: street,
  stretch: stretch,
);

List<ParkingSpot> _spots(
  List<CityCurb> curbs, {
  OsmArea? area,
  StreetSource source = testCity,
}) => CityStreets(
  area ?? _area,
  timeZoneId: 'Europe/Paris',
).spotsOf(source, curbs);

void main() {
  test('un trottoir trouve sa rue, son côté et son pâté de maisons', () {
    final [south, north] = _spots([
      _curb('s', [_p(20, -6), _p(40, -6)]),
      _curb('n', [_p(20, 6), _p(40, 6)]),
    ]);

    expect(south.streetName, 'Main Street');
    expect(south.sideLabel, 'Côté sud');
    expect(north.sideLabel, 'Côté nord');
    expect(south.block!.id, north.block!.id);
    expect(south.origin, StreetRulesOrigin.city);
    expect(south.source, testCity);
    expect(south.sourceId, 'test:s');
    expect(south.timeZoneId, 'Europe/Paris');
    expect(south.capacitySource, ParkingCapacitySource.calculated);
  });

  test('au coin, la direction du trottoir choisit la rue', () {
    // À 8 m de Main Street et à 6 m d'Oak Street, mais parallèle à la première.
    final [spot] = _spots([
      _curb('coin', [_p(4, 5), _p(12, 5)]),
    ]);
    expect(spot.streetName, 'Main Street');
  });

  test('le nom donné par la ville départage deux rues voisines', () {
    final area = OsmArea(
      center: _center,
      features: [
        _street(1, 'Main Street', [_p(-100, 0), _p(100, 0)]),
        _street(3, 'Back Lane', [_p(-100, 14), _p(100, 14)]),
      ],
    );
    ParkingSpot at(String? street) => _spots([
      _curb('a', [_p(20, 8), _p(40, 8)], street: street),
    ], area: area).single;

    expect(at(null).streetName, 'Back Lane', reason: 'la plus proche');
    expect(at('MAIN ST').streetName, 'Main Street');
    expect(at('MAIN ST').sideLabel, 'Côté nord');
  });

  test('un même nom se reconnaît sous l’écriture de chaque ville', () {
    String nameOf(String mapped, String published) => _spots(
      [
        _curb('a', [_p(20, 6), _p(40, 6)], street: published),
      ],
      area: OsmArea(
        center: _center,
        features: [
          _street(1, mapped, [_p(-100, 0), _p(100, 0)]),
        ],
      ),
    ).single.streetName!;

    for (final (mapped, published) in [
      ('Carrer de Villarroel', 'VILLARROEL'),
      ('Carrer del Comte d’Urgell', "COMTE D'URGELL"),
      ('Avinguda del Paral·lel', 'PARAL.LEL'),
      ('Rue de la République', 'RUE DE LA REPUBLIQUE'),
      ('Allées Charles de Fitte', 'ALLEES CHARLES DE FITTE'),
      ('E Street Northwest', 'E ST NW'),
      ('D Street Northwest', 'D ST NW'),
      ('East Capitol Street', 'E CAPITOL ST'),
      ('South Street', 'SOUTH ST'),
      ('Saint Pauls Terrace', 'ST PAULS TCE'),
      ('Avenue Road', 'AVENUE RD'),
      ('1st Avenue', '1ST AVE'),
    ]) {
      expect(nameOf(mapped, published), mapped);
    }
    // Deux rues qui n'ont en commun que « rue de la ».
    expect(
      nameOf('Rue de la Halle', 'RUE DE LA REPUBLIQUE'),
      'Rue De La Republique',
    );
  });

  test('une place d’angle porte le nom de sa rue, comme sur la carte', () {
    // En pan coupé, elle ne longe aucune des deux rues.
    String nameOf(String published) => _spots(
      [
        _curb('a', [_p(8, 14), _p(18, 4)], street: published),
      ],
      area: OsmArea(
        center: _center,
        features: [
          _street(1, 'Carrer del Comte Borrell', [_p(0, -90), _p(0, 90)]),
          _street(2, 'Carrer del Comte d’Urgell', [_p(130, -90), _p(130, 90)]),
          _street(3, 'Carrer de Sepúlveda', [_p(-90, 0), _p(200, 0)]),
          _street(4, 'Carrer de Sant Antoni Abat', [_p(30, 30), _p(30, 90)]),
          _street(5, 'Ronda de Sant Antoni', [_p(60, 30), _p(60, 90)]),
        ],
      ),
    ).single.streetName!;
    expect(nameOf('SANT ANTONI'), 'Ronda de Sant Antoni');
    expect(nameOf('SANT ANTONI ABAT'), 'Carrer de Sant Antoni Abat');
    expect(nameOf('SEPULVEDA'), 'Carrer de Sepúlveda');
    expect(nameOf('COMTE BORRELL'), 'Carrer del Comte Borrell');
    expect(nameOf("COMTE D'URGELL"), 'Carrer del Comte d’Urgell');
    expect(nameOf("COMTE D'ARAGO"), "Comte D'Arago");
    expect(nameOf("O'FARRELL ST"), "O'Farrell St");
  });

  test('un grand axe est une rue, un tunnel n’en est pas une', () {
    OsmArea area(String type, [Map<String, String> tags = const {}]) => OsmArea(
      center: _center,
      features: [
        OsmFeature(
          type: 'way',
          id: 1,
          tags: {'highway': type, 'name': 'Camden Street', ...tags},
          lines: [
            [_p(-100, 0), _p(100, 0)],
          ],
        ),
      ],
    );
    String? sideOf(OsmArea area) => _spots([
      _curb('a', [_p(20, 6), _p(40, 6)], street: 'CAMDEN STREET'),
    ], area: area).single.sideLabel;
    expect(sideOf(area('trunk')), 'Côté nord');
    expect(sideOf(area('trunk', {'tunnel': 'yes'})), isNull);
    expect(sideOf(area('motorway')), isNull);
  });

  test('un nom inconnu de la carte reste celui de la ville', () {
    final [spot] = _spots([
      _curb('a', [_p(20, -6), _p(40, -6)], street: 'ELM ST'),
    ]);
    expect(spot.streetName, 'Elm St');
    expect(spot.block, isNotNull, reason: 'c’est bien là, sous un autre nom');
  });

  test('loin de toute rue : le trottoir garde sa place et son pâté', () {
    final [spot] = _spots([
      _curb('a', [_p(20, -60), _p(40, -60)], stretch: '12'),
    ]);
    expect(spot.block!.id, 'test:12');
    expect(spot.sideLabel, isNull);
  });

  test('deux bouts qui se touchent n’en font qu’un, dans l’ordre', () {
    final [spot] = _spots([
      // Le second est dessiné à l'envers, comme le font certaines villes.
      _curb('b', [_p(40, -6), _p(30, -6)], capacity: 3),
      _curb('a', [_p(20, -6), _p(30, -6)]),
    ]);
    expect(spot.capacity, 5);
    expect(
      [for (final point in spot.points) point.longitude],
      [
        for (final east in [20.0, 30.0, 30.0, 40.0])
          closeTo(_p(east, 0).longitude, 1e-9),
      ],
    );
  });

  test('une entrée de garage, une autre règle ou l’autre côté séparent', () {
    int count(CityCurb other) => _spots([
      _curb('a', [_p(20, -6), _p(30, -6)]),
      other,
    ]).length;

    expect(count(_curb('b', [_p(30.5, -6), _p(40, -6)])), 1);
    expect(count(_curb('b', [_p(33, -6), _p(40, -6)])), 2);
    expect(count(_curb('b', [_p(30, 6), _p(40, 6)])), 2);
    expect(
      count(
        _curb('b', [_p(30, -6), _p(40, -6)], terms: const [CurbTerm.paid()]),
      ),
      2,
    );
  });

  test('un bout où aucune voiture ne tient n’est pas proposé', () {
    expect(
      _spots([
        _curb('a', [_p(20, -6), _p(22, -6)], capacity: 0),
      ]),
      isEmpty,
    );
    // Il complète pourtant son voisin.
    expect(
      _spots([
        _curb('a', [_p(20, -6), _p(22, -6)], capacity: 0),
        _curb('b', [_p(22, -6), _p(30, -6)], capacity: 1),
      ]).single.capacity,
      1,
    );
    // Interdit, il le reste.
    expect(
      _spots([
        _curb(
          'a',
          [_p(20, -6), _p(22, -6)],
          capacity: 0,
          terms: const [CurbTerm.forbidden()],
        ),
      ]).single.regime,
      ParkingRegime.interdit,
    );
  });

  group('ce que la carte des contributeurs ajoute', () {
    final mapped = const OsmCurbParser().spots(_area);
    Set<String> kept(
      List<ParkingSpot> published, {
      Iterable<GeoBox> described = const [],
    }) => {
      for (final spot in CityStreets(
        _area,
      ).withoutPublished(mapped, published, described: described))
        '${spot.streetName} ${spot.sideLabel}',
    };

    test('les côtés que la ville décrit cèdent la place', () {
      expect(mapped, hasLength(greaterThan(3)));
      final all = kept(const []);
      expect(all, {
        'Main Street Côté nord',
        'Main Street Côté sud',
        'Oak Street Côté est',
        'Oak Street Côté ouest',
      });
      final left = kept(
        _spots([
          _curb('w', [_p(-40, -6), _p(-20, -6)]),
          _curb('e', [_p(20, -6), _p(40, -6)]),
        ]),
      );
      expect(left, all.difference({'Main Street Côté sud'}));
    });

    test('une seule place d’une source partielle ne dit pas le trottoir', () {
      const partial = StreetSource(
        id: 'partial',
        city: 'Test',
        publisher: 'Test',
        url: 'https://example.test',
        license: 'CC0',
      );
      List<ParkingSpot> published(int places) => _spots([
        _curb('w', [_p(-40, -6), _p(-20, -6)], capacity: places),
      ], source: partial);

      expect(kept(published(1)), contains('Main Street Côté sud'));
      expect(kept(published(2)), isNot(contains('Main Street Côté sud')));
    });

    test('au-delà du cadre demandé, une ville qui publie tout sait mieux', () {
      final south = _p(-200, 20);
      final north = _p(200, 200);
      final window = GeoBox(
        south: south.latitude,
        west: south.longitude,
        north: north.latitude,
        east: north.longitude,
      );
      expect(kept(const [], described: [window]), {
        'Oak Street Côté est',
        'Oak Street Côté ouest',
      });
    });
  });

  test('le terre-plein d’une avenue n’ajoute pas un trait d’interdiction', () {
    final area = OsmArea(
      center: _center,
      features: [
        OsmFeature(
          type: 'way',
          id: 9,
          tags: const {
            'highway': 'primary',
            'name': 'Broadway',
            'parking:left': 'no',
            'parking:right': 'lane',
          },
          lines: [
            [_p(-100, 0), _p(100, 0)],
          ],
        ),
      ],
    );
    final mapped = const OsmCurbParser().spots(area);
    Set<ParkingRegime> kept(List<GeoBox> described) => {
      for (final spot in CityStreets(
        area,
      ).withoutPublished(mapped, const [], described: described))
        spot.regime,
    };
    expect(kept(const []), contains(ParkingRegime.interdit));
    expect(kept([GeoBox.around(_center, 400)]), {ParkingRegime.autre});
  });

  test('sans carte, la ville suffit', () {
    final [spot] = const CityStreetsWithoutMap().spots;
    expect(spot.block, isNull);
    expect(spot.streetName, 'Main St');
  });
}

/// OpenStreetMap en panne.
class CityStreetsWithoutMap {
  const CityStreetsWithoutMap();

  List<ParkingSpot> get spots => CityStreets(null).spotsOf(testCity, [
    _curb('a', [_p(20, -6), _p(40, -6)], street: 'MAIN ST'),
  ]);
}
