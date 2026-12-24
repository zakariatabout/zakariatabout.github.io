import 'package:latlong2/latlong.dart';

import '../l10n/l10n.dart';
import '../models/city_insights.dart';
import 'charge_label.dart';
import 'street_names.dart';
import 'walking.dart';

/// « 6 € », « 4,40 € ».
String formatEuros(double amount) => grammar.money(amount);

/// « à l’instant », « il y a 3 min » : âge d'un relevé en direct.
String liveAgeLabel(DateTime asOf, DateTime now) {
  final minutes = now.difference(asOf).inMinutes;
  return minutes < 1
      ? tr('à l’instant')
      : tr('il y a {minutes}\u00A0min', {'minutes': minutes});
}

/// Ce qui attend, à un parking, quelqu'un qui arrive à un instant donné.
enum GarageState {
  /// Rien ne s'oppose à y aller.
  usable,

  /// Annoncé complet en direct.
  full,

  /// Annoncé fermé en direct, ou hors de ses horaires publiés.
  closed,

  /// Abonnés ou clients seulement.
  restricted,
}

/// Un parking tel que l'app le présente : la carte, la liste et la fiche
/// lisent toutes ce même résumé, et ne peuvent donc pas se contredire.
class GarageSummary {
  const GarageSummary._({
    required this.garage,
    required this.distanceMeters,
    required this.state,
    this.freeSpaces,
    this.liveAsOf,
    this.price,
    this.isFree = false,
    this.hours,
  });

  /// [wall] est l'heure murale d'arrivée au lieu, pour juger les horaires ;
  /// null si elle est inconnue. [isLater] ignore les places libres en direct :
  /// elles ne disent rien d'une arrivée plus tard dans la journée.
  factory GarageSummary.of(
    ParkingGarage garage, {
    required LatLng destination,
    required DateTime now,
    DateTime? wall,
    bool isLater = false,
    bool moto = false,
  }) {
    final live = switch (garage.live) {
      final live? when !isLater && live.isCurrentAt(now) => live,
      _ => null,
    };
    final isOpen = wall == null ? null : garage.schedule?.isActiveAt(wall);
    final state = garage.isSubscribersOnly || garage.isCustomersOnly
        ? GarageState.restricted
        : live != null && live.isClosed
        ? GarageState.closed
        : live != null && (live.isFull || live.freeSpaces == 0)
        ? GarageState.full
        // Un parking qui publie des places libres est ouvert, quoi que
        // disent des horaires saisis à la main.
        : live?.freeSpaces == null && isOpen == false
        ? GarageState.closed
        : GarageState.usable;
    return GarageSummary._(
      garage: garage,
      distanceMeters: garage.distanceTo(destination),
      state: state,
      freeSpaces: live?.freeSpaces,
      liveAsOf: live?.asOf,
      isFree: garage.isFree,
      price: garagePriceLabel(garage, moto: moto),
      hours: garageHoursLabel(garage),
    );
  }

  final ParkingGarage garage;

  /// À vol d'oiseau, depuis la destination.
  final double distanceMeters;
  final GarageState state;

  /// Places libres publiées en direct ; null si la source n'en dit rien.
  final int? freeSpaces;

  /// Heure du relevé en direct ; null sans relevé actuel.
  final DateTime? liveAsOf;

  /// « 4,40 €/h », « 3 EUR/h », « Payant » ; null si la source se tait.
  final String? price;

  /// Vrai seulement si la ville elle-même déclare le parking gratuit.
  final bool isFree;

  /// Horaires lisibles : « 24 h/24 », « lun.–sam. 7 h–20 h ».
  final String? hours;

  bool get isUsable => state == GarageState.usable;

  int get minutesOnFoot => walkMinutes(distanceMeters);

  /// « 132 places libres », « Complet », « Fermé » ; null si rien n'est dit.
  String? get availability => switch (state) {
    GarageState.full => tr('Complet'),
    GarageState.closed =>
      liveAsOf == null ? tr('Fermé à cette heure') : tr('Fermé'),
    GarageState.restricted =>
      garage.isSubscribersOnly
          ? tr('Abonnés uniquement')
          : tr('Réservé aux clients'),
    GarageState.usable => switch (freeSpaces) {
      final free? => trCount(
        free,
        '{count} place libre',
        '{count} places libres',
      ),
      null => liveAsOf == null ? null : tr('Ouvert'),
    },
  };

  /// Où sont les places : « souterrain », « à étages »…
  String? get kindLabel => switch (garage.kind) {
    GarageKind.underground => tr('souterrain'),
    GarageKind.multiStorey => tr('à étages'),
    GarageKind.surface => tr('en surface'),
    GarageKind.rooftop => tr('sur un toit'),
    null => null,
  };

  /// Un accès non précisé compte comme un léger détour : à distance presque
  /// égale, un parking dont on sait qu'il accueille le public passe devant.
  static const double _unknownAccessDetour = 150;

