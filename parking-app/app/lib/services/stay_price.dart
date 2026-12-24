import 'dart:math' as math;

import '../l10n/l10n.dart';
import '../models/city_insights.dart';
import '../models/parking_spot.dart';
import 'charge_label.dart';
import 'curb_rules.dart';
import 'curb_spot_rules.dart';
import 'garage_summary.dart';
import 'paris_parking_rules.dart';
import 'weekly_schedule.dart';

/// Ce que coûte un séjour, dans la monnaie du lieu.
class StayPrice {
  const StayPrice(this.amount, this.currency);
  static const free = StayPrice(0, null);

  final double amount;

  /// Symbole, ou code quand le symbole prêterait à confusion : « € », « $ »,
  /// « HKD ». Null si le séjour est gratuit.
  final String? currency;

  bool get isFree => amount == 0;

  /// « Gratuit », « 12 € », « $4.50 ».
  String get label => currency == null
      ? tr('Gratuit')
      : chargeLabel('${amount.toStringAsFixed(2)} $currency');

  /// Faux entre deux monnaies : rien n'est converti.
  bool isComparableTo(StayPrice other) =>
      isFree || other.isFree || currency == other.currency;
}

/// Ce que la rue permet à qui veut y rester un certain temps.
class StreetStay {
  const StreetStay.priced(StayPrice this.price) : longest = null;
  const StreetStay.limited(Duration this.longest) : price = null;

  /// Prix de tout le séjour ; null s'il y est trop long.
  final StayPrice? price;

  /// Temps qu'on peut y passer, quand c'est moins que voulu.
  final Duration? longest;
}

/// Moins que cela, la rue ne sert à rien pour ce séjour.
const _worthwhile = Duration(minutes: 30);

/// Séjour de [stay] sur [spot] à partir de [wall], heure du lieu ; null si la
/// source n'en dit pas le prix, ou si l'on ne peut pas s'y garer.
///
/// Rien n'est deviné : une règle illisible, un tarif qui change avec la durée
/// ou un prix absent laissent la rue hors de la comparaison.
StreetStay? streetStay(
  ParkingSpot spot,
  DateTime wall,
  Duration stay, {
  Iterable<StreetParkingTariff> tariffs = const [],
  TariffVehicle vehicle = TariffVehicle.car,
  bool hasDisabledPermit = false,
}) {
  final rules = spot.rules;
  return rules == null
      ? _parisStay(spot, wall, stay, tariffs, vehicle, hasDisabledPermit)
      : spot.regime == ParkingRegime.handicap ||
            spot.regime == ParkingRegime.moto &&
                vehicle != TariffVehicle.motorbike
      ? null
      : _ruledStay(rules, wall, stay);
}

StreetStay? _ruledStay(CurbRules rules, DateTime wall, Duration stay) {
  if (rules.hasOpaqueClause ||
      rules.maxStay.hasOpaqueClause ||
      rules.charges.hasOpaqueClause) {
    return null;
  }
  final start = wallClock(wall);
  // Minutes payantes, par tarif : une ville qui fait monter le prix compte
  // ensemble celles d'avant et d'après une pause.
  final due = <String, int>{};
  var isPriced = true;
  // Temps passé d'affilée sous une même durée limitée.
  var limitedSince = start;
  int? limit;
  for (final period in rules.periods(start, start.add(stay))) {
    StreetStay? until(DateTime moment) {
      final longest = moment.difference(start);
      return longest < _worthwhile ? null : StreetStay.limited(longest);
    }

    final answer = period.answer;
    // Une durée limitée que l'app ne sait pas mesurer.
    if (answer.maxStay != null && answer.maxStayMinutes == null) return null;
    if (answer.maxStayMinutes != limit) {
      limit = answer.maxStayMinutes;
      limitedSince = period.from;
    }
    final isOpen = switch (answer.permission) {
      CurbPermission.free ||
      CurbPermission.paid ||
      CurbPermission.allowed => true,
      _ => false,
    };
    if (!isOpen) return until(period.from);
    if (limit != null) {
      final latest = limitedSince.add(Duration(minutes: limit));
      if (latest.isBefore(period.to)) return until(latest);
    }
    switch (answer.permission) {
      case CurbPermission.paid:
        final paid = period.to.difference(period.from).inMinutes;
        due.update(
          period.charge ?? '',
          (minutes) => minutes + paid,
          ifAbsent: () => paid,
        );
      case CurbPermission.allowed:
        isPriced = false;
      default:
    }
  }
  if (!isPriced) return null;
  var amount = 0.0;
  String? currency;
  for (final MapEntry(key: charge, value: minutes) in due.entries) {
    final rate = timedRate(charge);
    final cost = rate?.priceOf(minutes);
    if (cost == null || currency != null && currency != rate!.currency) {
      return null;
    }
    amount += cost;
    currency = rate!.currency;
  }
  if (amount > 0) return StreetStay.priced(StayPrice(amount, currency));
  // Une source qui ne connaît que les parcmètres ne promet pas la gratuité.
  return rules.isPriceOnly ? null : const StreetStay.priced(StayPrice.free);
}

