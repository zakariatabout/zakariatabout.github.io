// Lecture « place par place » du stationnement en voirie : nature de chaque
// emplacement, ce qu'on peut y faire à un instant donné, et filtres
// d'affichage.
//
// Hors de Paris, chaque emplacement porte ses propres règles
// ([ParkingSpot.rules]) : elles sont lues à l'heure du lieu, sans rien
// supposer de ce qu'elles ne disent pas.
//
// À Paris (jeu `stationnement-voie-publique-emplacements`), les règles
// découlent du régime publié par la Ville. Leurs sources :
//  - horaires payants et durée visiteur : Ville de Paris, « Payer son
//    stationnement » (voir paris_parking_rules.dart) ;
//  - zones de livraison : Ville de Paris, « FAQ stationnement »
//    (https://www.paris.fr/pages/stationnement-foire-aux-questions-7571) —
//    sur une zone partagée (ligne jaune simple discontinue), le
//    stationnement est autorisé tous les jours de 20 h à 7 h, le dimanche et
//    les jours fériés ; une zone à double ligne jaune est réservée aux
//    livraisons en permanence ;
//  - voies mixtes et rotatives : même FAQ — les voies rotatives ne
//    proposent pas le tarif résident ;
//  - zone tarifaire par arrondissement : relevée dans le jeu « zones
//    tarifaires » le 13/11/2026 (1er au 11e : zone 1 ; 12e au 20e : zone 2).
//  - deux-roues motorisés : Ville de Paris, « Le stationnement payant pour
//    les 2-roues motorisés »
//    (https://www.paris.fr/pages/tout-savoir-sur-le-stationnement-payant-pour-les-2-roues-motorises-21304)
//    — ils stationnent sur les emplacements marqués motos ou 2RM et sur la
//    bande de stationnement payant utilisée par les voitures.
//
// Rien ici ne remplace la signalisation : l'inventaire est un relevé daté.

import 'package:flutter/foundation.dart';

import '../l10n/l10n.dart';
import '../models/parking_spot.dart';
import '../models/city_insights.dart';
import 'charge_label.dart';
import 'curb_rules.dart';
import 'garage_summary.dart' show formatEuros;
import 'paris_parking_rules.dart';
import 'paris_time.dart';
import 'place_context.dart';
import 'weekly_schedule.dart' show wallClock;

/// Nature d'un emplacement, lue dans `regpri` / `regpar`.
enum CurbSpotKind {
  /// Voie mixte : visiteurs et résidents.
  paidMixed,

  /// Voie rotative : visiteurs, sans tarif résident.
  paidVisitors,
  free,

  /// GIG-GIC : titulaires d'une carte de stationnement.
  disabled,

  /// Zone de livraison partagée (« ZL périodique »).
  deliveryShared,

  /// Zone de livraison permanente.
  deliveryOnly,
  motorbike,
  bicycle,

  /// Recharge électrique (Bélib').
  charging,
  carSharing,
  coach,
  taxi,

  /// Services publics, transport de fonds, travaux, marché…
  reserved,
  unknown,

  /// Hors de Paris : payant, sans autre précision sur le public.
  paid,

  /// Hors de Paris : stationnement permis, prix non précisé par la source.
  allowed,

  /// Hors de Paris : stationnement ou arrêt interdit.
  forbidden,
}

extension CurbSpotKindLabel on CurbSpotKind {
  String get label => switch (this) {
    CurbSpotKind.paidMixed => tr('Payant · visiteurs et résidents'),
    CurbSpotKind.paidVisitors => tr('Payant · visiteurs (voie rotative)'),
    CurbSpotKind.free => tr('Gratuit'),
    CurbSpotKind.disabled => tr('Réservé PMR (GIG-GIC)'),
    CurbSpotKind.deliveryShared => tr('Livraison partagée'),
    CurbSpotKind.deliveryOnly => tr('Livraison permanente'),
    CurbSpotKind.motorbike => tr('Deux-roues motorisés'),
    CurbSpotKind.bicycle => tr('Vélos'),
    CurbSpotKind.charging => tr('Recharge électrique'),
    CurbSpotKind.carSharing => tr('Véhicules partagés'),
    CurbSpotKind.coach => tr('Autocars'),
    CurbSpotKind.taxi => tr('Taxis'),
    CurbSpotKind.reserved => tr('Réservé'),
    CurbSpotKind.unknown => tr('Régime à vérifier sur place'),
    CurbSpotKind.paid => tr('Payant'),
    CurbSpotKind.allowed => tr('Stationnement autorisé'),
    CurbSpotKind.forbidden => tr('Stationnement interdit'),
  };

