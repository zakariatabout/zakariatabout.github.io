import '../../models/city_insights.dart';
import '../cities/city_feed.dart';
import '../cities/geo_box.dart';
import 'live_feed.dart';

/// Villes dont le portail (Opendatasoft) sait chercher autour d'un point.
final List<LiveFeed> opendatasoftFeeds = [
  _city(
    const LiveSource(
      id: 'nantes',
      place: 'Nantes',
      provider: 'Nantes Métropole',
      license: 'ODbL',
      url: 'https://data.nantesmetropole.fr/',
    ),
    const GeoBox(south: 47.10, north: 47.35, west: -1.75, east: -1.35),
    host: 'data.nantesmetropole.fr',
    dataset: '244400404_parkings-publics-nantes-disponibilites',
    position: 'location',
    read: _nantes,
  ),
  _city(
    const LiveSource(
      id: 'strasbourg',
      place: 'Strasbourg',
      provider: 'Ville et Eurométropole de Strasbourg',
      license: 'Licence Ouverte',
      url: 'https://data.strasbourg.eu/',
    ),
    const GeoBox(south: 48.48, north: 48.68, west: 7.62, east: 7.84),
    host: 'data.strasbourg.eu',
    dataset: 'occupation-parkings-temps-reel',
    position: 'position',
    read: _strasbourg,
  ),
  _city(
    const LiveSource(
      id: 'bordeaux',
      place: 'Bordeaux',
      provider: 'Bordeaux Métropole',
      license: 'Licence Ouverte',
      url: 'https://opendata.bordeaux-metropole.fr/',
    ),
    const GeoBox(south: 44.72, north: 44.98, west: -0.80, east: -0.42),
    host: 'opendata.bordeaux-metropole.fr',
    dataset: 'st_park_p',
    position: 'geo_point_2d',
    read: _bordeaux,
  ),
  _city(
    const LiveSource(
      id: 'toulouse',
      place: 'Toulouse',
      provider: 'Toulouse Métropole',
      license: 'Licence Ouverte',
      url: 'https://data.toulouse-metropole.fr/',
    ),
    const GeoBox(south: 43.50, north: 43.72, west: 1.28, east: 1.58),
    host: 'data.toulouse-metropole.fr',
    dataset: 'parcs-de-stationnement',
    position: 'geo_point_2d',
    read: _toulouse,
  ),
  _city(
    const LiveSource(
      id: 'orleans',
      place: 'Orléans',
      provider: 'Orléans Métropole',
      license: 'Licence Ouverte',
      url: 'https://data.orleans-metropole.fr/',
    ),
    const GeoBox(south: 47.80, north: 47.98, west: 1.78, east: 2.05),
    host: 'data.orleans-metropole.fr',
    dataset: 'om-mobilite-parcs-stationnement',
    position: 'geo',
    read: _orleans,
  ),
  _city(
    const LiveSource(
      id: 'gent',
      place: 'Gent',
      provider: 'Stad Gent',
      license: 'Gratis Hergebruik',
      url: 'https://data.stad.gent/',
    ),
    const GeoBox(south: 50.97, north: 51.15, west: 3.60, east: 3.85),
    host: 'data.stad.gent',
    dataset: 'bezetting-parkeergarages-real-time',
    position: 'location',
    read: _ghent,
  ),
  _city(
    const LiveSource(
      id: 'basel',
      place: 'Basel',
      provider: 'Kanton Basel-Stadt',
      license: 'CC BY 4.0',
      url: 'https://data.bs.ch/explore/dataset/100088/',
    ),
    const GeoBox(south: 47.53, north: 47.60, west: 7.54, east: 7.66),
    host: 'data.bs.ch',
    dataset: '100088',
    position: 'geo_point_2d',
    read: _basel,
  ),
  _city(
    const LiveSource(
      id: 'bologna',
      place: 'Bologna',
      provider: 'Comune di Bologna',
      license: 'CC BY 4.0',
      url:
          'https://opendata.comune.bologna.it/explore/dataset/'
          'disponibilita-parcheggi-vigente/',
    ),
    const GeoBox(south: 44.45, north: 44.55, west: 11.27, east: 11.42),
    host: 'opendata.comune.bologna.it',
    dataset: 'disponibilita-parcheggi-vigente',
    position: 'coordinate',
    read: _bologna,
  ),
  _city(
    const LiveSource(
      id: 'dortmund',
      place: 'Dortmund',
      provider: 'Stadt Dortmund',
      license: 'dl-de/zero-2-0',
      url: 'https://open-data.dortmund.de/explore/dataset/parkhauser/',
    ),
    const GeoBox(south: 51.42, north: 51.60, west: 7.30, east: 7.63),
    host: 'open-data.dortmund.de',
    dataset: 'parkhauser',
    position: 'geo_point_2d',
    read: _dortmund,
  ),
];

