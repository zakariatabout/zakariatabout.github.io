import 'dart:math' as math;

import '../../models/street_source.dart';
import '../curb_rules.dart';
import '../network_client.dart';
import 'city_feed.dart';
import 'curb_week.dart';
import 'geo_box.dart';
import 'long_island_plane.dart';
import 'new_york_signs.dart';

/// New York publie chacun de ses panneaux : ce qu'il dit, à quelle distance du
/// carrefour il est planté, vers où pointe sa flèche. D'un panneau au suivant,
/// la règle est celle vers laquelle les deux pointent.
class NewYork extends CityFeed {
  const NewYork();

  static const _host = 'data.cityofnewyork.us';
  static const _signs = 'nfid-uabd';
  static const _meters = 'e7yp-wx55';

  /// Au-delà, l'adresse de la requête deviendrait trop longue.
  static const _ordersPerRequest = 250;

  @override
  StreetSource get source => const StreetSource(
    id: 'nyc',
    city: 'New York',
    publisher: 'NYC DOT',
    url: 'https://data.cityofnewyork.us/d/nfid-uabd',
    license: 'NYC Open Data',
    gaps: {StreetSourceGap.holidays},
  );

  @override
  GeoBox get area =>
      const GeoBox(south: 40.490, west: -74.265, north: 40.920, east: -73.695);

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async {
    final rates = _ratesIn(window, reader);
    final (:west, :east, :south, :north) = LongIslandPlane.boundsOf(window);
    // Un côté de rue à cheval sur le cadre se lit en entier : sans son
    // dernier panneau, une règle paraîtrait s'étendre jusqu'au carrefour.
    final orders = await reader.socrata(
      _host,
      _signs,
      select: 'order_number',
      where:
          'sign_x_coord between $west and $east and '
          'sign_y_coord between $south and $north',
      group: 'order_number',
    );
    final numbers = [
      for (final row in orders)
        if (textOf(row['order_number']) case final number?)
          if (_isOrder.hasMatch(number)) number,
    ]..sort();
    final signs = await Future.wait([
      for (var i = 0; i < numbers.length; i += _ordersPerRequest)
        reader.socrata(
          _host,
          _signs,
          select:
              'order_number,on_street,side_of_street,sign_description,'
              'sign_notes,distance_from_intersection,arrow_direction,'
              'sign_x_coord,sign_y_coord',
          where:
              "sign_description not like '%BUS%PANEL%' and order_number in "
              "('${numbers.skip(i).take(_ordersPerRequest).join("','")}')",
        ),
    ]);
    return [
      for (final curb in curbsOf([
        for (final rows in signs) ...rows,
      ], await rates))
        // Une rue sans carrefour, le long d'un parc, continue bien plus loin.
        if (curb.points.any(window.contains)) curb,
    ];
  }

  static final _isOrder = RegExp(r'^[A-Z0-9-]+$');

  /// Tarif de chaque zone de paiement. Sans lui, un trottoir payant reste
  /// payant : son prix manque, c'est tout.
  static Future<Map<String, String>> _ratesIn(
    GeoBox window,
    CityReader reader,
  ) async {
    try {
      return ratesOf(
        await reader.socrata(
          _host,
          _meters,
          select: 'pay_by_cel,all_vehi_2',
          where: "intersects(the_geom,'${window.wkt}')",
        ),
      );
    } on NetworkException {
      return const {};
    }
  }

  static Map<String, String> ratesOf(List<Json> rows) => {
    for (final row in rows)
      if ((textOf(row['pay_by_cel']), _rate(textOf(row['all_vehi_2']))) case (
        final zone?,
        final rate?,
      ))
        zone: rate,
  };

  static final _flat = RegExp(r'^\$(\d+\.\d\d) per (30 Minutes|Hour)$');
  static final _rising = RegExp(
    r'^\$(\d+\.\d\d) 1st Hour(?: / \$(\d+\.\d\d) 2nd Hour)?'
    r"(?: / \$(\d+\.\d\d) (?:3rd Hour|(Add'l) Hours))?( \()?",
  );

  /// « $1.50 1st Hour / $2.50 2nd Hour » → « $1.50 /h; 1 h $1.50; 2 h $4.00 » :
  /// la deuxième heure coûte plus cher que la première.
  static String? _rate(String? text) {
    if (_flat.firstMatch(text ?? '') case final flat?) {
      final amount = double.parse(flat[1]!) * (flat[2] == 'Hour' ? 1 : 2);
      return amount == 0 ? null : hourly(r'$', amount);
    }
    final rising = _rising.firstMatch(text ?? '');
    if (rising == null) return null;
    final hours = [
      for (var hour = 1; hour <= 3; hour++)
        ?double.tryParse(rising[hour] ?? ''),
    ];
    if (hours.contains(0)) return null;
    // Les heures suivantes coûtent autant que la troisième.
    if (rising[4] != null) hours.add(hours.last);
    // « (Mon-Thurs) » : les autres jours, seule la première est la même.
    if (rising[5] != null) hours.length = 1;
    var total = 0.0;
    return [
      hourly(r'$', hours.first),
      for (final (index, amount) in hours.indexed)
        '${index + 1} h \$${(total += amount).toStringAsFixed(2)}',
    ].join('; ');
  }

