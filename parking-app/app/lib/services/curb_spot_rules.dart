// Lecture « place par place » de l'inventaire de voirie de la Ville de Paris
// (jeu `stationnement-voie-publique-emplacements`) : nature de chaque
// emplacement, ce qu'on peut y faire à un instant donné, et filtres
// d'affichage.
//
// Logique pure, sans réseau. Sources des règles :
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

import '../models/parking_spot.dart';
import '../models/city_insights.dart';
import 'paris_parking_rules.dart';
import 'paris_time.dart';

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
}

extension CurbSpotKindLabel on CurbSpotKind {
  String get label => switch (this) {
    CurbSpotKind.paidMixed => 'Payant · visiteurs et résidents',
    CurbSpotKind.paidVisitors => 'Payant · visiteurs (voie rotative)',
    CurbSpotKind.free => 'Gratuit',
    CurbSpotKind.disabled => 'Réservé PMR (GIG-GIC)',
    CurbSpotKind.deliveryShared => 'Livraison partagée',
    CurbSpotKind.deliveryOnly => 'Livraison permanente',
    CurbSpotKind.motorbike => 'Deux-roues motorisés',
    CurbSpotKind.bicycle => 'Vélos',
    CurbSpotKind.charging => 'Recharge électrique',
    CurbSpotKind.carSharing => 'Véhicules partagés',
    CurbSpotKind.coach => 'Autocars',
    CurbSpotKind.taxi => 'Taxis',
    CurbSpotKind.reserved => 'Réservé',
    CurbSpotKind.unknown => 'Régime à vérifier sur place',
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

/// Ce qu'on peut faire sur un emplacement à un instant donné.
enum CurbSpotAccess {
  /// Stationnement possible sans payer.
  free,

  /// Stationnement possible, payant.
  paid,

  /// Usage particulier (recharge) : possible sous condition.
  conditional,

  /// Réservé à d'autres usagers à cet instant.
  reserved,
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

  /// « Gratuit maintenant », « Payant · 6 €/h »…
  final String headline;

  /// Précision : prochain changement, règle applicable.
  final String? detail;

  /// Prix de la première heure, s'il est connu pour la zone de la place.
  final double? hourlyRate;
}

String _hour(DateTime moment) => moment.minute == 0
    ? '${moment.hour} h'
    : '${moment.hour} h ${moment.minute.toString().padLeft(2, '0')}';

const _weekdays = [
  'lundi',
  'mardi',
  'mercredi',
  'jeudi',
  'vendredi',
  'samedi',
  'dimanche',
];

/// « 20 h », « demain 9 h », « lundi 9 h ».
String _relative(DateTime moment, DateTime now) {
  final days = DateTime.utc(
    moment.year,
    moment.month,
    moment.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  return switch (days) {
    0 => _hour(moment),
    1 => 'demain ${_hour(moment)}',
    _ => '${_weekdays[moment.weekday - 1]} ${_hour(moment)}',
  };
}

String _euros(double amount) {
  final text = amount == amount.roundToDouble()
      ? amount.toStringAsFixed(0)
      : amount.toStringAsFixed(2).replaceAll('.', ',');
  return '$text €';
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

/// Statut de [spot] à [now] pour un véhicule donné.
///
/// [tariff] est la grille d'une zone tarifaire : elle n'est utilisée que si
/// l'arrondissement de la place appartient à cette zone.
CurbSpotStatus curbSpotStatus(
  ParkingSpot spot,
  DateTime now, {
  TariffVehicle vehicle = TariffVehicle.car,
  bool hasDisabledPermit = false,
  StreetParkingTariff? tariff,
}) {
  final paris = atParis(now);
  final kind = curbSpotKind(spot);
  final isMotorbike = vehicle == TariffVehicle.motorbike;

  CurbSpotStatus paidOrFree() {
    if (hasDisabledPermit) {
      return const CurbSpotStatus(
        access: CurbSpotAccess.free,
        headline: 'Gratuit avec votre carte',
        detail: 'Ticket HANDI à prendre sur une place payante.',
      );
    }
    final change = ParisStreetParkingRules.nextChange(paris);
    if (!ParisStreetParkingRules.isPaidAt(paris)) {
      return CurbSpotStatus(
        access: CurbSpotAccess.free,
        headline: 'Gratuit maintenant',
        detail: 'Payant à partir de ${_relative(change, paris)}.',
      );
    }
    final zone = tariffZoneOfArrondissement(spot.arrondissement);
    final rates = tariff != null && zone != null && tariff.zone == zone
        ? tariff.hourlyRates(
            vehicle: vehicle,
            saturday: paris.weekday == DateTime.saturday,
          )
        : const <double>[];
    final rate = rates.isEmpty ? null : rates.first;
    final zoneLabel = zone == null ? '' : ' (zone $zone)';
    return CurbSpotStatus(
      access: CurbSpotAccess.paid,
      headline: rate == null
          ? 'Payant maintenant$zoneLabel'
          : 'Payant · ${_euros(rate)}/h$zoneLabel',
      detail:
          'Gratuit à partir de ${_relative(change, paris)}. '
          '6 heures au plus pour un visiteur.',
      hourlyRate: rate,
    );
  }

  switch (kind) {
    case CurbSpotKind.paidMixed:
    case CurbSpotKind.paidVisitors:
      return paidOrFree();
    case CurbSpotKind.free:
      return const CurbSpotStatus(
        access: CurbSpotAccess.free,
        headline: 'Gratuit',
      );
    case CurbSpotKind.disabled:
      return hasDisabledPermit
          ? const CurbSpotStatus(
              access: CurbSpotAccess.free,
              headline: 'Réservé PMR : gratuit avec votre carte',
            )
          : const CurbSpotStatus(
              access: CurbSpotAccess.reserved,
              headline: 'Réservé aux titulaires d’une carte de stationnement',
            );
    case CurbSpotKind.deliveryShared:
      final change = _sharedDeliveryNextChange(paris);
      const rule =
          'Zone de livraison partagée : stationnement autorisé de 20 h à '
          '7 h, le dimanche et les jours fériés.';
      return sharedDeliveryOpenAt(paris)
          ? CurbSpotStatus(
              access: CurbSpotAccess.free,
              headline: 'Ouverte à tous jusqu’à ${_relative(change, paris)}',
              detail: rule,
            )
          : CurbSpotStatus(
              access: CurbSpotAccess.reserved,
              headline: 'Livraisons jusqu’à ${_relative(change, paris)}',
              detail: rule,
            );
    case CurbSpotKind.deliveryOnly:
      return const CurbSpotStatus(
        access: CurbSpotAccess.reserved,
        headline: 'Livraisons uniquement, à toute heure',
      );
    case CurbSpotKind.motorbike:
      return isMotorbike
          ? paidOrFree()
          : const CurbSpotStatus(
              access: CurbSpotAccess.reserved,
              headline: 'Réservé aux deux-roues motorisés',
            );
    case CurbSpotKind.charging:
      return const CurbSpotStatus(
        access: CurbSpotAccess.conditional,
        headline: 'Réservé à la recharge',
        detail: 'Le temps de la charge d’un véhicule électrique.',
      );
    case CurbSpotKind.bicycle:
      return const CurbSpotStatus(
        access: CurbSpotAccess.reserved,
        headline: 'Réservé aux vélos',
      );
    case CurbSpotKind.carSharing:
      return const CurbSpotStatus(
        access: CurbSpotAccess.reserved,
        headline: 'Réservé aux véhicules partagés',
      );
    case CurbSpotKind.coach:
      return const CurbSpotStatus(
        access: CurbSpotAccess.reserved,
        headline: 'Réservé aux autocars',
      );
    case CurbSpotKind.taxi:
      return const CurbSpotStatus(
        access: CurbSpotAccess.reserved,
        headline: 'Réservé aux taxis',
      );
    case CurbSpotKind.reserved:
      return const CurbSpotStatus(
        access: CurbSpotAccess.reserved,
        headline: 'Emplacement réservé',
      );
    case CurbSpotKind.unknown:
      return const CurbSpotStatus(
        access: CurbSpotAccess.reserved,
        headline: 'Régime à vérifier sur place',
      );
  }
}

/// Filtres de la carte « Places ».
enum CurbSpotFilter {
  all('Toutes'),
  free('Gratuites'),
  paid('Payantes'),
  disabled('PMR'),
  delivery('Livraison'),
  charging('Recharge'),
  motorbike('Motos');

  const CurbSpotFilter(this.label);

  final String label;
}

/// Filtres proposés pour un véhicule : « Motos » n'a de sens qu'en
/// deux-roues motorisé.
List<CurbSpotFilter> curbSpotFiltersFor(TariffVehicle vehicle) => [
  CurbSpotFilter.all,
  CurbSpotFilter.free,
  CurbSpotFilter.paid,
  if (vehicle == TariffVehicle.motorbike) CurbSpotFilter.motorbike,
  CurbSpotFilter.disabled,
  CurbSpotFilter.delivery,
  CurbSpotFilter.charging,
];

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
  CurbSpotAccess access() => curbSpotStatus(
    spot,
    now,
    vehicle: vehicle,
    hasDisabledPermit: hasDisabledPermit,
  ).access;
  return switch (filter) {
    CurbSpotFilter.all => switch (kind) {
      CurbSpotKind.paidMixed ||
      CurbSpotKind.paidVisitors ||
      CurbSpotKind.free ||
      CurbSpotKind.disabled ||
      CurbSpotKind.deliveryShared ||
      CurbSpotKind.charging => true,
      CurbSpotKind.motorbike => isMotorbike,
      _ => false,
    },
    CurbSpotFilter.free => access() == CurbSpotAccess.free,
    CurbSpotFilter.paid => access() == CurbSpotAccess.paid,
    CurbSpotFilter.disabled => kind == CurbSpotKind.disabled,
    CurbSpotFilter.delivery =>
      kind == CurbSpotKind.deliveryShared || kind == CurbSpotKind.deliveryOnly,
    CurbSpotFilter.charging => kind == CurbSpotKind.charging,
    CurbSpotFilter.motorbike => kind == CurbSpotKind.motorbike,
  };
}

/// Nombre de places publiées dans [spots] (un emplacement sans capacité
/// publiée compte pour une place).
int curbSpotPlaces(Iterable<ParkingSpot> spots) =>
    spots.fold(0, (total, spot) => total + (spot.capacity ?? 1));

/// « en créneau », « en épi », « en bataille » ; null si non publié.
String? curbSpotLayoutLabel(ParkingSpot spot) {
  final layout = _fold(spot.layout);
  if (layout.contains('longitudinal')) return 'en créneau';
  if (layout.contains('epi')) return 'en épi';
  if (layout.contains('bataille')) return 'en bataille';
  return null;
}