  /// [label] sans « Payant », quand le statut le dit déjà.
  String get audience => switch (this) {
    CurbSpotKind.paidMixed => tr('visiteurs et résidents'),
    CurbSpotKind.paidVisitors => tr('visiteurs (voie rotative)'),
    _ => label,
  };
}

String _fold(String? value) => (value ?? '')
    .toLowerCase()
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[àâ]'), 'a')
    .replaceAll('î', 'i')
    .replaceAll('ô', 'o')
    .replaceAll('’', "'");

/// Nature de [spot]. Les champs bruts de la source priment ; sans eux (tracé
/// issu d'une autre source), on se rabat sur le régime déjà classé.
CurbSpotKind curbSpotKind(ParkingSpot spot) {
  if (spot.rules case final rules?) return _ruledKind(spot, rules);
  final primary = _fold(spot.primaryRegime);
  final detail = _fold(spot.detailedRegime);
  if (primary.isEmpty && detail.isEmpty) {
    return switch (spot.regime) {
      ParkingRegime.payant => CurbSpotKind.paidMixed,
      ParkingRegime.gratuit => CurbSpotKind.free,
      ParkingRegime.handicap => CurbSpotKind.disabled,
      ParkingRegime.livraison => CurbSpotKind.deliveryOnly,
      ParkingRegime.moto => CurbSpotKind.motorbike,
      ParkingRegime.velo => CurbSpotKind.bicycle,
      ParkingRegime.taxi => CurbSpotKind.taxi,
      ParkingRegime.autocar => CurbSpotKind.coach,
      ParkingRegime.resident || ParkingRegime.interdit => CurbSpotKind.reserved,
      ParkingRegime.autre => CurbSpotKind.unknown,
    };
  }
  if (primary.contains('gig') || detail.contains('gig')) {
    return CurbSpotKind.disabled;
  }
  if (primary.contains('livraison')) {
    return detail.contains('periodique')
        ? CurbSpotKind.deliveryShared
        : CurbSpotKind.deliveryOnly;
  }
  if (primary.contains('electrique')) return CurbSpotKind.charging;
  if (primary.contains('autocar')) return CurbSpotKind.coach;
  if (primary.contains('location')) {
    return detail.contains('velib')
        ? CurbSpotKind.bicycle
        : CurbSpotKind.carSharing;
  }
  if (primary.contains('2 roues')) {
    if (detail.contains('velo')) return CurbSpotKind.bicycle;
    return CurbSpotKind.motorbike;
  }
  if (primary.contains('gratuit')) return CurbSpotKind.free;
  if (primary.contains('rotatif')) return CurbSpotKind.paidVisitors;
  if (primary.contains('mixte')) return CurbSpotKind.paidMixed;
  if (primary.contains('autre')) {
    return detail.contains('taxi') ? CurbSpotKind.taxi : CurbSpotKind.reserved;
  }
  return CurbSpotKind.unknown;
}

CurbSpotKind _ruledKind(ParkingSpot spot, CurbRules rules) =>
    switch (spot.regime) {
      ParkingRegime.payant => CurbSpotKind.paid,
      ParkingRegime.gratuit => CurbSpotKind.free,
      ParkingRegime.handicap => CurbSpotKind.disabled,
      ParkingRegime.livraison => CurbSpotKind.deliveryOnly,
      ParkingRegime.moto => CurbSpotKind.motorbike,
      ParkingRegime.velo => CurbSpotKind.bicycle,
      ParkingRegime.taxi => CurbSpotKind.taxi,
      ParkingRegime.autocar => CurbSpotKind.coach,
      ParkingRegime.interdit => CurbSpotKind.forbidden,
      ParkingRegime.resident => CurbSpotKind.reserved,
      ParkingRegime.autre =>
        rules.at(null).permission == CurbPermission.chargingOnly
            ? CurbSpotKind.charging
            : CurbSpotKind.allowed,
    };