  /// Trottoirs que décrivent [signs], panneaux de côtés de rue entiers.
  static List<CityCurb> curbsOf(
    List<Json> signs, [
    Map<String, String> rates = const {},
  ]) {
    final orders = <String, List<Json>>{};
    for (final sign in signs) {
      if (textOf(sign['order_number']) case final order?) {
        orders.putIfAbsent(order, () => []).add(sign);
      }
    }
    return [
      for (final MapEntry(key: order, value: signs) in orders.entries)
        ...?_BlockFace.read(order, signs)?.curbs(rates),
    ];
  }
}

/// Un poteau : ses règles, et celles qui valent de part et d'autre.
class _Pole {
  _Pole(this.feet);

  /// Pieds depuis le carrefour.
  final double feet;
  (double, double)? position;
  final before = <NewYorkRule>{};
  final after = <NewYorkRule>{};

  /// Comment se garer, de chaque côté : en épi, en bataille, le long du
  /// trottoir.
  String? layoutBefore;
  String? layoutAfter;
  final zones = <String>{};

  bool get isBlank => before.isEmpty && after.isEmpty;
}

/// Un côté de rue, d'un carrefour au suivant.
class _BlockFace {
  _BlockFace._({
    required this.order,
    required this.street,
    required this.heading,
    required this.facing,
    required this.poles,
  });

  final String order;
  final String? street;

  /// Direction de la marche ; null si le côté n'a qu'un poteau.
  final (double, double)? heading;

  /// Direction de la rue vers le trottoir, en degrés.
  final double facing;

  /// Dans l'ordre de la marche ; ceux qui ne règlent rien n'y sont plus.
  final List<_Pole> poles;

  static const _bearings = {'N': 0.0, 'E': 90.0, 'S': 180.0, 'W': 270.0};
  static const _arrows = {
    'North': (0.0, 1.0),
    'East': (1.0, 0.0),
    'South': (0.0, -1.0),
    'West': (-1.0, 0.0),
  };

  /// La ville place ses panneaux au milieu de la chaussée : de là au bord.
  static const _halfStreetFeet = 13.0;

  /// Une rue coupée par un carrefour en T fait deux pâtés de maisons : les
  /// longs trottoirs se rangent par morceaux.
  static const _pieceFeet = 80.0;

  /// Après le dernier poteau, le trottoir va jusqu'au carrefour, que la ville
  /// ne situe pas : de quoi en donner la direction.
  static const _stepFeet = 25.0;

  static _BlockFace? read(String order, List<Json> signs) {
    final facing = _bearings[textOf(signs.first['side_of_street'])];
    if (facing == null) return null;
    final byFeet = <double, _Pole>{};
    final rules = <(_Pole, NewYorkRule, String?)>[];
    final layouts = <(_Pole, String, String?)>[];
    for (final sign in signs) {
      final feet = numberOf(sign['distance_from_intersection']);
      if (feet == null) return null;
      final pole = byFeet[feet] ??= _Pole(feet);
      if ((numberOf(sign['sign_x_coord']), numberOf(sign['sign_y_coord']))
          case (final x?, final y?)) {
        pole.position ??= (x, y);
      }
      final text = textOf(sign['sign_description']) ?? '';
      if (text.startsWith('PAY-BY-CELL')) {
        if (textOf(sign['sign_notes']) case final zone?) pole.zones.add(zone);
      }
      final arrow = text.contains(_doubleArrow)
          ? null
          : textOf(sign['arrow_direction']);
      for (final rule in _read[text] ??= readNewYorkSign(text)) {
        rules.add((pole, rule, arrow));
      }
      if (newYorkLayout(text) case final layout?) {
        layouts.add((pole, layout, arrow));
      }
    }
    final poles = byFeet.values.toList()
      ..sort((a, b) => a.feet.compareTo(b.feet));
    _dropStrays(poles);
    final heading = _heading(poles);
    // La ville les a tous mis au même endroit : on ne saurait les ranger.
    if (heading == null && poles.length > 1) return null;
    // Vers où pointe une flèche : au-delà du poteau, ou en deçà.
    double forwardOf(String? arrow) {
      final (east, north) = _arrows[arrow] ?? (0.0, 0.0);
      return heading == null ? 0 : east * heading.$1 + north * heading.$2;
    }

    for (final (pole, rule, arrow) in rules) {
      // Seul poteau de la rue, et une flèche : on ne sait pas de quel côté.
      if (heading == null && arrow != null) return null;
      final forward = forwardOf(arrow);
      // Une flèche en travers de la rue vaut des deux côtés.
      if (forward < 0.3) pole.before.add(rule);
      if (forward > -0.3) pole.after.add(rule);
    }
    for (final (pole, layout, arrow) in layouts) {
      final forward = forwardOf(arrow);
      if (forward < 0.3) pole.layoutBefore = layout;
      if (forward > -0.3) pole.layoutAfter = layout;
    }
    if (heading != null) _placeOthers(poles, heading);
    poles.removeWhere((pole) => pole.isBlank);
    if (poles.isEmpty) return null;
    return _BlockFace._(
      order: order,
      street: textOf(signs.first['on_street']),
      heading: heading,
      facing: heading == null ? facing : _normal(heading, facing),
      poles: poles,
    );
  }