LiveFeed _city(
  LiveSource source,
  GeoBox area, {
  required String host,
  required String dataset,
  required String position,
  required ParkingGarage? Function(Json row, LiveSource source) read,
}) => LiveRows(
  source: source,
  area: area,
  rows: (reader, center) =>
      reader.around(center, host: host, dataset: dataset, position: position),
  read: read,
);

/// Statuts publiés avec le jeu : 0 comptage hors service, 1 fermé, 2 réservé
/// aux abonnés en ce moment, 5 ouvert à tous.
ParkingGarage? _nantes(Json row, LiveSource source) {
  final name = textOf(row['grp_nom']);
  final position = spotOf(row['location']);
  if (name == null || position == null) return null;
  final status = row['grp_statut'];
  final free = countOf(row['grp_disponible']);
  return ParkingGarage(
    id: 'nantes:${row['grp_identifiant']}',
    name: calmName(name),
    position: position,
    address: textOf(row['adresse']),
    isPublic: true,
    totalSpaces: capacityOf(row['grp_exploitation']),
    source: GarageSource.liveFeed,
    live: status == 0 || status is! num
        ? null
        : occupancyOf(
            source,
            DateTime.tryParse(textOf(row['grp_horodatage']) ?? ''),
            free: free,
            isClosed: status != 5,
            isFull: free != null && free <= (countOf(row['grp_complet']) ?? 0),
          ),
  );
}

/// L'heure `ts` est l'heure de Strasbourg, publiée à tort comme UTC (vérifié
/// le 22/12/2026) : elle est relue comme une heure locale.
ParkingGarage? _strasbourg(Json row, LiveSource source) {
  final name = textOf(row['nom_parking']);
  final position = spotOf(row['position']);
  if (name == null || position == null) return null;
  final status = row['etat'];
  return ParkingGarage(
    id: 'strasbourg:${row['idsurfs'] ?? name}',
    name: name,
    position: position,
    isPublic: true,
    totalSpaces: capacityOf(row['total']),
    isParkAndRide: row['parking_relais'] == 'oui',
    source: GarageSource.liveFeed,
    live: status != 1 && status != 2
        ? null
        : occupancyOf(
            source,
            wallTimeOf(row['ts'], 'Europe/Paris'),
            free: countOf(row['libre']),
            isClosed: status == 2,
            isFull: row['infousager'] == 'COMPLET',
          ),
  );
}

/// Seuls les parkings connectés (`connecte`) comptent leurs places ; les
/// autres gardent le nombre du jour où ils ont cessé de le faire. Celui des
/// autocars et celui qui se réserve d'avance ne servent à personne en route.
ParkingGarage? _bordeaux(Json row, LiveSource source) {
  final name = textOf(row['nom']);
  final position = spotOf(row['geo_point_2d']);
  if (name == null ||
      position == null ||
      name.contains('Cars Tourisme') ||
      (textOf(row['infor'])?.startsWith('Réservation obligatoire') ?? false)) {
    return null;
  }
  final regime = textOf(row['ta_type']) ?? '';
  final isForSubscribers = regime.contains('RESERVE_ABONNES');
  final total = capacityOf(row['total']);
  return ParkingGarage(
    id: 'bordeaux:${row['ident']}',
    name: calmName(name),
    position: position,
    address: textOf(row['adresse']),
    isPublic: !isForSubscribers,
    isSubscribersOnly: isForSubscribers,
    isFree: regime == 'GRATUIT',
    totalSpaces: total,
    pmrSpaces: capacityOf(row['np_pmr']),
    evSpaces: capacityOf(row['np_vle']),
    heightLimitCm: heightOf(row['gabari_std']),
    operatorName: textOf(row['exploit']),
    url: webPageOf(row['url']),
    isParkAndRide: regime.contains('RELAIS'),
    source: GarageSource.liveFeed,
    kind: switch (row['type']) {
      'ENTERRE' => GarageKind.underground,
      'SILO' => GarageKind.multiStorey,
      'SURFACE' || 'ENCLOS' => GarageKind.surface,
      _ => null,
    },
    carRates: ratesOf(row, const {
      'th_quar': Duration(minutes: 15),
      'th_demi': Duration(minutes: 30),
      'th_heur': Duration(hours: 1),
      'th_2': Duration(hours: 2),
      'th_3': Duration(hours: 3),
      'th_4': Duration(hours: 4),
      'th_10': Duration(hours: 10),
      'th_24': Duration(hours: 24),
    }),
    live: row['connecte'] != 1
        ? null
        : occupancyOf(
            source,
            DateTime.tryParse(textOf(row['mdate']) ?? ''),
            free: countOf(row['libres']),
            total: total,
            isClosed: row['etat'] == 'FERME',
            isFull: row['etat'] == 'COMPLET',
          ),
  );
}