/// Vrai si la source rattache l'emplacement à un marché (« Mixte Marché »,
/// « Rotatif Marché », « Gratuit Marché », « Marché »).
bool curbSpotIsOnMarket(ParkingSpot spot) =>
    _fold(spot.detailedRegime).contains('marche');

/// Zone tarifaire d'un arrondissement : « 1 » du 1er au 11e, « 2 » du 12e au
/// 20e ; null si l'arrondissement est inconnu.
String? tariffZoneOfArrondissement(int? arrondissement) {
  if (arrondissement == null || arrondissement < 1 || arrondissement > 20) {
    return null;
  }
  return arrondissement <= 11 ? '1' : '2';
}

/// Grille de la zone tarifaire où se trouve [spot], si [tariffs] la contient.
StreetParkingTariff? tariffOfSpot(
  ParkingSpot spot,
  Iterable<StreetParkingTariff> tariffs,
) {
  final zone = tariffZoneOfArrondissement(spot.arrondissement);
  return tariffs.where((tariff) => tariff.zone == zone).firstOrNull;
}

/// Ce qu'on peut faire sur un emplacement à un instant donné.
enum CurbSpotAccess {
  /// Stationnement possible sans payer.
  free,

  /// Stationnement possible, payant.
  paid,

  /// Stationnement possible ; la source ne dit pas s'il est payant.
  allowed,

  /// Usage particulier (recharge) : possible sous condition.
  conditional,

  /// Réservé à d'autres usagers à cet instant.
  reserved,

  /// Interdit à cet instant.
  forbidden;

  /// Vrai si un visiteur peut s'y garer à cet instant.
  bool get isOpen => this == free || this == paid || this == allowed;
}

@immutable
class CurbSpotStatus {
  const CurbSpotStatus({
    required this.access,
    required this.headline,
    this.detail,
    this.hourlyRate,
  });

  final CurbSpotAccess access;

  /// « Gratuit jusqu’à demain 9 h », « Payant jusqu’à 20 h · 6 €/h »…
  final String headline;

  /// Précision : prochain changement, règle applicable.
  final String? detail;

  /// Prix de la première heure, s'il est connu pour la zone de la place.
  final double? hourlyRate;
}

/// Vrai si une zone de livraison partagée est ouverte à tous à [parisTime] :
/// de 20 h à 7 h, le dimanche et les jours fériés.
bool sharedDeliveryOpenAt(DateTime parisTime) =>
    parisTime.hour >= 20 ||
    parisTime.hour < 7 ||
    !ParisStreetParkingRules.isPaidDay(parisTime);

/// Prochain basculement d'une zone de livraison partagée après [parisTime].
DateTime _sharedDeliveryNextChange(DateTime parisTime) {
  final open = sharedDeliveryOpenAt(parisTime);
  // Pas de quart d'heure : les bornes (7 h, 20 h, minuit) en sont multiples.
  var cursor = DateTime.utc(
    parisTime.year,
    parisTime.month,
    parisTime.day,
    parisTime.hour,
    (parisTime.minute ~/ 15) * 15,
  );
  for (var step = 0; step < 4 * 24 * 8; step++) {
    cursor = cursor.add(const Duration(minutes: 15));
    if (sharedDeliveryOpenAt(cursor) != open) return cursor;
  }
  return cursor;
}

