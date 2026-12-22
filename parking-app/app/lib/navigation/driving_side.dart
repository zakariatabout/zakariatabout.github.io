import 'package:latlong2/latlong.dart';

import '../services/world_city_index.dart';

/// Pays et territoires où l'on roule à gauche (codes ISO 3166-1), recoupés
/// avec Wikidata (propriété P1622) le 22/12/2026.
const Set<String> _leftHandCountries = {
  'AG', 'AI', 'AU', 'BB', 'BD', 'BM', 'BN', 'BS', 'BT', 'BW', 'CC', 'CK', //
  'CX', 'CY', 'DM', 'FJ', 'FK', 'GB', 'GD', 'GG', 'GY', 'HK', 'ID', 'IE', //
  'IM', 'IN', 'JE', 'JM', 'JP', 'KE', 'KI', 'KN', 'KY', 'LC', 'LK', 'LS', //
  'MO', 'MS', 'MT', 'MU', 'MV', 'MW', 'MY', 'MZ', 'NA', 'NF', 'NP', 'NR', //
  'NU', 'NZ', 'PG', 'PK', 'PN', 'SB', 'SC', 'SG', 'SH', 'SR', 'SZ', 'TC', //
  'TH', 'TK', 'TL', 'TO', 'TT', 'TV', 'TZ', 'UG', 'VC', 'VG', 'VI', 'WS', //
  'ZA', 'ZM', 'ZW', //
};

/// Vrai si l'on roule à gauche autour de [point] : un demi-tour s'y fait par
/// la droite, un rond-point dans le sens des aiguilles d'une montre.
///
/// Le pays en décide, pas le serveur d'itinéraire : le serveur public répond
/// « à droite » même à Londres (constaté le 22/12/2026).
bool drivesOnLeftAt(LatLng point) => _leftHandCountries.contains(
  WorldCityIndex.shared.areaOf(point)?.countryCode,
);
