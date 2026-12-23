import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../models/osm_area.dart';
import '../models/parking_spot.dart';
import '../models/street_segment.dart';
import 'curb_rules.dart';

/// Part des rues dont le stationnement est renseigné autour d'un point.
///
/// OpenStreetMap est rempli à la main, ville par ville : presque complet à
/// Berlin, presque vide à New York. L'app doit le mesurer sur place, à chaque
/// destination, plutôt que tenir une liste de villes.
class StreetRulesCoverage {
  const StreetRulesCoverage({
    required this.taggedShare,
    required this.permittedStretches,
  });

  static const none = StreetRulesCoverage(
    taggedShare: 0,
    permittedStretches: 0,
  );

  /// Mesure la couverture des [streets] d'un quartier et de ses rangées.
  factory StreetRulesCoverage.of(
    Iterable<StreetSegment> streets,
    Iterable<ParkingSpot> spots,
  ) {
    var total = 0.0;
    var described = 0.0;
    for (final street in streets) {
      total += street.lengthMeters * 2;
      described += street.lengthMeters * street.describedSides;
    }
    return StreetRulesCoverage(
      taggedShare: total == 0 ? 0 : described / total,
      permittedStretches: spots.where(_isOpenToCars).length,
    );
  }

  static bool _isOpenToCars(ParkingSpot spot) =>
      spot.regime != ParkingRegime.moto &&
      spot.regime != ParkingRegime.handicap &&
      switch (spot.rules?.at(null).permission) {
        CurbPermission.free ||
        CurbPermission.paid ||
        CurbPermission.allowed => spot.regime != ParkingRegime.interdit,
        _ => false,
      };

  /// Longueur de bordures renseignées, rapportée à la longueur totale (0..1).
  final double taggedShare;

  /// Nombre de rangées où le stationnement est permis à un moment donné.
  final int permittedStretches;

  static const double _minimumShare = 0.35;
  static const int _minimumStretches = 5;

  /// Vrai si l'on peut conseiller un tour de rues sans tromper : assez de
  /// bordures renseignées, et assez de rangées où se garer.
  bool get isUsable =>
      taggedShare >= _minimumShare && permittedStretches >= _minimumStretches;
}

/// Orientation des voitures garées, et place qu'elles prennent le long du
/// trottoir. Longueurs du projet de relevé du stationnement de Berlin
/// (github.com/SupaplexOSM/street_parking.py).
enum _Orientation {
  parallel('Longitudinal', 5.2, 4.4),
  diagonal('Epi', 3.1, 4.04),
  perpendicular('Bataille', 2.5, 1.8);

  const _Orientation(this.layout, this.spacingMeters, this.widthMeters);

  final String layout;

  /// Longueur de bordure par voiture, manœuvre comprise.
  final double spacingMeters;

  /// Longueur de bordure occupée par une seule voiture.
  final double widthMeters;

  static _Orientation? of(String? raw) => switch (raw) {
    'parallel' => parallel,
    'diagonal' => diagonal,
    'perpendicular' => perpendicular,
    _ => null,
  };

  int placesOn(double meters) => math.max(
    0,
    ((meters + spacingMeters - widthMeters) / spacingMeters).floor(),
  );
}

/// Transforme les étiquettes de stationnement d'OpenStreetMap en rangées de
/// places, côté par côté et pâté de maisons par pâté de maisons.
///
/// Fonctions pures. Règle de lecture : ce qui n'est pas écrit est inconnu,
/// jamais permis.
class OsmCurbParser {
  const OsmCurbParser({this.timeZoneId});

  /// Fuseau du lieu, recopié sur chaque emplacement.
  final String? timeZoneId;

  /// Du milieu d'un carrefour à la première place : une demi-largeur de rue
  /// (4 m) et les 5 m où le stationnement est interdit presque partout.
  static const double _crossingClearanceMeters = 9;

  /// En deçà, une voiture ne tient pas.
  static const double _minimumStretchMeters = 4.4;

  static const _absent = {
    'no',
    'no_parking',
    'no_stopping',
    'no_standing',
    'fire_lane',
  };

  static const _orientations = {'parallel', 'diagonal', 'perpendicular'};

