import 'package:latlong2/latlong.dart';

import '../services/world_city_index.dart';

/// Unité des panneaux de vitesse et des compteurs d'un pays.
enum SpeedUnit {
  kilometers('km/h', 'kilomètres par heure', 1),
  miles('mph', 'miles par heure', 1.609344);

  const SpeedUnit(this.label, this.spokenLabel, this._kilometers);

  final String label;
  final String spokenLabel;
  final double _kilometers;

  int fromMetersPerSecond(double speed) => (speed * 3.6 / _kilometers).round();

  /// Le nombre écrit sur le panneau : 40 km/h, c'est « 25 » à Los Angeles.
  int fromKilometersPerHour(int speed) => (speed / _kilometers).round();
}

/// Pays et territoires dont la route parle en miles par heure (codes
/// ISO 3166-1), d'après « Miles per hour », Wikipédia en anglais, lu le
/// 24/12/2026. Le Liberia n'y est pas : la plupart de ses panneaux sont en
/// kilomètres par heure.
const Set<String> _milesCountries = {
  'AG', 'AI', 'AS', 'BS', 'BZ', 'DM', 'FK', 'FM', 'GB', 'GD', 'GG', 'GU', //
  'IM', 'IO', 'JE', 'KN', 'KY', 'LC', 'MH', 'MP', 'MS', 'PR', 'PW', 'SH', //
  'TC', 'US', 'VC', 'VG', 'VI', //
};

/// Là où la limitation s'écrit sur une plaque rectangulaire, sans cercle
/// rouge.
const Set<String> _plateCountries = {
  'AS', 'CA', 'GU', 'MP', 'PR', 'US', 'VI', //
};

/// Comment la vitesse se lit au bord des routes, quelque part.
typedef SpeedSigns = ({SpeedUnit unit, bool isPlate});

SpeedSigns speedSignsAt(LatLng point) {
  final country = WorldCityIndex.shared.areaOf(point)?.countryCode;
  return (
    unit: _milesCountries.contains(country)
        ? SpeedUnit.miles
        : SpeedUnit.kilometers,
    isPlate: _plateCountries.contains(country),
  );
}
