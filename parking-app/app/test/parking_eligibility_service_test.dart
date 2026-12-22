import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/parking_eligibility_service.dart';

StreetSegment street({bool forbidden = false}) => StreetSegment(
  id: 7,
  name: 'Rue test',
  highwayType: 'residential',
  parkingForbidden: forbidden,
  points: const [LatLng(48.8566, 2.3510), LatLng(48.8566, 2.3540)],
);

ParkingSpot spot(ParkingRegime regime, {double latitude = 48.85665}) =>
    ParkingSpot(
      regime: regime,
      points: [LatLng(latitude, 2.3520), LatLng(latitude, 2.3521)],
    );

void main() {
  const service = ParkingEligibilityService();
  const visitor = ParkingUserProfile();

  test('un emplacement payant proche est éligible au visiteur', () {
    final result = service.assess(street(), [
      spot(ParkingRegime.payant),
    ], visitor);
    expect(result.status, EligibilityStatus.eligible);
  });

  test('une zone résidentielle exige le permis', () {
    final spots = [spot(ParkingRegime.resident)];
    expect(
      service.assess(street(), spots, visitor).status,
      EligibilityStatus.ineligible,
    );
    expect(
      service
          .assess(
            street(),
            spots,
            const ParkingUserProfile(hasResidentPermit: true),
          )
          .status,
      EligibilityStatus.eligible,
    );
  });

  test('une donnée absente reste inconnue', () {
    final result = service.assess(street(), const [], visitor);
    expect(result.status, EligibilityStatus.unknown);
    expect(result.canRecommend, isFalse);
  });

  test('un régime réservé annule le score en mode strict', () {
    final segment = street();
    final score = ScoredSegment(
      segment: segment,
      capacity: 20,
      occupancy: 0.8,
      probabilityFree: 0.7,
    );
    final assessments = service.assessAll(
      [segment],
      [spot(ParkingRegime.livraison)],
      visitor,
    );
    final constrained = service.applyToScores([score], assessments).single;
    expect(constrained.capacity, 0);
    expect(constrained.probabilityFree, 0);
  });

  test('une interdiction OSM reste prioritaire', () {
    final result = service.assess(street(forbidden: true), [
      spot(ParkingRegime.payant),
    ], visitor);
    expect(result.status, EligibilityStatus.ineligible);
  });

  test('construit un réseau de secours avec la capacité officielle', () {
    final segments = service.segmentsFromSpots([
      ParkingSpot(
        regime: ParkingRegime.payant,
        points: const [LatLng(48.8566, 2.3520), LatLng(48.8566, 2.3521)],
        streetName: 'RUE DE TEST',
        capacity: 6,
        sourceId: '42',
      ),
    ]);

    expect(segments, hasLength(1));
    expect(segments.single.name, 'RUE DE TEST');
    expect(segments.single.knownCapacity, 6);
    expect(segments.single.parkingSides, 1);
    expect(segments.single.id, isNegative);
    expect(segments.single.parkingSourceKey, isNotEmpty);
  });

  test('une unité réservée n hérite jamais du payant voisin', () {
    final delivery = ParkingSpot(
      regime: ParkingRegime.livraison,
      points: const [LatLng(48.854203, 2.355907), LatLng(48.85421, 2.35592)],
      capacity: 20,
      sourceId: 'livraison-20',
    );
    final paid = ParkingSpot(
      regime: ParkingRegime.payant,
      points: const [LatLng(48.85424, 2.35594), LatLng(48.85425, 2.35595)],
      capacity: 1,
      sourceId: 'payant-1',
    );
    final spots = [delivery, paid];
    final segments = service.segmentsFromSpots(spots);

    final reserved = service.assess(segments.first, spots, visitor);
    final eligible = service.assess(segments.last, spots, visitor);

    expect(reserved.status, EligibilityStatus.ineligible);
    expect(reserved.regimes, {ParkingRegime.livraison});
    expect(segments.first.knownCapacity, 20);
    expect(eligible.status, EligibilityStatus.eligible);
    expect(eligible.regimes, {ParkingRegime.payant});
  });

  group('règles propres à chaque rangée', () {
    // Mardi 22 décembre 2026, 15 h.
    final tuesday = DateTime(2026, 12, 22, 15);

    ParkingSpot ruled(
      Map<String, String> tags, {
      ParkingRegime regime = ParkingRegime.payant,
    }) => ParkingSpot(
      origin: StreetRulesOrigin.openStreetMap,
      regime: regime,
      points: const [LatLng(52.48, 13.42), LatLng(52.481, 13.42)],
      rules: CurbRules.fromTags((attribute) => tags[attribute]),
    );

    EligibilityStatus status(
      ParkingSpot spot, {
      ParkingUserProfile profile = visitor,
      DateTime? arrival,
      bool unknownTime = false,
    }) => service
        .assessRules(spot, profile, unknownTime ? null : arrival ?? tuesday)
        .status;

    test('permis, payant ou de prix inconnu : conseillé', () {
      for (final tags in [
        {'fee': 'no'},
        {'fee': 'yes'},
        <String, String>{},
      ]) {
        expect(status(ruled(tags)), EligibilityStatus.eligible);
      }
    });

    test('interdit, réservé, livraison ou recharge : jamais', () {
      for (final tags in [
        {'restriction': 'no_parking'},
        {'restriction': 'loading_only'},
        {'restriction': 'charging_only'},
        {'access': 'private', 'private': 'residents'},
        {'access': 'customers'},
      ]) {
        expect(status(ruled(tags)), EligibilityStatus.ineligible);
      }
    });

    test('la règle suit l’heure d’arrivée', () {
      final spot = ruled({
        'fee': 'no',
        'restriction:conditional': 'no_parking @ (Mo-Fr 16:00-18:00)',
      });
      expect(
        status(spot, arrival: DateTime(2026, 12, 22, 9)),
        EligibilityStatus.eligible,
      );
      expect(
        status(spot, arrival: DateTime(2026, 12, 22, 15, 30)),
        EligibilityStatus.ineligible,
        reason: 'interdit dans une demi-heure',
      );
      expect(
        status(spot, arrival: DateTime(2026, 12, 22, 17)),
        EligibilityStatus.ineligible,
      );
      expect(
        status(spot, arrival: DateTime(2026, 12, 26, 17)),
        EligibilityStatus.eligible,
        reason: 'samedi',
      );
      expect(status(spot, unknownTime: true), EligibilityStatus.unknown);
    });

    test('une règle illisible écarte la rangée', () {
      expect(
        status(
          ruled({'restriction:conditional': 'no_parking @ (school days)'}),
        ),
        EligibilityStatus.unknown,
      );
    });

    test('un arrêt de quelques minutes n’est pas une place', () {
      expect(
        status(ruled({'maxstay': '15 minutes'})),
        EligibilityStatus.ineligible,
      );
      expect(status(ruled({'maxstay': '2 hours'})), EligibilityStatus.eligible);
    });

    test('moto et place réservée aux handicapés', () {
      const moto = ParkingUserProfile(vehicleKind: VehicleKind.motorcycle);
      const card = ParkingUserProfile(hasPmrPermit: true);
      expect(
        status(ruled({}, regime: ParkingRegime.moto), profile: moto),
        EligibilityStatus.eligible,
      );
      expect(status(ruled({}), profile: moto), EligibilityStatus.unknown);
      expect(
        status(ruled({}, regime: ParkingRegime.moto)),
        EligibilityStatus.ineligible,
      );
      final reserved = ruled({}, regime: ParkingRegime.handicap);
      expect(status(reserved), EligibilityStatus.ineligible);
      expect(status(reserved, profile: card), EligibilityStatus.eligible);
    });
  });
}