  /// Rues de la zone, sans règle : pour le fond et le calcul de couverture.
  static List<StreetSegment> streets(OsmArea area) => [
    for (final street in area.streets)
      for (final line in street.lines)
        if (line.length > 1)
          StreetSegment(
            id: street.id,
            name: street.name ?? StreetSegment.unnamed,
            highwayType: street.tags['highway']!,
            isOneWay: _isOneWay(street.tags),
            isBridgeOrTunnel: [
              'bridge',
              'tunnel',
            ].any((key) => (street.tags[key] ?? 'no') != 'no'),
            parkingForbidden:
                _absent.contains(_presence(street.tags, 'left')) &&
                _absent.contains(_presence(street.tags, 'right')),
            parkingSides: _permittedSides(street.tags),
            describedSides: const [
              'left',
              'right',
            ].where((side) => _presence(street.tags, side) != null).length,
            points: line,
          ),
  ];

  static int? _permittedSides(Map<String, String> tags) {
    final left = _presence(tags, 'left');
    final right = _presence(tags, 'right');
    if (left == null && right == null) return null;
    return [
      left,
      right,
    ].where((side) => side != null && !_absent.contains(side)).length;
  }

  static bool _isOneWay(Map<String, String> tags) =>
      tags['oneway'] == 'yes' ||
      tags['oneway'] == '-1' ||
      tags['junction'] == 'roundabout';

  /// Rangées de places de la zone : bordures décrites sur la rue, places
  /// dessinées à part, et places réservées repérées une à une.
  List<ParkingSpot> spots(OsmArea area) {
    final degrees = _junctionDegrees(area);
    final streets = [
      for (final street in area.streets) (street, _blocks(street, degrees)),
    ];
    return List.unmodifiable([
      for (final (street, blocks) in streets) ..._streetSides(street, blocks),
      for (final bay in area.curbsideBays) ?_bay(bay, streets),
      for (final space in area.parkingSpaces) ?_reservedSpace(space, streets),
      for (final bay in area.motorcycleParkings) ?_motorcycles(bay, streets),
    ]);
  }

  /// Portions d'une rue entre deux carrefours, numérotées dans l'ordre.
  static List<CurbBlock> _blocks(OsmFeature street, Map<_Key, int> degrees) {
    final isOneWay = _isOneWay(street.tags);
    var index = 0;
    return [
      for (final line in street.lines)
        for (final stretch in _stretches(line, degrees))
          CurbBlock(
            id: '${street.ref}:${index++}',
            points: stretch,
            isOneWay: isOneWay,
          ),
    ];
  }

  // ── Bordures décrites sur la rue ─────────────────────────────────────────

  /// Présence de stationnement d'un côté : la valeur déclarée, `yes` si seul
  /// un attribut l'atteste, null si rien n'est dit.
  static String? _presence(Map<String, String> tags, String side) {
    final direct = tags['parking:$side'] ?? tags['parking:both'];
    if (direct != null) return direct;
    final legacy = tags['parking:lane:$side'] ?? tags['parking:lane:both'];
    if (legacy != null) {
      return _orientations.contains(legacy) || legacy == 'marked'
          ? 'lane'
          : legacy;
    }
    final restriction = _attribute(tags, side, 'restriction');
    if (restriction != null && _absent.contains(restriction)) return 'no';
    final prefixes = ['parking:$side:', 'parking:both:'];
    return tags.keys.any((key) => prefixes.any(key.startsWith)) ? 'yes' : null;
  }

  static String? _attribute(
    Map<String, String> tags,
    String side,
    String attribute,
  ) =>
      tags['parking:$side:$attribute'] ??
      tags['parking:both:$attribute'] ??
      _legacyCondition(tags, side, attribute);

