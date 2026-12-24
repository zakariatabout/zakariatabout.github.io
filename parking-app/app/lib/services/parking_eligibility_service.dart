import '../l10n/l10n.dart';
import '../models/parking_spot.dart';
import '../models/street_segment.dart';
import 'curb_rules.dart';

enum VehicleKind { car, motorcycle, bicycle, coach }

class ParkingUserProfile {
  const ParkingUserProfile({
    this.vehicleKind = VehicleKind.car,
    this.hasResidentPermit = false,
    this.hasPmrPermit = false,
  });

  final VehicleKind vehicleKind;
  final bool hasResidentPermit;
  final bool hasPmrPermit;
}

enum EligibilityStatus { eligible, ineligible, unknown }

class SegmentEligibility {
  const SegmentEligibility({
    required this.status,
    required this.regimes,
    required this.reason,
    required this.nearestDataMeters,
  });

  final EligibilityStatus status;
  final Set<ParkingRegime> regimes;
  final String reason;
  final double? nearestDataMeters;

  bool get canRecommend => status == EligibilityStatus.eligible;
}

/// Dit quels emplacements conviennent au véhicule de l'utilisateur.
///
/// À Paris, rapproche les unités candidates de l'inventaire Paris Data ;
/// ailleurs, [assessRules] lit les règles propres à chaque emplacement.
///
/// Cette jointure locale est volontairement conservative : l'absence de
/// donnée devient `unknown`, jamais une autorisation implicite. Le futur
/// pipeline PostGIS remplacera cette étape par une association côté de rue et
/// un moteur de règles temporelles versionnés. Ce garde-fou exclut dès
/// maintenant les régimes manifestement inéligibles, sans prétendre constituer
/// une validation juridique complète.
class ParkingEligibilityService {
  const ParkingEligibilityService({this.maxMatchDistanceMeters = 24});

  final double maxMatchDistanceMeters;

  /// Construit les unités de décision à partir de Paris Data. Un enregistrement
  /// représente un emplacement ou une rangée inventoriée et conserve sa
  /// capacité déclarée lorsqu'elle existe ; sinon une occasion minimale est
  /// retenue. Les points deviennent de courts segments techniques destinés au
  /// rendu et au routage, pas des emprises de bordure officielles.
  List<StreetSegment> segmentsFromSpots(Iterable<ParkingSpot> spots) {
    final segments = <StreetSegment>[];
    var index = 0;
    for (final spot in spots) {
      if (spot.points.length < 2) continue;
      final sourceKey = _spotSourceKey(spot);
      segments.add(
        StreetSegment(
          id: _stableNegativeId('$sourceKey-$index'),
          name: spot.streetName ?? tr('Emplacement réglementé'),
          highwayType: 'residential',
          points: spot.points,
          parkingSides: 1,
          knownCapacity: spot.capacity ?? 1,
          parkingSourceKey: sourceKey,
        ),
      );
      index++;
    }
    return segments;
  }

  String _spotSourceKey(ParkingSpot spot) {
    final coordinates = spot.points
        .map(
          (point) =>
              '${point.latitude.toStringAsFixed(7)},'
              '${point.longitude.toStringAsFixed(7)}',
        )
        .join(';');
    return <String>[
      spot.sourceId ?? '',
      spot.regime.name,
      spot.streetName ?? '',
      spot.rawLabel ?? '',
      spot.capacity?.toString() ?? '',
      coordinates,
    ].join('|');
  }