  static final _doubleArrow = RegExp('<-+>');

  /// Les mêmes textes reviennent des milliers de fois.
  static final _read = <String, List<NewYorkRule>>{};

  /// Oublie les positions que démentent les distances au carrefour : un poteau
  /// saisi une rue plus loin, ou dix poteaux au même endroit.
  static void _dropStrays(List<_Pole> poles) {
    final crowds = <(double, double), List<_Pole>>{};
    for (final pole in _placed(poles)) {
      crowds.putIfAbsent(pole.position!, () => []).add(pole);
    }
    for (final crowd in crowds.values) {
      if (crowd.length < 3) continue;
      for (final pole in crowd) {
        pole.position = null;
      }
    }
    final placed = _placed(poles);
    final votes = [
      for (final pole in placed)
        placed.where((other) {
          final walked = (other.feet - pole.feet).abs();
          final apart = _distance(pole, other);
          return other != pole && (apart - walked).abs() <= 25 + walked / 10;
        }).length,
    ];
    final most = votes.fold(0, math.max);
    for (final (index, pole) in placed.indexed) {
      if (votes[index] * 3 < most) pole.position = null;
    }
  }

  static List<_Pole> _placed(List<_Pole> poles) => [
    for (final pole in poles)
      if (pole.position != null) pole,
  ];

  static double _distance(_Pole a, _Pole b) {
    final (ax, ay) = a.position!;
    final (bx, by) = b.position!;
    return math.sqrt(math.pow(bx - ax, 2) + math.pow(by - ay, 2));
  }

  /// Direction de la marche, d'après le premier et le dernier poteau ; null
  /// s'il n'y en a qu'un, ou si la ville les a tous mis au même endroit.
  static (double, double)? _heading(List<_Pole> poles) {
    final placed = _placed(poles);
    if (placed.length < 2) return null;
    final (first, last) = (placed.first, placed.last);
    final length = _distance(first, last);
    if (length < 10 || length < (last.feet - first.feet) / 4) return null;
    return (
      (last.position!.$1 - first.position!.$1) / length,
      (last.position!.$2 - first.position!.$2) / length,
    );
  }

  /// Perpendiculaire à la marche, du côté que dit la ville.
  static double _normal((double, double) heading, double facing) {
    final right = math.atan2(heading.$1, heading.$2) * 180 / math.pi + 90;
    final isRight = math.cos((right - facing) * math.pi / 180) > 0;
    return (isRight ? right : right + 180) % 360;
  }

  /// Un poteau sans coordonnées se place d'après ses voisins.
  static void _placeOthers(List<_Pole> poles, (double, double) heading) {
    final placed = _placed(poles);
    for (final pole in poles) {
      if (pole.position != null) continue;
      final next = placed.indexWhere((other) => other.feet > pole.feet);
      pole.position = next > 0
          ? _between(placed[next - 1], placed[next], pole.feet)
          : _step(next == 0 ? placed.first : placed.last, pole.feet, heading);
    }
  }

  /// Le point à [feet] du carrefour, tout droit depuis [pole].
  static (double, double) _step(
    _Pole pole,
    double feet,
    (double, double) heading,
  ) => (
    pole.position!.$1 + heading.$1 * (feet - pole.feet),
    pole.position!.$2 + heading.$2 * (feet - pole.feet),
  );

  static (double, double) _between(_Pole a, _Pole b, double feet) {
    final (ax, ay) = a.position!;
    final (bx, by) = b.position!;
    final ratio = b.feet == a.feet ? 0 : (feet - a.feet) / (b.feet - a.feet);
    return (ax + (bx - ax) * ratio, ay + (by - ay) * ratio);
  }