/// Statut de [spot] à l'instant [at] pour un véhicule donné.
///
/// [tariffs] sont les grilles des zones tarifaires : le prix est celui de la
/// zone de la place. [readAt] est l'instant où le statut se lit, si [at] est
/// une arrivée prévue : « demain » se compte de ce jour-là.
CurbSpotStatus curbSpotStatus(
  ParkingSpot spot,
  DateTime at, {
  DateTime? readAt,
  TariffVehicle vehicle = TariffVehicle.car,
  bool hasDisabledPermit = false,
  Iterable<StreetParkingTariff> tariffs = const [],
}) {
  if (spot.rules case final rules?) {
    return _ruledStatus(
      spot,
      rules,
      at,
      readAt: readAt ?? at,
      isMotorbike: vehicle == TariffVehicle.motorbike,
      hasDisabledPermit: hasDisabledPermit,
    );
  }
  final paris = atParis(at);
  final today = atParis(readAt ?? at);
  final kind = curbSpotKind(spot);
  final isMotorbike = vehicle == TariffVehicle.motorbike;

  CurbSpotStatus paidOrFree() {
    if (hasDisabledPermit) {
      return CurbSpotStatus(
        access: CurbSpotAccess.free,
        headline: tr('Gratuit avec votre carte'),
        detail: tr('Ticket HANDI à prendre sur une place payante.'),
      );
    }
    final change = ParisStreetParkingRules.nextChange(paris);
    final until = grammar.until(change, today);
    final isPaid = ParisStreetParkingRules.isPaidAt(paris);
    final rate = tariffOfSpot(spot, tariffs)
        ?.hourlyRates(
          vehicle: vehicle,
          saturday: (isPaid ? paris : change).weekday == DateTime.saturday,
        )
        .firstOrNull;
    final price = rate == null ? null : '${formatEuros(rate)}/h';
    return isPaid
        ? CurbSpotStatus(
            access: CurbSpotAccess.paid,
            headline: [
              tr('Payant {until}', {'until': until}),
              ?price,
            ].join(' · '),
            detail: tr('Ensuite, gratuit. 6 heures au plus pour un visiteur.'),
            hourlyRate: rate,
          )
        : CurbSpotStatus(
            access: CurbSpotAccess.free,
            headline: tr('Gratuit {until}', {'until': until}),
            detail: price == null
                ? tr('Ensuite, payant.')
                : tr('Ensuite, payant\u00A0: {price}.', {'price': price}),
          );
  }

  switch (kind) {
    case CurbSpotKind.paidMixed:
    case CurbSpotKind.paidVisitors:
      return paidOrFree();
    case CurbSpotKind.free:
      return CurbSpotStatus(
        access: CurbSpotAccess.free,
        headline: tr('Gratuit'),
      );
    case CurbSpotKind.disabled:
      return hasDisabledPermit
          ? CurbSpotStatus(
              access: CurbSpotAccess.free,
              headline: tr('Réservé PMR\u00A0: gratuit avec votre carte'),
            )
          : CurbSpotStatus(
              access: CurbSpotAccess.reserved,
              headline: tr(
                'Réservé aux titulaires d’une carte de stationnement',
              ),
            );
    case CurbSpotKind.deliveryShared:
      final change = _sharedDeliveryNextChange(paris);
      final until = grammar.until(change, today);
      final rule = tr(
        'Zone de livraison partagée\u00A0: stationnement autorisé de {from} à '
        '{to}, le dimanche et les jours fériés.',
        {
          'from': grammar.openingHour(20 * 60),
          'to': grammar.openingHour(7 * 60),
        },
      );
      return sharedDeliveryOpenAt(paris)
          ? CurbSpotStatus(
              access: CurbSpotAccess.free,
              headline: tr('Ouverte à tous {until}', {'until': until}),
              detail: rule,
            )
          : CurbSpotStatus(
              access: CurbSpotAccess.reserved,
              headline: tr('Livraisons {until}', {'until': until}),
              detail: rule,
            );
    case CurbSpotKind.deliveryOnly:
      return CurbSpotStatus(
        access: CurbSpotAccess.reserved,
        headline: tr('Livraisons uniquement, à toute heure'),
      );
    case CurbSpotKind.motorbike:
      return isMotorbike
          ? paidOrFree()
          : CurbSpotStatus(
              access: CurbSpotAccess.reserved,
              headline: tr('Réservé aux deux-roues motorisés'),
            );
    case CurbSpotKind.charging:
      return CurbSpotStatus(
        access: CurbSpotAccess.conditional,
        headline: tr('Réservé à la recharge'),
        detail: tr('Le temps de la charge d’un véhicule électrique.'),
      );
    case CurbSpotKind.bicycle:
      return CurbSpotStatus(
        access: CurbSpotAccess.reserved,
        headline: tr('Réservé aux vélos'),
      );
    case CurbSpotKind.carSharing:
      return CurbSpotStatus(
        access: CurbSpotAccess.reserved,
        headline: tr('Réservé aux véhicules partagés'),
      );
    case CurbSpotKind.coach:
      return CurbSpotStatus(
        access: CurbSpotAccess.reserved,
        headline: tr('Réservé aux autocars'),
      );
    case CurbSpotKind.taxi:
      return CurbSpotStatus(
        access: CurbSpotAccess.reserved,
        headline: tr('Réservé aux taxis'),
      );
    case CurbSpotKind.reserved:
      return CurbSpotStatus(
        access: CurbSpotAccess.reserved,
        headline: tr('Emplacement réservé'),
      );
    // Les trois derniers n'existent que sur un emplacement doté de ses propres
    // règles, traité plus haut.
    case CurbSpotKind.unknown:
    case CurbSpotKind.paid:
    case CurbSpotKind.allowed:
    case CurbSpotKind.forbidden:
      return CurbSpotStatus(
        access: CurbSpotAccess.reserved,
        headline: tr('Régime à vérifier sur place'),
      );
  }
}

