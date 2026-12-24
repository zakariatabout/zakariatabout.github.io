import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../config.dart';
import '../../models/city_insights.dart';
import '../../models/parking_spot.dart';
import '../../models/street_source.dart';
import '../curb_rules.dart';
import '../local_plane.dart';
import '../network_client.dart';
import '../ttl_cache.dart';
import 'city_feed.dart';
import 'geo_box.dart';

/// Places à parcmètre de Hong Kong, une par une : heures payantes, prix, durée
/// maximale, et l'état que relève chaque parcmètre.
///
/// Un parcmètre s'endort à la fin de ses heures payantes. Le fichier est récrit
/// toutes les trois minutes, nuit comprise, mais une place libre à la fermeture
/// y reste « libre » jusqu'au matin : son état n'est montré que s'il est vivant.
class HongKong extends CityFeed {
  HongKong({DateTime Function()? clock, this._client})
    : _clock = clock ?? DateTime.now,
      _inventory = TtlCache(ttl: const Duration(hours: 24), clock: clock),
      _states = TtlCache(
        ttl: const Duration(minutes: 1),
        maxEntries: 1,
        clock: clock,
      );

  @override
  StreetSource get source => const StreetSource(
    id: 'hk',
    city: 'Hong Kong',
    publisher: 'Transport Department',
    url:
        'https://data.gov.hk/en-data/dataset/'
        'hk-td-msd_1-metered-parking-spaces-data',
    license: 'DATA.GOV.HK Terms of Use',
    notice:
        'Data source: Transport Department, Government of the Hong Kong '
        'Special Administrative Region, via DATA.GOV.HK and the CSDI Portal. '
        'The Government and the relevant organisations own the intellectual '
        'property rights in the data.',
    gaps: {StreetSourceGap.bans},
  );

  @override
  GeoBox get area =>
      const GeoBox(south: 22.15, west: 113.83, north: 22.57, east: 114.45);

  /// L'état des places change sans cesse ; leur inventaire est gardé à part.
  @override
  Duration get shelfLife => const Duration(minutes: 1);

  static const _layer =
      'https://portal.csdi.gov.hk/server/rest/services/common/'
      'td_rcd_1638930345315_81787/MapServer/0';

  static final _statesFile = Uri.parse(
    'https://resource.data.one.gov.hk/td/psiparkingspaces/occupancystatus/'
    'occupancystatus.csv',
  );

  /// UTC+8 toute l'année.
  static const _offset = Duration(hours: 8);

  /// Un parcmètre muet depuis plus longtemps, sur une place limitée à quelques
  /// heures, est plus sûrement en panne que fidèle.
  static const _stuckAfter = Duration(hours: 36);

  final DateTime Function() _clock;
  final http.Client? _client;
  final TtlCache<String, List<_Meter>> _inventory;
  final TtlCache<Uri, Map<String, String>> _states;

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async {
    final key = window.bounds;
    var meters = _inventory.get(key);
    if (meters == null) {
      meters = _metersOf(
        await reader.arcgis(
          _layer,
          window,
          // A : tout véhicule léger. Au-delà de 90000, des parcmètres d'essai.
          where: "VehicleType='A' AND PoleId<90000",
          fields: const [
            ...['PoleId', 'ParkingSpaceId', 'Street', 'Street_tc'],
            ...['SectionOfStreet', 'LPP', 'OperatingPeriod', 'TimeUnit'],
            'PaymentUnit',
          ],
        ),
      );
      _inventory.set(key, meters);
    }
    if (meters.isEmpty) return const [];
    return _curbsOf(meters, await _readStates());
  }

  /// Ligne de chaque place de Hong Kong : la ville n'en publie pas d'extrait.
  /// Vide si elle ne répond pas : restent les tarifs.
  Future<Map<String, String>> _readStates() async {
    if (_states.get(_statesFile) case final lines?) return lines;
    // Du CSV, que [CityReader] ne lit pas.
    final network = NetworkClient(
      client: _client,
      timeout: const Duration(seconds: 5),
      maxGetRetries: 0,
    );
    try {
      final response = await network.get(_statesFile, headers: kIdentity);
      network.requireSuccess(
        response,
        _statesFile,
        acceptedStatusCodes: const {200},
      );
      final text = utf8.decode(response.bodyBytes, allowMalformed: true);
      final lines = {
        for (final line in const LineSplitter().convert(text))
          if (line.indexOf(',') case final comma when comma > 0)
            line.substring(0, comma): line.substring(comma + 1),
      };
      _states.set(_statesFile, lines);
      return lines;
    } on NetworkException {
      return const {};
    } finally {
      network.close();
    }
  }

