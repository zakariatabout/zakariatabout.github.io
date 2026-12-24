import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../l10n/l10n.dart';
import '../models/city_insights.dart';
import '../models/parking_spot.dart';
import '../models/street_segment.dart';
import '../services/curb_spot_rules.dart';
import '../services/street_names.dart';
import 'parking_map_controller.dart';

/// Une rue où l'on peut se garer, telle que l'app la présente.
class StreetOption {
  const StreetOption({
    required this.name,
    required this.distanceMeters,
    required this.status,
    required this.places,
    this.step,
    this.lastStep,
    this.side,
    this.arePlacesEstimated = false,
    this.vacantPlaces,
    this.spot,
  });

  /// Rang dans le tour conseillé, à partir de 1 : le numéro porté sur la
  /// carte. Null pour une rue hors tour.
  final int? step;

  /// Dernier rang d'une ligne qui réunit plusieurs portions d'une même rue ;
  /// null si elle n'en compte qu'une.
  final int? lastStep;
  final String name;

  /// Distance à vol d'oiseau jusqu'à la destination.
  final double distanceMeters;

  /// Ce qu'on peut y faire à l'arrivée ; null si aucune place n'est
  /// rapprochée de la rue.
  final CurbSpotStatus? status;

  /// Ce qu'on peut y faire, en clair ; null pour une rue hors tour dont on ne
  /// sait rien.
  String? get ruleLabel =>
      status?.headline ?? (step == null ? null : tr('Règle à lire sur place'));

  /// Places où ce statut s'applique, libres ou non.
  final int places;

  /// « Côté sud », quand un seul des deux trottoirs convient.
  final String? side;

  /// Vrai si le nombre de places est calculé d'après la longueur du trottoir.
  final bool arePlacesEstimated;

  /// Places que des capteurs disent libres ; null sans capteur.
  final int? vacantPlaces;

  /// Emplacement à ouvrir quand on touche la rue.
  final ParkingSpot? spot;

  /// Cette ligne, prolongée de la portion [next] de la même rue.
  StreetOption _joinedWith(StreetOption next) => StreetOption(
    step: step,
    lastStep: next.step,
    name: name,
    side: side,
    status: status,
    distanceMeters: math.min(distanceMeters, next.distanceMeters),
    places: places + next.places,
    arePlacesEstimated: arePlacesEstimated || next.arePlacesEstimated,
    vacantPlaces: vacantPlaces == null && next.vacantPlaces == null
        ? null
        : (vacantPlaces ?? 0) + (next.vacantPlaces ?? 0),
    // La portion la plus proche est celle qu'on ouvre.
    spot: next.distanceMeters < distanceMeters ? next.spot : spot,
  );
}

/// Lignes à lister pour [streets] : les portions d'une même rue, sous la même
/// règle, n'en font qu'une. Sur la carte, chacune garde son numéro.
///
/// Dans un tour, seules des portions qui se suivent sont réunies : l'ordre du
/// trajet reste lisible.
List<StreetOption> listedStreets(List<StreetOption> streets) {
  bool isSameStreet(StreetOption a, StreetOption b) =>
      a.name == b.name &&
      a.name != StreetSegment.unnamed &&
      a.side == b.side &&
      a.status?.access == b.status?.access &&
      a.status?.headline == b.status?.headline;
  final rows = <StreetOption>[];
  for (final street in streets) {
    final index = street.step == null
        ? rows.indexWhere((row) => isSameStreet(row, street))
        : rows.isNotEmpty && isSameStreet(rows.last, street)
        ? rows.length - 1
        : -1;
    if (index < 0) {
      rows.add(street);
    } else {
      rows[index] = rows[index]._joinedWith(street);
    }
  }
  return rows;
}

/// Nombre de rues différentes dans [streets]. Deux voies sans nom comptent
/// chacune pour une.
int countStreets(Iterable<StreetOption> streets) {
  final names = <String>{};
  var unnamed = 0;
  for (final street in streets) {
    street.name == StreetSegment.unnamed ? unnamed++ : names.add(street.name);
  }
  return names.length + unnamed;
}

/// Qui se gare, et quand : ce dont dépend le statut d'une place.
typedef StreetVisit = ({
  DateTime now,
  TariffVehicle vehicle,
  bool hasDisabledPermit,
});

/// Rues du tour de [state], dans l'ordre où on les parcourt.
List<StreetOption> loopStreets(ParkingMapState state, StreetVisit visit) {
  final loop = state.loop;
  final destination = state.destination;
  if (loop == null || destination == null) return const [];
  final spots = _spotsByStep(state);
  return [
    for (final (index, scored) in loop.orderedSegments.indexed)
      _option(
        state,
        visit,
        spots[index],
        name: scored.segment.name,
        distanceMeters: scored.segment.distanceTo(destination),
        fallbackPlaces: scored.capacity,
        step: index + 1,
      ),
  ];
}

