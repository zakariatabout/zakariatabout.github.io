import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../models/city_insights.dart';
import '../services/curb_spot_rules.dart';
import '../services/garage_summary.dart';
import '../services/walking.dart';
import 'parking_map_controller.dart';
import 'street_options.dart';

/// Ce que l'on regarde autour de la destination : une seule famille à la
/// fois, sur la carte comme dans la fiche.
enum PlaceLens { street, garages, charging }

/// Ce que l'app peut dire des rues autour de la destination.
enum StreetAdvice {
  loading,

  /// Un tour de rues est conseillé.
  loop,

  /// Règles trop peu publiées pour conseiller une place : un tour des rues
  /// voisines, où aller lire les panneaux.
  exploring,

  /// Rues trop peu renseignées pour en conseiller une.
  sparse,

  /// Personne n'a renseigné ces rues.
  unknown,

  /// Rues renseignées, mais aucune ne convient à l'heure d'arrivée.
  nothingNow,

  /// La source n'a pas répondu.
  failed,
}

extension StreetTour on StreetAdvice {
  /// Vrai si un tour de rues est affiché, prêt à être suivi.
  bool get hasTour =>
      this == StreetAdvice.loop || this == StreetAdvice.exploring;
}

/// Tout ce que la fiche de destination montre, calculé une fois pour la
/// carte, la fiche et ses boutons.
class DestinationView {
  const DestinationView._({
    required this.lens,
    required this.advice,
    required this.streets,
    required this.garages,
    required this.stations,
    required this.title,
    required this.subtitle,
    required this.arePlacesLoading,
    required this.isGarageCountKnown,
  });

  /// [chosenLens] est le choix de l'utilisateur ; sans lui, la rue passe
  /// devant quand l'app sait y conseiller quelque chose, sinon les parkings.
  factory DestinationView.of(
    ParkingMapState state, {
    required DateTime now,
    TariffVehicle vehicle = TariffVehicle.car,
    bool hasDisabledPermit = false,
    PlaceLens? chosenLens,
  }) {
    final destination = state.destination;
    final insights = state.insights;
    final advice = _adviceOf(state);
    final visit = (
      now: now,
      vehicle: vehicle,
      hasDisabledPermit: hasDisabledPermit,
    );
    final streets = advice.hasTour
        ? loopStreets(state, visit)
        : knownStreets(state, visit);
    final ranked = insights == null || destination == null
        ? const <GarageSummary>[]
        : garageOptions(
            insights,
            destination,
            now: now,
            // À l'heure d'arrivée : un parking fermé à 20 h n'aide pas
            // quelqu'un qui vient à 22 h.
            wall: state.plannedArrival ?? state.place?.localTime(now),
            isLater: !state.isNow,
            moto: vehicle == TariffVehicle.motorbike,
          );
    final advised = advisedGarage(ranked);
    // La liste, la carte et le bouton commencent par le même.
    final garages = [
      ?advised,
      for (final garage in ranked)
        if (garage != advised) garage,
    ];
    final stations = insights == null || destination == null
        ? const <ChargingStation>[]
        : ([...insights.chargingStations]..sort(
            (a, b) =>
                a.distanceTo(destination).compareTo(b.distanceTo(destination)),
          ));
    final arePlacesLoading = state.insightsStatus == DataLayerStatus.loading;
    final automatic = switch (advice) {
      StreetAdvice.loop || StreetAdvice.loading => PlaceLens.street,
      _ when advised != null => PlaceLens.garages,
      _ when state.isAroundUser && garages.any((garage) => garage.isUsable) =>
        PlaceLens.garages,
      _ => PlaceLens.street,
    };
    final lens = switch (chosenLens) {
      PlaceLens.charging when stations.isEmpty => automatic,
      final chosen? => chosen,
      null => automatic,
    };
    final (title, subtitle) = switch (lens) {
      PlaceLens.street => _streetHeadline(state, advice, streets, now),
      PlaceLens.garages => _garageHeadline(garages, arePlacesLoading, state),
      PlaceLens.charging => _chargingHeadline(stations, destination!),
    };
    return DestinationView._(
      lens: lens,
      advice: advice,
      streets: streets,
      garages: garages,
      stations: stations,
      title: title,
      subtitle: subtitle,
      arePlacesLoading: arePlacesLoading,
      isGarageCountKnown:
          garages.isNotEmpty ||
          !(arePlacesLoading || _areGaragesMissing(state)),
    );
  }