  static int _compare(GarageSummary a, GarageSummary b) {
    if (a.isUsable != b.isUsable) return a.isUsable ? -1 : 1;
    if ((a.state == GarageState.restricted) !=
        (b.state == GarageState.restricted)) {
      return a.state == GarageState.restricted ? 1 : -1;
    }
    double reach(GarageSummary summary) =>
        summary.distanceMeters +
        (summary.garage.isPublic ? 0 : _unknownAccessDetour);
    return reach(a).compareTo(reach(b));
  }
}

/// Parkings autour de [destination], les plus utiles d'abord : ceux où l'on
/// peut entrer, du plus proche au plus éloigné ; puis complets et fermés ;
/// puis réservés. Les vélostations sont omises.
List<GarageSummary> garageOptions(
  CityInsights insights,
  LatLng destination, {
  required DateTime now,
  DateTime? wall,
  bool isLater = false,
  bool moto = false,
}) => [
  for (final garage in insights.garages)
    if (garage.hasMotorVehicleSpaces)
      GarageSummary.of(
        garage,
        destination: destination,
        now: now,
        wall: wall,
        isLater: isLater,
        moto: moto,
      ),
]..sort(GarageSummary._compare);

/// Parking à conseiller d'office parmi [garages], triés du plus utile au moins
/// utile : la source le dit ouvert à tous, et l'on en revient à pied.
///
/// Un accès inconnu se propose, il ne se conseille pas : mieux vaut mener à
/// l'adresse que devant une barrière.
GarageSummary? advisedGarage(
  List<GarageSummary> garages, {
  double withinMeters = 500,
}) => garages
    .where(
      (summary) =>
          summary.isUsable &&
          summary.garage.isPublic &&
          summary.distanceMeters <= withinMeters,
    )
    .firstOrNull;

/// Prix de [garage] en deux mots (« 4,80 €/h », « Payant ») ; null s'il est
/// inconnu.
String? garagePriceLabel(ParkingGarage garage, {bool moto = false}) {
  if (garage.isFree) return tr('Gratuit');
  final hourly = garage.priceAt(const Duration(hours: 1), moto: moto);
  if (hourly != null) return '${formatEuros(hourly)}/h';
  if (garage.chargeLabel case final charge?) return chargeLabel(charge);
  return switch (garage.hasFee) {
    true => tr('Payant'),
    // Un « gratuit » de contributeur n'engage pas l'exploitant.
    false => tr('Indiqué gratuit'),
    null => null,
  };
}

/// Horaires de [garage] tels qu'on les lit : traduits quand l'app les
/// comprend, sinon recopiés de la source.
String? garageHoursLabel(ParkingGarage garage) {
  final raw = garage.hoursLabel?.trim();
  if (raw == null || raw.isEmpty) return null;
  // « 24h / 24 », « 07h / 23h » : écriture de la Ville de Paris.
  final paris = _parisHours.firstMatch(raw);
  if (paris != null) {
    final from = int.parse(paris.group(1)!);
    final to = int.parse(paris.group(2)!);
    return from == 24
        ? '24\u00A0h/24'
        : '${grammar.openingHour(from * 60)}–${grammar.openingHour(to * 60)}';
  }
  final label = garage.schedule?.describe() ?? raw;
  return label.isEmpty ? null : label;
}

final _parisHours = RegExp(r'^(\d{1,2})\s*h\s*/\s*(\d{1,2})\s*h?$');

/// Nom qui se comprend seul : « Parking Star Ferry », mais « Parking · Cat
/// Street » et « Parkhaus Neukölln » tels quels.
String spokenGarageName(ParkingGarage garage) => withParkingWord(garage.name);

/// « Aller à Star Ferry », « Aller au parking Hector Malot », « Aller au
/// parking, Cat Street ».
String goToGarageLabel(ParkingGarage garage) {
  // Sans nom à lui, c'est « le parking », et sa rue le situe.
  if (garage.description case GarageDescription(
    operator: null,
    :final street,
  ) when !garage.hasOwnName) {
    return street == null
        ? tr('Aller au parking')
        : tr('Aller au parking, {street}', {'street': street});
  }
  final name = garage.name.replaceAll(' · ', ', ');
  // « Aller au parking Hector Malot » : seul le français accorde.
  final isCommonNoun =
      appLanguage == AppLanguage.french &&
      RegExp(
        r'^(?:parking|parc|garage)\b',
        caseSensitive: false,
      ).hasMatch(name);
  return isCommonNoun
      ? 'Aller au ${name[0].toLowerCase()}${name.substring(1)}'
      : tr('Aller à {name}', {'name': name});
}

/// [goToGarageLabel] pour un bouton, où un nom interminable serait coupé.
String goToGarageButton(ParkingGarage garage) {
  final label = goToGarageLabel(garage);
  if (label.length <= 32) return label;
  return garage.isPublic
      ? tr('Aller au parking conseillé')
      : tr('Aller au parking voisin');
}
