import 'package:latlong2/latlong.dart';

import '../../models/city_insights.dart';
import '../cities/city_feed.dart';
import '../cities/geo_box.dart';
import '../network_client.dart';
import '../place_context.dart';
import 'live_feed.dart';

/// Villes qui publient, chacune à sa façon, une ligne par parking.
const List<LiveFeed> worldFeeds = [
  LiveRows(
    source: LiveSource(
      id: 'firenze',
      place: 'Firenze',
      provider: 'Comune di Firenze',
      license: 'CC BY 4.0',
      url: 'https://opendata.comune.fi.it/',
    ),
    area: GeoBox(south: 43.72, north: 43.84, west: 11.15, east: 11.34),
    rows: _florenceRows,
    read: _florence,
  ),
  LiveRows(
    source: LiveSource(
      id: 'valencia',
      place: 'València',
      provider: 'Ajuntament de València',
      license: 'CC BY 4.0',
      url: 'https://opendata.vlci.valencia.es/dataset/parkings',
    ),
    area: GeoBox(south: 39.41, north: 39.53, west: -0.45, east: -0.29),
    rows: _valenciaRows,
    read: _valencia,
  ),
  LiveRows(
    source: LiveSource(
      id: 'brno',
      place: 'Brno',
      provider: 'Statutární město Brno',
      license: 'CC BY 4.0',
      url: 'https://data.brno.cz/',
    ),
    area: GeoBox(south: 49.12, north: 49.27, west: 16.48, east: 16.73),
    rows: _brnoRows,
    read: _brno,
  ),
  LiveRows(
    source: LiveSource(
      id: 'edmonton',
      place: 'Edmonton',
      provider: 'City of Edmonton',
      license: 'Open Data Terms of Use',
      url:
          'https://www.edmonton.ca/city_government/documents/'
          'Web-version2.1-OpenDataAgreement.pdf',
    ),
    area: GeoBox(south: 53.40, north: 53.65, west: -113.70, east: -113.30),
    rows: _edmontonRows,
    read: _edmonton,
  ),
];

/// Luxembourg ne répond pas aux pages web.
const LiveFeed luxembourgFeed = LiveRows(
  source: LiveSource(
    id: 'luxembourg',
    place: 'Luxembourg',
    provider: 'Ville de Luxembourg',
    license: 'CC BY',
    url:
        'https://data.public.lu/fr/datasets/'
        'mobilite-emplacements-de-parking-libres/',
  ),
  area: GeoBox(south: 49.55, north: 49.67, west: 6.04, east: 6.22),
  rows: _luxembourgRows,
  read: _luxembourg,
);

Future<Iterable<Json>> _florenceRows(LiveReader reader, LatLng center) async {
  final features = await reader.features(
    Uri.https(
      'datigis.comune.fi.it',
      '/resources/open-data/dati-in-tempo-reale-sui-posti-liberi-nei-'
          'parcheggi-di-firenze-posti-liberi/fipark_posti_liberi.geojson',
    ),
  );
  return features.map(_withPosition);
}

Json _withPosition(CityFeature feature) => {
  ...feature.fields,
  'position': feature.lines.firstOrNull?.firstOrNull,
};

/// La ville donne trois capacités qui se contredisent : aucune n'est reprise.
/// `aggiornamento` (« 24-12-2026 18:45 ») est l'heure de Florence.
ParkingGarage? _florence(Json row, LiveSource source) {
  final name = textOf(row['nome']);
  final position = row['position'];
  if (name == null || position is! LatLng) return null;
  final [day, month, year, clock] = switch (RegExp(
    r'^(\d\d)-(\d\d)-(\d{4}) (\d\d:\d\d)$',
  ).firstMatch(textOf(row['aggiornamento']) ?? '')) {
    final match? => match.groups([1, 2, 3, 4]),
    null => const [null, null, null, null],
  };
  return ParkingGarage(
    id: 'firenze:${row['id']}',
    name: name,
    position: position,
    address: textOf(row['indirizzo']),
    isPublic: true,
    pmrSpaces: capacityOf(row['posti_riservati_disabili']),
    hoursLabel: _allDay(row['orario_apertura']),
    hasFee: textOf(row['tariffe']) == null ? null : true,
    source: GarageSource.liveFeed,
    live: occupancyOf(
      source,
      wallTimeOf(
        day == null ? null : '$year-$month-$day $clock',
        'Europe/Rome',
      ),
      free: countOf(row['posti_liberi']),
    ),
  );
}