  /// Ancienne écriture `parking:condition:*`, encore présente çà et là.
  static String? _legacyCondition(
    Map<String, String> tags,
    String side,
    String attribute,
  ) {
    String? read(String suffix) =>
        tags['parking:condition:$side$suffix'] ??
        tags['parking:condition:both$suffix'];
    final condition = read('');
    if (condition == null) return null;
    final interval = read(':time_interval');
    if (attribute == 'maxstay') return read(':maxstay');
    String? translate(String? value, String wanted) => switch ((
      value,
      wanted,
    )) {
      ('free', 'fee') => 'no',
      ('ticket', 'fee') => 'yes',
      ('residents' || 'private', 'access') => 'private',
      ('customers', 'access') => 'customers',
      ('no_parking' || 'no_stopping' || 'no_standing', 'restriction') => value,
      _ => null,
    };
    if (attribute == 'private') {
      return condition == 'residents' && interval == null ? 'residents' : null;
    }
    if (attribute.endsWith(':conditional')) {
      if (interval == null) return null;
      final wanted = attribute.substring(0, attribute.indexOf(':'));
      final value = translate(condition, wanted);
      return value == null ? null : '$value @ ($interval)';
    }
    // Avec un intervalle, la condition ne vaut que pendant celui-ci.
    return translate(
      interval == null ? condition : read(':default'),
      attribute,
    );
  }

  List<ParkingSpot> _streetSides(OsmFeature street, List<CurbBlock> blocks) {
    final result = <ParkingSpot>[];
    for (final side in const ['left', 'right']) {
      final presence = _presence(street.tags, side);
      // « separate » : les places sont dessinées à part, voir [_bay].
      if (presence == null || presence == 'separate') continue;
      final rules = CurbRules.fromTags(
        (attribute) => _attribute(street.tags, side, attribute),
      );
      final forbidden = _absent.contains(presence);
      final orientation = _Orientation.of(
        _attribute(street.tags, side, 'orientation') ??
            street.tags['parking:lane:$side'] ??
            street.tags['parking:lane:both'],
      );
      final offset = switch (presence) {
        'street_side' || 'on_kerb' => 5.0,
        _ => 3.6,
      };
      final declared = blocks.length == 1
          ? _positive(_attribute(street.tags, side, 'capacity'))
          : null;
      for (final (index, block) in blocks.indexed) {
        final plane = _Plane(block.points.first);
        final length = plane.length(block.points);
        if (length < _minimumStretchMeters) continue;
        final places = forbidden
            ? 0
            : (orientation ?? _Orientation.parallel).placesOn(length);
        if (!forbidden && places == 0) continue;
        result.add(
          _spot(
            rules: rules,
            regime: forbidden ? ParkingRegime.interdit : _regime(rules),
            points: plane.offset(
              block.points,
              side == 'right' ? offset : -offset,
            ),
            streetName: street.name,
            sideLabel: _sideLabel(
              plane.bearing(block.points) + (side == 'right' ? 90 : -90),
            ),
            orientation: orientation,
            capacity: forbidden ? 0 : declared ?? places,
            isDeclared: !forbidden && declared != null,
            sourceId: 'osm:${street.ref}:$side:$index',
            block: block,
          ),
        );
      }
    }
    return result;
  }

  static int? _positive(String? raw) {
    final value = int.tryParse(raw?.trim() ?? '');
    return value == null || value <= 0 ? null : value;
  }

  /// Coupe une rue à chaque carrefour et retire l'espace où l'on ne peut pas
  /// se garer autour de celui-ci.
  static List<List<LatLng>> _stretches(
    List<LatLng> line,
    Map<_Key, int> degrees,
  ) {
    if (line.length < 2) return const [];
    bool isJunction(LatLng point) => (degrees[_key(point)] ?? 0) >= 3;
    final result = <List<LatLng>>[];
    var start = 0;
    for (var i = 1; i < line.length; i++) {
      final isLast = i == line.length - 1;
      if (!isLast && !isJunction(line[i])) continue;
      final part = line.sublist(start, i + 1);
      final plane = _Plane(part.first);
      final trimmed = plane.trim(
        part,
        isJunction(part.first) ? _crossingClearanceMeters : 0,
        isJunction(part.last) ? _crossingClearanceMeters : 0,
      );
      if (trimmed != null) result.add(trimmed);
      start = i;
    }
    return result;
  }

  /// Nombre de branches de rue qui se rejoignent en chaque point : trois ou
  /// plus, c'est un carrefour.
  static Map<_Key, int> _junctionDegrees(OsmArea area) {
    final degrees = <_Key, int>{};
    for (final street in area.streets) {
      for (final line in street.lines) {
        for (var i = 0; i < line.length; i++) {
          final branches = i == 0 || i == line.length - 1 ? 1 : 2;
          degrees.update(
            _key(line[i]),
            (count) => count + branches,
            ifAbsent: () => branches,
          );
        }
      }
    }
    return degrees;
  }

