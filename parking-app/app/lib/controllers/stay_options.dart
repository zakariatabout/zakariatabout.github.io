import '../models/city_insights.dart';
import '../models/parking_spot.dart';
import '../services/garage_summary.dart';
import '../services/stay_price.dart';
import 'parking_map_controller.dart';
import 'street_options.dart';

/// Une rue où rester, et ce qu'il en coûte.
typedef StreetStayOption = ({
  ParkingSpot spot,
  double distanceMeters,
  StayPrice price,
});

/// Un parking où rester, et ce qu'il en coûte.
typedef GarageStayOption = ({GarageSummary summary, StayPrice price});

/// Où rester un temps donné au meilleur prix : dans la rue, ou au parking.
class StayOptions {
  const StayOptions({
    required this.stay,
    this.street,
    this.streetLimit,
    this.garage,
  });

  /// Durées proposées.
  static const choices = [
    Duration(hours: 1),
    Duration(hours: 2),
    Duration(hours: 4),
    Duration(hours: 8),
  ];

  /// Le temps d'une course ou d'un repas.
  static const usual = Duration(hours: 2);

  /// Le meilleur prix de chaque côté autour de la destination de [state], pour
  /// qui arrive à l'heure prévue ; null tant que tout n'est pas chargé, ou si
  /// l'heure du lieu est inconnue.
  static StayOptions? of(
    ParkingMapState state,
    List<GarageSummary> garages,
    StreetVisit visit,
    Duration stay,
  ) {
    final destination = state.destination;
    final wall = state.plannedArrival ?? state.place?.localTime(visit.now);
    if (destination == null || wall == null) return null;
    final tariffs = state.insights?.tariffs ?? const <StreetParkingTariff>[];
    final streets = [
      for (final spot in state.curbSpots)
        if ((spot.capacity ?? 1) > 0)
          (
            spot: spot,
            distance: streetDistance(spot, destination),
            stay: streetStay(
              spot,
              wall,
              stay,
              tariffs: tariffs,
              vehicle: visit.vehicle,
              hasDisabledPermit: visit.hasDisabledPermit,
            ),
          ),
    ];
    final street = cheapestStay(
      streets,
      price: (offer) => offer.stay?.price,
      distance: (offer) => offer.distance,
    );
    final offers = [
      for (final summary in garages)
        if (isStayCandidate(summary))
          (
            summary: summary,
            price: garageStay(
              summary.garage,
              wall,
              stay,
              moto: visit.vehicle == TariffVehicle.motorbike,
            ),
          ),
    ];
    final garage = cheapestStay(
      offers,
      price: (offer) => offer.price,
      distance: (offer) => offer.summary.distanceMeters,
    );
    return StayOptions(
      stay: stay,
      street: street == null
          ? null
          : (
              spot: street.spot,
              distanceMeters: street.distance,
              price: street.stay!.price!,
            ),
      streetLimit: street == null
          ? longestStay(streets.map((offer) => offer.stay))
          : null,
      garage: garage == null
          ? null
          : (summary: garage.summary, price: garage.price!),
    );
  }

  final Duration stay;

  /// La rue la moins chère où l'on peut rester aussi longtemps.
  final StreetStayOption? street;

  /// Temps qu'on peut passer dans la rue, quand c'est moins que [stay].
  final Duration? streetLimit;

  /// Le parking public le moins cher, ouvert à l'arrivée comme au départ.
  final GarageStayOption? garage;

  /// Vrai si l'app a un prix à donner.
  bool get hasPrice => street != null || garage != null;

  /// Vrai si la rue est la moins chère, faux si c'est le parking ; null si
  /// l'un des deux prix manque, s'ils sont égaux ou ne se comparent pas.
  bool? get isStreetCheaper {
    final (a, b) = (street?.price, garage?.price);
    if (a == null || b == null || !a.isComparableTo(b)) return null;
    final gap = b.amount - a.amount;
    return gap.abs() < 0.01 ? null : gap > 0;
  }
}
