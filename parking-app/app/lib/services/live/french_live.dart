import 'package:latlong2/latlong.dart';

import '../../models/city_insights.dart';
import '../cities/city_feed.dart';
import '../cities/geo_box.dart';
import '../network_client.dart';
import 'live_feed.dart';

/// Villes françaises dont le portail a son propre format.
final List<LiveFeed> frenchFeeds = [
  const _Lyon(),
  const LiveRows(
    source: LiveSource(
      id: 'lille',
      place: 'Lille',
      provider: 'Métropole européenne de Lille',
      license: 'Licence Ouverte',
      url:
          'https://www.data.gouv.fr/datasets/'
          'disponibilite-temps-reel-des-parkings-mel-3',
    ),
    area: GeoBox(south: 50.54, north: 50.78, west: 2.92, east: 3.28),
    rows: _lilleRows,
    read: _lille,
  ),
  const LiveRows(
    source: LiveSource(
      id: 'montpellier',
      place: 'Montpellier',
      provider: 'Montpellier Méditerranée Métropole',
      license: 'ODbL',
      url:
          'https://data.montpellier3m.fr/dataset/disponibilite-des-places-'
          'dans-les-parkings-de-montpellier-mediterranee-metropole',
    ),
    area: GeoBox(south: 43.53, north: 43.70, west: 3.76, east: 4.00),
    rows: _montpellierRows,
    read: _montpellier,
  ),
  const LiveRows(
    source: LiveSource(
      id: 'grenoble',
      place: 'Grenoble',
      provider: 'M, mobilités de l’aire grenobloise',
      license: 'ODbL',
      url:
          'https://www.data.gouv.fr/datasets/'
          'disponibilite-temps-des-parkings-1',
    ),
    area: GeoBox(south: 45.08, north: 45.27, west: 5.60, east: 5.86),
    rows: _grenobleRows,
    read: _grenoble,
  ),
];

/// Lyon Parc Auto : un fichier de compteurs, et des fiches très complètes.
class _Lyon extends LiveFeed {
  const _Lyon()
    : super(
        source: const LiveSource(
          id: 'lyon',
          place: 'Lyon',
          provider: 'Métropole de Lyon, LPA',
          license: 'Licence Ouverte',
          url:
              'https://www.data.gouv.fr/datasets/parkings-lyon-parc-auto-de-la-'
              'metropole-de-lyon-disponibilites-temps-reel',
        ),
        area: const GeoBox(south: 45.68, north: 45.83, west: 4.74, east: 4.98),
      );

  static final _counters = Uri.https(
    'download.data.grandlyon.com',
    '/files/rdata/lpa_mobilite.donnees/parking_temps_reel.json',
  );

  @override
  Future<LiveParkings> fetch(LiveReader reader, LatLng center) async {
    final cardsUri =
        Uri.https('data.grandlyon.com', '/geoserver/lyon-parc-auto/ows', {
          'SERVICE': 'WFS',
          'VERSION': '2.0.0',
          'request': 'GetFeature',
          'typename': 'lyon-parc-auto:lpa_mobilite.parking_lpa_2_0_0',
          'outputFormat': 'application/json',
          'SRSNAME': 'EPSG:4326',
          'bbox': '${_boxAround(center).bounds},EPSG:4326',
        });
    final [counters, cards] = await Future.wait([
      reader.json(_counters),
      reader.lasting(cardsUri),
    ]);
    final counts = {
      for (final row in CityReader.rows(counters, _counters))
        row['Parking_schema:identifier']: row,
    };
    return LiveParkings(
      garages: [
        for (final card in CityReader.featuresOf(cards, cardsUri))
          ?_garage(card, counts[card.fields['identifier']]),
      ],
      attributions: [source.credit],
    );
  }