/// Emplacements des rues du tour de [state].
Iterable<ParkingSpot> tourSpots(ParkingMapState state) =>
    _spotsByStep(state).expand((spots) => spots);

/// Emplacements de chaque étape du tour.
List<List<ParkingSpot>> _spotsByStep(ParkingMapState state) {
  // À Paris, chaque emplacement est sa propre rangée et partage son tracé avec
  // le tour ; ailleurs, les deux trottoirs d'une rue ont une clé commune.
  final isParis = state.isParis;
  final spotsByRow = isParis
      ? Map<Object?, List<ParkingSpot>>.identity()
      : <Object?, List<ParkingSpot>>{};
  for (final spot in state.curbSpots) {
    spotsByRow
        .putIfAbsent(isParis ? spot.points : spot.stretchKey, () => [])
        .add(spot);
  }
  return [
    for (final scored in state.loop?.orderedSegments ?? const <ScoredSegment>[])
      [
        for (final row in scored.rows)
          // Une rue à explorer n'a pas de clé : aucun emplacement connu.
          if (isParis || row.parkingSourceKey != null)
            ...?spotsByRow[isParis ? row.points : row.parkingSourceKey],
      ],
  ];
}

/// Rues où la source dit qu'on peut se garer à l'arrivée, de la plus proche à
/// la plus éloignée. Pour un quartier trop peu renseigné pour un tour : ce
/// qu'on sait, sans prétendre à plus.
List<StreetOption> knownStreets(ParkingMapState state, StreetVisit visit) {
  final destination = state.destination;
  if (destination == null || state.isParis) return const [];
  final groups = <String, List<ParkingSpot>>{};
  for (final spot in state.curbSpots) {
    if (spot.stretchKey case final key?) {
      groups.putIfAbsent(key, () => []).add(spot);
    }
  }
  final streets = [
    for (final group in groups.values)
      _option(
        state,
        visit,
        group,
        name: group.first.streetName ?? StreetSegment.unnamed,
        distanceMeters: streetDistance(group.first, destination),
      ),
  ]..retainWhere((street) => street.status?.access.isOpen ?? false);
  return streets..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
}

/// Distance à vol d'oiseau de la rue de [spot] à [destination].
double streetDistance(ParkingSpot spot, LatLng destination) => StreetSegment(
  id: 0,
  name: '',
  highwayType: '',
  points: spot.block?.points ?? spot.points,
).distanceTo(destination);

/// Quand les deux trottoirs n'ont pas la même règle, c'est la plus favorable
/// qui est montrée, avec son côté.
StreetOption _option(
  ParkingMapState state,
  StreetVisit visit,
  List<ParkingSpot> spots, {
  required String name,
  required double distanceMeters,
  int fallbackPlaces = 0,
  int? step,
}) {
  final rows = [
    for (final spot in spots)
      (
        spot: spot,
        status: curbSpotStatus(
          spot,
          state.plannedArrival ?? visit.now,
          readAt: visit.now,
          vehicle: visit.vehicle,
          hasDisabledPermit: visit.hasDisabledPermit,
          tariffs: state.insights?.tariffs ?? const [],
        ),
      ),
  ]..sort((a, b) => _rank(a.status).compareTo(_rank(b.status)));
  final best = rows.firstOrNull;
  final alike = [
    for (final row in rows)
      if (row.status.access == best?.status.access) row.spot,
  ];
  final sides = {for (final spot in alike) ?spot.sideLabel};
  // Un capteur ne dit rien d'une arrivée plus tard dans la journée.
  final live = [
    if (state.isNow)
      for (final spot in alike) ?curbOccupancy(spot, visit.now),
  ];
  return StreetOption(
    step: step,
    name: prettyStreetName(name),
    distanceMeters: distanceMeters,
    status: best?.status,
    places: alike.isEmpty ? fallbackPlaces : curbSpotPlaces(alike),
    side: sides.length == 1 && rows.length > alike.length ? sides.first : null,
    arePlacesEstimated:
        !state.isParis &&
        alike.any(
          (spot) => spot.capacitySource == ParkingCapacitySource.calculated,
        ),
    vacantPlaces: live.isEmpty
        ? null
        : live.fold<int>(0, (sum, row) => sum + row.vacant),
    spot: best?.spot,
  );
}

/// Du plus favorable au moins favorable pour un visiteur.
int _rank(CurbSpotStatus status) => switch (status.access) {
  CurbSpotAccess.free => 0,
  CurbSpotAccess.allowed => 1,
  CurbSpotAccess.paid => 2,
  CurbSpotAccess.conditional => 3,
  CurbSpotAccess.reserved => 4,
  CurbSpotAccess.forbidden => 5,
};