  Iterable<CityCurb> curbs(Map<String, String> rates) sync* {
    final (first, last) = (poles.first, poles.last);
    final heading = this.heading;
    if (heading == null) {
      yield* _curb(
        first.after,
        [first],
        rates,
        [first.position!],
        feet: 0,
        extent: CurbExtent.wholeBlock,
        layout: first.layoutAfter,
      );
      return;
    }
    yield* _curb(
      first.before,
      [first],
      rates,
      [_step(first, 0, heading), first.position!],
      feet: 0,
      layout: first.layoutBefore,
    );
    for (var i = 1; i < poles.length; i++) {
      final (a, b) = (poles[i - 1], poles[i]);
      // Les deux poteaux disent presque toujours la même chose ; sinon, tout
      // ce que l'un ou l'autre impose compte.
      final rules = a.after.union(b.before);
      final pieces = math.max(1, ((b.feet - a.feet) / _pieceFeet).ceil());
      final width = (b.feet - a.feet) / pieces;
      for (var piece = 0; piece < pieces; piece++) {
        final feet = a.feet + width * piece;
        yield* _curb(
          rules,
          [a, b],
          rates,
          [_between(a, b, feet), _between(a, b, feet + width)],
          feet: feet,
          layout: a.layoutAfter ?? b.layoutBefore,
        );
      }
    }
    yield* _curb(
      last.after,
      [last],
      rates,
      [last.position!, _step(last, last.feet + _stepFeet, heading)],
      feet: last.feet,
      extent: CurbExtent.toBlockEnd,
      layout: last.layoutAfter,
    );
  }

  Iterable<CityCurb> _curb(
    Set<NewYorkRule> posted,
    List<_Pole> ends,
    Map<String, String> rates,
    List<(double, double)> line, {
    required double feet,
    required String? layout,
    CurbExtent extent = CurbExtent.asDrawn,
  }) sync* {
    if (posted.isEmpty) return;
    final rules = {...posted, ...?_missingCleaning(posted, ends)};
    final rate = _rateAt(ends, rates);
    final week = CurbWeek();
    for (final rule in rules) {
      (rule.term.fee == 'yes' && rate != null ? rule.priced(rate) : rule).addTo(
        week,
      );
    }
    final angle = facing * math.pi / 180;
    yield CityCurb.of(
      week.terms,
      // Un trottoir sans panneau à cette heure-là est libre d'accès.
      otherwise: const CurbTerm.free(),
      id: '$order:${feet.round()}',
      points: [
        for (final (x, y) in line)
          LongIslandPlane.toLatLng(
            x + math.sin(angle) * _halfStreetFeet,
            y + math.cos(angle) * _halfStreetFeet,
          ),
      ],
      facing: facing,
      extent: extent,
      streetName: _streetName(street),
      stretch: order,
      layout: layout,
      rawRules: week.unread,
    );
  }

  /// Le nettoyage se lit sur tout le côté de la rue : entre deux poteaux qui
  /// ne le répètent pas, il vaut comme chez leurs voisins.
  Iterable<NewYorkRule>? _missingCleaning(
    Set<NewYorkRule> posted,
    List<_Pole> ends,
  ) {
    if (posted.any(
      (rule) =>
          rule.isCleaning || rule.isAlways && rule.term.restriction != 'none',
    )) {
      return null;
    }
    Iterable<NewYorkRule> cleaning(Iterable<_Pole> poles) => [
      for (final pole in poles)
        [
          for (final rule in pole.before.union(pole.after))
            if (rule.isCleaning) rule,
        ],
    ].firstWhere((rules) => rules.isNotEmpty, orElse: () => const []);
    return [
      ...cleaning(poles.reversed.where((pole) => pole.feet < ends.first.feet)),
      ...cleaning(poles.where((pole) => pole.feet > ends.last.feet)),
    ];
  }

  /// Tarif affiché à l'un des deux poteaux, sinon le seul de la rue.
  String? _rateAt(List<_Pole> ends, Map<String, String> rates) {
    Set<String> among(Iterable<_Pole> poles) => {
      for (final pole in poles)
        for (final zone in pole.zones) ?rates[zone],
    };
    final near = among(ends);
    final found = near.isEmpty ? among(poles) : near;
    return found.length == 1 ? found.single : null;
  }

  /// « WEST    8 STREET » → « West 8th Street », comme sur la carte.
  static String? _streetName(String? raw) => raw == null
      ? null
      : titled(
          raw.replaceAllMapped(RegExp(r'\b(\d+)(?= )'), (match) {
            final number = match[1]!;
            final isTeen = RegExp(r'1[123]$').hasMatch(number);
            final suffix = isTeen
                ? 'TH'
                : switch (number[number.length - 1]) {
                    '1' => 'ST',
                    '2' => 'ND',
                    '3' => 'RD',
                    _ => 'TH',
                  };
            return '$number$suffix';
          }),
        );
}