/// Places qu'un capteur dit libres, sur combien d'équipées ; null sans
/// capteur, ou si le relevé est trop ancien pour décrire la rue où l'on
/// arrive.
({int vacant, int monitored})? curbOccupancy(ParkingSpot spot, DateTime now) {
  final asOf = spot.occupancyAsOf;
  final monitored = spot.monitoredSpaces;
  if (asOf == null || monitored == 0) return null;
  return LiveOccupancy(asOf: asOf, provider: '').isCurrentAt(now)
      ? (vacant: spot.vacantSpaces, monitored: monitored)
      : null;
}

/// Heure civile d'un emplacement à [instant] ; null si son fuseau est inconnu.
DateTime? curbSpotLocalTime(ParkingSpot spot, DateTime instant) {
  if (spot.origin == StreetRulesOrigin.parisData) return atParis(instant);
  final zone = spot.timeZoneId;
  return zone == null ? null : atZone(instant, zone);
}

/// Ce que [spot] permet à l'instant [at], sans les mots : la carte le demande
/// pour chaque trottoir.
CurbSpotAccess curbSpotAccess(
  ParkingSpot spot,
  DateTime at, {
  TariffVehicle vehicle = TariffVehicle.car,
  bool hasDisabledPermit = false,
}) {
  final rules = spot.rules;
  // Une place réservée à un usage ne dépend pas de l'heure : le statut le dit
  // d'emblée.
  final isReserved =
      spot.regime == ParkingRegime.handicap ||
      spot.regime == ParkingRegime.moto;
  return rules == null || isReserved
      ? curbSpotStatus(
          spot,
          at,
          vehicle: vehicle,
          hasDisabledPermit: hasDisabledPermit,
        ).access
      : _accessOf(rules.at(curbSpotLocalTime(spot, at)).permission);
}

CurbSpotAccess _accessOf(CurbPermission permission) => switch (permission) {
  CurbPermission.free => CurbSpotAccess.free,
  CurbPermission.paid => CurbSpotAccess.paid,
  CurbPermission.allowed => CurbSpotAccess.allowed,
  CurbPermission.chargingOnly => CurbSpotAccess.conditional,
  CurbPermission.forbidden => CurbSpotAccess.forbidden,
  CurbPermission.loadingOnly ||
  CurbPermission.reserved => CurbSpotAccess.reserved,
};

