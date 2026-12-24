import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/city_insights.dart';
import 'parked_curb.dart';

/// Marché découvert proche de la voiture au moment de se garer.
///
/// La distance est mesurée sur l'appareil, entre la position de la voiture
/// et l'emprise publiée par la Ville : la position n'est envoyée nulle part
/// pour l'obtenir.
@immutable
class ParkedMarket {
  const ParkedMarket({required this.market, required this.distanceMeters});

  final StreetMarket market;

  /// Distance de la voiture à l'emprise du marché, en mètres (0 = dessus).
  final double distanceMeters;

  /// Au-delà, un marché n'est plus « près de la voiture ».
  static const double nearbyRadiusMeters = 100;

  /// En deçà, la voiture est sur l'emprise ou tout contre : la précision du
  /// GPS en ville ne permet pas de trancher plus finement.
  static const double onFootprintMeters = 30;

  bool get isOnFootprint => distanceMeters <= onFootprintMeters;

  /// Marchés dont l'emprise passe à moins de [radiusMeters] de [car], du
  /// plus proche au plus éloigné, [limit] au plus.
  static List<ParkedMarket> near(
    LatLng car,
    Iterable<StreetMarket> markets, {
    double radiusMeters = nearbyRadiusMeters,
    int limit = 3,
  }) {
    final nearby = <ParkedMarket>[
      for (final market in markets)
        ParkedMarket(
          market: market,
          distanceMeters: market.distanceToFootprint(car),
        ),
    ]..removeWhere((entry) => entry.distanceMeters > radiusMeters);
    nearby.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    return List.unmodifiable(nearby.take(limit));
  }

  Map<String, dynamic> toJson() => {
    'market': market.toJson(),
    'distance': distanceMeters.round(),
  };

  /// Jamais d'exception : une donnée malformée donne `null`.
  static ParkedMarket? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final market = StreetMarket.fromJson(raw['market']);
    final distance = raw['distance'];
    if (market == null || distance is! num) return null;
    if (!distance.isFinite || distance < 0) return null;
    return ParkedMarket(market: market, distanceMeters: distance.toDouble());
  }
}

/// Parking où la voiture est garée : c'est son tarif qui compte, pas celui de
/// la rue.
@immutable
class ParkedGarage {
  const ParkedGarage({required this.name, this.price});

  final String name;

  /// « 4,80 €/h », relevé au moment de se garer ; null s'il est inconnu.
  final String? price;

  Map<String, dynamic> toJson() => {'name': name, 'price': ?price};

  /// Jamais d'exception : une donnée malformée donne `null`.
  static ParkedGarage? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    final price = raw['price'];
    if (name is! String || name.isEmpty) return null;
    return ParkedGarage(name: name, price: price is String ? price : null);
  }
}

/// Minuteur de stationnement : heure de fin du ticket choisie par
/// l'utilisateur et repère libre (« 2e sous-sol, place 214 »).
///
/// Tout reste sur l'appareil. L'heure de fin est celle que la personne
/// déclare : ParkRadar ne sait pas ce qui a réellement été payé.
@immutable
class ParkingTimer {
  const ParkingTimer({
    this.endsAt,
    this.note,
    this.garage,
    this.tariff,
    this.curb,
    this.markets = const [],
    this.marketAlertAt,
  });

  static const empty = ParkingTimer();

  /// Fin du ticket (instant absolu), ou null si aucun rappel n'est réglé.
  final DateTime? endsAt;

  /// Repère saisi par l'utilisateur, ou null.
  final String? note;

  /// Parking où est la voiture ; null dans la rue.
  final ParkedGarage? garage;

  /// Grille tarifaire de la zone, relevée au moment de se garer. La garder
  /// ici évite de renvoyer la position de la voiture à un service pour la
  /// retrouver à chaque réouverture de l'app.
  final StreetParkingTariff? tariff;

  /// Règles de la rue, hors de Paris (même raison que [tariff]).
  final ParkedCurb? curb;

  /// Marchés proches de la voiture, relevés au moment de se garer (même
  /// raison que [tariff]).
  final List<ParkedMarket> markets;

  /// Heure du rappel « marché » que l'utilisateur a demandé, ou null.
  final DateTime? marketAlertAt;

  bool get isEmpty =>
      endsAt == null &&
      (note == null || note!.isEmpty) &&
      garage == null &&
      tariff == null &&
      curb == null &&
      markets.isEmpty &&
      marketAlertAt == null;

  /// Vrai si l'on sait quelque chose de la rue où est la voiture.
  bool get knowsStreet => tariff != null || curb != null || markets.isNotEmpty;

  /// Prochain moment où la rue devient payante ou interdite à la voiture, si
  /// on le sait. Un parking, lui, ne change pas.
  StreetChange? changeAfter(DateTime instant, {required bool isParis}) =>
      garage != null || (!isParis && curb == null)
      ? null
      : StreetChange.after(instant, curb: isParis ? null : curb);

  /// Celui qui a lieu à [instant], s'il y en a un.
  StreetChange? changeAt(DateTime instant, {required bool isParis}) {
    final next = changeAfter(
      instant.subtract(const Duration(minutes: 1)),
      isParis: isParis,
    );
    return next != null && next.at.isAtSameMomentAs(instant) ? next : null;
  }

  /// Temps restant avant la fin du ticket ; négatif une fois dépassé.
  Duration? remainingAt(DateTime now) => endsAt?.difference(now);

  ParkingTimer withEnd(DateTime? endsAt) => ParkingTimer(
    endsAt: endsAt,
    note: note,
    garage: garage,
    tariff: tariff,
    curb: curb,
    markets: markets,
    marketAlertAt: marketAlertAt,
  );