/// « 24/24h », « 7/7j et 24/24h. », « 7j/7 et 24h/24. » → `24/7` ; les autres
/// horaires restent écrits comme la ville les écrit.
String? _allDay(Object? raw) {
  final text = textOf(raw)?.replaceAll(RegExp(r'\s+'), ' ');
  if (text == null) return null;
  return RegExp(r'^(?:7(?:/7 ?j|j/7) et )?24(?:/24 ?h|h/24)\.?$').hasMatch(text)
      ? '24/7'
      : text;
}

Future<Iterable<Json>> _valenciaRows(LiveReader reader, LatLng center) async {
  final features = await reader.arcgis(
    'https://geoportal.valencia.es/server/rest/services/OPENDATA/Trafico/'
    'MapServer/194',
    GeoBox.around(center, LiveReader.radiusMeters.toDouble()),
    fields: const [
      'objectid',
      'nombre',
      'direccion',
      'plazastota',
      'plazaslibr',
      'ultima_mod',
    ],
  );
  return features.map(_withPosition);
}

ParkingGarage? _valencia(Json row, LiveSource source) {
  final name = textOf(row['nombre']);
  final position = row['position'];
  if (name == null || position is! LatLng) return null;
  final total = capacityOf(row['plazastota']);
  return ParkingGarage(
    id: 'valencia:${row['objectid']}',
    name: calmName(name),
    position: position,
    address: textOf(row['direccion']),
    isPublic: true,
    totalSpaces: total,
    source: GarageSource.liveFeed,
    live: occupancyOf(
      source,
      _instant(row['ultima_mod']),
      free: countOf(row['plazaslibr']),
      total: total,
    ),
  );
}

DateTime? _instant(Object? milliseconds) => milliseconds is num
    ? DateTime.fromMillisecondsSinceEpoch(milliseconds.toInt(), isUtc: true)
    : null;

Future<Iterable<Json>> _brnoRows(LiveReader reader, LatLng center) async {
  // La couche n'a pas de géométrie : ses huit parkings se lisent d'un coup.
  final uri = Uri.https(
    'services6.arcgis.com',
    '/fUWVlHWZNxUvTUh8/arcgis/rest/services/carparks_live1/FeatureServer/0/'
        'query',
    {
      'f': 'json',
      'where': '1=1',
      'outFields': 'ObjectId,name,capacity,free,Latitude,Longitude,startdate',
    },
  );
  return switch (await reader.json(uri)) {
    {'features': final List<Object?> features} => [
      for (final feature in features)
        if (feature case {'attributes': final Json fields}) fields,
    ],
    _ => throw NetworkPayloadException('Parkings attendus', uri: uri),
  };
}

/// `startdate` est l'heure de Brno, publiée à tort comme UTC (vérifié le
/// 24/12/2026).
ParkingGarage? _brno(Json row, LiveSource source) {
  final name = textOf(row['name']);
  final position = pointOf(row['Latitude'], row['Longitude']);
  if (name == null || position == null) return null;
  final total = capacityOf(row['capacity']);
  final wall = _instant(row['startdate']);
  // « Parkovací dům » : parking à étages. Les autres noms n'en disent rien.
  final structure = RegExp(
    r'^(?:P ?\+ ?R )?parkovací dům ',
    caseSensitive: false,
  );
  return ParkingGarage(
    id: 'brno:$name',
    name: name.replaceFirst(structure, ''),
    position: position,
    isPublic: true,
    totalSpaces: total,
    isParkAndRide: name.startsWith(RegExp(r'P ?\+ ?R')),
    kind: name.startsWith(structure) ? GarageKind.multiStorey : null,
    source: GarageSource.liveFeed,
    live: occupancyOf(
      source,
      wall?.subtract(atZone(wall, 'Europe/Prague').timeZoneOffset),
      free: countOf(row['free']),
      total: total,
    ),
  );
}

