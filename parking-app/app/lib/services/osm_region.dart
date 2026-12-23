import 'package:latlong2/latlong.dart';

import 'place_context.dart';

/// Découpage du monde des extraits OpenStreetMap de Geofabrik, que reprennent
/// les serveurs qui n'hébergent qu'un continent à la fois.
enum OsmRegion {
  europe('api'),
  northAmerica('api-na'),
  centralAmerica('api-ca'),
  southAmerica('api-sa'),
  asia('api-as'),
  africa('api-af'),
  oceania('api-oc');

  const OsmRegion(this.path);

  /// Nom de la région dans l'adresse du serveur.
  final String path;

  /// Région de [point], ou null loin de toute grande ville.
  static OsmRegion? of(LatLng point) => ofZone(WorldTimeZones.zoneAt(point));

  /// Région d'un fuseau IANA : son nom commence par le continent.
  static OsmRegion? ofZone(String? zone) {
    final slash = zone?.indexOf('/') ?? -1;
    if (zone == null || slash < 0) return null;
    final city = zone.substring(slash + 1);
    return switch (zone.substring(0, slash)) {
      'Europe' => europe,
      'Africa' => africa,
      'Asia' => _europeanCities.contains(city) ? europe : asia,
      'Australia' => oceania,
      'Pacific' => city == 'Honolulu' ? northAmerica : oceania,
      'Atlantic' => city == 'Canary' ? africa : null,
      'America' =>
        city.startsWith('Argentina/') || _southAmerica.contains(city)
            ? southAmerica
            : _centralAmerica.contains(city)
            ? centralAmerica
            : northAmerica,
      _ => null,
    };
  }

  /// En Asie pour l'heure, en Europe pour Geofabrik.
  static const _europeanCities = {'Nicosia', 'Tbilisi'};

  static const _centralAmerica = {
    'Costa_Rica',
    'El_Salvador',
    'Guatemala',
    'Havana',
    'Jamaica',
    'Managua',
    'Panama',
    'Port-au-Prince',
    'Puerto_Rico',
    'Santo_Domingo',
    'Tegucigalpa',
  };

  static const _southAmerica = {
    'Araguaina',
    'Asuncion',
    'Bahia',
    'Belem',
    'Boa_Vista',
    'Bogota',
    'Campo_Grande',
    'Caracas',
    'Cuiaba',
    'Fortaleza',
    'Guayaquil',
    'Guyana',
    'La_Paz',
    'Lima',
    'Maceio',
    'Manaus',
    'Montevideo',
    'Paramaribo',
    'Porto_Velho',
    'Recife',
    'Rio_Branco',
    'Santarem',
    'Santiago',
    'Sao_Paulo',
  };
}
