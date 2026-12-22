import 'package:latlong2/latlong.dart';

import '../models/geocoding_result.dart';

/// Une ville proposée à qui découvre l'app, avec ce qu'on y trouve de mieux.
class FeaturedCity {
  const FeaturedCity(this.name, this.strength, this.place, this.location);

  final String name;

  /// « rue par rue », « places en direct » : vérifié source par source.
  final String strength;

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
    'place par place',
    'Place de la Bastille',
    LatLng(48.8532, 2.3692),
  ),
  FeaturedCity(
    'Berlin',
    'rue par rue',
    'Oranienstraße',
    LatLng(52.5012, 13.4180),
  ),
  FeaturedCity(
    'Los Angeles',
    'capteurs dans la rue',
    'Pershing Square',
    LatLng(34.0480, -118.2520),
  ),
  FeaturedCity(
    'Hong Kong',
    'parkings en direct',
    'Central',
    LatLng(22.2819, 114.1580),
  ),
  FeaturedCity(
    'Nantes',
    'rues et parkings en direct',
    'Place du Commerce',
    LatLng(47.2133, -1.5583),
  ),
  FeaturedCity(
    'New York',
    'parkings et bornes',
    'Times Square',
    LatLng(40.7580, -73.9855),
  ),
  FeaturedCity(
    'Tokyo',
    'parkings du quartier',
    'Shibuya',
    LatLng(35.6595, 139.7005),
  ),
];