Future<Iterable<Json>> _edmontonRows(LiveReader reader, LatLng center) =>
    reader.socrata('data.edmonton.ca', '5n7q-vvzu', limit: 200);

/// `sensor_timestamp` retarde de six heures (vérifié le 24/12/2026) : l'heure
/// juste est celle de la demande, en heure d'Edmonton.
ParkingGarage? _edmonton(Json row, LiveSource source) {
  final name = textOf(row['location_name']);
  final position = switch (row['point']) {
    {'coordinates': [final num longitude, final num latitude]} => pointOf(
      latitude,
      longitude,
    ),
    _ => null,
  };
  if (name == null || position == null) return null;
  final total = capacityOf(row['total_spaces']);
  return ParkingGarage(
    id: 'edmonton:$name',
    name: name,
    position: position,
    address: textOf(row['location_address']),
    isPublic: true,
    totalSpaces: total,
    source: GarageSource.liveFeed,
    live: occupancyOf(
      source,
      wallTimeOf(row['request_timestamp'], 'America/Edmonton'),
      free: countOf(row['free_spaces']),
      total: total,
    ),
  );
}

Future<Iterable<Json>> _luxembourgRows(LiveReader reader, LatLng center) async {
  final uri = Uri.https('feed.vdl.lu', '/circulation/parking/feed.json');
  return switch (await reader.json(uri)) {
    {'last_build_date': final Object? date, 'parking': final Json garages} => [
      for (final garage in garages.values)
        if (garage is Json) {...garage, 'date': date},
    ],
    _ => throw NetworkPayloadException('Parkings attendus', uri: uri),
  };
}

/// En panne, un compteur dit « 0 place, complet » : ce n'est pas vrai.
ParkingGarage? _luxembourg(Json row, LiveSource source) {
  final name = textOf(row['titre']);
  Json part(String field) => switch (row[field]) {
    final Json fields => fields,
    _ => const {},
  };
  final place = part('localisation');
  final position = pointOf(place['latitude'], place['longitude']);
  if (name == null || position == null) return null;
  final total = capacityOf(row['total']);
  final hours = switch (row['ouverture']) {
    {'fr': final Object? text} => _allDay(text),
    _ => null,
  };
  return ParkingGarage(
    id: 'luxembourg:${row['id']}',
    name: name,
    position: position,
    address: switch (place['entree']) {
      [{'adresse': final Object? address}, ...] => textOf(address),
      _ => null,
    },
    isPublic: true,
    totalSpaces: total,
    pmrSpaces: capacityOf(part('nominal')['handicapes']),
    evSpaces: capacityOf(part('nominal')['e-cars']),
    heightLimitCm: heightOf(part('restrictions')['max_hauteur']),
    phone: textOf(part('divers')['telephone']),
    hoursLabel: hours == '24/7' ? hours : null,
    isParkAndRide: part('divers')['park_and_ride'] == true,
    hasFee: part('paiement')['politique_tarifaire'] == 'payant' ? true : null,
    source: GarageSource.liveFeed,
    live: row['panne'] == true
        ? null
        : occupancyOf(
            source,
            _mailDate(textOf(row['date'])),
            free: countOf(row['actuel']),
            total: total,
            isClosed: row['ouvert'] == false,
            isFull: row['complet'] == true,
          ),
  );
}

/// « Thu, 24 Dec 2026 19:59:00 +0100 ».
DateTime? _mailDate(String? text) {
  final match = RegExp(
    r'(\d{1,2}) (\w{3}) (\d{4}) (\d\d:\d\d:\d\d) ([+-]\d{4})$',
  ).firstMatch(text ?? '');
  if (match == null) return null;
  const months = [
    ...['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'],
    ...['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
  ];
  String two(Object value) => '$value'.padLeft(2, '0');
  return DateTime.tryParse(
    '${match[3]}-${two(months.indexOf(match[2]!) + 1)}-${two(match[1]!)}'
    'T${match[4]}${match[5]}',
  );
}
