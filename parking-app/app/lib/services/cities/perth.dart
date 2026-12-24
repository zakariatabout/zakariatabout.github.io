import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../models/parking_spot.dart';
import '../../models/street_source.dart';
import '../curb_rules.dart';
import '../local_plane.dart';
import 'city_feed.dart';
import 'curb_week.dart';
import 'geo_box.dart';

/// Perth dessine chaque place de rue, et recopie ce que disent ses panneaux :
/// « MOTOR VEHICLE 2 HOUR MON-SAT 8AM-6PM, NO FEE SUN 12PM-6PM ». Une place à
/// plusieurs règles revient autant de fois.
class Perth extends CityFeed {
  const Perth();

  static const _layer =
      'https://services7.arcgis.com/v8XBa2naYNQGOjlG/arcgis/rest/services/'
      'PS_AST_PARKINGBAYSEXPLODED_PV/FeatureServer/0';

  @override
  StreetSource get source => const StreetSource(
    id: 'per',
    city: 'Perth',
    publisher: 'City of Perth',
    url:
        'https://geohub-perth.opendata.arcgis.com/datasets/'
        'perth::parking-bays-restrictions',
    license: 'CC BY 4.0',
    gaps: {StreetSourceGap.prices, StreetSourceGap.holidays},
  );

  @override
  GeoBox get area =>
      const GeoBox(south: -31.985, west: 115.80, north: -31.925, east: 115.90);

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async =>
      curbsOf(
        await reader.arcgis(
          _layer,
          window,
          fields: const ['RESTRICT_TYPE', 'FEE', 'RESTRICT_DESC'],
        ),
      );

  /// Origine fixe : une place garde son identifiant d'une demande à l'autre.
  static final _plane = LocalPlane(const LatLng(-31.954, 115.858));

  static List<CityCurb> curbsOf(List<CityFeature> features) {
    final bays = <(int, int), _Bay>{};
    for (final feature in features) {
      final corners = feature.lines.firstOrNull;
      if (corners == null || corners.length < 4) continue;
      final bay = _Bay([for (final corner in corners) _plane.toMeters(corner)]);
      // Même dessin, au demi-mètre près : une autre règle de la même place.
      final (x, y) = bay.middle;
      bays
          .putIfAbsent(((x * 2).round(), (y * 2).round()), () => bay)
          .add(feature.fields);
    }
    return [
      for (final row in _rowsOf(bays.values.toList()))
        CityCurb(
          // Le même bout, quel que soit l'ordre où la ville rend les places.
          id: ([row.first.id, row.last.id]..sort()).first,
          points: [for (final bay in row) _plane.toLatLng(bay.middle)],
          rules: row.first.rules,
          regime: row.first.regime,
          // Une zone d'un seul tenant (taxis, autobus) n'est pas une place.
          capacity: row.any((bay) => bay.length > 10.5) ? null : row.length,
          isCounted: true,
        ),
    ];
  }

  /// Places de même règle qui se touchent et se suivent.
  static List<List<_Bay>> _rowsOf(List<_Bay> bays) {
    final left = bays.toSet();
    final rows = <List<_Bay>>[];
    for (final bay in bays) {
      if (!left.remove(bay)) continue;
      var row = [bay];
      for (var end = 0; end < 2; end++) {
        while (true) {
          final next = _after(row, left);
          if (next == null) break;
          left.remove(next);
          row.add(next);
        }
        row = row.reversed.toList();
      }
      rows.add(row);
    }
    return rows;
  }

  /// La place qui prolonge [row] tout droit ; null si elle s'arrête là.
  static _Bay? _after(List<_Bay> row, Set<_Bay> left) {
    final last = row.last;
    _Bay? best;
    var nearest = double.infinity;
    for (final bay in left) {
      final step = _gap(last.middle, bay.middle);
      if (step >= nearest || step > 14) continue;
      if (!identical(bay.rules, last.rules) || bay.regime != last.regime) {
        continue;
      }
      if (!bay.touches(last)) continue;
      if (row.length > 1) {
        final (ax, ay) = row[row.length - 2].middle;
        final (bx, by) = last.middle;
        final (cx, cy) = bay.middle;
        final straight = (bx - ax) * (cx - bx) + (by - ay) * (cy - by);
        if (straight < 0.9 * step * _gap((ax, ay), (bx, by))) continue;
      }
      nearest = step;
      best = bay;
    }
    return best;
  }

