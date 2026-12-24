import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../models/parking_spot.dart';
import '../../models/street_source.dart';
import '../curb_rules.dart';
import '../network_client.dart';
import '../ttl_cache.dart';
import 'city_feed.dart';
import 'geo_box.dart';

/// Places à parcmètre de Los Angeles, place par place : inventaire officiel
/// du LADOT (domaine public) et état relevé par capteur là où il existe.
///
/// Le jeu ne publie pas les heures payantes : l'app affiche le tarif et la
/// durée maximale, et renvoie aux panneaux pour le reste.
class LosAngeles extends CityFeed {
  LosAngeles({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      _inventory = TtlCache(ttl: const Duration(hours: 24), clock: clock);

  @override
  StreetSource get source => const StreetSource(
    id: 'la',
    city: 'Los Angeles',
    publisher: 'LADOT',
    url: 'https://data.lacity.org/d/s49e-q6j2',
    license: 'CC0',
    gaps: {StreetSourceGap.paidHours, StreetSourceGap.cleaning},
  );

  @override
  GeoBox get area =>
      const GeoBox(south: 33.70, west: -118.67, north: 34.34, east: -118.15);

  /// L'état des places change sans cesse ; leur inventaire est gardé à part.
  @override
  Duration get shelfLife => const Duration(seconds: 45);

  static const _host = 'data.lacity.org';
  static const _sensors = 'e7h6-4a3e';

  /// Au-delà de cet âge du dernier signal, tous capteurs confondus, le
  /// service est considéré comme arrêté : aucun état n'est montré.
  static const Duration _maxSilence = Duration(minutes: 15);

  /// Un capteur muet depuis plus longtemps, sur une place limitée à quelques
  /// heures, est plus sûrement en panne que fidèle.
  static const Duration _stuckAfter = Duration(hours: 36);

  final DateTime Function() _clock;
  final TtlCache<String, List<_Meter>> _inventory;

  /// Rangées de places, une par pâté de maisons et par tarif. Des capteurs en
  /// panne laissent les tarifs.
  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async {
    final key = window.bounds;
    var meters = _inventory.get(key);
    if (meters == null) {
      meters = [
        for (final record in await reader.socrata(
          _host,
          's49e-q6j2',
          where:
              'within_box(latlng,${window.north.toStringAsFixed(5)},'
              '${window.west.toStringAsFixed(5)},'
              '${window.south.toStringAsFixed(5)},'
              '${window.east.toStringAsFixed(5)})',
          limit: 3000,
        ))
          ?_Meter.fromRecord(record),
      ];
      _inventory.set(key, meters);
    }
    if (meters.isEmpty) return const [];
    return _rows(meters, await _readSensors(meters, reader));
  }

  Future<_Sensors> _readSensors(List<_Meter> meters, CityReader reader) async {
    try {
      final ids = meters.map((meter) => "'${meter.id}'").join(',');
      final [states, latest] = await Future.wait([
        reader.socrata(_host, _sensors, where: 'spaceid in($ids)', limit: 3000),
        reader.socrata(_host, _sensors, select: 'max(eventtime) as latest'),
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

  static List<CityCurb> _rows(List<_Meter> meters, _Sensors sensors) {
    final groups = <String, List<_Meter>>{};
    for (final meter in meters) {
      groups
          .putIfAbsent(
            '${meter.block}|${meter.rate}|${meter.timeLimit}',
            () => [],
          )
          .add(meter);
    }
    return [
      for (final MapEntry(:key, value: group) in groups.entries)
        _row(key, group, sensors),
    ];
  }

  static CityCurb _row(String key, List<_Meter> group, _Sensors sensors) {
    final ordered = _alongTheCurb(group);
    final first = ordered.first;
    final space = first.block.indexOf(' ');
    final number = space < 0
        ? null
        : int.tryParse(first.block.substring(0, space));
    final street = number == null
        ? first.block
        : first.block.substring(space + 1);
    return CityCurb(
      id: key,
      regime: ParkingRegime.payant,
      points: [for (final meter in ordered) meter.position],
      streetName: street,
      houseNumber: number?.toString(),
      // « 700 HILL ST » et « 701 HILL ST » : les deux trottoirs du même pâté
      // de maisons.
      stretch: number == null ? null : '${number ~/ 100}:$street',
      capacity: group.length,
      isCounted: true,
      rules: CurbRules(
        fee: const TimedValue(base: 'yes'),
        charge: first.rate,
        maxStay: TimedValue(base: first.timeLimit),
      ),
      occupancyAsOf: sensors.asOf,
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

  /// Les heures du jeu sont en UTC, sans le dire (« 2026-12-22T14:58:38.000 »).
  static DateTime? _utc(Object? raw) =>
      raw is String && raw.isNotEmpty ? DateTime.tryParse('${raw}Z') : null;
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