  static _Key _key(LatLng point) =>
      ((point.latitude * 1e7).round(), (point.longitude * 1e7).round());

  // ── Places dessinées à part ──────────────────────────────────────────────

  ParkingSpot? _bay(OsmFeature bay, List<_Street> streets) {
    final rules = CurbRules.fromTags((attribute) => bay.tags[attribute]);
    final axis = _axis(bay);
    final declared = _positive(bay.tags['capacity']);
    final declaredOrientation = _Orientation.of(bay.tags['orientation']);
    // Sans orientation déclarée, la profondeur de l'aire la révèle : 2 m pour
    // des voitures en file, près de 5 m en bataille.
    final orientation =
        declaredOrientation ??
        (axis.depth >= 3.5
            ? _Orientation.perpendicular
            : _Orientation.parallel);
    final street = _nearestStreet(bay.center, streets);
    return _spot(
      rules: rules,
      regime: _regime(rules),
      points: axis.points,
      streetName: bay.name ?? street?.name,
      sideLabel: street == null ? null : _sideLabel(street.bearing),
      orientation: declaredOrientation,
      capacity: declared ?? math.max(1, orientation.placesOn(axis.length)),
      isDeclared: declared != null,
      sourceId: 'osm:${bay.ref}',
      block: street?.block,
    );
  }

  /// Place individuelle réservée (personnes handicapées, recharge). Les
  /// autres font partie d'un parking déjà listé.
  ParkingSpot? _reservedSpace(OsmFeature space, List<_Street> streets) {
    final kind = space.tags['parking_space'] ?? space.tags['access'];
    final isDisabled =
        kind == 'disabled' ||
        const {'yes', 'designated', 'only'}.contains(space.tags['disabled']);
    final isCharging = kind == 'charging';
    if (!isDisabled && !isCharging) return null;
    final street = _nearestStreet(space.center, streets);
    // Loin de toute rue, la place appartient à un parking.
    if (street == null) return null;
    final rules = CurbRules.fromTags(
      (attribute) => switch (attribute) {
        'disabled' when isDisabled => 'designated',
        'access' when isDisabled => null,
        'restriction' when isCharging => 'charging_only',
        _ => space.tags[attribute],
      },
    );
    return _spot(
      rules: rules,
      regime: _regime(rules),
      points: _tick(space.center),
      streetName: street.name,
      sideLabel: _sideLabel(street.bearing),
      orientation: null,
      capacity: _positive(space.tags['capacity']) ?? 1,
      isDeclared: true,
      sourceId: 'osm:${space.ref}',
      block: street.block,
    );
  }

  /// Emplacement réservé aux deux-roues motorisés, ouvert à tous.
  ParkingSpot? _motorcycles(OsmFeature bay, List<_Street> streets) {
    if (const {
      'private',
      'no',
      'customers',
      'permit',
      'employees',
    }.contains(bay.tags['access'])) {
      return null;
    }
    final street = _nearestStreet(bay.center, streets);
    final declared = _positive(bay.tags['capacity']);
    return _spot(
      rules: CurbRules.fromTags((attribute) => bay.tags[attribute]),
      regime: ParkingRegime.moto,
      points: _axis(bay).points,
      streetName: bay.name ?? street?.name,
      sideLabel: street == null ? null : _sideLabel(street.bearing),
      orientation: null,
      capacity: declared,
      isDeclared: declared != null,
      sourceId: 'osm:${bay.ref}',
      block: street?.block,
    );
  }

  ParkingSpot _spot({
    required CurbRules rules,
    required ParkingRegime regime,
    required List<LatLng> points,
    required String? streetName,
    required String? sideLabel,
    required _Orientation? orientation,
    required int? capacity,
    required bool isDeclared,
    required String sourceId,
    required CurbBlock? block,
  }) => ParkingSpot(
    origin: StreetRulesOrigin.openStreetMap,
    regime: regime,
    points: points,
    streetName: streetName,
    sideLabel: sideLabel,
    layout: orientation?.layout,
    capacity: capacity,
    capacitySource: capacity == null
        ? null
        : isDeclared
        ? ParkingCapacitySource.actual
        : ParkingCapacitySource.calculated,
    residentialZone: rules.zone,
    rules: rules,
    timeZoneId: timeZoneId,
    sourceId: sourceId,
    block: block,
  );

