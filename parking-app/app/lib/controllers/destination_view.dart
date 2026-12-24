import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../l10n/l10n.dart';
import '../models/city_insights.dart';
import '../services/curb_spot_rules.dart';
import '../services/garage_summary.dart';
import 'parking_map_controller.dart';
import 'stay_options.dart';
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
    this.stay,
  });

  /// [chosenLens] est le choix de l'utilisateur ; sans lui, la rue passe
  /// devant quand l'app sait y conseiller quelque chose, sinon les parkings.
  /// [stay] est le temps qu'on compte rester.
  factory DestinationView.of(
    ParkingMapState state, {
    required DateTime now,
    TariffVehicle vehicle = TariffVehicle.car,
    bool hasDisabledPermit = false,
    PlaceLens? chosenLens,
    Duration stay = StayOptions.usual,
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
      // Un prix qui change sous les yeux inquiète : tout, ou rien.
      stay: arePlacesLoading || advice == StreetAdvice.loading
          ? null
          : StayOptions.of(state, garages, visit, stay),
    );
  }

  final PlaceLens lens;
  final StreetAdvice advice;

  /// Où rester au meilleur prix ; null tant que tout n'est pas chargé.
  final StayOptions? stay;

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
      tr('Recherche des places…'),
      tr('Règles et parkings du quartier'),
    ),
    StreetAdvice.loop => _loopHeadline(state, streets, now),
    StreetAdvice.exploring => _explorationHeadline(state, streets),
    StreetAdvice.sparse => (
      tr('Pas de tour à conseiller ici'),
      tr('Seulement {share} % des rues du quartier sont renseignées', {
        'share': math.max(1, (state.coverage.taggedShare * 100).round()),
      }),
    ),
    StreetAdvice.unknown => (
      tr('Règles de rue inconnues ici'),
      tr('Personne ne les a encore publiées pour ce quartier'),
    ),
    StreetAdvice.nothingNow when _areAllTaken(streets) => (
      tr('Aucune place libre repérée'),
      _seenBySensors(tr('Toutes prises d’après les capteurs,'), state, now),
    ),
    StreetAdvice.nothingNow => (
      tr('Aucune rue à conseiller'),
      state.isNow
          ? tr('Rien de permis à cette heure dans les rues voisines')
          : tr('Rien de permis à l’heure choisie dans les rues voisines'),
    ),
    StreetAdvice.failed => (
      tr('Règles de rue non chargées'),
      tr('La source n’a pas répondu. Réessayez dans un instant.'),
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
        _tripLabel(route.durationSeconds),
        trCount(
          countStreets(streets),
          '{distance}, par {count} rue où se garer',
          '{distance}, par {count} rues où se garer',
          {'distance': formatDistance(route.distanceMeters)},
        ),
      );
    }
    final vacant = streets.fold(0, (sum, row) => sum + (row.vacantPlaces ?? 0));
    if (vacant > 0) {
      return (
        trCount(
          vacant,
          '{count} place libre repérée',
          '{count} places libres repérées',
        ),
        _seenBySensors(
          trCount(vacant, 'Vue par capteur', 'Vues par capteur'),
          state,
          now,
        ),
      );
    }
    final count = trCount(
      countStreets(streets),
      '{count} rue où se garer',
      '{count} rues où se garer',
    );
    bool isFree(StreetOption row) => row.status?.access == CurbSpotAccess.free;
    final free = countStreets(streets.where(isFree));
    if (state.loop!.difficulty case final difficulty?) {
      return (
        count,
        tr('{time} de recherche\u00A0· estimation', {
          'time': difficulty.expectedTimeLabel,
        }),
      );
    }
    return (
      count,
      [
        // Une rue peut être gratuite d'un carrefour à l'autre, puis payante.
        if (streets.every(isFree))
          tr('Gratuit')
        else if (free > 0)
          trCount(free, 'Dont {count} gratuite', 'Dont {count} gratuites'),
        free > 0
            ? tr('places permises, pas forcément libres')
            : tr('Places permises, pas forcément libres'),
      ].join(' · '),
    );
  }

  static (String, String) _explorationHeadline(
    ParkingMapState state,
    List<StreetOption> streets,
  ) {
    final streetCount = countStreets(streets);
    if (state.route case final route?) {
      return (
        _tripLabel(route.durationSeconds),
        trCount(
          streetCount,
          '{distance}, par {count} rue à explorer',
          '{distance}, par {count} rues à explorer',
          {'distance': formatDistance(route.distanceMeters)},
        ),
      );
    }
    final share = (state.coverage.taggedShare * 100).round();
    return (
      trCount(streetCount, '{count} rue à explorer', '{count} rues à explorer'),
      share < 1
          ? tr('Règles non publiées ici\u00A0: lisez les panneaux')
          : tr('Règles publiées à {percent} %\u00A0: lisez les panneaux', {
              'percent': share,
            }),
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
          ? (tr('Recherche des parkings…'), tr('Autour de la destination'))
          : _areGaragesMissing(state)
          ? (tr('Parkings non chargés'), tr('La source n’a pas répondu'))
          : (
              tr('Aucun parking recensé'),
              capitalized(
                tr('à moins de {distance}', {'distance': formatDistance(1000)}),
              ),
            );
    }
    final usable = [
      for (final garage in garages)
        if (garage.isUsable) garage,
    ];
    final live = garages.where((garage) => garage.liveAsOf != null).length;
    return (
      usable.isEmpty
          ? tr('Aucun parking accessible')
          : trCount(
              usable.length,
              '{count} parking à proximité',
              '{count} parkings à proximité',
            ),
      [
        if (usable.isNotEmpty)
          _from(usable.map((garage) => garage.distanceMeters).reduce(math.min)),
        live == 0
            ? tr('places libres non publiées ici')
            : tr('places libres en direct pour {sources}', {'sources': live}),
      ].join(' · '),
    );
  }

  static (String, String) _chargingHeadline(
    List<ChargingStation> stations,
    LatLng destination,
  ) {
    final nearest = _from(stations.first.distanceTo(destination));
    final live = [
      for (final station in stations)
        if (station.hasLiveStatus) station,
    ];
    if (live.isEmpty) {
      return (
        trCount(
          stations.length,
          '{count} station de recharge',
          '{count} stations de recharge',
        ),
        tr('{place} · disponibilité non publiée ici', {'place': nearest}),
      );
    }
    final free = live.fold(0, (sum, station) => sum + station.availablePoints);
    return (
      free == 0
          ? tr('Bornes toutes occupées')
          : trCount(free, '{count} borne libre', '{count} bornes libres'),
      tr('{place} · disponibilité en direct', {'place': nearest}),
    );
  }

  /// « Trajet de 12 min ».
  static String _tripLabel(double seconds) => tr('Trajet de {duration}', {
    'duration': grammar.duration(math.max(1, (seconds / 60).ceil())),
  });

  /// « Dès 350 m » : ce qu'il y a de plus près.
  static String _from(double meters) =>
      tr('Dès {distance}', {'distance': formatDistance(meters)});
}