/// Statut d'un emplacement qui porte ses propres règles.
CurbSpotStatus _ruledStatus(
  ParkingSpot spot,
  CurbRules rules,
  DateTime at, {
  required DateTime readAt,
  required bool isMotorbike,
  required bool hasDisabledPermit,
}) {
  if (spot.regime == ParkingRegime.handicap) {
    return hasDisabledPermit
        ? CurbSpotStatus(
            access: CurbSpotAccess.conditional,
            headline: tr('Réservé PMR'),
            detail: tr(
              'Vérifiez sur place que votre carte est reconnue ici, et si la '
              'place est payante.',
            ),
          )
        : CurbSpotStatus(
            access: CurbSpotAccess.reserved,
            headline: tr('Réservé aux titulaires d’une carte de stationnement'),
          );
  }
  if (spot.regime == ParkingRegime.moto && !isMotorbike) {
    return CurbSpotStatus(
      access: CurbSpotAccess.reserved,
      headline: tr('Réservé aux deux-roues motorisés'),
    );
  }

  final wall = curbSpotLocalTime(spot, at);
  final today = curbSpotLocalTime(spot, readAt);
  final answer = rules.at(wall);
  final access = _accessOf(answer.permission);
  final change = today == null ? null : answer.until;
  final until = change == null ? null : grammar.until(change, today!);
  // Une condition illisible, ou une heure inconnue : la règle de base est
  // donnée, sans faire croire qu'elle vaut en ce moment.
  final isTimely = answer.isCertain;
  final charge = rules.chargeAt(wall);
  final price = charge == null ? null : chargeLabel(charge);
  final limit = isTimely
      ? _stayLimit(answer, wallClock(wall!), today)
      : answer.maxStay == null
      ? null
      : tr('{stay} au plus', {'stay': answer.maxStay});
  // « Gratuit jusqu'à mardi » tromperait là où l'on ne reste que deux heures.
  final stay = isTimely && answer.permission == CurbPermission.free
      ? limit
      : null;

  final headline = switch (answer.permission) {
    CurbPermission.free =>
      !isTimely
          ? tr('Gratuit, sauf horaires affichés')
          : rules.isPriceOnly
          ? stay != null
                ? tr('Gratuit · {stay}, sauf panneau contraire', {'stay': stay})
                : until == null
                ? tr('Gratuit, sauf panneau contraire')
                : tr('Gratuit {until}, sauf panneau contraire', {
                    'until': until,
                  })
          : stay != null
          ? tr('Gratuit · {stay}', {'stay': stay})
          : until == null
          ? tr('Gratuit')
          : tr('Gratuit {until}', {'until': until}),
    CurbPermission.paid => [
      !isTimely || until == null
          ? tr('Payant')
          : tr('Payant {until}', {'until': until}),
      ?price,
    ].join(' · '),
    CurbPermission.allowed =>
      !isTimely || until == null
          ? tr('Autorisé · prix non précisé')
          : tr('Autorisé {until} · prix non précisé', {'until': until}),
    CurbPermission.chargingOnly =>
      until == null
          ? tr('Réservé à la recharge')
          : tr('Recharge {until}', {'until': until}),
    CurbPermission.loadingOnly =>
      until == null
          ? tr('Livraisons uniquement')
          : tr('Livraisons {until}', {'until': until}),
    CurbPermission.forbidden =>
      until == null
          ? tr('Stationnement interdit')
          : answer.isCleaning
          ? tr('Interdit {until} · nettoyage de la rue', {'until': until})
          : tr('Stationnement interdit {until}', {'until': until}),
    CurbPermission.reserved => [
      tr('Réservé\u00A0: {who}', {
        'who': answer.reservedFor ?? tr('usage particulier'),
      }),
      ?until,
    ].join(' '),
  };

  final next = switch (answer.next) {
    _ when until == null => null,
    // Le titre dit la durée permise : le prochain changement se date ici.
    final next? when stay != null => _datedChange(
      next,
      grammar.from(change!, today!),
      isCleaning: answer.isCleaningNext,
    ),
    CurbPermission.forbidden when answer.isCleaningNext => tr(
      'Ensuite, nettoyage de la rue\u00A0: stationnement interdit.',
    ),
    CurbPermission.free => tr('Ensuite, gratuit.'),
    CurbPermission.paid => tr('Ensuite, payant.'),
    CurbPermission.allowed => tr('Ensuite, autorisé.'),
    CurbPermission.forbidden => tr('Ensuite, stationnement interdit.'),
    CurbPermission.loadingOnly => tr('Ensuite, livraisons uniquement.'),
    CurbPermission.chargingOnly => tr('Ensuite, réservé à la recharge.'),
    CurbPermission.reserved => tr('Ensuite, réservé.'),
    null => null,
  };
  final details = [
    ?next,
    if (answer.price case final later?
        when isTimely && today != null && access == CurbSpotAccess.paid)
      tr('{price} {from}.', {
        'price': chargeLabel(later.charge),
        'from': grammar.from(later.from, today),
      }),
    if (charge != null && access == CurbSpotAccess.paid)
      if (chargeNote(charge) case final note?) '${capitalized(note)}.',
    if (stay == null && access.isOpen && limit != null)
      '${capitalized(limit)}.',
    if (!isTimely)
      wall == null
          ? tr(
              'Heure locale inconnue\u00A0: les horaires sont à lire sur place.',
            )
          : tr('Une condition est à lire sur place.'),
    if (isMotorbike && spot.regime != ParkingRegime.moto && access.isOpen)
      tr(
        'Règle écrite pour les voitures\u00A0: vérifiez-la pour votre deux-roues.',
      ),
    if (hasDisabledPermit && access == CurbSpotAccess.paid)
      tr('Avec une carte PMR, la gratuité dépend de la ville.'),
  ];
  return CurbSpotStatus(
    access: access,
    headline: headline,
    detail: details.isEmpty ? null : details.join(' '),
  );
}

