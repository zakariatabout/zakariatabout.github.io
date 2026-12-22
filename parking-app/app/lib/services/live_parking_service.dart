import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../models/city_insights.dart';
import 'network_client.dart';
import 'place_context.dart';
import 'ttl_cache.dart';

/// Parkings d'une source en direct, et comment la citer.
class LiveParkings {
  const LiveParkings({required this.garages, required this.attributions});

  static const none = LiveParkings(garages: [], attributions: []);

  final List<ParkingGarage> garages;
  final List<String> attributions;
}

/// Places libres publiées en direct par les villes et les exploitants.
///
/// Une source n'est admise que si elle est officielle, sans clé, utilisable
/// depuis un navigateur, sous licence ouverte, et date chacun de ses relevés.
/// Un relevé trop vieux est écarté : la fiche reste, sans places libres.
///
/// Hors des zones couvertes, aucune requête n'est émise.
class LiveParkingService {
  LiveParkingService({
    http.Client? client,
    Duration timeout = const Duration(seconds: 10),
    Duration cacheTtl = const Duration(seconds: 60),
    DateTime Function()? clock,
  }) : _network = NetworkClient(
         client: client,
         timeout: timeout,
         maxGetRetries: 1,
       ),
       _clock = clock ?? DateTime.now,
       _cache = TtlCache(ttl: cacheTtl, clock: clock);

  static const int radiusMeters = 1500;

  final NetworkClient _network;
  final DateTime Function() _clock;
  final TtlCache<String, LiveParkings> _cache;

  static const List<_Feed> _feeds = [
    _OpendatasoftFeed(
      south: 47.10,
      north: 47.35,
      west: -1.75,
      east: -1.35,
      provider: 'Nantes Métropole',
      license: 'ODbL',
      url:
          'https://data.nantesmetropole.fr/api/explore/v2.1/catalog/datasets/'
          '244400404_parkings-publics-nantes-disponibilites/records',
      positionField: 'location',
      read: _nantes,
    ),
    _OpendatasoftFeed(
      south: 48.48,
      north: 48.68,
      west: 7.62,
      east: 7.84,
      provider: 'Ville et Eurométropole de Strasbourg',
      license: 'Licence Ouverte',
      url:
          'https://data.strasbourg.eu/api/explore/v2.1/catalog/datasets/'
          'occupation-parkings-temps-reel/records',
      positionField: 'position',
      read: _strasbourg,
    ),
    _OpendatasoftFeed(
      south: 50.97,
      north: 51.15,
      west: 3.60,
      east: 3.85,
      provider: 'Stad Gent',
      license: 'Gratis Hergebruik',
      url:
          'https://data.stad.gent/api/explore/v2.1/catalog/datasets/'
          'bezetting-parkeergarages-real-time/records',
      positionField: 'location',
      read: _ghent,
    ),
    _HongKongFeed(),
    _ParkApiFeed(),
  ];

  /// Vrai si une source en direct existe autour de [center].
  static bool covers(LatLng center) =>
      _feeds.any((feed) => feed.covers(center));

  /// Parkings en direct autour de [center]. Lève une [NetworkException] si la
  /// source de la zone ne répond pas correctement.
  Future<LiveParkings> fetch(LatLng center) async {
    final feed = _feeds.where((feed) => feed.covers(center)).firstOrNull;
    if (feed == null) return LiveParkings.none;
    final key =
        '${center.latitude.toStringAsFixed(3)},'
        '${center.longitude.toStringAsFixed(3)}';
    if (_cache.get(key) case final cached?) return cached;
    // Centre arrondi à ~11 m, comme pour toutes les sources.
    final point = LatLng(
      double.parse(center.latitude.toStringAsFixed(4)),
      double.parse(center.longitude.toStringAsFixed(4)),
    );
    final result = await feed.fetch(_network, point);
    final now = _clock();
    final garages = <ParkingGarage>[];
    for (final garage in result.garages) {
      final live = garage.live;
      final current = live != null && !live.isCurrentAt(now)
          ? _withoutLive(garage)
          : garage;
      final twin = garages.indexWhere(
        // Deux exploitants publient parfois le même parking ; deux parkings
        // voisins ne sont confondus qu'à quelques mètres.
        (kept) => kept.isSameFacilityAs(current, maxDistanceMeters: 30),
      );
      if (twin < 0) {
        garages.add(current);
      } else if (garages[twin].live == null && current.live != null) {
        garages[twin] = current.completedBy(garages[twin]);
      } else {
        garages[twin] = garages[twin].completedBy(current);
      }
    }
    final parkings = LiveParkings(
      garages: List.unmodifiable(garages),
      attributions: garages.isEmpty ? const [] : result.attributions,
    );
    _cache.set(key, parkings);
    return parkings;
  }