  ParkingGarage? _garage(CityFeature card, Json? count) {
    final fields = card.fields;
    final name = textOf(fields['name']);
    if (name == null || card.lines.isEmpty) return null;
    int? spaces(bool Function(Json group) accepts) {
      final groups = fields['capacity'];
      if (groups is! List) return null;
      for (final group in groups) {
        if (group is Json && accepts(group)) {
          return capacityOf(group['mv:maximumValue']);
        }
      }
      return null;
    }

    final total = spaces(
      (group) =>
          group['mv:userGroup'] == null &&
          group['mv:validForVehicle'] == 'mv:Car',
    );
    final isForAll = fields['publicaccess'] == true;
    return ParkingGarage(
      id: 'lyon:${fields['identifier']}',
      name: name.replaceFirst('Parking LPA ', 'Parking '),
      position: card.lines.first.first,
      address: switch (fields['address']) {
        {'schema:streetAddress': final Object? street} => textOf(street),
        _ => null,
      },
      isPublic: isForAll,
      isSubscribersOnly: fields['publicaccess'] == false,
      totalSpaces: total,
      pmrSpaces: spaces(
        (group) =>
            group['mv:userGroup'] == 'mv:PersonsWithDisabledParkingPermit',
      ),
      evSpaces: spaces(
        (group) => group['mv:validForVehicle'] == 'mv:ElectricVehicle',
      ),
      heightLimitCm: heightOf(fields['vehicleheightlimitinm']),
      operatorName: 'LPA',
      phone: textOf(fields['telephone']),
      url: webPageOf(fields['url']),
      source: GarageSource.liveFeed,
      hoursLabel: _isAlwaysOpen(fields['openinghoursspecification'])
          ? '24/7'
          : null,
      kind: switch (fields['description']) {
        'Parking souterrain' => GarageKind.underground,
        'Parking en structure' => GarageKind.multiStorey,
        _ => null,
      },
      hasFee: isForAll ? true : null,
      chargeLabel: _price(fields['offer']),
      live: count == null
          ? null
          : occupancyOf(
              source,
              DateTime.tryParse(textOf(count['dct:date']) ?? ''),
              free: countOf(count['mv:currentValue']),
              isClosed: count['ferme'] == true,
            ),
    );
  }

  static bool _isAlwaysOpen(Object? hours) => switch (hours) {
    [
      {
        'opens': '00:00',
        'closes': '23:59',
        'dayOfWeek': final List<Object?> days,
      },
    ] =>
      days.length == 7,
    _ => false,
  };

  /// « 0.85 EUR/15 min » : le pas du tarif horaire des visiteurs, premier de
  /// la grille ; les suivants sont les tarifs réduits. Un tarif par paliers,
  /// dont le premier est gratuit, ne tient pas en un prix.
  static String? _price(Object? offers) {
    if (offers is! List) return null;
    for (final offer in offers) {
      if (offer is! Json ||
          !(textOf(offer['schema:name']) ?? '').startsWith('Tarif horaire')) {
        continue;
      }
      final steps = [
        if (offer['schema:priceSpecification'] case final List<Object?> items)
          for (final item in items)
            if (item case {
              'schema:price': final num price,
              'schema:unitCode': 'MIN',
              'schema:referenceQuantity': {'schema:value': final num minutes},
            })
              (price, minutes),
      ];
      if (steps case [(final price, final minutes)] when price > 0) {
        return '${price.toStringAsFixed(2)} EUR/$minutes min';
      }
      return null;
    }
    return null;
  }
}

GeoBox _boxAround(LatLng center) =>
    GeoBox.around(center, LiveReader.radiusMeters.toDouble());

Future<Iterable<Json>> _lilleRows(LiveReader reader, LatLng center) async {
  final uri = Uri.https(
    'data.lillemetropole.fr',
    '/geoserver/ogc/features/v1/collections/'
        'mel_mobilite_et_transport:parking/items',
    {'f': 'json', 'limit': '100', 'bbox': _boxAround(center).bounds},
  );
  return (await reader.features(uri)).map((feature) => feature.fields);
}

/// `dtdate` est l'heure de Lille, publiée à tort comme UTC (vérifié le
/// 24/12/2026). Un état « . » veut dire « inconnu ».
ParkingGarage? _lille(Json row, LiveSource source) {
  final name = textOf(row['nom']);
  final position = pointOf(row['latitude'], row['longitude']);
  if (name == null || position == null) return null;
  final state = textOf(row['etat']) ?? '.';
  final total = capacityOf(row['nbr_total']);
  return ParkingGarage(
    id: 'lille:${row['id']}',
    name: calmName(name),
    position: position,
    address: textOf(row['adresse']),
    isPublic: true,
    totalSpaces: total,
    source: GarageSource.liveFeed,
    live: state == '.'
        ? null
        : occupancyOf(
            source,
            wallTimeOf(row['dtdate'], 'Europe/Paris'),
            free: countOf(row['nbr_libre']),
            total: total,
            isClosed: state == 'FERME',
            isFull: state == 'COMPLET',
          ),
  );
}