/// Toulouse ne compte pas les places libres de ses parkings, mais publie ce
/// que chacun coûte pour 1, 2, 3, 4 et 24 heures : de quoi le comparer à la
/// rue, dont elle publie aussi le prix.
ParkingGarage? _toulouse(Json row, LiveSource source) {
  final name = textOf(row['nom']);
  final position = spotOf(row['geo_point_2d']);
  if (name == null || position == null) return null;
  final users = textOf(row['type_usager']) ?? '';
  return ParkingGarage(
    id: 'toulouse:${row['id']}',
    name: calmName(name),
    position: position,
    address: textOf(row['adresse']),
    isPublic: row['public'] == 'T' && users.split(', ').contains('tous'),
    isFree: row['gratuit'] == 'T',
    totalSpaces: capacityOf(row['nb_places']),
    pmrSpaces: capacityOf(row['nb_pmr']),
    evSpaces: capacityOf(row['nb_voitures_electriques']),
    heightLimitCm: heightOf(row['hauteur_max']),
    operatorName: textOf(row['gestionnaire']),
    source: GarageSource.liveFeed,
    kind: switch (row['type_ouvrage']) {
      'Enterré' => GarageKind.underground,
      'Aérien' => GarageKind.multiStorey,
      _ => null,
    },
    carRates: ratesOf(row, const {
      'tarif_1h': Duration(hours: 1),
      'tarif_2h': Duration(hours: 2),
      'tarif_3h': Duration(hours: 3),
      'tarif_4h': Duration(hours: 4),
      'tarif_24h': Duration(hours: 24),
    }),
  );
}

ParkingGarage? _orleans(Json row, LiveSource source) {
  final name = textOf(row['nom']);
  final position = spotOf(row['geo']);
  if (name == null || position == null) return null;
  final total = capacityOf(row['nb_places']);
  final isForAll = row['type_usagers'] == 'tous';
  return ParkingGarage(
    id: 'orleans:${row['id_equipement'] ?? row['id_interne']}',
    name: calmName(name),
    position: position,
    address: textOf(row['adresse']),
    isPublic: isForAll,
    isSubscribersOnly: textOf(row['type_usagers'])?.startsWith('abo') ?? false,
    totalSpaces: total,
    pmrSpaces: capacityOf(row['nb_pmr']),
    evSpaces: capacityOf(row['nb_voitures_electriques']),
    heightLimitCm: heightOf(row['hauteur_max']),
    operatorName: textOf(row['nom_gestionnaire']),
    url: webPageOf(row['url']),
    isParkAndRide:
        textOf(row['type_parking'])?.startsWith('Parking Relais') ?? false,
    source: GarageSource.liveFeed,
    live: row['places_disponibles_temps_reel'] != 'oui'
        ? null
        : occupancyOf(
            source,
            DateTime.tryParse(
              textOf(row['horodatage_maj_places_disponibles']) ?? '',
            ),
            free: countOf(row['nb_places_disponibles']),
            total: total,
            isClosed: row['etat_equipement'] != 'en service',
          ),
  );
}

