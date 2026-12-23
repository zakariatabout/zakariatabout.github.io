import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';
import 'package:timezone/timezone.dart' as timezone;

import '../models/parking_spot.dart';
import 'paris_parking_service.dart';
import 'time_zone_data.dart';
import 'world_city_zones.dart';

/// Contexte d'un lieu : son heure civile et la source de ses règles de rue.
///
/// Tout ce qui dépendait implicitement de Paris (heure, source, vocabulaire)
/// passe par cet objet. Un fuseau inconnu vaut `null` : les règles horaires
/// sont alors montrées telles quelles, jamais évaluées à une heure devinée.
class PlaceContext {
  const PlaceContext._({
    required this.location,
    required this.origin,
    required this.timeZoneId,
  });

  factory PlaceContext.of(LatLng location) {
    if (ParisParkingService.isInParis(location)) {
      return PlaceContext._(
        location: location,
        origin: StreetRulesOrigin.parisData,
        timeZoneId: 'Europe/Paris',
      );
    }
    return PlaceContext._(
      location: location,
      origin: isInLosAngeles(location)
          ? StreetRulesOrigin.losAngelesMeters
          : StreetRulesOrigin.openStreetMap,
      timeZoneId: WorldTimeZones.zoneAt(location),
    );
  }

  final LatLng location;
  final StreetRulesOrigin origin;

  /// Nom IANA présent dans la base de fuseaux, ou null si le lieu est loin de
  /// toute ville connue ou à cheval sur deux heures légales.
  final String? timeZoneId;

  bool get isParis => origin == StreetRulesOrigin.parisData;

  /// Vrai si les règles viennent d'un inventaire publié par la ville.
  bool get hasOfficialInventory => origin != StreetRulesOrigin.openStreetMap;

  /// Heure civile du lieu à [instant], ou null si le fuseau est inconnu.
  DateTime? localTime(DateTime instant) {
    final zone = timeZoneId;
    return zone == null ? null : atZone(instant, zone);
  }

  /// Prochaine occurrence de l'heure pleine [hour] au lieu, ou null.
  DateTime? nextHour(DateTime instant, int hour) {
    final zone = timeZoneId;
    return zone == null ? null : nextHourInZone(instant, hour, zone);
  }

  /// Cadre approximatif de la ville de Los Angeles. L'inventaire ne couvre
  /// que la ville : ailleurs dans ce cadre (Beverly Hills, Santa Monica…),
  /// il est vide et les règles d'OpenStreetMap prennent le relais.
  static bool isInLosAngeles(LatLng p) =>
      p.latitude >= 33.70 &&
      p.latitude <= 34.34 &&
      p.longitude >= -118.67 &&
      p.longitude <= -118.15;
}

/// Fuseau d'un point, d'après la grande ville la plus proche.
abstract final class WorldTimeZones {
  /// À moins de cette distance d'une ville de référence, on est dans son
  /// agglomération : son heure est la bonne.
  static const double _insideCityKm = 25;

  /// Au-delà, aucune ville ne renseigne plus sur l'heure du lieu.
  static const double _maxKm = 400;

  static List<String>? _zones;
  static late Float32List _latitudes;
  static late Float32List _longitudes;
  static late Uint16List _zoneIndexes;

  static void _load() {
    if (_zones != null) return;
    final zones = <String>[];
    final latitudes = <double>[];
    final longitudes = <double>[];
    final indexes = <int>[];
    for (final MapEntry(key: zone, value: cities) in worldCityZones.entries) {
      final index = zones.length;
      zones.add(zone);
      for (final city in cities.split(' ')) {
        if (city.isEmpty) continue;
        final comma = city.indexOf(',');
        latitudes.add(int.parse(city.substring(0, comma)) / 100);
        longitudes.add(int.parse(city.substring(comma + 1)) / 100);
        indexes.add(index);
      }
    }
    _latitudes = Float32List.fromList(latitudes);
    _longitudes = Float32List.fromList(longitudes);
    _zoneIndexes = Uint16List.fromList(indexes);
    _zones = zones;
  }

  /// Nom IANA du fuseau de [point], ou null s'il ne peut pas être établi.
  ///
  /// Hors d'une agglomération connue, toutes les villes alentour doivent
  /// être à la même heure : près d'une frontière horaire, on préfère ne rien
  /// affirmer.
  static String? zoneAt(LatLng point) {
    if (!point.latitude.isFinite || !point.longitude.isFinite) return null;
    _load();
    var nearest = -1;
    var nearestKm = double.infinity;
    for (var i = 0; i < _latitudes.length; i++) {
      final km = _km(point, i);
      if (km < nearestKm) {
        nearestKm = km;
        nearest = i;
      }
    }
    if (nearest < 0 || nearestKm > _maxKm) return null;
    final zone = _zones![_zoneIndexes[nearest]];
    if (nearestKm <= _insideCityKm) return zone;
    final reach = nearestKm * 2 + 50;
    final now = DateTime.now();
    final offset = atZone(now, zone).timeZoneOffset;
    final half = now.add(const Duration(days: 182));
    final halfOffset = atZone(half, zone).timeZoneOffset;
    for (var i = 0; i < _latitudes.length; i++) {
      final other = _zones![_zoneIndexes[i]];
      if (other == zone || _km(point, i) > reach) continue;
      if (atZone(now, other).timeZoneOffset != offset ||
          atZone(half, other).timeZoneOffset != halfOffset) {
        return null;
      }
    }
    return zone;
  }

  static double _km(LatLng point, int index) {
    const radians = math.pi / 180;
    final latitude = _latitudes[index];
    var deltaLongitude = (_longitudes[index] - point.longitude).abs();
    if (deltaLongitude > 180) deltaLongitude = 360 - deltaLongitude;
    final x =
        deltaLongitude *
        radians *
        math.cos((latitude + point.latitude) / 2 * radians);
    final y = (latitude - point.latitude) * radians;
    return 6371 * math.sqrt(x * x + y * y);
  }
}

bool _initialized = false;

timezone.Location _location(String zone) {
  if (!_initialized) {
    // Celles du paquet datent de 2025 : le Maroc et l'ouest du Canada ont
    // changé d'heure légale depuis.
    timezone.initializeDatabase(base64Decode(timeZoneData));
    _initialized = true;
  }
  return timezone.getLocation(zone);
}

/// Convertit [instant] vers l'heure civile du fuseau [zone] (nom IANA), avec
/// ses passages à l'heure d'été.
DateTime atZone(DateTime instant, String zone) =>
    timezone.TZDateTime.from(instant, _location(zone));

/// Prochaine occurrence de l'heure pleine [hour] dans le fuseau [zone].
DateTime nextHourInZone(DateTime instant, int hour, String zone) {
  final location = _location(zone);
  final now = atZone(instant, zone);
  var planned = timezone.TZDateTime(
    location,
    now.year,
    now.month,
    now.day,
    hour,
  );
  if (!planned.isAfter(now)) {
    planned = timezone.TZDateTime(
      location,
      now.year,
      now.month,
      now.day + 1,
      hour,
    );
  }
  return planned;
}