  static double _gap((double, double) a, (double, double) b) =>
      math.sqrt(math.pow(a.$1 - b.$1, 2) + math.pow(a.$2 - b.$2, 2));
}

/// Une place dessinée au sol, et les règles de ses panneaux.
class _Bay {
  _Bay(this.corners);

  /// En mètres, dans le plan du quartier.
  final List<(double, double)> corners;

  final _week = CurbWeek();
  final _types = <String>{};
  CurbTerm? _others;

  late final (double, double) middle = () {
    double center(Iterable<double> values) =>
        (values.reduce(math.min) + values.reduce(math.max)) / 2;
    return (
      center(corners.map((corner) => corner.$1)),
      center(corners.map((corner) => corner.$2)),
    );
  }();

  late final String id = '${middle.$1.round()}_${middle.$2.round()}';

  late final double length = [
    for (var i = 1; i < corners.length; i++)
      Perth._gap(corners[i - 1], corners[i]),
  ].reduce(math.max);

  /// Vrai si les deux places ont un coin commun.
  bool touches(_Bay other) =>
      corners.any((a) => other.corners.any((b) => Perth._gap(a, b) < 0.6));

  late final CurbRules rules = CurbRules.of(
    _week.terms,
    // Hors des heures du panneau, la ville ne dit rien : ni prix ni limite,
    // « sauf panneau contraire ».
    otherwise: _others ?? const CurbTerm.free(),
    isPriceOnly: true,
    rawRules: _week.unread,
  );

  late final ParkingRegime regime = switch (_types) {
    _ when _types.every((type) => type.startsWith('MOTORCYCLE')) =>
      ParkingRegime.moto,
    _ when _types.contains('ACROD PARKING') => ParkingRegime.handicap,
    _ when _types.every((type) => type == 'TAXI ZONE') => ParkingRegime.taxi,
    _ => CityCurb.regimeOf([
      if (_week.terms.every((term) => term.when != null))
        _others ?? const CurbTerm.free(),
      ..._week.terms,
    ]),
  };

  /// Ajoute une règle publiée pour cette place.
  void add(Json fields) {
    final type = textOf(fields['RESTRICT_TYPE']) ?? '';
    _types.add(type);
    final text = _plain(textOf(fields['RESTRICT_DESC']) ?? '');
    final stay = _stayOf(text);
    final use = _useOf(type, text);
    // Une place « ACROD » l'est à toute heure : la durée vaut pour la carte.
    if (use != null && type == 'ACROD PARKING' || text.isEmpty) {
      _week.add(use ?? _car(true, null), days: _everyDay, from: 0, to: _day);
      return;
    }
    if (text.contains('OTHER TIMES')) {
      final term = use ?? _car(fields['FEE'] == 'Y', stay);
      if (_others == null || CurbRules.isBan(term.restriction)) _others = term;
      return;
    }
    final spans = _spansOf(text);
    if (spans == null) {
      _week.addUnread(const CurbTerm.forbidden(), text);
      // Faute de savoir quand, elle vaut dès qu'aucune autre ne parle.
      _others ??= use ?? _car(fields['FEE'] == 'Y', stay);
      return;
    }
    for (final span in spans) {
      _week.add(
        use ?? _car(fields['FEE'] == 'Y' && !span.isFree, stay),
        days: span.days,
        from: span.from,
        to: span.to,
      );
    }
  }

  static CurbTerm _car(bool isPaid, String? stay) =>
      isPaid ? CurbTerm.paid(stay: stay) : CurbTerm.free(stay: stay);

  /// À qui la place est gardée ; null si toute voiture (ou toute moto) peut
  /// s'y garer.
  static CurbTerm? _useOf(String type, String text) => switch (type) {
    'MOTOR VEHICLE PARKING' ||
    'MOTOR VEHICLE NO FEE' ||
    'MOTORCYCLE PARKING' ||
    'MOTORCYCLE NO FEE' =>
      // « PUBLIC PARK USERS ONLY »
      text.contains('ONLY') ? const CurbTerm.reserved('other') : null,
    'ELECTRIC MOTOR VEHICLE PARKING' => const CurbTerm.reserved(
      'charging_only',
    ),
    'ACROD PARKING' => const CurbTerm.reserved('disabled'),
    'LOADING ZONE' => const CurbTerm.reserved('loading_only'),
    'TAXI ZONE' => const CurbTerm.reserved('taxi'),
    'BUS ZONE' || 'BLUE CAT BUS' => const CurbTerm.reserved('bus_stop'),
    _ when type.startsWith('PICK') => const CurbTerm.reserved(
      'passenger_loading',
    ),
    _ when text.contains('RESIDENT PERMITS EXCEPTED') =>
      const CurbTerm.reserved('residents'),
    _
        when type.startsWith('CLEARWAY') ||
            type.startsWith('NO ') ||
            type == 'WORK ZONE' =>
      const CurbTerm.forbidden(),
    _ => const CurbTerm.reserved('other'),
  };