Future<Iterable<Json>> _montpellierRows(
  LiveReader reader,
  LatLng center,
) async {
  final uri =
      Uri.https('portail-api-data.montpellier.fr', '/ngsi-ld/v1/entities', {
        'type': 'OffStreetParking',
        'limit': '100',
        'georel': 'near;maxDistance==${LiveReader.radiusMeters}',
        'geometry': 'Point',
        'coordinates': '[${center.longitude},${center.latitude}]',
      });
  return CityReader.rows(await reader.json(uri), uri);
}

/// Format NGSI-LD : chaque champ est un objet `{value, observedAt}`.
ParkingGarage? _montpellier(Json row, LiveSource source) {
  Object? value(String field) => switch (row[field]) {
    {'value': final Object? value} => value,
    _ => null,
  };
  final name = textOf(value('name'));
  final position = switch (value('location')) {
    {'coordinates': [final num longitude, final num latitude, ...]} => pointOf(
      latitude,
      longitude,
    ),
    _ => null,
  };
  if (name == null || position == null) return null;
  final total = capacityOf(value('totalSpotNumber'));
  final observedAt = switch (row['availableSpotNumber']) {
    {'observedAt': final Object? at} => textOf(at),
    _ => null,
  };
  return ParkingGarage(
    id: 'montpellier:${row['id']}',
    name: calmName(name),
    position: position,
    address: textOf(value('address')),
    isPublic: value('typeOfUse') == 'tous',
    isFree: value('isFree') == true,
    totalSpaces: total,
    pmrSpaces: capacityOf(value('disabledParkingNumber')),
    evSpaces: capacityOf(value('nb_voitures_electriques')),
    heightLimitCm: heightOf(value('maximumAllowedHeight')),
    operatorName: textOf(value('owner')),
    source: GarageSource.liveFeed,
    kind: value('parkingType') == 'enclos_en_surface'
        ? GarageKind.surface
        : null,
    hasFee: value('isFree') == false ? true : null,
    live: occupancyOf(
      source,
      DateTime.tryParse(observedAt ?? ''),
      free: countOf(value('availableSpotNumber')),
      total: total,
      isClosed: value('status') == 'Closed',
    ),
  );
}

/// Les compteurs, rangés par identifiant, et les fiches de toute la région.
Future<Iterable<Json>> _grenobleRows(LiveReader reader, LatLng center) async {
  final countersUri = Uri.https('data.mobilites-m.fr', '/api/dyn/parking/json');
  final cardsUri = Uri.https('data.mobilites-m.fr', '/api/points/json', {
    'types': 'parking',
  });
  final [counters, cards] = await Future.wait([
    reader.json(countersUri),
    reader.lasting(cardsUri),
  ]);
  if (counters is! Json) {
    throw NetworkPayloadException('Compteurs attendus', uri: countersUri);
  }
  return [
    for (final card in CityReader.featuresOf(cards, cardsUri))
      if (card.lines.isNotEmpty)
        {
          ...card.fields,
          'position': card.lines.first.first,
          'count': counters[card.fields['id']],
        },
  ];
}

ParkingGarage? _grenoble(Json row, LiveSource source) {
  final name = textOf(row['nom']);
  if (name == null) return null;
  final total = capacityOf(row['nb_places']);
  final count = row['count'];
  final (time, free) = switch (count) {
    {'time': final num time, 'nb_places_libres': final num free} => (
      DateTime.fromMillisecondsSinceEpoch(time.toInt(), isUtc: true),
      countOf(free),
    ),
    _ => (null, null),
  };
  return ParkingGarage(
    id: 'grenoble:${row['id']}',
    name: calmName(name),
    position: row['position'] as LatLng,
    address: textOf(row['adresse']),
    isPublic: row['type_usagers'] == 'tous',
    isSubscribersOnly: textOf(row['type_usagers'])?.startsWith('abo') ?? false,
    isFree: row['gratuit'] == true,
    totalSpaces: total,
    pmrSpaces: capacityOf(row['nb_pmr']),
    evSpaces: capacityOf(row['nb_voitures_electriques']),
    heightLimitCm: heightOf(row['hauteur_max']),
    url: webPageOf(row['url']),
    source: GarageSource.liveFeed,
    kind: row['type_ouvrage'] == 'enclos_en_surface'
        ? GarageKind.surface
        : null,
    carRates: ratesOf(row, const {
      'tarif_1h': Duration(hours: 1),
      'tarif_2h': Duration(hours: 2),
      'tarif_3h': Duration(hours: 3),
      'tarif_4h': Duration(hours: 4),
      'tarif_24h': Duration(hours: 24),
    }),
    live: occupancyOf(source, time, free: free, total: total),
  );
}