  List<CityCurb> _curbsOf(List<_Meter> meters, Map<String, String> lines) {
    final now = _clock();
    final wall = now.toUtc().add(_offset);
    final states = {
      for (final meter in meters)
        if (meter.isAwakeAt(wall)) meter: ?_stateOf(lines[meter.id], now),
    };
    // Les parcmètres de même horaire dorment ensemble, les jours fériés aussi,
    // que l'app ne connaît pas : le dernier qui a parlé date tous les autres.
    final spokeAt = <String, DateTime>{};
    for (final MapEntry(key: meter, value: state) in states.entries) {
      final last = spokeAt[meter.period];
      if (last == null || state.changedAt.isAfter(last)) {
        spokeAt[meter.period] = state.changedAt;
      }
    }
    spokeAt.removeWhere(
      (_, at) => !LiveOccupancy(asOf: at, provider: '').isCurrentAt(now),
    );
    states.removeWhere((meter, _) => !spokeAt.containsKey(meter.period));
    return [
      for (final row in _rowsOf(meters))
        CityCurb(
          id: row.first.id,
          regime: ParkingRegime.payant,
          points: [for (final meter in row) meter.position],
          streetName: row.first.street,
          stretch: row.first.stretch,
          capacity: row.length,
          isCounted: true,
          rules: row.first.rules,
          occupancyAsOf: spokeAt[row.first.period],
          spaces: List.unmodifiable([
            for (final meter in row)
              CurbSpace(
                id: meter.id,
                position: meter.position,
                isVacant: states[meter]?.isVacant,
                changedAt: states[meter]?.changedAt,
              ),
          ]),
        ),
    ];
  }

  /// « N,V,12/24/2026 11:53:35 PM » : parcmètre en service, place libre. Null
  /// s'il est hors service, muet depuis trop longtemps, ou daté de demain.
  static ({bool isVacant, DateTime changedAt})? _stateOf(
    String? line,
    DateTime now,
  ) {
    if (line?.split(',') case ['N', ('V' || 'O') && final state, final stamp]) {
      final changedAt = _instantOf(stamp);
      if (changedAt == null) return null;
      final age = now.difference(changedAt);
      return age > _stuckAfter || age <= const Duration(minutes: -5)
          ? null
          : (isVacant: state == 'V', changedAt: changedAt);
    }
    return null;
  }

  static final _stamp = RegExp(
    r'^(\d{2})/(\d{2})/(\d{4}) (\d{2}):(\d{2}):(\d{2}) ([AP])M$',
  );

  static DateTime? _instantOf(String stamp) {
    final match = _stamp.firstMatch(stamp.trim());
    if (match == null) return null;
    int part(int group) => int.parse(match[group]!);
    return DateTime.utc(
      part(3),
      part(1),
      part(2),
      part(4) % 12 + (match[7] == 'P' ? 12 : 0),
      part(5),
      part(6),
    ).subtract(_offset);
  }

  static List<_Meter> _metersOf(List<CityFeature> features) {
    final meters = <String, _Meter>{};
    for (final feature in features) {
      if (_Meter.of(feature) case final meter?) meters[meter.id] = meter;
    }
    return meters.values.toList()..sort((a, b) => a.pole.compareTo(b.pole));
  }

  /// Places qui se suivent sur un même trottoir. Les numéros des parcmètres
  /// avancent avec la rue ; les deux places de chacun sont dites dans un sens
  /// ou dans l'autre.
  static List<List<_Meter>> _rowsOf(List<_Meter> meters) {
    final poles = <(int, String), List<_Meter>>{};
    for (final meter in meters) {
      poles.putIfAbsent((meter.pole, meter.kin), () => []).add(meter);
    }
    final rows = <List<_Meter>>[];
    for (final pole in poles.values) {
      final row = rows.lastOrNull;
      if (row == null) {
        rows.add(pole);
        continue;
      }
      if (row.first.pole == row.last.pole) {
        row.sort((a, b) => _gap(b, pole.first).compareTo(_gap(a, pole.first)));
      }
      pole.sort((a, b) => _gap(row.last, a).compareTo(_gap(row.last, b)));
      _continues(row, pole.first) ? row.addAll(pole) : rows.add(pole);
    }
    return rows;
  }

  static double _gap(_Meter a, _Meter b) =>
      LocalPlane(a.position).length([a.position, b.position]);

  /// Vrai si [next] prolonge [row] : un grand pas, ou un pas de côté, mène en
  /// face ou au pâté de maisons suivant.
  static bool _continues(List<_Meter> row, _Meter next) {
    final last = row.last;
    if (next.kin != last.kin) return false;
    if (row.length == 1) return _gap(last, next) <= 8;
    final plane = LocalPlane(last.position);
    final turn =
        plane.bearing([row[row.length - 2].position, last.position]) -
        plane.bearing([last.position, next.position]);
    // Une place fait 5 m : de quoi enjamber celle qui manque.
    return _gap(last, next) <= 13 && math.cos(turn * math.pi / 180) >= 0.9;
  }
}