  int _stableNegativeId(String value) {
    var hash = 0x811c9dc5;
    for (final codeUnit in value.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return -(hash == 0 ? 1 : hash);
  }

  SegmentEligibility assess(
    StreetSegment segment,
    Iterable<ParkingSpot> spots,
    ParkingUserProfile profile,
  ) => _assess(segment, spots, _bySourceKey(spots), profile);

  Map<String, ParkingSpot> _bySourceKey(Iterable<ParkingSpot> spots) {
    final result = <String, ParkingSpot>{};
    for (final spot in spots) {
      result.putIfAbsent(_spotSourceKey(spot), () => spot);
    }
    return result;
  }

  SegmentEligibility _assess(
    StreetSegment segment,
    Iterable<ParkingSpot> spots,
    Map<String, ParkingSpot> bySourceKey,
    ParkingUserProfile profile,
  ) {
    if (segment.parkingForbidden || segment.parkingSides == 0) {
      return SegmentEligibility(
        status: EligibilityStatus.ineligible,
        regimes: {ParkingRegime.interdit},
        reason: tr('Stationnement interdit par la voirie'),
        nearestDataMeters: 0,
      );
    }

    final matched = <ParkingSpot>[];
    var nearest = double.infinity;
    final sourceKey = segment.parkingSourceKey;
    if (sourceKey != null) {
      // Les unités créées depuis Paris Data restent liées à leur propre
      // régime. Un emplacement deux-roues ou livraison ne doit jamais hériter
      // du régime payant d'un voisin situé à quelques mètres.
      if (bySourceKey[sourceKey] case final spot?) {
        matched.add(spot);
        nearest = 0;
      }
    } else {
      // Compatibilité pour d'éventuels segments externes : la proximité reste
      // conservative et l'absence de correspondance échoue fermée.
      for (final spot in spots) {
        for (final point in spot.points) {
          final distance = segment.distanceTo(point);
          if (distance < nearest) nearest = distance;
          if (distance <= maxMatchDistanceMeters) {
            matched.add(spot);
            break;
          }
        }
      }
    }

    if (matched.isEmpty) {
      return SegmentEligibility(
        status: EligibilityStatus.unknown,
        regimes: const {},
        reason: sourceKey == null
            ? tr('Régime de bordure non rapproché')
            : tr('Enregistrement source introuvable'),
        nearestDataMeters: nearest.isFinite ? nearest : null,
      );
    }

    final regimes = matched.map((spot) => spot.regime).toSet();
    if (regimes.any((regime) => _isEligible(regime, profile))) {
      return SegmentEligibility(
        status: EligibilityStatus.eligible,
        regimes: regimes,
        reason: tr('Emplacement compatible avec le profil'),
        nearestDataMeters: nearest,
      );
    }
    if (regimes.contains(ParkingRegime.autre)) {
      return SegmentEligibility(
        status: EligibilityStatus.unknown,
        regimes: regimes,
        reason: tr('Régime non interprété'),
        nearestDataMeters: nearest,
      );
    }
    return SegmentEligibility(
      status: EligibilityStatus.ineligible,
      regimes: regimes,
      reason: tr('Emplacements réservés ou interdits pour ce profil'),
      nearestDataMeters: nearest,
    );
  }

  Map<int, SegmentEligibility> assessAll(
    Iterable<StreetSegment> segments,
    Iterable<ParkingSpot> spots,
    ParkingUserProfile profile,
  ) {
    final bySourceKey = _bySourceKey(spots);
    return {
      for (final segment in segments)
        segment.id: _assess(segment, spots, bySourceKey, profile),
    };
  }

  /// Une règle qui change dans moins d'une heure ne laisse pas le temps de
  /// se garer : l'emplacement n'est pas conseillé.
  static const Duration _minimumStay = Duration(minutes: 60);

  /// Durée maximale trop courte pour quelqu'un qui cherche à se garer.
  static const int _shortestUsefulStayMinutes = 30;

  /// Peut-on conseiller [spot] à une arrivée à l'heure murale [arrival] ?
  ///
  /// Pour les lieux où chaque emplacement porte ses propres règles. Tout doute
  /// écarte l'emplacement : règle illisible, heure du lieu inconnue alors que
  /// la règle dépend de l'heure, changement proche.
  SegmentEligibility assessRules(
    ParkingSpot spot,
    ParkingUserProfile profile,
    DateTime? arrival,
  ) {
    SegmentEligibility verdict(EligibilityStatus status, String reason) =>
        SegmentEligibility(
          status: status,
          regimes: {spot.regime},
          reason: reason,
          nearestDataMeters: 0,
        );

    if (profile.vehicleKind == VehicleKind.motorcycle) {
      return spot.regime == ParkingRegime.moto
          ? verdict(EligibilityStatus.eligible, tr('Emplacement deux-roues'))
          : verdict(
              EligibilityStatus.unknown,
              tr('Règle deux-roues non publiée'),
            );
    }
    if (profile.vehicleKind != VehicleKind.car) {
      return verdict(
        EligibilityStatus.unknown,
        tr('Véhicule non pris en charge'),
      );
    }
    if (spot.regime == ParkingRegime.moto ||
        spot.regime == ParkingRegime.interdit) {
      return verdict(EligibilityStatus.ineligible, tr('Interdit aux voitures'));
    }
    if (spot.regime == ParkingRegime.handicap && !profile.hasPmrPermit) {
      return verdict(EligibilityStatus.ineligible, tr('Réservé PMR'));
    }
    final rules = spot.rules;
    if (rules == null) {
      return verdict(EligibilityStatus.unknown, tr('Règle non publiée'));
    }
    final timed = [rules.restriction, rules.access];
    if (timed.any((value) => value.hasOpaqueClause) ||
        (arrival == null && timed.any((value) => value.clauses.isNotEmpty))) {
      return verdict(EligibilityStatus.unknown, tr('Règle à lire sur place'));
    }
    final answer = rules.at(arrival);
    if (!_mayPark(answer.permission)) {
      return verdict(
        EligibilityStatus.ineligible,
        tr('Interdit à cette heure'),
      );
    }
    final until = answer.until;
    final next = answer.next;
    if (arrival != null &&
        until != null &&
        next != null &&
        !_mayPark(next) &&
        until.difference(arrival) < _minimumStay) {
      return verdict(
        EligibilityStatus.ineligible,
        tr('Interdit d’ici une heure'),
      );
    }
    final limit = CurbRules.maxStayMinutes(
      arrival == null ? rules.maxStay.base : rules.maxStay.at(arrival),
    );
    if (limit != null && limit < _shortestUsefulStayMinutes) {
      return verdict(EligibilityStatus.ineligible, tr('Arrêt trop court'));
    }
    return verdict(EligibilityStatus.eligible, tr('Stationnement permis'));
  }

  static bool _mayPark(CurbPermission permission) => switch (permission) {
    CurbPermission.free ||
    CurbPermission.paid ||
    CurbPermission.allowed => true,
    _ => false,
  };

  List<ScoredSegment> applyToScores(
    Iterable<ScoredSegment> scores,
    Map<int, SegmentEligibility> assessments, {
    bool failClosed = true,
  }) {
    return [
      for (final score in scores)
        if (_mayKeep(score, assessments[score.segment.id], failClosed))
          score
        else
          ScoredSegment(
            segment: score.segment,
            capacity: 0,
            occupancy: score.occupancy,
            probabilityFree: 0,
          ),
    ];
  }

  bool _mayKeep(
    ScoredSegment score,
    SegmentEligibility? assessment,
    bool failClosed,
  ) {
    if (score.capacity == 0) return false;
    if (assessment == null || assessment.status == EligibilityStatus.unknown) {
      return !failClosed;
    }
    return assessment.status == EligibilityStatus.eligible;
  }

  bool _isEligible(ParkingRegime regime, ParkingUserProfile profile) {
    return switch (profile.vehicleKind) {
      VehicleKind.car => switch (regime) {
        ParkingRegime.payant || ParkingRegime.gratuit => true,
        ParkingRegime.resident => profile.hasResidentPermit,
        ParkingRegime.handicap => profile.hasPmrPermit,
        _ => false,
      },
      VehicleKind.motorcycle => regime == ParkingRegime.moto,
      VehicleKind.bicycle => regime == ParkingRegime.velo,
      VehicleKind.coach => regime == ParkingRegime.autocar,
    };
  }
}