  ParkingTimer withNote(String? note) {
    final cleaned = note?.trim();
    return ParkingTimer(
      endsAt: endsAt,
      note: cleaned == null || cleaned.isEmpty ? null : cleaned,
      garage: garage,
      tariff: tariff,
      curb: curb,
      markets: markets,
      marketAlertAt: marketAlertAt,
    );
  }

  ParkingTimer withTariff(StreetParkingTariff? tariff) => ParkingTimer(
    endsAt: endsAt,
    note: note,
    garage: garage,
    tariff: tariff,
    curb: curb,
    markets: markets,
    marketAlertAt: marketAlertAt,
  );

  /// Avec ce qu'on vient d'apprendre de la rue.
  ParkingTimer withStreet({
    StreetParkingTariff? tariff,
    ParkedCurb? curb,
    List<ParkedMarket> markets = const [],
  }) => ParkingTimer(
    endsAt: endsAt,
    note: note,
    garage: garage,
    tariff: tariff,
    curb: curb,
    markets: markets,
    marketAlertAt: marketAlertAt,
  );

  ParkingTimer withMarketAlert(DateTime? marketAlertAt) => ParkingTimer(
    endsAt: endsAt,
    note: note,
    garage: garage,
    tariff: tariff,
    curb: curb,
    markets: markets,
    marketAlertAt: marketAlertAt,
  );

  Map<String, dynamic> toJson() => {
    if (endsAt != null) 'endsAt': endsAt!.toUtc().toIso8601String(),
    if (note != null) 'note': note,
    if (garage case final garage?) 'garage': garage.toJson(),
    if (tariff case final tariff?)
      'tariff': {
        'zone': tariff.zone,
        'car': tariff.hourlyCarWeekday,
        'carSaturday': tariff.hourlyCarSaturday,
        'motorbike': tariff.hourlyMotorbikeWeekday,
        'motorbikeSaturday': tariff.hourlyMotorbikeSaturday,
        'heavy': tariff.hourlyHeavyVehicle,
      },
    if (curb case final curb?) 'curb': curb.toJson(),
    if (markets.isNotEmpty)
      'markets': [for (final entry in markets) entry.toJson()],
    if (marketAlertAt != null)
      'marketAlertAt': marketAlertAt!.toUtc().toIso8601String(),
  };

  static StreetParkingTariff? _tariffFromJson(Object? raw) {
    if (raw is! Map) return null;
    final zone = raw['zone'];
    if (zone is! String || zone.isEmpty) return null;
    List<double> rates(Object? value) => value is List
        ? [
            for (final item in value)
              if (item is num && item.isFinite && item >= 0) item.toDouble(),
          ]
        : const [];
    return StreetParkingTariff(
      zone: zone,
      hourlyCarWeekday: rates(raw['car']),
      hourlyCarSaturday: rates(raw['carSaturday']),
      hourlyMotorbikeWeekday: rates(raw['motorbike']),
      hourlyMotorbikeSaturday: rates(raw['motorbikeSaturday']),
      hourlyHeavyVehicle: rates(raw['heavy']),
    );
  }

  /// Jamais d'exception : une donnée malformée redonne un minuteur vide.
  static ParkingTimer fromJson(Object? raw) {
    if (raw is! Map) return empty;
    final rawEnd = raw['endsAt'];
    final rawNote = raw['note'];
    final rawMarkets = raw['markets'];
    final rawAlert = raw['marketAlertAt'];
    final end = rawEnd is String ? DateTime.tryParse(rawEnd) : null;
    final note = rawNote is String ? rawNote.trim() : null;
    return ParkingTimer(
      endsAt: end,
      note: note == null || note.isEmpty
          ? null
          : (note.length > maxNoteLength
                ? note.substring(0, maxNoteLength)
                : note),
      garage: ParkedGarage.fromJson(raw['garage']),
      tariff: _tariffFromJson(raw['tariff']),
      curb: ParkedCurb.fromJson(raw['curb']),
      markets: List.unmodifiable([
        if (rawMarkets is List)
          for (final entry in rawMarkets) ?ParkedMarket.fromJson(entry),
      ]),
      marketAlertAt: rawAlert is String ? DateTime.tryParse(rawAlert) : null,
    );
  }

  static const int maxNoteLength = 120;
}

abstract interface class ParkingTimerStore {
  Future<ParkingTimer> load();
  Future<void> save(ParkingTimer timer);
  Future<void> clear();
}

/// Stockage local du minuteur (SharedPreferences). Rien n'est transmis.
class SharedPreferencesParkingTimerStore implements ParkingTimerStore {
  static const _key = 'parking_timer_v1';

  @override
  Future<ParkingTimer> load() async {
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_key);
    if (raw == null) return ParkingTimer.empty;
    try {
      return ParkingTimer.fromJson(jsonDecode(raw));
    } catch (_) {
      await preferences.remove(_key);
      return ParkingTimer.empty;
    }
  }

  @override
  Future<void> save(ParkingTimer timer) async {
    final preferences = await SharedPreferences.getInstance();
    if (timer.isEmpty) {
      await preferences.remove(_key);
      return;
    }
    await preferences.setString(_key, jsonEncode(timer.toJson()));
  }

  @override
  Future<void> clear() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_key);
  }
}

/// Stockage en mémoire, pour les tests et l'injection.
class InMemoryParkingTimerStore implements ParkingTimerStore {
  InMemoryParkingTimerStore([this.timer = ParkingTimer.empty]);

  ParkingTimer timer;

  @override
  Future<ParkingTimer> load() async => timer;

  @override
  Future<void> save(ParkingTimer timer) async => this.timer = timer;

  @override
  Future<void> clear() async => timer = ParkingTimer.empty;
}