/// « 2 h au plus », « 2 h au plus dès 9 h » ; null si rien ne limite le séjour
/// avant que la règle change.
String? _stayLimit(CurbAnswer answer, DateTime wall, DateTime? today) {
  final minutes = answer.maxStayMinutes;
  final end = minutes == null ? null : wall.add(Duration(minutes: minutes));
  bool isBeforeEnd(DateTime moment) => end == null || !moment.isAfter(end);
  if (answer.limit case final limit?
      when today != null && isBeforeEnd(limit.from)) {
    return tr('{stay} au plus {from}', {
      'stay': limit.stay,
      'from': grammar.from(limit.from, today),
    });
  }
  final until = answer.until;
  final changesFirst = end != null && until != null && isBeforeEnd(until);
  return answer.maxStay == null || changesFirst
      ? null
      : tr('{stay} au plus', {'stay': answer.maxStay});
}

/// « Payant dès 18 h. », « Interdit dès mardi 12 h (nettoyage de la rue). »
String? _datedChange(
  CurbPermission next,
  String from, {
  required bool isCleaning,
}) => switch (next) {
  CurbPermission.paid => tr('Payant {from}.', {'from': from}),
  CurbPermission.forbidden when isCleaning => tr(
    'Interdit {from}\u00A0: nettoyage de la rue.',
    {'from': from},
  ),
  CurbPermission.forbidden => tr('Interdit {from}.', {'from': from}),
  CurbPermission.loadingOnly ||
  CurbPermission.chargingOnly ||
  CurbPermission.reserved => tr('Réservé {from}.', {'from': from}),
  CurbPermission.free || CurbPermission.allowed => null,
};

/// Filtres de la carte « Places ».
enum CurbSpotFilter {
  all,

  /// Places qu'un capteur dit libres en ce moment.
  vacant,
  free,
  paid,

  /// Stationnement permis, prix non précisé par la source.
  allowed,
  disabled,
  delivery,
  charging,
  motorbike;

  String get label => switch (this) {
    all => tr('Toutes'),
    vacant => tr('Libres'),
    free => tr('Gratuites'),
    paid => tr('Payantes'),
    allowed => tr('Prix inconnu'),
    disabled => tr('PMR'),
    delivery => tr('Livraison'),
    charging => tr('Recharge'),
    motorbike => tr('Motos'),
  };
}