  static ParkingGarage _withoutLive(ParkingGarage garage) => ParkingGarage(
    id: garage.id,
    name: garage.name,
    position: garage.position,
    address: garage.address,
    isPublic: garage.isPublic,
    totalSpaces: garage.totalSpaces,
    pmrSpaces: garage.pmrSpaces,
    evSpaces: garage.evSpaces,
    heightLimitCm: garage.heightLimitCm,
    hoursLabel: garage.hoursLabel,
    operatorName: garage.operatorName,
    url: garage.url,
    isParkAndRide: garage.isParkAndRide,
    source: garage.source,
    kind: garage.kind,
    hasFee: garage.hasFee,
    chargeLabel: garage.chargeLabel,
  );

  void close() => _network.close();

  void dispose() => close();
}

/// Une source en direct et la zone qu'elle couvre.
abstract class _Feed {
  const _Feed();

  double get south;
  double get north;
  double get west;
  double get east;

  bool covers(LatLng p) =>
      p.latitude >= south &&
      p.latitude <= north &&
      p.longitude >= west &&
      p.longitude <= east;

  Future<LiveParkings> fetch(NetworkClient network, LatLng center);
}

Future<Map<String, dynamic>> _getObject(NetworkClient network, Uri uri) async {
  final response = await network.get(
    uri,
    headers: const {'User-Agent': kUserAgent},
  );
  network.requireSuccess(response, uri, acceptedStatusCodes: const {200});
  return network.decodeObject(response, uri);
}

List<Map<String, dynamic>> _records(
  Map<String, dynamic> data,
  String field,
  Uri uri,
) {
  final raw = data[field];
  if (raw is! List) {
    throw NetworkPayloadException('Le champ $field est invalide', uri: uri);
  }
  return [
    for (final item in raw)
      if (item is Map<String, dynamic>) item,
  ];
}

String? _text(Object? raw) {
  final text = raw is String ? raw.trim() : '';
  return text.isEmpty ? null : text;
}

int? _count(Object? raw) => raw is num && raw >= 0 ? raw.round() : null;

/// Capacité publiée ; une capacité nulle veut dire « pas renseignée ».
int? _capacity(Object? raw) => switch (_count(raw)) {
  0 => null,
  final count => count,
};

LatLng? _position(Object? latitude, Object? longitude) {
  if (latitude is! num || longitude is! num) return null;
  if (latitude.abs() > 90 || longitude.abs() > 180) return null;
  return LatLng(latitude.toDouble(), longitude.toDouble());
}

String? _webPage(Object? raw) {
  final uri = Uri.tryParse(_text(raw) ?? '');
  return uri != null && (uri.isScheme('https') || uri.isScheme('http'))
      ? uri.toString()
      : null;
}

/// « FEYDEAU » → « Feydeau » : un nom tout en capitales se lit mal.
String _title(String name) => name != name.toUpperCase()
    ? name
    : name
          .split(' ')
          .map(
            (word) => word.length <= 1
                ? word
                : word[0] + word.substring(1).toLowerCase(),
          )
          .join(' ');

/// Instant d'une heure murale (« 2026-12-22 22:54:18 ») du fuseau [zone].
DateTime? _wallTime(Object? raw, String zone) {
  final text = _text(raw);
  if (text == null || text.length < 19) return null;
  final wall = DateTime.tryParse(
    '${text.substring(0, 19).replaceFirst(' ', 'T')}Z',
  );
  if (wall == null) return null;
  // Le décalage lu à l'heure approchée est le bon, sauf dans l'heure d'un
  // changement d'heure : le relevé serait alors écarté comme trop vieux.
  return wall.subtract(atZone(wall, zone).timeZoneOffset);
}