/// À Paris, la règle tient à la sorte de place, et le prix à sa zone.
StreetStay? _parisStay(
  ParkingSpot spot,
  DateTime wall,
  Duration stay,
  Iterable<StreetParkingTariff> tariffs,
  TariffVehicle vehicle,
  bool hasDisabledPermit,
) {
  const free = StreetStay.priced(StayPrice.free);
  final isPaid = switch (curbSpotKind(spot)) {
    CurbSpotKind.paidMixed || CurbSpotKind.paidVisitors => true,
    CurbSpotKind.motorbike => vehicle == TariffVehicle.motorbike,
    _ => false,
  };
  if (!isPaid) return curbSpotKind(spot) == CurbSpotKind.free ? free : null;
  if (hasDisabledPermit) return free;
  final start = wallClock(wall);
  final end = start.add(stay);
  final tariff = tariffOfSpot(spot, tariffs);
  var amount = 0.0;
  for (
    var day = DateTime.utc(start.year, start.month, start.day);
    day.isBefore(end);
    day = day.add(const Duration(days: 1))
  ) {
    if (!ParisStreetParkingRules.isPaidDay(day)) continue;
    DateTime at(int hour) => day.add(Duration(hours: hour));
    final from = _later(start, at(ParisStreetParkingRules.paidStartHour));
    final to = _earlier(end, at(ParisStreetParkingRules.paidEndHour));
    if (!from.isBefore(to)) continue;
    final paid = to.difference(from);
    const most = ParisStreetParkingRules.maxVisitorDuration;
    if (paid > most) {
      return StreetStay.limited(from.add(most).difference(start));
    }
    final cost = tariff?.costFor(
      paid,
      vehicle: vehicle,
      saturday: day.weekday == DateTime.saturday,
    );
    if (cost == null) return null;
    amount += cost;
  }
  return amount == 0 ? free : StreetStay.priced(StayPrice(amount, '€'));
}

DateTime _later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;
DateTime _earlier(DateTime a, DateTime b) => a.isBefore(b) ? a : b;

/// Prix d'un séjour de [stay] à [garage], à partir de [wall] ; null s'il n'est
/// pas publié, ou si le parking ferme avant la fin.
StayPrice? garageStay(
  ParkingGarage garage,
  DateTime? wall,
  Duration stay, {
  bool moto = false,
}) {
  final schedule = garage.schedule;
  if (wall != null && schedule != null) {
    // Un parking fermé garde la voiture jusqu'au lendemain.
    if (!schedule.isActiveAt(wall) || !schedule.isActiveAt(wall.add(stay))) {
      return null;
    }
  }
  final cost = garage.costFor(stay, moto: moto);
  if (cost != null) return cost == 0 ? StayPrice.free : StayPrice(cost, '€');
  final rate = switch (garage.chargeLabel) {
    final charge? when !moto => timedRate(charge),
    _ => null,
  };
  // Toute période entamée est due.
  final due = rate?.priceOf(
    (stay.inMinutes / rate.minutes).ceil() * rate.minutes,
  );
  return due == null ? null : StayPrice(due, rate!.currency);
}

/// Parking dont l'entrée est à [_reach] mètres au plus, ouvert à tous.
bool isStayCandidate(GarageSummary summary) =>
    summary.isUsable &&
    summary.garage.isPublic &&
    summary.distanceMeters <= _reach;

const _reach = 800.0;

/// Le moins cher de [offers], et à prix égal le plus proche ; null si aucun
/// n'a de prix, ou si les monnaies ne se comparent pas.
T? cheapestStay<T>(
  Iterable<T> offers, {
  required StayPrice? Function(T offer) price,
  required double Function(T offer) distance,
}) {
  T? best;
  for (final offer in offers) {
    final cost = price(offer);
    if (cost == null) continue;
    if (best == null) {
      best = offer;
      continue;
    }
    final record = price(best)!;
    if (!cost.isComparableTo(record)) return null;
    final gap = cost.amount - record.amount;
    if (gap < -0.005 ||
        gap.abs() <= 0.005 && distance(offer) < distance(best)) {
      best = offer;
    }
  }
  return best;
}

/// La plus longue des durées de [stays] ; null si aucune n'est limitée.
Duration? longestStay(Iterable<StreetStay?> stays) {
  var minutes = 0;
  for (final stay in stays) {
    minutes = math.max(minutes, stay?.longest?.inMinutes ?? 0);
  }
  return minutes == 0 ? null : Duration(minutes: minutes);
}
