import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/place_context.dart';

/// Décalage attendu (minutes) le 15 janvier et le 15 juillet 2027.
const _cities = <String, (double, double, int, int)>{
  'Paris': (48.8566, 2.3522, 60, 120),
  'Marseille': (43.2965, 5.3698, 60, 120),
  'Londres': (51.5074, -0.1278, 0, 60),
  'Berlin': (52.5200, 13.4050, 60, 120),
  'Madrid': (40.4168, -3.7038, 60, 120),
  'Málaga': (36.7213, -4.4214, 60, 120),
  'Lisbonne': (38.7223, -9.1393, 0, 60),
  'Amsterdam': (52.3676, 4.9041, 60, 120),
  'Stockholm': (59.3293, 18.0686, 60, 120),
  'Athènes': (37.9838, 23.7275, 120, 180),
  'Kiev': (50.4501, 30.5234, 120, 180),
  'Istanbul': (41.0082, 28.9784, 180, 180),
  'Moscou': (55.7558, 37.6173, 180, 180),
  // Leur heure légale a changé en 2026.
  'Casablanca': (33.5731, -7.5898, 0, 0),
  'Rabat': (34.0209, -6.8416, 0, 0),
  'Vancouver': (49.2827, -123.1207, -420, -420),
  'Calgary': (51.0447, -114.0719, -360, -360),
  'Winnipeg': (49.8951, -97.1384, -300, -300),
  // À quelques kilomètres d'une frontière horaire.
  'Firozpur': (30.9612, 74.6092, 330, 330),
  'Alger': (36.7538, 3.0588, 60, 60),
  'Tunis': (36.8065, 10.1815, 60, 60),
  'Le Caire': (30.0444, 31.2357, 120, 180),
  'Dakar': (14.7167, -17.4677, 0, 0),
  'Abidjan': (5.3600, -4.0083, 0, 0),
  'Lagos': (6.5244, 3.3792, 60, 60),
  'Kinshasa': (-4.4419, 15.2663, 60, 60),
  'Nairobi': (-1.2921, 36.8219, 180, 180),
  'Johannesburg': (-26.2041, 28.0473, 120, 120),
  'Dubaï': (25.2048, 55.2708, 240, 240),
  'Riyad': (24.7136, 46.6753, 180, 180),
  'Mumbai': (19.0760, 72.8777, 330, 330),
  'Delhi': (28.6139, 77.2090, 330, 330),
  'Bangkok': (13.7563, 100.5018, 420, 420),
  'Singapour': (1.3521, 103.8198, 480, 480),
  'Hong Kong': (22.3193, 114.1694, 480, 480),
  'Pékin': (39.9042, 116.4074, 480, 480),
  'Séoul': (37.5665, 126.9780, 540, 540),
  'Tokyo': (35.6762, 139.6503, 540, 540),
  'Sydney': (-33.8688, 151.2093, 660, 600),
  'Brisbane': (-27.4698, 153.0251, 600, 600),
  'Auckland': (-36.8485, 174.7633, 780, 720),
  'New York': (40.7580, -73.9855, -300, -240),
  'Chicago': (41.8781, -87.6298, -360, -300),
  'Denver': (39.7392, -104.9903, -420, -360),
  'Phoenix': (33.4484, -112.0740, -420, -420),
  'Los Angeles': (34.0522, -118.2437, -480, -420),
  'San Francisco': (37.7749, -122.4194, -480, -420),
  'Toronto': (43.6532, -79.3832, -300, -240),
  'Montréal': (45.5017, -73.5673, -300, -240),
  'Mexico': (19.4326, -99.1332, -360, -360),
  'Bogota': (4.7110, -74.0721, -300, -300),
  'Lima': (-12.0464, -77.0428, -300, -300),
  'São Paulo': (-23.5505, -46.6333, -180, -180),
  'Buenos Aires': (-34.6037, -58.3816, -180, -180),
  'Santiago': (-33.4489, -70.6693, -180, -240),
};

void main() {
  test('heure civile des grandes villes, hiver et été', () {
    final winter = DateTime.utc(2027, 1, 15, 12);
    final summer = DateTime.utc(2027, 7, 15, 12);
    for (final MapEntry(key: name, value: city) in _cities.entries) {
      final (latitude, longitude, january, july) = city;
      final place = PlaceContext.of(LatLng(latitude, longitude));
      expect(place.timeZoneId, isNotNull, reason: name);
      expect(
        place.localTime(winter)!.timeZoneOffset.inMinutes,
        january,
        reason: '$name en janvier',
      );
      expect(
        place.localTime(summer)!.timeZoneOffset.inMinutes,
        july,
        reason: '$name en juillet',
      );
    }
  });

  test('chaque fuseau nommé dans le code a ses heures légales', () {
    final names = RegExp(
      "'((?:Africa|America|Asia|Atlantic|Australia|Europe|Indian|Pacific)"
      "/[A-Za-z_/-]+)'",
    );
    final named = {
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final match in names.allMatches(file.readAsStringSync()))
            match[1]!,
    };
    expect(named, containsAll(['Asia/Hong_Kong', 'America/Los_Angeles']));
    for (final zone in named) {
      expect(
        () => atZone(DateTime.utc(2027), zone),
        returnsNormally,
        reason: zone,
      );
    }
  });

  test('en pleine mer ou loin de toute ville, aucune heure affirmée', () {
    expect(WorldTimeZones.zoneAt(const LatLng(-40, -120)), isNull);
    expect(WorldTimeZones.zoneAt(const LatLng(double.nan, 2)), isNull);
    final nowhere = PlaceContext.of(const LatLng(-40, -120));
    expect(nowhere.localTime(DateTime.utc(2027)), isNull);
    expect(nowhere.nextHour(DateTime.utc(2027), 9), isNull);
  });

  test('chaque lieu sait d’où viennent ses règles', () {
    expect(
      PlaceContext.of(const LatLng(48.8566, 2.3522)).origin,
      StreetRulesOrigin.parisData,
    );
    expect(
      PlaceContext.of(const LatLng(34.0480, -118.2520)).origin,
      StreetRulesOrigin.losAngelesMeters,
    );
    final berlin = PlaceContext.of(const LatLng(52.5200, 13.4050));
    expect(berlin.origin, StreetRulesOrigin.openStreetMap);
    expect(berlin.isParis, isFalse);
    expect(berlin.hasOfficialInventory, isFalse);
  });

  test('prochaine heure pleine, à l’heure du lieu', () {
    final tokyo = PlaceContext.of(const LatLng(35.6762, 139.6503));
    // 23 h UTC = 8 h le lendemain à Tokyo.
    final next = tokyo.nextHour(DateTime.utc(2027, 3, 1, 23), 9)!;

    expect((next.day, next.hour), (2, 9));
  });
}