/// Un parcmètre, et la place qu'il dessert.
class _Meter {
  const _Meter({
    required this.id,
    required this.pole,
    required this.position,
    required this.period,
    required this.rules,
    required this.kin,
    this.street,
    this.stretch,
  });

  static _Meter? of(CityFeature feature) {
    final fields = feature.fields;
    final id = textOf(fields['ParkingSpaceId']);
    final pole = numberOf(fields['PoleId'])?.round();
    final position = feature.lines.firstOrNull?.firstOrNull;
    if (id == null || pole == null || position == null) return null;
    final period = textOf(fields['OperatingPeriod']) ?? '?';
    final english = textOf(fields['Street']);
    final section = textOf(fields['SectionOfStreet']);
    final stay = numberOf(fields['LPP'])?.round() ?? 0;
    final minutes = numberOf(fields['TimeUnit'])?.round() ?? 0;
    final price = numberOf(fields['PaymentUnit']) ?? 0;
    return _Meter(
      id: id,
      pole: pole,
      position: position,
      period: period,
      rules: _rulesOf(
        period,
        CurbTerm.paid(
          price: price > 0 && minutes > 0
              ? 'HK\$${price.toStringAsFixed(2)} /$minutes minutes'
              : null,
          stay: stay > 0 ? '$stay minutes' : null,
        ),
      ),
      kin: [english, section, period, stay, minutes, price].join('|'),
      // Les plaques portent les deux noms, OpenStreetMap aussi.
      street: switch ((textOf(fields['Street_tc']), english)) {
        (final chinese?, final english?) => '$chinese $english',
        (final chinese, final english) => chinese ?? english,
      },
      stretch: section == null ? null : '$english|$section',
    );
  }

  /// Sens de chaque code, d'après le dictionnaire officiel des données ; le
  /// chiffre qui le précède n'y change pas les heures.
  static CurbRules _rulesOf(String period, CurbTerm paid) {
    CurbRules during(String hours, {String? ban}) => CurbRules.of(
      [paid.during(hours), if (ban != null) CurbTerm.forbidden(when: ban)],
      otherwise: const CurbTerm.free(),
      isPriceOnly: true,
    );
    CurbRules onSign(String text) => CurbRules.of(
      [CurbTerm.forbidden(when: text)],
      otherwise: paid,
      isPriceOnly: true,
      rawRules: [text],
    );
    return switch (period) {
      'A' || '3A' => during('Mo-Sa 08:00-24:00; PH off'),
      'B' || '3B' => during('Mo-Sa 08:00-20:00; PH off'),
      'D' || '3D' => during('Mo-Sa 08:00-24:00; Su,PH 10:00-22:00'),
      'E' || '3E' => during('Mo-Su 07:00-20:00'),
      'F' || '3F' => during('Mo-Su 08:00-21:00'),
      'G' || '3G' => during('Mo-Su 07:00-19:00'),
      'H' || '3H' => during('Mo-Su 08:00-20:00'),
      'J' || '4J' || '7J' => during('Mo-Su 08:00-24:00'),
      'P' || '4P' => during('Mo-Sa 08:00-20:00', ban: 'Su'),
      'Q' || '4Q' => during('Mo-Sa 08:00-20:00; Su,PH 10:00-22:00'),
      'S' || '4S' => during(
        'Mo-Fr 17:00-24:00; Sa 08:00-24:00; Su,PH 10:00-22:00',
        ban: 'Mo-Fr 08:00-17:00',
      ),
      // Payants le soir : la ville ne dit pas ce qu'est la place le jour.
      'N' || '4N' => onSign('07:00 pm - Midnight daily'),
      'T' || '5T' => onSign(
        '05:30 pm - Midnight on Mondays to Fridays, 08:00 am - Midnight on '
        'Saturdays, 10:00 am - 10:00 pm on Sundays and public holidays',
      ),
      _ => onSign('Operating period $period'),
    };
  }

  final String id;
  final int pole;
  final LatLng position;

  /// Code des heures payantes.
  final String period;
  final CurbRules rules;

  /// Même rue, même tarif, mêmes heures : deux places peuvent faire rangée.
  final String kin;
  final String? street;
  final String? stretch;

  /// Vrai aux heures payantes, les seules où le parcmètre relève la place.
  bool isAwakeAt(DateTime wall) {
    final answer = rules.at(wall);
    return answer.isCertain && answer.permission == CurbPermission.paid;
  }
}