// ── Opendatasoft : Nantes, Strasbourg, Gand ────────────────────────────────

typedef _RecordReader =
    ParkingGarage? Function(Map<String, dynamic> record, String provider);

class _OpendatasoftFeed extends _Feed {
  const _OpendatasoftFeed({
    required this.south,
    required this.north,
    required this.west,
    required this.east,
    required this.provider,
    required this.license,
    required this.url,
    required this.positionField,
    required this.read,
  });

  @override
  final double south;
  @override
  final double north;
  @override
  final double west;
  @override
  final double east;

  final String provider;
  final String license;
  final String url;
  final String positionField;
  final _RecordReader read;

  @override
  Future<LiveParkings> fetch(NetworkClient network, LatLng center) async {
    final uri = Uri.parse(url).replace(
      queryParameters: {
        'where':
            'within_distance($positionField, '
            "geom'POINT(${center.longitude} ${center.latitude})', "
            '${LiveParkingService.radiusMeters}m)',
        'limit': '100',
      },
    );
    final data = await _getObject(network, uri);
    return LiveParkings(
      garages: [
        for (final record in _records(data, 'results', uri))
          ?read(record, provider),
      ],
      attributions: ['$provider ($license)'],
    );
  }
}

LatLng? _odsPosition(Object? raw) =>
    raw is Map ? _position(raw['lat'], raw['lon']) : null;

/// Statuts publiés avec le jeu : 0 comptage hors service, 1 fermé, 2 réservé
/// aux abonnés en ce moment, 5 ouvert à tous.
ParkingGarage? _nantes(Map<String, dynamic> record, String provider) {
  final name = _text(record['grp_nom']);
  final position = _odsPosition(record['location']);
  if (name == null || position == null) return null;
  final status = record['grp_statut'];
  final free = _count(record['grp_disponible']);
  final asOf = DateTime.tryParse(_text(record['grp_horodatage']) ?? '');
  return ParkingGarage(
    id: 'nantes:${record['grp_identifiant']}',
    name: _title(name),
    position: position,
    address: _text(record['adresse']),
    isPublic: true,
    totalSpaces: _capacity(record['grp_exploitation']),
    source: GarageSource.liveFeed,
    live: asOf == null || status == 0 || status is! num
        ? null
        : LiveOccupancy(
            asOf: asOf,
            provider: provider,
            freeSpaces: status == 5 ? free : null,
            isClosed: status != 5,
            isFull:
                status == 5 &&
                free != null &&
                free <= (_count(record['grp_complet']) ?? 0),
          ),
  );
}

/// L'heure `ts` est l'heure de Strasbourg, publiée à tort comme UTC (vérifié
/// le 22/12/2026) : elle est relue comme une heure locale.
ParkingGarage? _strasbourg(Map<String, dynamic> record, String provider) {
  final name = _text(record['nom_parking']);
  final position = _odsPosition(record['position']);
  if (name == null || position == null) return null;
  final status = record['etat'];
  final asOf = _wallTime(record['ts'], 'Europe/Paris');
  return ParkingGarage(
    id: 'strasbourg:${record['idsurfs'] ?? name}',
    name: name,
    position: position,
    isPublic: true,
    totalSpaces: _capacity(record['total']),
    isParkAndRide: record['parking_relais'] == 'oui',
    source: GarageSource.liveFeed,
    live: asOf == null || (status != 1 && status != 2)
        ? null
        : LiveOccupancy(
            asOf: asOf,
            provider: provider,
            freeSpaces: status == 1 ? _count(record['libre']) : null,
            isClosed: status == 2,
            isFull: status == 1 && record['infousager'] == 'COMPLET',
          ),
  );
}