  final PlaceLens lens;
  final StreetAdvice advice;

  /// Rues du tour conseillé, dans l'ordre du trajet ; sans tour, celles que
  /// la source connaît, de la plus proche à la plus éloignée.
  final List<StreetOption> streets;

  /// Parkings, les plus utiles d'abord.
  final List<GarageSummary> garages;

  /// Bornes de recharge, de la plus proche à la plus éloignée.
  final List<ChargingStation> stations;
  final String title;
  final String subtitle;

  /// Vrai tant que parkings et bornes n'ont pas répondu.
  final bool arePlacesLoading;

  /// Faux tant que la source n'a rien dit : « 0 parking » serait inventé.
  final bool isGarageCountKnown;

  /// Meilleur parking où aller maintenant ; null si aucun ne convient.
  GarageSummary? get bestGarage {
    final first = garages.firstOrNull;
    return first != null && first.isUsable ? first : null;
  }

  /// Parking où mène le bouton principal ; null s'il mène ailleurs.
  GarageSummary? get targetGarage =>
      lens == PlaceLens.garages ? bestGarage : null;

  /// Borne la plus proche où l'on peut espérer se brancher ; null si toutes
  /// sont annoncées occupées.
  ChargingStation? get bestStation => stations
      .where((station) => !station.hasLiveStatus || station.hasAvailablePoint)
      .firstOrNull;

  static StreetAdvice _adviceOf(ParkingMapState state) {
    if (state.canFollowLoop) {
      // Un tour affiché puis aussitôt changé ferait douter des deux.
      return state.isTourPending
          ? StreetAdvice.loading
          : state.loop!.isExploration
          ? StreetAdvice.exploring
          : StreetAdvice.loop;
    }
    if (state.legalStatus == DataLayerStatus.loading ||
        state.streetStatus == DataLayerStatus.loading) {
      return StreetAdvice.loading;
    }
    if (state.legalStatus == DataLayerStatus.unavailable) {
      return StreetAdvice.failed;
    }
    return switch (state.trust) {
      StreetRulesTrust.none => StreetAdvice.unknown,
      StreetRulesTrust.partial => StreetAdvice.sparse,
      _ => StreetAdvice.nothingNow,
    };
  }

  static (String, String) _streetHeadline(
    ParkingMapState state,
    StreetAdvice advice,
    List<StreetOption> streets,
    DateTime now,
  ) => switch (advice) {
    StreetAdvice.loading => (
      'Recherche des places…',
      'Règles et parkings du quartier',
    ),
    StreetAdvice.loop => _loopHeadline(state, streets, now),
    StreetAdvice.exploring => _explorationHeadline(state, streets),
    StreetAdvice.sparse => (
      'Pas de tour à conseiller ici',
      'Seulement ${math.max(1, (state.coverage.taggedShare * 100).round())} % '
          'des rues du quartier sont renseignées',
    ),
    StreetAdvice.unknown => (
      'Règles de rue inconnues ici',
      'Personne ne les a encore publiées pour ce quartier',
    ),
    StreetAdvice.nothingNow when _areAllTaken(streets) => (
      'Aucune place libre repérée',
      _seenBySensors('Toutes prises d’après les capteurs,', state, now),
    ),
    StreetAdvice.nothingNow => (
      'Aucune rue à conseiller',
      state.isNow
          ? 'Rien de permis à cette heure dans les rues voisines'
          : 'Rien de permis à l’heure choisie dans les rues voisines',
    ),
    StreetAdvice.failed => (
      'Règles de rue non chargées',
      'La source n’a pas répondu. Réessayez dans un instant.',
    ),
  };

  /// Vrai si l'on pourrait se garer dans ces rues, mais qu'un capteur dit
  /// chaque place prise : ce n'est pas la règle qui manque, c'est la place.
  static bool _areAllTaken(List<StreetOption> streets) =>
      streets.isNotEmpty && streets.every((street) => street.vacantPlaces == 0);

  /// [text], suivi de l'âge du relevé des capteurs.
  static String _seenBySensors(
    String text,
    ParkingMapState state,
    DateTime now,
  ) {
    final asOf = state.curbSpots
        .map((spot) => spot.occupancyAsOf)
        .nonNulls
        .firstOrNull;
    return asOf == null ? text : '$text ${liveAgeLabel(asOf, now)}';
  }

