import 'package:latlong2/latlong.dart';

import '../l10n/l10n.dart';
import '../models/geocoding_result.dart';

/// Ce que l'app sait le mieux d'une ville.
enum CityStrength {
  spots,
  streets,
  sensors,
  liveGarages,
  streetsAndLiveGarages,
  garages;

  String get label => switch (this) {
    spots => tr('place par place'),
    streets => tr('rue par rue'),
    sensors => tr('capteurs dans la rue'),
    liveGarages => tr('parkings en direct'),
    streetsAndLiveGarages => tr('rues et parkings en direct'),
    garages => tr('parkings du quartier'),
  };
}

/// Une ville proposée à qui découvre l'app, avec ce qu'on y trouve de mieux.
class FeaturedCity {
  const FeaturedCity(this.name, this.strength, this.place, this.location);

  final String name;

  /// Ce que l'app y sait, vérifié source par source.
  final CityStrength strength;

  /// Lieu connu, au cœur d'un quartier bien renseigné.
  final String place;
  final LatLng location;

  GeocodingResult get destination =>
      GeocodingResult(displayName: '$place, $name', location: location);
}

/// Villes dont l'app exploite le mieux les données, une par sorte de source.
const featuredCities = [
  FeaturedCity(
    'Paris',
    CityStrength.spots,
    'Place de la Bastille',
    LatLng(48.8532, 2.3692),
  ),
  FeaturedCity(
    'New York',
    CityStrength.streets,
    'SoHo',
    LatLng(40.7241, -74.0018),
  ),
  FeaturedCity(
    'London',
    CityStrength.streets,
    'Camden Town',
    LatLng(51.5390, -0.1426),
  ),
  FeaturedCity(
    'Berlin',
    CityStrength.streets,
    'Oranienstraße',
    LatLng(52.5012, 13.4180),
  ),
  FeaturedCity(
    'Barcelona',
    CityStrength.streets,
    'Sant Antoni',
    LatLng(41.3790, 2.1620),
  ),
  FeaturedCity(
    'Los Angeles',
    CityStrength.sensors,
    'Pershing Square',
    LatLng(34.0480, -118.2520),
  ),
  FeaturedCity(
    'Hong Kong',
    CityStrength.liveGarages,
    'Central',
    LatLng(22.2819, 114.1580),
  ),
  FeaturedCity(
    'Toulouse',
    CityStrength.streets,
    'Saint-Cyprien',
    LatLng(43.5977, 1.4310),
  ),
  FeaturedCity(
    'Nantes',
    CityStrength.streetsAndLiveGarages,
    'Place du Commerce',
    LatLng(47.2133, -1.5583),
  ),
  FeaturedCity(
    'Tokyo',
    CityStrength.garages,
    'Shibuya',
    LatLng(35.6595, 139.7005),
  ),
];
