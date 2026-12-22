import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../models/parking_spot.dart';
import 'curb_rules.dart';
import 'network_client.dart';
import 'ttl_cache.dart';

/// Places à parcmètre de Los Angeles, place par place : inventaire officiel
/// du LADOT (domaine public) et état relevé par capteur là où il existe.
///
/// Le jeu ne publie pas les heures payantes : l'app affiche le tarif et la
/// durée maximale, et renvoie aux panneaux pour le reste.
class LosAngelesMetersService {
  LosAngelesMetersService({
    http.Client? client,
    Duration timeout = const Duration(seconds: 12),
    DateTime Function()? clock,
  }) : _network = NetworkClient(
         client: client,
         timeout: timeout,
         maxGetRetries: 1,
       ),
       _clock = clock ?? DateTime.now,
       _inventory = TtlCache(ttl: const Duration(hours: 24), clock: clock),
       _states = TtlCache(ttl: const Duration(seconds: 45), clock: clock);

  static const int radiusMeters = 450;

  static final Uri _inventoryUri = Uri.https(
    'data.lacity.org',
    '/resource/s49e-q6j2.json',
  );
  static final Uri _sensorsUri = Uri.https(
    'data.lacity.org',
    '/resource/e7h6-4a3e.json',
  );

  /// Au-delà de cet âge du dernier signal, tous capteurs confondus, le
  /// service est considéré comme arrêté : aucun état n'est montré.
  static const Duration _maxSilence = Duration(minutes: 15);

  /// Un capteur muet depuis plus longtemps, sur une place limitée à quelques
  /// heures, est plus sûrement en panne que fidèle.
  static const Duration _stuckAfter = Duration(hours: 36);

  final NetworkClient _network;
  final DateTime Function() _clock;
  final TtlCache<String, List<_Meter>> _inventory;
  final TtlCache<String, _Sensors> _states;

  /// Rangées de places autour de [center], une par pâté de maisons et par
  /// tarif. Lève une [NetworkException] si l'inventaire ne répond pas ; des
  /// capteurs en panne retirent seulement l'état des places.
  Future<List<ParkingSpot>> fetchSpots(LatLng center) async {
    final latitude = center.latitude.toStringAsFixed(4);
    final longitude = center.longitude.toStringAsFixed(4);
    final key = '$latitude,$longitude';
    var meters = _inventory.get(key);
    if (meters == null) {
      meters = [
        for (final record in await _records(_inventoryUri, {
          r'$where': 'within_circle(latlng,$latitude,$longitude,$radiusMeters)',
          r'$limit': '2000',
        }))
          ?_Meter.fromRecord(record),
      ];
      _inventory.set(key, meters);
    }
    if (meters.isEmpty) return const [];
    var sensors = _states.get(key);
    if (sensors == null) {
      sensors = await _readSensors(meters);
      if (sensors.asOf != null) _states.set(key, sensors);
    }
    return _rows(meters, sensors);
  }

  Future<_Sensors> _readSensors(List<_Meter> meters) async {
    try {
      final ids = meters.map((meter) => "'${meter.id}'").join(',');
      final [states, latest] = await Future.wait([
        _records(_sensorsUri, {
          r'$where': 'spaceid in($ids)',
          r'$limit': '2000',
        }),
        _records(_sensorsUri, {r'$select': 'max(eventtime) as latest'}),
      ]);
      final asOf = _utc(latest.firstOrNull?['latest']);
      final now = _clock();
      if (asOf == null || now.difference(asOf) > _maxSilence) {
        return const _Sensors();
      }
      return _Sensors(
        asOf: asOf,
        states: {
          for (final record in states)
            if (_utc(record['eventtime']) case final changedAt?
                when now.difference(changedAt) <= _stuckAfter)
              '${record['spaceid']}': (
                isVacant: record['occupancystate'] == 'VACANT',
                changedAt: changedAt,
              ),
        },
      );
    } on NetworkException {
      return const _Sensors();
    }
  }

  static List<ParkingSpot> _rows(List<_Meter> meters, _Sensors sensors) {
    final groups = <String, List<_Meter>>{};
    for (final meter in meters) {
      groups
          .putIfAbsent(
            '${meter.block}|${meter.rate}|${meter.timeLimit}',
            () => [],
          )
          .add(meter);
    }
    return List.unmodifiable([
      for (final MapEntry(:key, value: group) in groups.entries)
        _row(key, group, sensors),
    ]);
  }