  static (String, String) _loopHeadline(
    ParkingMapState state,
    List<StreetOption> streets,
    DateTime now,
  ) {
    if (state.route case final route?) {
      // L'aperçu : le trajet entier, du départ à la dernière rue.
      return (
        'Trajet de ${math.max(1, (route.durationSeconds / 60).ceil())}\u00A0min',
        '${formatWalkDistance(route.distanceMeters)}, par '
            '${_count(countStreets(streets), 'rue')} où se garer',
      );
    }
    final vacant = streets.fold(0, (sum, row) => sum + (row.vacantPlaces ?? 0));
    if (vacant > 0) {
      final s = vacant > 1 ? 's' : '';
      return (
        '$vacant place$s libre$s repérée$s',
        _seenBySensors('Vue$s par capteur', state, now),
      );
    }
    final count = countStreets(streets);
    bool isFree(StreetOption row) => row.status?.access == CurbSpotAccess.free;
    final free = countStreets(streets.where(isFree));
    if (state.loop!.difficulty case final difficulty?) {
      return (
        '${_count(count, 'rue')} où se garer',
        '${difficulty.expectedTimeLabel} de recherche\u00A0· estimation',
      );
    }
    return (
      '${_count(count, 'rue')} où se garer',
      [
        // Une rue peut être gratuite d'un carrefour à l'autre, puis payante.
        if (streets.every(isFree))
          'Gratuit'
        else if (free > 0)
          'Dont ${_count(free, 'gratuite')}',
        free > 0
            ? 'places permises, pas forcément libres'
            : 'Places permises, pas forcément libres',
      ].join(' · '),
    );
  }

  static (String, String) _explorationHeadline(
    ParkingMapState state,
    List<StreetOption> streets,
  ) {
    final count = '${_count(countStreets(streets), 'rue')} à explorer';
    if (state.route case final route?) {
      return (
        'Trajet de ${math.max(1, (route.durationSeconds / 60).ceil())}\u00A0min',
        '${formatWalkDistance(route.distanceMeters)}, par $count',
      );
    }
    final share = (state.coverage.taggedShare * 100).round();
    return (
      count,
      share < 1
          ? 'Règles non publiées ici\u00A0: lisez les panneaux'
          : 'Règles publiées à $share %\u00A0: lisez les panneaux',
    );
  }

  static bool _areGaragesMissing(ParkingMapState state) =>
      state.insightsStatus == DataLayerStatus.unavailable ||
      !(state.insights?.isAvailable(CityDataSource.osmGarages) ?? true);

  static (String, String) _garageHeadline(
    List<GarageSummary> garages,
    bool isLoading,
    ParkingMapState state,
  ) {
    if (garages.isEmpty) {
      return isLoading
          ? ('Recherche des parkings…', 'Autour de la destination')
          : _areGaragesMissing(state)
          ? ('Parkings non chargés', 'La source n’a pas répondu')
          : ('Aucun parking recensé', 'À moins d’un kilomètre');
    }
    final usable = [
      for (final garage in garages)
        if (garage.isUsable) garage,
    ];
    final live = garages.where((garage) => garage.liveAsOf != null).length;
    return (
      usable.isEmpty
          ? 'Aucun parking accessible'
          : '${_count(usable.length, 'parking')} à proximité',
      [
        if (usable.isNotEmpty)
          'Dès ${formatWalkDistance(usable.map((garage) => garage.distanceMeters).reduce(math.min))}',
        live == 0
            ? 'places libres non publiées ici'
            : 'places libres en direct pour $live',
      ].join(' · '),
    );
  }

  static (String, String) _chargingHeadline(
    List<ChargingStation> stations,
    LatLng destination,
  ) {
    final nearest =
        'Dès ${formatWalkDistance(stations.first.distanceTo(destination))}';
    final live = [
      for (final station in stations)
        if (station.hasLiveStatus) station,
    ];
    if (live.isEmpty) {
      return (
        '${_count(stations.length, 'station')} de recharge',
        '$nearest · disponibilité non publiée ici',
      );
    }
    final free = live.fold(0, (sum, station) => sum + station.availablePoints);
    return (
      free == 0
          ? 'Bornes toutes occupées'
          : '${_count(free, 'borne')} libre${free > 1 ? 's' : ''}',
      '$nearest · disponibilité en direct',
    );
  }

  static String _count(int value, String noun) =>
      '$value $noun${value > 1 ? 's' : ''}';
}
