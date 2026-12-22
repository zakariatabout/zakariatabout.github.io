import 'package:latlong2/latlong.dart';

import '../models/city_insights.dart';
import '../models/osm_area.dart';
import 'readable_name.dart';

/// Parkings hors voirie relevés dans OpenStreetMap, prêts à afficher.
///
/// Les contributeurs ne publient presque jamais de tarif : les fiches rendues
/// n'ont donc en général ni prix ni horaires, et l'interface doit le dire
/// (« Tarif non publié ») plutôt que d'en déduire.
abstract final class OsmGarageParser {
  /// Convertit les objets de [area] en parkings, du plus proche au plus
  /// éloigné de [center], dans un rayon de [radiusMeters]. Fonction pure.
  ///
  /// Un même ouvrage est souvent cartographié plusieurs fois (le parking, ses
  /// entrées, parfois deux fiches) : une seule est gardée, la plus
  /// renseignée, l'ouvrage lui-même passant avant ses entrées.
  static List<ParkingGarage> parse(
    OsmArea area,
    LatLng center, {
    bool coveredOnly = false,
    int radiusMeters = 1000,
  }) {
    final candidates = <_Candidate>[];
    for (final feature in area.carParks) {
      final garage = ParkingGarage.fromOsm(
        feature,
        coveredOnly: coveredOnly,
        street: switch (feature.name) {
          final name? when !hasForeignScript(name) => null,
          _ => area.streetNameNear(feature.center),
        },
      );
      if (garage == null) continue;
      final distance = garage.distanceTo(center);
      if (distance > radiusMeters) continue;
      candidates.add(
        _Candidate(
          garage,
          distance: distance,
          isEntrance: feature.tags['amenity'] == 'parking_entrance',
          isNamed: feature.name != null,
        ),
      );
    }
    candidates.sort((a, b) {
      if (a.isEntrance != b.isEntrance) return a.isEntrance ? 1 : -1;
      final byDetail = b.detail.compareTo(a.detail);
      return byDetail != 0 ? byDetail : a.distance.compareTo(b.distance);
    });
    final kept = <_Candidate>[];
    for (final candidate in candidates) {
      if (kept.any((k) => k.garage.isSameFacilityAs(candidate.garage))) {
        continue;
      }
      kept.add(candidate);
    }
    kept.sort((a, b) => a.distance.compareTo(b.distance));
    return List.unmodifiable([for (final candidate in kept) candidate.garage]);
  }
}

/// Parking candidat, avec de quoi choisir la meilleure fiche d'un ouvrage
/// cartographié plusieurs fois.
class _Candidate {
  _Candidate(
    this.garage, {
    required this.distance,
    required this.isEntrance,
    required bool isNamed,
  }) : detail =
           (isNamed ? 2 : 0) +
           (garage.isAccessKnown ? 1 : 0) +
           [
             garage.operatorName,
             garage.totalSpaces,
             garage.url,
             garage.hoursLabel,
             garage.heightLimitCm,
             garage.phone,
             garage.address,
             garage.hasFee,
           ].nonNulls.length;

  final ParkingGarage garage;
  final double distance;
  final bool isEntrance;

  /// Nombre d'informations utiles portées par la fiche.
  final int detail;
}