/// Filtres proposés pour un véhicule : « Motos » n'a de sens qu'en
/// deux-roues motorisé.
///
/// À Paris ([spots] absent), la liste est fixe. Ailleurs, elle se limite à ce
/// que la source décrit vraiment autour de la destination : un filtre
/// toujours vide ferait croire à une absence, pas à un silence.
List<CurbSpotFilter> curbSpotFiltersFor(
  TariffVehicle vehicle, {
  Iterable<ParkingSpot>? spots,
}) {
  if (spots == null) {
    return [
      CurbSpotFilter.all,
      CurbSpotFilter.free,
      CurbSpotFilter.paid,
      if (vehicle == TariffVehicle.motorbike) CurbSpotFilter.motorbike,
      CurbSpotFilter.disabled,
      CurbSpotFilter.delivery,
      CurbSpotFilter.charging,
    ];
  }
  final kinds = {for (final spot in spots) curbSpotKind(spot)};
  final statesPrice = spots.any((spot) => spot.rules?.statesFee ?? false);
  return [
    CurbSpotFilter.all,
    if (spots.any((spot) => spot.monitoredSpaces > 0)) CurbSpotFilter.vacant,
    if (statesPrice) ...[CurbSpotFilter.free, CurbSpotFilter.paid],
    if (kinds.contains(CurbSpotKind.allowed)) CurbSpotFilter.allowed,
    if (vehicle == TariffVehicle.motorbike &&
        kinds.contains(CurbSpotKind.motorbike))
      CurbSpotFilter.motorbike,
    if (kinds.contains(CurbSpotKind.disabled)) CurbSpotFilter.disabled,
    if (kinds.contains(CurbSpotKind.deliveryOnly)) CurbSpotFilter.delivery,
    if (kinds.contains(CurbSpotKind.charging)) CurbSpotFilter.charging,
  ];
}

/// Vrai si [spot] doit apparaître sous [filter].
///
/// « Toutes » ne montre que ce qui concerne le véhicule : les emplacements
/// vélos, taxis, autocars ou de service encombreraient la carte sans jamais
/// être une solution.
bool curbSpotMatches(
  ParkingSpot spot,
  CurbSpotFilter filter,
  DateTime now, {
  TariffVehicle vehicle = TariffVehicle.car,
  bool hasDisabledPermit = false,
}) {
  final kind = curbSpotKind(spot);
  final isMotorbike = vehicle == TariffVehicle.motorbike;
  CurbSpotAccess access() => curbSpotAccess(
    spot,
    now,
    vehicle: vehicle,
    hasDisabledPermit: hasDisabledPermit,
  );
  return switch (filter) {
    CurbSpotFilter.all => switch (kind) {
      CurbSpotKind.paidMixed ||
      CurbSpotKind.paidVisitors ||
      CurbSpotKind.free ||
      CurbSpotKind.disabled ||
      CurbSpotKind.deliveryShared ||
      CurbSpotKind.charging ||
      CurbSpotKind.paid ||
      CurbSpotKind.allowed => true,
      CurbSpotKind.motorbike => isMotorbike,
      // Interdit ou réservé à certaines heures : à montrer, puisque la place
      // peut s'ouvrir. En permanence : ce n'est pas une place.
      CurbSpotKind.forbidden || CurbSpotKind.reserved => _mayOpen(spot),
      _ => false,
    },
    CurbSpotFilter.vacant => (curbOccupancy(spot, now)?.vacant ?? 0) > 0,
    CurbSpotFilter.free => access() == CurbSpotAccess.free,
    CurbSpotFilter.paid => access() == CurbSpotAccess.paid,
    CurbSpotFilter.allowed => access() == CurbSpotAccess.allowed,
    CurbSpotFilter.disabled => kind == CurbSpotKind.disabled,
    CurbSpotFilter.delivery =>
      kind == CurbSpotKind.deliveryShared || kind == CurbSpotKind.deliveryOnly,
    CurbSpotFilter.charging => kind == CurbSpotKind.charging,
    CurbSpotFilter.motorbike => kind == CurbSpotKind.motorbike,
  };
}

/// Vrai si une place interdite ou réservée peut s'ouvrir à tous à une autre
/// heure, d'après ses propres règles.
bool _mayOpen(ParkingSpot spot) {
  final rules = spot.rules;
  return rules != null &&
      (rules.restriction.clauses.isNotEmpty || rules.access.clauses.isNotEmpty);
}

/// Nombre de places publiées dans [spots] (un emplacement sans capacité
/// publiée compte pour une place).
int curbSpotPlaces(Iterable<ParkingSpot> spots) =>
    spots.fold(0, (total, spot) => total + (spot.capacity ?? 1));

/// « en créneau », « en épi », « en bataille » ; null si non publié.
String? curbSpotLayoutLabel(ParkingSpot spot) {
  final layout = _fold(spot.layout);
  if (layout.contains('longitudinal')) return tr('en créneau');
  if (layout.contains('epi')) return tr('en épi');
  if (layout.contains('bataille')) return tr('en bataille');
  return null;
}