  static ParkingRegime _regime(CurbRules rules) {
    if (const {'designated', 'yes', 'only'}.contains(rules.disabled.base)) {
      return ParkingRegime.handicap;
    }
    return switch (rules.at(null).permission) {
      CurbPermission.free => ParkingRegime.gratuit,
      CurbPermission.paid => ParkingRegime.payant,
      CurbPermission.forbidden => ParkingRegime.interdit,
      CurbPermission.loadingOnly => ParkingRegime.livraison,
      CurbPermission.reserved => ParkingRegime.resident,
      CurbPermission.allowed ||
      CurbPermission.chargingOnly => ParkingRegime.autre,
    };
  }

  // ── Géométrie ────────────────────────────────────────────────────────────

  static const double _nearStreetMeters = 30;

  /// Rue la plus proche de [point], direction de la rue vers le point, et
  /// portion de cette rue qui passe devant.
  static ({String? name, double bearing, CurbBlock? block})? _nearestStreet(
    LatLng point,
    List<_Street> streets,
  ) {
    final plane = _Plane(point);
    _Street? nearest;
    var bearing = 0.0;
    var best = _nearStreetMeters;
    for (final candidate in streets) {
      for (final line in candidate.$1.lines) {
        final (distance, direction) = plane.towardOrigin(line);
        if (distance < best) {
          best = distance;
          bearing = direction;
          nearest = candidate;
        }
      }
    }
    if (nearest == null) return null;
    CurbBlock? block;
    var bestBlock = _nearStreetMeters;
    for (final candidate in nearest.$2) {
      final (distance, _) = plane.towardOrigin(candidate.points);
      if (distance < bestBlock) {
        bestBlock = distance;
        block = candidate;
      }
    }
    return (name: nearest.$1.name, bearing: bearing, block: block);
  }

  static const _sides = [
    'nord',
    'nord-est',
    'est',
    'sud-est',
    'sud',
    'sud-ouest',
    'ouest',
    'nord-ouest',
  ];

  static String _sideLabel(double bearing) =>
      'Côté ${_sides[(((bearing % 360) + 360) % 360 / 45).round() % 8]}';

  /// Petit trait posé sur un point, pour les objets sans longueur.
  static List<LatLng> _tick(LatLng point) => [
    point,
    LatLng(point.latitude + 0.00002, point.longitude),
  ];

  /// Axe d'une aire de stationnement : la ligne médiane de sa longueur.
  static ({List<LatLng> points, double length, double depth}) _axis(
    OsmFeature bay,
  ) {
    final line = bay.lines.first;
    if (line.length < 2) {
      return (points: _tick(line.first), length: 0, depth: 0);
    }
    final plane = _Plane(bay.center);
    if (!bay.isArea) {
      return (points: line, length: plane.length(line), depth: 0);
    }
    final points = [for (final point in line) plane.toMeters(point)];
    var longest = 0.0;
    var direction = (1.0, 0.0);
    for (var i = 0; i < points.length - 1; i++) {
      final dx = points[i + 1].$1 - points[i].$1;
      final dy = points[i + 1].$2 - points[i].$2;
      final length = math.sqrt(dx * dx + dy * dy);
      if (length > longest) {
        longest = length;
        direction = (dx / length, dy / length);
      }
    }
    var alongMin = double.infinity, alongMax = -double.infinity;
    var acrossMin = double.infinity, acrossMax = -double.infinity;
    for (final (x, y) in points) {
      final along = x * direction.$1 + y * direction.$2;
      final across = -x * direction.$2 + y * direction.$1;
      alongMin = math.min(alongMin, along);
      alongMax = math.max(alongMax, along);
      acrossMin = math.min(acrossMin, across);
      acrossMax = math.max(acrossMax, across);
    }
    final across = (acrossMin + acrossMax) / 2;
    LatLng at(double along) => plane.toLatLng((
      along * direction.$1 - across * direction.$2,
      along * direction.$2 + across * direction.$1,
    ));
    return (
      points: [at(alongMin), at((alongMin + alongMax) / 2), at(alongMax)],
      length: alongMax - alongMin,
      depth: acrossMax - acrossMin,
    );
  }
}

typedef _Key = (int, int);

