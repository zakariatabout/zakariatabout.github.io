import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/osm_area.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';
import 'package:parking_app/services/osm_curb_parser.dart';

import 'support/osm.dart';

const _origin = LatLng(0, 0);
const _meter = 1 / 111194.93;

/// Rue droite vers l'est, de [length] mètres, à l'équateur (un degré y vaut
/// la même distance dans les deux sens).
OsmFeature _street(
  Map<String, String> tags, {
  int id = 1,
  double from = 0,
  double length = 104,
  double north = 0,
}) => OsmFeature(
  type: 'way',
  id: id,
  tags: {'highway': 'residential', 'name': 'Rue Droite', ...tags},
  lines: [
    [
      LatLng(north * _meter, from * _meter),
      LatLng(north * _meter, (from + length) * _meter),
    ],
  ],
);

List<ParkingSpot> _spots(List<OsmFeature> features) => const OsmCurbParser(
  timeZoneId: 'Europe/Berlin',
).spots(OsmArea(center: _origin, features: features));

double _length(ParkingSpot spot) => const Distance(
  roundResult: false,
).distance(spot.points.first, spot.points.last);

void main() {
  test('sans étiquette, rien : une absence n est jamais une autorisation', () {
    expect(_spots([_street(const {})]), isEmpty);
  });

  test('les jours fériés se savent en France, pas en Alsace ni ailleurs', () {
    bool isPaidAtChristmas(LatLng place, String timeZoneId) {
      final street = OsmFeature(
        type: 'way',
        id: 1,
        tags: const {
          'highway': 'residential',
          'parking:left': 'lane',
          'parking:left:fee': 'no',
          'parking:left:fee:conditional': 'yes @ (Mo-Sa 09:00-19:00; PH off)',
        },
        lines: [
          [place, LatLng(place.latitude, place.longitude + 0.002)],
        ],
      );
      final rules = OsmCurbParser(
        timeZoneId: timeZoneId,
      ).spots(OsmArea(center: place, features: [street])).first.rules!;
      expect(
        rules.at(DateTime.utc(2026, 12, 24, 10)).permission,
        CurbPermission.paid,
      );
      final isPaid =
          rules.at(DateTime.utc(2026, 12, 25, 10)).permission ==
          CurbPermission.paid;
      // L'app avoue ne pas savoir là où elle ne sait pas, et là seulement.
      expect(rules.mentionsHolidays, isPaid);
      return isPaid;
    }

    expect(
      isPaidAtChristmas(const LatLng(44.84, -0.58), 'Europe/Paris'),
      isFalse,
      reason: 'Bordeaux',
    );
    expect(
      isPaidAtChristmas(const LatLng(43.70, 7.27), 'Europe/Paris'),
      isFalse,
      reason: 'Nice',
    );
    for (final (name, place, zone) in const [
      ('Strasbourg', LatLng(48.58, 7.75), 'Europe/Paris'),
      ('Metz', LatLng(49.12, 6.18), 'Europe/Paris'),
      ('Monaco', LatLng(43.74, 7.42), 'Europe/Paris'),
      ('Bruxelles', LatLng(50.85, 4.35), 'Europe/Brussels'),
    ]) {
      expect(isPaidAtChristmas(place, zone), isTrue, reason: name);
    }
  });

  test('chaque côté a sa rangée, décalée du bon côté', () {
    final spots = _spots([
      _street(const {
        'parking:left': 'lane',
        'parking:left:orientation': 'parallel',
        'parking:right': 'lane',
        'parking:right:orientation': 'perpendicular',
      }),
    ]);

    expect(spots, hasLength(2));
    final [left, right] = spots;
    // En roulant vers l'est, la gauche est au nord.
    expect(left.sideLabel, 'Côté nord');
    expect(left.points.first.latitude / _meter, closeTo(3.6, 0.01));
    expect(right.sideLabel, 'Côté sud');
    expect(right.points.first.latitude / _meter, closeTo(-3.6, 0.01));
    expect(left.layout, 'Longitudinal');
    expect(right.layout, 'Bataille');
    // 104 m : 20 voitures en file, 41 en bataille.
    expect(left.capacity, 20);
    expect(right.capacity, 41);
    expect(left.capacitySource, ParkingCapacitySource.calculated);
    expect(left.origin, StreetRulesOrigin.openStreetMap);
    expect(left.timeZoneId, 'Europe/Berlin');
    expect(left.sourceId, 'osm:way/1:left:0');
  });

  test('permis sans autre précision : ni gratuit, ni payant', () {
    final spot = _spots([
      _street(const {'parking:both': 'yes'}),
    ]).first;

    expect(spot.regime, ParkingRegime.autre);
    expect(spot.rules!.at(null).permission, CurbPermission.allowed);
    expect(spot.layout, isNull);
  });

  test('« pas de stationnement » de ce côté : interdit, jamais autorisé', () {
    for (final tags in const [
      {'parking:left': 'no'},
      {'parking:lane:left': 'no_stopping'},
      {'parking:lane:left': 'no', 'parking:both:fee': 'yes'},
      {'parking:left': 'no', 'parking:left:maxstay': '2 hours'},
    ]) {
      final spot = _spots([_street(tags)]).first;
      final status = curbSpotStatus(spot, DateTime.utc(2026, 12, 22, 12));
      expect(status.access, CurbSpotAccess.forbidden, reason: '$tags');
      expect(status.headline, 'Stationnement interdit');
      expect(status.detail, isNull);
    }
    // Interdit le jour, ouvert la nuit : la condition reste lue.
    final [spot] = _spots([
      _street(const {
        'parking:left:restriction': 'no_parking',
        'parking:left:restriction:conditional': 'none @ (20:00-07:00)',
      }),
    ]);
    CurbSpotAccess at(int hour) =>
        curbSpotStatus(spot, DateTime.utc(2026, 12, 22, hour)).access;
    expect(at(12), CurbSpotAccess.forbidden);
    expect(at(21), CurbSpotAccess.allowed);
  });

  test('interdit : la rangée est gardée, sans aucune place', () {
    final spots = _spots([
      _street(const {'parking:both': 'no'}),
      _street(
        const {'parking:right:restriction': 'no_stopping'},
        id: 2,
        north: 50,
      ),
    ]);

    expect(spots, hasLength(3));
    expect(spots.every((s) => s.regime == ParkingRegime.interdit), isTrue);
    expect(spots.every((s) => s.capacity == 0), isTrue);
  });

  test('payant, résidents, livraison, zone', () {
    ParkingRegime regime(Map<String, String> tags) => _spots([
      _street({'parking:right': 'lane', ...tags}),
    ]).single.regime;

    expect(regime(const {'parking:right:fee': 'yes'}), ParkingRegime.payant);
    expect(regime(const {'parking:right:fee': 'no'}), ParkingRegime.gratuit);
    expect(
      regime(const {
        'parking:right:access': 'private',
        'parking:right:private': 'residents',
      }),
      ParkingRegime.resident,
    );
    expect(
      regime(const {'parking:right:restriction': 'loading_only'}),
      ParkingRegime.livraison,
    );
    expect(
      _spots([
        _street(const {'parking:right': 'lane', 'parking:right:zone': '67'}),
      ]).single.residentialZone,
      '67',
    );
  });

  test('un carrefour coupe la rangée et la raccourcit', () {
    final spots = _spots([
      _street(const {'parking:right': 'lane'}, length: 60),
      _street(const {'parking:right': 'lane'}, id: 2, from: 60, length: 60),
      // Rue perpendiculaire, sans étiquette.
      OsmFeature(
        type: 'way',
        id: 3,
        tags: const {'highway': 'residential'},
        lines: [
          [
            const LatLng(-50 * _meter, 60 * _meter),
            const LatLng(0, 60 * _meter),
            const LatLng(50 * _meter, 60 * _meter),
          ],
        ],
      ),
    ]);

    expect(spots, hasLength(2));
    // 60 m moins les 9 m du carrefour, d'un seul bout.
    expect(_length(spots.first), closeTo(51, 0.1));
    expect(_length(spots.last), closeTo(51, 0.1));
  });

  test('ancienne écriture encore lue', () {
    final spots = _spots([
      _street(const {
        'parking:lane:left': 'parallel',
        'parking:lane:right': 'no_parking',
        'parking:condition:left': 'ticket',
        'parking:condition:left:maxstay': '2 h',
      }),
    ]);

    expect(spots.first.regime, ParkingRegime.payant);
    expect(spots.first.layout, 'Longitudinal');
    expect(spots.first.rules!.at(null).maxStay, '2\u00A0h');
    expect(spots.last.regime, ParkingRegime.interdit);
  });

  test('capacité déclarée : reprise pour une rue entière seulement', () {
    final declared = _spots([
      _street(const {'parking:right': 'lane', 'parking:right:capacity': '7'}),
    ]).single;

    expect(declared.capacity, 7);
    expect(declared.capacitySource, ParkingCapacitySource.actual);
  });

  test('aire dessinée à part : axe, capacité et rue la plus proche', () {
    final spots = _spots([
      _street(const {'parking:right': 'separate'}),
      OsmFeature(
        type: 'way',
        id: 9,
        isArea: true,
        tags: const {
          'amenity': 'parking',
          'parking': 'street_side',
          'fee': 'yes',
        },
        // 26 m sur 2 m, au sud de la rue.
        lines: [
          [
            const LatLng(-5 * _meter, 20 * _meter),
            const LatLng(-5 * _meter, 46 * _meter),
            const LatLng(-7 * _meter, 46 * _meter),
            const LatLng(-7 * _meter, 20 * _meter),
            const LatLng(-5 * _meter, 20 * _meter),
          ],
        ],
      ),
    ]);

    final bay = spots.single;
    expect(bay.sourceId, 'osm:way/9');
    expect(bay.streetName, 'Rue Droite');
    expect(bay.sideLabel, 'Côté sud');
    expect(bay.regime, ParkingRegime.payant);
    expect(_length(bay), closeTo(26, 0.1));
    expect(bay.anchor.latitude / _meter, closeTo(-6, 0.01));
    expect(bay.capacity, 5);
  });

  test('place réservée isolée : signalée ; une place ordinaire, non', () {
    OsmFeature space(int id, Map<String, String> tags) => OsmFeature(
      type: 'node',
      id: id,
      tags: {'amenity': 'parking_space', ...tags},
      lines: const [
        [LatLng(4 * _meter, 10 * _meter)],
      ],
    );
    final spots = _spots([
      _street(const {}),
      space(5, const {'parking_space': 'disabled'}),
      space(6, const {'parking_space': 'charging'}),
      space(7, const {}),
    ]);

    expect(spots.map((s) => s.sourceId), ['osm:node/5', 'osm:node/6']);
    expect(spots.first.regime, ParkingRegime.handicap);
    expect(spots.last.rules!.at(null).permission, CurbPermission.chargingOnly);
  });

  test('les deux trottoirs partagent la portion de rue qui les dessert', () {
    final spots = _spots([
      _street(const {'parking:both': 'lane', 'oneway': 'yes'}),
      OsmFeature(
        type: 'node',
        id: 8,
        tags: const {'amenity': 'motorcycle_parking', 'capacity': '12'},
        lines: const [
          [LatLng(-6 * _meter, 40 * _meter)],
        ],
      ),
      OsmFeature(
        type: 'node',
        id: 9,
        tags: const {'amenity': 'motorcycle_parking', 'access': 'private'},
        lines: const [
          [LatLng(-6 * _meter, 60 * _meter)],
        ],
      ),
    ]);

    expect(spots, hasLength(3));
    expect(spots.map((s) => s.block!.id).toSet(), {'way/1:0'});
    expect(spots.first.block!.isOneWay, isTrue);
    // Le parcours suit la chaussée, pas le trottoir.
    expect(spots.first.block!.points.first.latitude, 0);
    final motorcycles = spots.last;
    expect(motorcycles.regime, ParkingRegime.moto);
    expect(motorcycles.capacity, 12);
    expect(motorcycles.streetName, 'Rue Droite');
  });

  test('couverture : longueur renseignée, rangées ouvertes aux voitures', () {
    final area = OsmArea(
      center: _origin,
      features: [
        _street(const {'parking:right': 'lane'}),
        _street(const {'parking:both': 'no'}, id: 2, north: 60),
        _street(const {}, id: 3, north: 120),
        _street(
          const {
            'parking:left': 'lane',
            'parking:left:access': 'private',
            'parking:right': 'separate',
          },
          id: 4,
          north: 180,
        ),
      ],
    );
    final coverage = StreetRulesCoverage.of(
      OsmCurbParser.streets(area),
      const OsmCurbParser().spots(area),
    );

    // 1 + 2 + 0 + 2 côtés décrits, sur 8.
    expect(coverage.taggedShare, closeTo(5 / 8, 0.001));
    expect(coverage.permittedStretches, 1);
    expect(coverage.isUsable, isFalse);
  });

  group('couverture mesurée sur de vraies réponses', () {
    StreetRulesCoverage coverage(String city, LatLng center) {
      final area = recordedArea(city, center);
      return StreetRulesCoverage.of(
        OsmCurbParser.streets(area),
        const OsmCurbParser().spots(area),
      );
    }

    test('Berlin est renseigné : l app peut conseiller un tour', () {
      final result = coverage('berlin', berlin);

      expect(result.taggedShare, greaterThan(0.9));
      expect(result.permittedStretches, greaterThan(200));
      expect(result.isUsable, isTrue);
    });

    test('New York et Tokyo ne le sont pas : elle doit le dire', () {
      for (final (city, center) in [('new_york', newYork), ('tokyo', tokyo)]) {
        final result = coverage(city, center);
        expect(result.taggedShare, lessThan(0.25), reason: city);
        expect(result.isUsable, isFalse, reason: city);
      }
    });
  });

  test('Berlin : règles, zone et horaires réels', () {
    final spots = const OsmCurbParser(
      timeZoneId: 'Europe/Berlin',
    ).spots(recordedArea('berlin', berlin));
    final paid = spots.where((s) => s.regime == ParkingRegime.payant);

    expect(paid, hasLength(greaterThan(150)));
    expect(
      paid.where((s) => s.streetName != null).length,
      greaterThan(paid.length * 0.9),
    );
    expect(spots.every((s) => s.points.length >= 2), isTrue);
    expect(
      spots.map((s) => s.sourceId).toSet(),
      hasLength(spots.length),
      reason: 'identifiants stables et uniques',
    );
    // Aucune rangée ne sort du quartier demandé.
    const distance = Distance();
    expect(spots.every((s) => distance(berlin, s.anchor) < 1500), isTrue);
  });
}