ParkingGarage? _ghent(Map<String, dynamic> record, String provider) {
  final name = _text(record['name']);
  final position = _odsPosition(record['location']);
  if (name == null || position == null) return null;
  final asOf = DateTime.tryParse(_text(record['lastupdate']) ?? '');
  final free = _count(record['availablecapacity']);
  final isClosed = record['temporaryclosed'] == 1 || record['isopennow'] == 0;
  return ParkingGarage(
    id: 'gent:$name',
    name: name,
    position: position,
    isPublic: true,
    totalSpaces: _capacity(record['totalcapacity']),
    hoursLabel: _text(record['openingtimesdescription']),
    operatorName: _text(record['operatorinformation']),
    url: _webPage(record['urllinkaddress']),
    hasFee: record['freeparking'] == 1 ? false : null,
    source: GarageSource.liveFeed,
    live: asOf == null
        ? null
        : LiveOccupancy(
            asOf: asOf,
            provider: provider,
            freeSpaces: isClosed ? null : free,
            isClosed: isClosed,
            isFull: !isClosed && free == 0,
          ),
  );
}

// ── Hong Kong ──────────────────────────────────────────────────────────────

class _HongKongFeed extends _Feed {
  const _HongKongFeed();

  @override
  double get south => 22.13;
  @override
  double get north => 22.58;
  @override
  double get west => 113.82;
  @override
  double get east => 114.45;

  static const _provider = 'Transport Department, Hong Kong';

  @override
  Future<LiveParkings> fetch(NetworkClient network, LatLng center) async {
    const latitudeSpan = LiveParkingService.radiusMeters / 111320;
    const longitudeSpan = latitudeSpan / 0.927; // cos(22°)
    Uri uri(String data) =>
        Uri.https('api.data.gov.hk', '/v1/carpark-info-vacancy', {
          'data': data,
          'vehicleTypes': 'privateCar',
          'lang': 'en_US',
          'extent': [
            center.longitude - longitudeSpan,
            center.latitude - latitudeSpan,
            center.longitude + longitudeSpan,
            center.latitude + latitudeSpan,
          ].map((value) => value.toStringAsFixed(4)).join(','),
        });
    final infoUri = uri('info');
    final vacancyUri = uri('vacancy');
    final [info, vacancy] = await Future.wait([
      _getObject(network, infoUri),
      _getObject(network, vacancyUri),
    ]);
    final live = {
      for (final record in _records(vacancy, 'results', vacancyUri))
        record['park_Id']: _live(record['privateCar']),
    };
    return LiveParkings(
      garages: [
        for (final record in _records(info, 'results', infoUri))
          ?_garage(record, live[record['park_Id']]),
      ],
      attributions: const ['$_provider (data.gov.hk)'],
    );
  }

  static ParkingGarage? _garage(
    Map<String, dynamic> record,
    LiveOccupancy? live,
  ) {
    final name = _text(record['name']);
    final position = _position(record['latitude'], record['longitude']);
    if (name == null || position == null) return null;
    final isClosed = record['opening_status'] == 'CLOSED';
    return ParkingGarage(
      id: 'hk:${record['park_Id']}',
      name: name,
      position: position,
      address: _text(record['displayAddress']),
      isPublic: true,
      phone: _text(record['contactNo']),
      url: _webPage(record['website']),
      source: GarageSource.liveFeed,
      live: live == null || !isClosed
          ? live
          : LiveOccupancy(asOf: live.asOf, provider: _provider, isClosed: true),
    );
  }

  /// Type A : nombre exact ; B : seulement « il reste des places » ou non ;
  /// C : fermé. Une valeur négative veut dire « pas de donnée ».
  static LiveOccupancy? _live(Object? raw) {
    if (raw is! List) return null;
    for (final item in raw) {
      if (item is! Map) continue;
      final asOf = _wallTime(item['lastupdate'], 'Asia/Hong_Kong');
      final vacancy = _count(item['vacancy']);
      final type = item['vacancy_type'];
      if (asOf == null) continue;
      if (type == 'C') {
        return LiveOccupancy(asOf: asOf, provider: _provider, isClosed: true);
      }
      if (vacancy == null || (type != 'A' && type != 'B')) continue;
      return LiveOccupancy(
        asOf: asOf,
        provider: _provider,
        freeSpaces: type == 'A' ? vacancy : null,
        isFull: vacancy == 0,
      );
    }
    return null;
  }
}

// ── ParkAPI (MobiData BW) : villes du Bade-Wurtemberg ──────────────────────