  static const _day = 24 * 60;
  static const _everyDay = [0, 1, 2, 3, 4, 5, 6];

  /// « Mon - Fr 8AM to 12Noon » → « MON-FRI 8AM-12PM ».
  static String _plain(String text) => text
      .toUpperCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp('(12 ?)?NOON'), '12PM')
      .replaceAll(RegExp(r'\bFR\b'), 'FRI')
      .replaceAll(' TO ', '-')
      .replaceAll(RegExp(' ?- ?'), '-');

  static final _duration = RegExp(r'\b(\d+) ?(HOUR|HR|MIN)S?\b');

  static String? _stayOf(String text) => switch (_duration.firstMatch(text)) {
    final match? => '${match[1]} ${match[2] == 'MIN' ? 'minutes' : 'hours'}',
    null => null,
  };

  static const _names = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

  static final _when = RegExp(
    '(?<day>${_names.join('|')})(?:-(?<last>${_names.join('|')}))?'
    r'|(?<from>\d{1,2})(?:\.(?<fromMinute>\d\d))?(?<fromHalf>AM|PM)?'
    r'-(?<to>\d{1,2})(?:\.(?<toMinute>\d\d))?(?<toHalf>AM|PM)',
  );

  /// Ce qui compte des chiffres sans dire une heure.
  static final _aside = RegExp(r'12 SEATS|AREA \d');

  /// Ce qui trahit un horaire resté sans lecture.
  static final _leftover = RegExp('\\d|\\b(${_names.join('|')}|DAILY)\\b');

  /// Périodes que dit [text] ; null s'il en reste une à lire.
  ///
  /// « NO FEE » vaut pour la partie de la phrase, entre deux virgules, qui le
  /// porte ; les jours valent jusqu'aux suivants.
  static List<({Iterable<int> days, int from, int to, bool isFree})>? _spansOf(
    String text,
  ) {
    const always = (days: _everyDay, from: 0, to: _day, isFree: false);
    if (text.contains('AT ALL TIMES')) return const [always];
    final spans = <({Iterable<int> days, int from, int to, bool isFree})>[];
    Iterable<int> days = _everyDay;
    for (final part
        in text
            .replaceAll(_duration, '')
            .replaceAll(_aside, '')
            .replaceAll('DAILY', 'MON-SUN')
            .split(',')) {
      final isFree = part.contains('NO FEE');
      if (part.replaceAll(_when, '').contains(_leftover)) return null;
      // Des jours sans heures : toute la journée.
      var isWhole = false;
      void wholeDays() {
        if (isWhole) {
          spans.add((days: days, from: 0, to: _day, isFree: isFree));
        }
      }

      for (final match in _when.allMatches(part)) {
        if (match.namedGroup('day') case final day?) {
          wholeDays();
          final first = _names.indexOf(day);
          final last = _names.indexOf(match.namedGroup('last') ?? day);
          if (last < first) return null;
          days = [for (var i = first; i <= last; i++) i];
          isWhole = true;
          continue;
        }
        isWhole = false;
        final to = _clock(match, 'to', match.namedGroup('toHalf')!);
        final from = _clock(
          match,
          'from',
          // « 12-6PM » : midi.
          match.namedGroup('fromHalf') ??
              (match.namedGroup('from') == '12' ? 'PM' : ''),
        );
        final end = to == 0 ? _day : to;
        // « SAT-SUN 6PM-8AM » : les panneaux veulent dire « de samedi soir à
        // dimanche matin », pas deux nuits.
        if (from == null || end == null || end <= from) return null;
        spans.add((days: days, from: from, to: end, isFree: isFree));
      }
      wholeDays();
    }
    return spans.isEmpty ? const [always] : spans;
  }

  static int? _clock(RegExpMatch match, String group, String half) {
    final hour = int.parse(match.namedGroup(group)!);
    final minute = int.parse(match.namedGroup('${group}Minute') ?? '0');
    if (half.isEmpty || hour < 1 || hour > 12 || minute > 59) return null;
    return hour % 12 * 60 + minute + (half == 'PM' ? 12 * 60 : 0);
  }
}
