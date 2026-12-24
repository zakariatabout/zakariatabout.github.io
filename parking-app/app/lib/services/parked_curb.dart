import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../models/parking_spot.dart';
import '../models/street_segment.dart';
import 'curb_rules.dart';
import 'curb_spot_rules.dart';
import 'paris_parking_rules.dart';
import 'paris_time.dart';
import 'weekly_schedule.dart' show wallClock;

/// Rue où est la voiture, hors de Paris : ses règles sont retenues avec elle,
/// et la fiche les rappelle sans renvoyer sa position à personne.
@immutable
class ParkedCurb {
  const ParkedCurb(this.spot);

  /// Emplacement recensé, réduit à ses règles.
  final ParkingSpot spot;

  /// Erreur d'un GPS en ville : un trottoir plus loin est celui d'un autre.
  static const _reachMeters = 20.0;

  /// Les règles valables pour [car], d'après les emplacements connus autour.
  ///
  /// Le GPS ne dit pas de quel côté de la rue on est garé : si elles changent
  /// d'un trottoir à l'autre, `null`, et c'est au panneau de répondre.
  static ParkedCurb? of(LatLng car, Iterable<ParkingSpot> spots) {
    ParkedCurb? found;
    String? rules;
    for (final spot in spots) {
      if (spot.rules == null) continue;
      final path = StreetSegment(
        id: 0,
        name: '',
        highwayType: '',
        points: spot.points.isEmpty ? [spot.anchor] : spot.points,
      );
      if (path.distanceTo(car) > _reachMeters) continue;
      final curb = ParkedCurb(spot);
      final read = jsonEncode(curb.toJson());
      if (rules != null && rules != read) return null;
      rules = read;
      found = curb;
    }
    return found;
  }

  /// Heure qu'il est à la voiture ; null si son fuseau est inconnu.
  DateTime? localTime(DateTime instant) => curbSpotLocalTime(spot, instant);

  Map<String, dynamic> toJson() => {
    'regime': spot.regime.name,
    'origin': spot.origin.name,
    'timeZone': ?spot.timeZoneId,
    'rules': spot.rules!.toJson(),
  };

  /// Jamais d'exception : une donnée malformée donne `null`.
  static ParkedCurb? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final regime = ParkingRegime.values.asNameMap()[raw['regime']];
    final origin = switch (raw['origin']) {
      // Avant la version 1.8, seule Los Angeles publiait ses parcmètres.
      'losAngelesMeters' => StreetRulesOrigin.city,
      final name => StreetRulesOrigin.values.asNameMap()[name],
    };
    final rules = CurbRules.fromJson(raw['rules']);
    if (regime == null || origin == null || rules == null) return null;
    final zone = raw['timeZone'];
    return ParkedCurb(
      ParkingSpot(
        regime: regime,
        origin: origin,
        points: const [],
        rules: rules,
        timeZoneId: zone is String ? zone : null,
      ),
    );
  }
}

/// Moment où la rue cesse d'accueillir la voiture comme elle le fait.
@immutable
class StreetChange {
  const StreetChange({
    required this.at,
    required this.localTime,
    this.isBan = false,
  });

  /// À Paris ([curb] absent), tout suit la même règle ; ailleurs, celle de
  /// [curb]. Null si rien ne change, ou si l'on ne sait pas quand.
  static StreetChange? after(DateTime instant, {ParkedCurb? curb}) {
    if (curb == null) {
      final paid = ParisStreetParkingRules.paidAgainAfter(instant);
      return paid == null
          ? null
          : StreetChange(at: paid, localTime: atParis(paid));
    }
    final now = curb.localTime(instant);
    if (now == null) return null;
    final answer = curb.spot.rules!.at(now);
    final until = answer.until;
    if (until == null || !answer.isCertain) return null;
    final isPaid = answer.next == CurbPermission.paid;
    final isWelcome =
        answer.permission == CurbPermission.free ||
        answer.permission == CurbPermission.allowed;
    final isBan = const {
      CurbPermission.forbidden,
      CurbPermission.loadingOnly,
      CurbPermission.chargingOnly,
      CurbPermission.reserved,
    }.contains(answer.next);
    if (!isBan && !(isPaid && isWelcome)) return null;
    // Deux heures murales : une nuit de changement d'heure, l'écart se
    // corrige à l'arrivée.
    var at = instant.toUtc().add(until.difference(wallClock(now)));
    at = at.add(until.difference(wallClock(curb.localTime(at)!)));
    return StreetChange(at: at, localTime: until, isBan: isBan);
  }

  final DateTime at;

  /// L'heure qu'il sera alors dans la rue.
  final DateTime localTime;

  /// Vrai si l'on n'a plus le droit d'y rester ; faux si la rue devient
  /// payante.
  final bool isBan;
}