class _ParkApiFeed extends _Feed {
  const _ParkApiFeed();

  @override
  double get south => 47.53;
  @override
  double get north => 49.80;
  @override
  double get west => 7.51;
  @override
  double get east => 10.50;

  static const _provider = 'MobiData BW';

  /// Contributeurs qui demandent à être nommés, par identifiant de source
  /// (`/sources`, relevé du 22/12/2026).
  static const _contributors = {
    2: 'Stadt Freiburg',
    3: 'Stadt Heidelberg',
    12: 'Stadt Karlsruhe',
    27: 'Stadt Herrenberg',
    37: 'Stadt Konstanz',
    40: 'Verband Region Stuttgart',
    41: 'Verband Region Stuttgart',
    42: 'Verband Region Stuttgart',
    43: 'Verband Region Stuttgart',
    56: 'Stadt Freiburg',
  };

  static const _kinds = {
    'UNDERGROUND': GarageKind.underground,
    'CAR_PARK': GarageKind.multiStorey,
    'OFF_STREET_PARKING_GROUND': GarageKind.surface,
  };

  @override
  Future<LiveParkings> fetch(NetworkClient network, LatLng center) async {
    final uri = Uri.https(
      'api.mobidata-bw.de',
      '/park-api/api/public/v3/parking-sites',
      {
        'lat': '${center.latitude}',
        'lon': '${center.longitude}',
        'radius': '${LiveParkingService.radiusMeters}',
        'purpose': 'CAR',
        'limit': '200',
      },
    );
    final data = await _getObject(network, uri);
    final contributors = <String>{};
    final garages = <ParkingGarage>[];
    for (final record in _records(data, 'items', uri)) {
      final garage = _garage(record);
      if (garage == null) continue;
      garages.add(garage);
      if (_contributors[record['source_id']] case final name?) {
        contributors.add(name);
      }
    }
    return LiveParkings(
      garages: garages,
      attributions: [
        contributors.isEmpty
            ? _provider
            : '$_provider (${contributors.join(', ')})',
      ],
    );
  }

  static ParkingGarage? _garage(Map<String, dynamic> record) {
    final name = _text(record['name']);
    final position = _position(record['lat'], record['lon']);
    final kind = _kinds[record['type']];
    if (name == null ||
        position == null ||
        kind == null ||
        record['purpose'] != 'CAR') {
      return null;
    }
    final height = _count(record['max_height']);
    final status = record['realtime_opening_status'];
    final free = _count(record['realtime_free_capacity']);
    final asOf = record['has_realtime_data'] == true
        ? DateTime.tryParse(_text(record['realtime_data_updated_at']) ?? '')
        : null;
    final isClosed = status == 'CLOSED';
    int? reserved(String type) {
      final restrictions = record['restrictions'];
      if (restrictions is! List) return null;
      for (final item in restrictions) {
        if (item is Map && item['type'] == type) {
          return _count(item['capacity']);
        }
      }
      return null;
    }

    return ParkingGarage(
      id: 'parkapi:${record['id']}',
      name: name,
      position: position,
      address: _text(record['address']),
      isPublic: true,
      totalSpaces: _capacity(record['capacity']),
      pmrSpaces: reserved('DISABLED'),
      evSpaces: reserved('CHARGING'),
      heightLimitCm: height == null || height < 100 || height > 600
          ? null
          : height,
      hoursLabel: _text(record['opening_hours']),
      operatorName: _text(record['operator_name']),
      url: _webPage(record['public_url']),
      isParkAndRide: const {
        'YES',
        'TRAIN',
        'BUS',
        'TRAM',
      }.contains(record['park_and_ride_type']),
      source: GarageSource.liveFeed,
      kind: kind,
      hasFee: switch (record['has_fee']) {
        final bool fee => fee,
        _ => null,
      },
      chargeLabel: _text(record['fee_description']),
      live: asOf == null || (free == null && !isClosed)
          ? null
          : LiveOccupancy(
              asOf: asOf,
              provider: _provider,
              freeSpaces: isClosed ? null : free,
              isClosed: isClosed,
              isFull: !isClosed && free == 0,
            ),
    );
  }
}