  static ParkingSpot _row(String key, List<_Meter> group, _Sensors sensors) {
    final ordered = _alongTheCurb(group);
    final first = ordered.first;
    final space = first.block.indexOf(' ');
    final number = space < 0 ? null : first.block.substring(0, space);
    final hasNumber = number != null && int.tryParse(number) != null;
    final points = [
      if (ordered.length == 1) ...[
        first.position,
        LatLng(first.position.latitude + 0.00002, first.position.longitude),
      ] else
        for (final meter in ordered) meter.position,
    ];
    return ParkingSpot(
      origin: StreetRulesOrigin.losAngelesMeters,
      regime: ParkingRegime.payant,
      points: points,
      streetName: _title(
        hasNumber ? first.block.substring(space + 1) : first.block,
      ),
      houseNumber: hasNumber ? number : null,
      capacity: group.length,
      capacitySource: ParkingCapacitySource.actual,
      sourceId: 'la:$key',
      timeZoneId: 'America/Los_Angeles',
      rules: CurbRules(
        fee: const TimedValue(base: 'yes'),
        charge: first.rate,
        maxStay: TimedValue(base: first.timeLimit),
      ),
      occupancyAsOf: sensors.asOf,
      // « 700 HILL ST » et « 701 HILL ST » : les deux trottoirs du même pâté
      // de maisons.
      block: hasNumber
          ? CurbBlock(
              id:
                  'la:${int.parse(number) ~/ 100}:'
                  '${first.block.substring(space + 1)}',
              points: points,
            )
          : null,
      spaces: List.unmodifiable([
        for (final meter in ordered)
          CurbSpace(
            id: meter.id,
            position: meter.position,
            isVacant: sensors.states[meter.id]?.isVacant,
            changedAt: sensors.states[meter.id]?.changedAt,
          ),
      ]),
    );
  }

  /// Range les parcmètres dans l'ordre du trottoir : du plus éloigné du
  /// centre du groupe jusqu'à l'autre bout.
  static List<_Meter> _alongTheCurb(List<_Meter> group) {
    if (group.length < 3) return group;
    double squared(LatLng a, LatLng b) {
      final x =
          (a.longitude - b.longitude) * math.cos(a.latitude * math.pi / 180);
      final y = a.latitude - b.latitude;
      return x * x + y * y;
    }

    final center = LatLng(
      group.fold(0.0, (sum, m) => sum + m.position.latitude) / group.length,
      group.fold(0.0, (sum, m) => sum + m.position.longitude) / group.length,
    );
    final end = group.reduce(
      (a, b) =>
          squared(a.position, center) >= squared(b.position, center) ? a : b,
    );
    return [...group]..sort(
      (a, b) => squared(
        a.position,
        end.position,
      ).compareTo(squared(b.position, end.position)),
    );
  }

  /// « HILL ST » → « Hill St ».
  static String _title(String text) => text
      .split(' ')
      .map(
        (word) =>
            word.isEmpty ? word : word[0] + word.substring(1).toLowerCase(),
      )
      .join(' ');

  Future<List<Map<String, dynamic>>> _records(
    Uri endpoint,
    Map<String, String> query,
  ) async {
    final uri = endpoint.replace(queryParameters: query);
    final response = await _network.get(
      uri,
      headers: const {'User-Agent': kUserAgent},
    );
    _network.requireSuccess(response, uri, acceptedStatusCodes: const {200});
    final data = _network.decodeJson(response, uri);
    if (data is! List) {
      throw NetworkPayloadException('Liste attendue', uri: uri);
    }
    return [
      for (final item in data)
        if (item is Map<String, dynamic>) item,
    ];
  }

  /// Les heures du jeu sont en UTC, sans le dire (« 2026-12-22T14:58:38.000 »).
  static DateTime? _utc(Object? raw) =>
      raw is String && raw.isNotEmpty ? DateTime.tryParse('${raw}Z') : null;

  void close() => _network.close();

  void dispose() => close();
}

class _Meter {
  const _Meter({
    required this.id,
    required this.block,
    required this.position,
    this.rate,
    this.timeLimit,
  });

  static _Meter? fromRecord(Map<String, dynamic> record) {
    final id = record['spaceid'];
    final block = record['blockface'];
    final point = record['latlng'];
    // L'identifiant repart dans une requête : rien d'autre que des lettres
    // et des chiffres n'y entre.
    if (id is! String ||
        !RegExp(r'^[A-Za-z0-9]{1,12}$').hasMatch(id) ||
        block is! String ||
        block.trim().isEmpty ||
        point is! Map) {
      return null;
    }
    final latitude = double.tryParse('${point['latitude']}');
    final longitude = double.tryParse('${point['longitude']}');
    if (latitude == null ||
        longitude == null ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      return null;
    }
    String? text(Object? raw) =>
        raw is String && raw.trim().isNotEmpty ? raw.trim() : null;
    return _Meter(
      id: id,
      block: block.trim(),
      position: LatLng(latitude, longitude),
      rate: switch ((text(record['ratetype']), text(record['raterange']))) {
        // Ces deux types publient un prix à l'heure, sans l'écrire ; les
        // autres (« $X/hr-$X/max », saisonniers) portent déjà leur unité.
        ('FLAT' || 'TOD', final range?) => '$range /h',
        (_, final range) => range,
      },
      timeLimit: text(record['timelimit']),
    );
  }

  final String id;
  final String block;
  final LatLng position;
  final String? rate;
  final String? timeLimit;
}

class _Sensors {
  const _Sensors({this.asOf, this.states = const {}});

  final DateTime? asOf;
  final Map<String, ({bool isVacant, DateTime changedAt})> states;
}