/// Une rue et ses portions entre carrefours.
typedef _Street = (OsmFeature, List<CurbBlock>);

/// Plan local en mètres autour d'un point : exact au centimètre à l'échelle
/// d'une rue.
class _Plane {
  _Plane(this.origin)
    : _scale = math.max(1e-6, math.cos(origin.latitude * _radians));

  static const double _radians = math.pi / 180;
  static const double _earthMeters = 6371000;

  final LatLng origin;
  final double _scale;

  (double, double) toMeters(LatLng point) => (
    (point.longitude - origin.longitude) * _radians * _earthMeters * _scale,
    (point.latitude - origin.latitude) * _radians * _earthMeters,
  );

  LatLng toLatLng((double, double) point) => LatLng(
    origin.latitude + point.$2 / _earthMeters / _radians,
    origin.longitude + point.$1 / (_earthMeters * _scale) / _radians,
  );

  double length(List<LatLng> line) {
    var total = 0.0;
    var previous = toMeters(line.first);
    for (final point in line.skip(1)) {
      final current = toMeters(point);
      total += _norm(current.$1 - previous.$1, current.$2 - previous.$2);
      previous = current;
    }
    return total;
  }

  static double _norm(double x, double y) => math.sqrt(x * x + y * y);

  /// Direction générale de [line], en degrés depuis le nord.
  double bearing(List<LatLng> line) {
    final start = toMeters(line.first);
    final end = toMeters(line.last);
    return math.atan2(end.$1 - start.$1, end.$2 - start.$2) / _radians;
  }

  /// Décale [line] de [meters] vers la droite (à gauche si négatif).
  List<LatLng> offset(List<LatLng> line, double meters) {
    final points = [for (final point in line) toMeters(point)];
    return [
      for (var i = 0; i < points.length; i++)
        () {
          final before = points[math.max(0, i - 1)];
          final after = points[math.min(points.length - 1, i + 1)];
          final dx = after.$1 - before.$1;
          final dy = after.$2 - before.$2;
          final norm = _norm(dx, dy);
          if (norm == 0) return line[i];
          return toLatLng((
            points[i].$1 + dy / norm * meters,
            points[i].$2 - dx / norm * meters,
          ));
        }(),
    ];
  }

  /// Retire [start] mètres au début et [end] à la fin ; null s'il ne reste
  /// rien.
  List<LatLng>? trim(List<LatLng> line, double start, double end) {
    final total = length(line);
    if (total - start - end <= 0) return null;
    final points = [for (final point in line) toMeters(point)];
    final result = <LatLng>[];
    var walked = 0.0;
    for (var i = 0; i < points.length - 1; i++) {
      final (ax, ay) = points[i];
      final (bx, by) = points[i + 1];
      final step = _norm(bx - ax, by - ay);
      if (step == 0) continue;
      LatLng at(double distance) {
        final ratio = ((distance - walked) / step).clamp(0.0, 1.0);
        return toLatLng((ax + (bx - ax) * ratio, ay + (by - ay) * ratio));
      }

      if (result.isEmpty && walked + step >= start) result.add(at(start));
      if (result.isNotEmpty) {
        if (walked + step >= total - end) {
          result.add(at(total - end));
          break;
        }
        result.add(line[i + 1]);
      }
      walked += step;
    }
    return result.length < 2 ? null : result;
  }

  /// Distance de l'origine du plan à [line], et direction depuis la ligne
  /// vers l'origine.
  (double, double) towardOrigin(List<LatLng> line) {
    var best = double.infinity;
    var bearing = 0.0;
    var previous = toMeters(line.first);
    for (final point in line.skip(1)) {
      final current = toMeters(point);
      final dx = current.$1 - previous.$1;
      final dy = current.$2 - previous.$2;
      final squared = dx * dx + dy * dy;
      final ratio = squared == 0
          ? 0.0
          : (-(previous.$1 * dx + previous.$2 * dy) / squared).clamp(0.0, 1.0);
      final x = previous.$1 + dx * ratio;
      final y = previous.$2 + dy * ratio;
      final distance = _norm(x, y);
      if (distance < best) {
        best = distance;
        bearing = math.atan2(-x, -y) / _radians;
      }
      previous = current;
    }
    return (best, bearing);
  }
}
