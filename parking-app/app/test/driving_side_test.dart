import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/navigation/driving_side.dart';

void main() {
  test('on roule à gauche à Londres, Tokyo, Hong Kong…', () {
    const cities = {
      'Londres': LatLng(51.5072, -0.1276),
      'Dublin': LatLng(53.3498, -6.2603),
      'Tokyo': LatLng(35.6595, 139.7005),
      'Hong Kong': LatLng(22.2819, 114.1589),
      'Macao': LatLng(22.1899, 113.5380),
      'Sydney': LatLng(-33.8688, 151.2093),
      'Johannesburg': LatLng(-26.2041, 28.0473),
      'Bangkok': LatLng(13.7563, 100.5018),
      'Mumbai': LatLng(19.0760, 72.8777),
    };
    for (final MapEntry(key: name, value: point) in cities.entries) {
      expect(drivesOnLeftAt(point), isTrue, reason: name);
    }
  });

  test('on roule à droite à Paris, New York, Shenzhen…', () {
    const cities = {
      'Paris': LatLng(48.8566, 2.3522),
      'Calais': LatLng(50.9513, 1.8587),
      'New York': LatLng(40.7580, -73.9855),
      'São Paulo': LatLng(-23.5505, -46.6333),
      'Shenzhen': LatLng(22.5431, 114.0579),
      'Zhuhai': LatLng(22.2710, 113.5767),
      'Gibraltar': LatLng(36.1408, -5.3541),
      'San Juan': LatLng(18.4653, -66.1167),
      'Dubaï': LatLng(25.2048, 55.2708),
      'Casablanca': LatLng(33.5731, -7.5898),
    };
    for (final MapEntry(key: name, value: point) in cities.entries) {
      expect(drivesOnLeftAt(point), isFalse, reason: name);
    }
  });

  test('loin de toute ville, rien ne change', () {
    expect(drivesOnLeftAt(const LatLng(0, -30)), isFalse);
  });
}