ParkingGarage? _ghent(Json row, LiveSource source) {
  final name = textOf(row['name']);
  final position = spotOf(row['location']);
  if (name == null || position == null) return null;
  return ParkingGarage(
    id: 'gent:$name',
    name: name,
    position: position,
    isPublic: true,
    totalSpaces: capacityOf(row['totalcapacity']),
    hoursLabel: textOf(row['openingtimesdescription']),
    operatorName: textOf(row['operatorinformation']),
    url: webPageOf(row['urllinkaddress']),
    hasFee: row['freeparking'] == 1 ? false : null,
    source: GarageSource.liveFeed,
    live: occupancyOf(
      source,
      DateTime.tryParse(textOf(row['lastupdate']) ?? ''),
      free: countOf(row['availablecapacity']),
      isClosed: row['temporaryclosed'] == 1 || row['isopennow'] == 0,
    ),
  );
}

/// Un parking fermé cesse de publier : son dernier relevé vieillit, mais la
/// ville le dit toujours fermé (`zu`).
ParkingGarage? _basel(Json row, LiveSource source) {
  final name = textOf(row['title']);
  final position = spotOf(row['geo_point_2d']);
  if (name == null || position == null) return null;
  final total = capacityOf(row['total']);
  final isClosed = row['status'] != 'offen';
  return ParkingGarage(
    id: 'basel:${row['id2'] ?? row['id']}',
    name: name,
    position: position,
    address: textOf(row['address']),
    isPublic: true,
    totalSpaces: total,
    hoursLabel: isClosed ? closedHours : null,
    url: webPageOf(row['link']),
    source: GarageSource.liveFeed,
    live: occupancyOf(
      source,
      DateTime.tryParse(textOf(row['published']) ?? ''),
      free: countOf(row['free']),
      total: total,
      isClosed: isClosed,
    ),
  );
}

/// `data` est l'heure de Bologne, publiée à tort comme UTC (vérifié le
/// 24/12/2026).
ParkingGarage? _bologna(Json row, LiveSource source) {
  final name = textOf(row['parcheggio']);
  final position = spotOf(row['coordinate']);
  if (name == null || position == null) return null;
  final total = capacityOf(row['posti_totali']);
  return ParkingGarage(
    id: 'bologna:${row['guid'] ?? name}',
    name: name,
    position: position,
    isPublic: true,
    totalSpaces: total,
    source: GarageSource.liveFeed,
    live: occupancyOf(
      source,
      wallTimeOf(row['data'], 'Europe/Rome'),
      free: countOf(row['posti_liberi']),
      total: total,
    ),
  );
}

/// Un zéro y veut souvent dire « pas de capteur » : trois parkings n'ont
/// jamais que lui. Il ne se lit donc pas « complet ».
ParkingGarage? _dortmund(Json row, LiveSource source) {
  final name = textOf(row['name']);
  final position = spotOf(row['geo_point_2d']);
  if (name == null || position == null) return null;
  final total = capacityOf(row['capacity']);
  return ParkingGarage(
    id: 'dortmund:${row['id'] ?? name}',
    name: name,
    position: position,
    isPublic: true,
    totalSpaces: total,
    hoursLabel: _germanWeek(row),
    isParkAndRide: row['type'] == 'Park and Ride',
    source: GarageSource.liveFeed,
    live: occupancyOf(
      source,
      DateTime.tryParse(textOf(row['zeitstempel']) ?? ''),
      free: capacityOf(row['frei']),
      total: total,
      isClosed: row['parkeinrichtung'] == 'geschlossen',
    ),
  );
}

/// « 07:00 - 22:30 », un champ par jour, « - » les jours de fermeture.
String? _germanWeek(Json row) {
  const days = {
    'montag': 'Mo',
    'dienstag': 'Tu',
    'mittwoch': 'We',
    'donnerst': 'Th',
    'freitag': 'Fr',
    'samstag': 'Sa',
    'sonntag': 'Su',
  };
  final parts = <String>[];
  for (final MapEntry(key: field, value: day) in days.entries) {
    final hours = textOf(row[field]);
    if (hours == null) return null;
    parts.add(
      hours == '-'
          ? '$day off'
          : '$day ${hours.replaceAll(' ', '').replaceAll('23:59', '24:00')}',
    );
  }
  return parts.join('; ');
}
