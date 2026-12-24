import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../models/osm_area.dart';
import '../../models/parking_spot.dart';
import '../../models/street_segment.dart';
import '../../models/street_source.dart';
import '../local_plane.dart';
import '../osm_curb_parser.dart';
import '../text_fold.dart';
import 'city_feed.dart';
import 'geo_box.dart';

/// Range ce que publient les villes dans les rues d'OpenStreetMap : quelle rue,
/// quel côté, quel pâté de maisons.
///
/// Fonctions pures. Une ville donne des bouts de trottoir ; sans les rues, on
/// ne saurait ni les conseiller ensemble, ni dire de quel côté se garer.
class CityStreets {
  CityStreets(OsmArea? area, {this.timeZoneId})
    : _blocks = [
        if (area != null)
          for (final (street, blocks) in OsmCurbParser.blocksOf(area))
            if ((street.tags['tunnel'] ?? 'no') == 'no')
              for (final block in blocks)
                _Block(
                  street.name,
                  block,
                  curbOffset: OsmCurbParser.curbOffset(street.tags),
                ),
      ];

  final List<_Block> _blocks;

  /// Fuseau du lieu, recopié sur chaque emplacement.
  final String? timeZoneId;

  /// Du milieu de la rue au trottoir, avenues comprises.
  static const double _reachMeters = 25;

  /// Handicap d'une rue qui ne porte pas le nom donné par la ville.
  static const double _otherNameMeters = 12;

  /// Un trottoir « jusqu'au carrefour » qui commence à moins de cela d'un
  /// carrefour l'avait déjà passé : il ne vaut pas pour le pâté suivant.
  static const double _justCrossedMeters = 12;

  /// En deçà, un tracé est trop court pour avoir une direction.
  static const double _directedMeters = 6;

  /// Deux bouts de trottoir se suivent si rien ne les sépare, pas même une
  /// entrée de garage.
  static const double _touchMeters = 1.5;

  /// Emplacements publiés par [source], un par bout de trottoir continu où la
  /// règle ne change pas.
  List<ParkingSpot> spotsOf(StreetSource source, Iterable<CityCurb> curbs) {
    final alone = <_Placed>[];
    final rows = <Object, List<_Placed>>{};
    for (final curb in curbs) {
      final placed = _place(curb);
      final side = placed.side;
      final isLine = curb.points.length > 1 || curb.facing != null;
      if (side == null || curb.spaces.isNotEmpty || !isLine) {
        alone.add(placed);
        continue;
      }
      final row = (
        side.block.block.id,
        side.isRight,
        identityHashCode(curb.rules),
        curb.regime,
        curb.layout,
      );
      rows.putIfAbsent(row, () => []).add(placed);
    }
    return [
      for (final placed in alone) _spot(source, [placed]),
      for (final row in rows.values)
        for (final run in _runs(row))
          if (_isRoomy(run)) _spot(source, run),
    ];
  }

  /// Faux si aucune voiture n'y tient : un bout de trottoir entre deux portes,
  /// ou trop près d'un carrefour.
  static bool _isRoomy(List<_Placed> run) => run.first.curb.facing != null
      ? OsmCurbParser.placesOn(_lengthOf(run)) > 0
      : run.first.curb.regime == ParkingRegime.interdit ||
            run.any((placed) => placed.curb.capacity != 0);

  static double _lengthOf(List<_Placed> run) =>
      run.map((placed) => placed.side!.end).reduce(math.max) -
      run.first.side!.start;

  /// Places d'une rangée ; celles que la ville ne compte pas se déduisent de
  /// sa longueur, si on la connaît.
  static int? _placesOf(List<_Placed> run) {
    final curb = run.first.curb;
    final counts = [for (final placed in run) ?placed.curb.capacity];
    if (counts.length == run.length) {
      return counts.reduce((sum, count) => sum + count);
    }
    return curb.facing == null || run.first.side == null
        ? null
        : OsmCurbParser.placesOn(_lengthOf(run), layout: curb.layout);
  }

  /// Emplacements relevés par les contributeurs que les villes ne décrivent
  /// pas déjà.
  ///
  /// [described] : les cadres où l'une d'elles publie tout. Un trottoir dont
  /// elle ne dit rien y est privé, ou n'est pas une place ; plus loin, elle en
  /// sait plus que la carte, et n'a pas été interrogée.
  List<ParkingSpot> withoutPublished(
    Iterable<ParkingSpot> mapped,
    Iterable<ParkingSpot> published, {
    Iterable<GeoBox> described = const [],
  }) {
    final places = <(String, bool), int>{};
    for (final spot in published) {
      final side = _sideOf(spot);
      if (side == null) continue;
      // Une source partielle ne décrit que ses places : à partir de deux,
      // c'est le trottoir ; une seule est celle du coin.
      final weight = spot.source!.isComplete ? 2 : spot.capacity ?? 1;
      places.update(side, (count) => count + weight, ifAbsent: () => weight);
    }
    bool isUseful(ParkingSpot spot) =>
        described.isEmpty ||
        spot.regime != ParkingRegime.interdit &&
            described.any((window) => window.contains(spot.anchor));
    return [
      for (final spot in mapped)
        if ((places[_sideOf(spot)] ?? 0) < 2 && isUseful(spot)) spot,
    ];
  }

  static (String, bool)? _sideOf(ParkingSpot spot) {
    final block = spot.block;
    return block == null || block.points.length < 2
        ? null
        : (block.id, LocalPlane(spot.anchor).footOn(block.points).isRight);
  }

  _Placed _place(CityCurb curb) {
    final points = curb.points;
    final middle = StreetSegment(
      id: 0,
      name: '',
      highwayType: '',
      points: points,
    ).midpoint;
    final plane = LocalPlane(middle);
    final facing = curb.facing;
    // Un tracé posé au jugé, d'une chaussée à l'autre, n'a pas la direction de
    // la rue ; le côté que dit la ville, si, à quelques degrés près.
    final (double? heading, double parallel) = facing != null
        ? (facing + 90, 0.5)
        : plane.length(points) >= _directedMeters
        ? (plane.bearing(points), 0.8)
        : (null, 0);
    final name = _word(curb.streetName);
    _Block? nearest;
    LineFoot? foot;
    // Sans position de part et d'autre de la rue, la distance ne départage
    // pas : le handicap d'un autre nom n'écarte personne.
    var best = facing == null ? _reachMeters : double.infinity;
    for (final block in _blocks) {
      if (!block.isNear(middle)) continue;
      final candidate = block.footFrom(plane);
      if (candidate.distance >= _reachMeters) continue;
      if (heading != null &&
          _cosine(heading - candidate.heading).abs() < parallel) {
        continue;
      }
      final isNamesake =
          name == null || block.word == null || block.word == name;
      // Une avenue à deux chaussées : celle du côté que dit la ville.
      final aside = facing == null
          ? 1.0
          : 1 + _cosine(candidate.bearing - facing);
      final cost =
          candidate.distance * aside + (isNamesake ? 0 : _otherNameMeters);
      if (cost >= best) continue;
      best = cost;
      nearest = block;
      foot = candidate;
    }
    if (nearest == null || foot == null) return _Placed(curb, null);
    final line = nearest.block.points;
    double along(LatLng point) => LocalPlane(point).footOn(line).along;
    final isRight = facing == null
        ? foot.isRight
        : _cosine(facing - foot.heading - 90) > 0;
    final first = along(points.first);
    final last = along(points.last);
    final end = plane.length(line);
    return _Placed(
      curb,
      _Side(
        block: nearest,
        bearing: facing == null
            ? foot.bearing
            : foot.heading + (isRight ? 90 : -90),
        isRight: isRight,
        first: curb.extent == CurbExtent.wholeBlock ? 0 : first,
        last: switch (curb.extent) {
          CurbExtent.asDrawn => last,
          CurbExtent.toBlockEnd when last < first =>
            end - first < _justCrossedMeters ? first : 0,
          CurbExtent.toBlockEnd => first < _justCrossedMeters ? first : end,
          CurbExtent.wholeBlock => end,
        },
      ),
    );
  }

  static double _cosine(double degrees) => math.cos(degrees * math.pi / 180);

  /// Coupe une rangée partout où deux bouts ne se touchent pas.
  static List<List<_Placed>> _runs(List<_Placed> row) {
    final sorted = [...row]
      ..sort((a, b) => a.side!.start.compareTo(b.side!.start));
    final runs = <List<_Placed>>[];
    var end = double.negativeInfinity;
    for (final placed in sorted) {
      final side = placed.side!;
      if (runs.isEmpty || side.start - end > _touchMeters) {
        runs.add([placed]);
      } else {
        runs.last.add(placed);
      }
      end = math.max(end, side.end);
    }
    return runs;
  }

  ParkingSpot _spot(StreetSource source, List<_Placed> run) {
    final curb = run.first.curb;
    final side = run.first.side;
    final points = curb.facing != null && side != null
        ? _besideStreet(run)
        : [
            for (final placed in run)
              ...(placed.side?.isBackward ?? false)
                  ? placed.curb.points.reversed
                  : placed.curb.points,
          ];
    final published = curb.streetName;
    final mapped =
        side?.block.street ??
        (published == null ? null : _namesake(published, points.first));
    return ParkingSpot(
      origin: StreetRulesOrigin.city,
      source: source,
      regime: curb.regime,
      points: points.length > 1
          ? points
          : [
              points.first,
              LatLng(points.first.latitude + 0.00002, points.first.longitude),
            ],
      streetName: switch (published) {
        null => mapped,
        _ when mapped != null && _word(published) == _word(mapped) => mapped,
        _ when published == published.toUpperCase() => titled(published),
        _ => published,
      },
      houseNumber: curb.houseNumber,
      sideLabel: side == null ? null : curbSideLabel(side.bearing),
      layout: curb.layout,
      capacity: _placesOf(run),
      capacitySource: curb.isCounted
          ? ParkingCapacitySource.actual
          : ParkingCapacitySource.calculated,
      residentialZone: curb.rules.zone,
      rules: curb.rules,
      timeZoneId: timeZoneId,
      sourceId: '${source.id}:${curb.id}',
      sourceUpdatedAt: curb.updatedAt,
      spaces: curb.spaces,
      occupancyAsOf: curb.occupancyAsOf,
      block:
          side?.block.block ??
          switch (curb.stretch) {
            final stretch? => CurbBlock(
              id: '${source.id}:$stretch',
              points: points,
            ),
            null => null,
          },
    );
  }

  /// Tracé d'une rangée dont la ville ne donne que le côté : la rue, décalée
  /// jusqu'aux voitures garées.
  static List<LatLng> _besideStreet(List<_Placed> run) {
    final side = run.first.side!;
    final line = side.block.block.points;
    final plane = LocalPlane(line.first);
    final end = side.start + _lengthOf(run);
    final offset = side.block.curbOffset;
    return plane.offset(
      plane.trim(line, side.start, plane.length(line) - end) ?? line,
      side.isRight ? offset : -offset,
    );
  }

  /// Nom, tel que la carte l'écrit, de la rue que la ville appelle
  /// [published] : pour une place d'angle, qui n'est le long d'aucune.
  String? _namesake(String published, LatLng near) {
    Set<String> spoken(String name) =>
        foldedWords(name).toSet().difference(_common);
    final wanted = spoken(published);
    if (wanted.isEmpty) return null;
    final plane = LocalPlane(near);
    String? found;
    var best = (extra: 9, distance: double.infinity);
    for (final block in _blocks) {
      if (block.word != _word(published)) continue;
      final words = spoken(block.street!);
      if (!words.containsAll(wanted)) continue;
      // « Ronda de Sant Antoni » plutôt que « Carrer de Sant Antoni Abat ».
      final extra = words.length - wanted.length;
      if (extra > best.extra) continue;
      final distance = block.footFrom(plane).distance;
      if (extra == best.extra && distance >= best.distance) continue;
      best = (extra: extra, distance: distance);
      found = block.street;
    }
    return found;
  }

  /// Premier mot qui distingue une rue, sans accent : « pine » pour « PINE
  /// ST » comme pour « Pine Street », « villarroel » pour « Carrer de
  /// Villarroel ». À défaut, son premier mot : « e » pour « E ST NW ».
  static String? _word(String? street) {
    final words = foldedWords(street ?? '');
    return words.where((word) => !_common.contains(word)).firstOrNull ??
        words.firstOrNull;
  }

  /// Sorte de voie, direction, article : ce que chaque ville abrège ou tait.
  static const _common = {
    ...['the', 'street', 'st', 'road', 'rd', 'avenue', 'ave', 'av', 'saint'],
    ...['rue', 'boulevard', 'bd', 'place', 'pl', 'quai', 'cours', 'chemin'],
    ...['allee', 'allees', 'impasse', 'de', 'du', 'des', 'la', 'le', 'les'],
    ...['calle', 'carrer', 'avinguda', 'avenida', 'passeig', 'paseo', 'placa'],
    ...['plaza', 'via', 'viale', 'piazza', 'corso', 'del', 'dels', 'della'],
    ...['ronda', 'rambla', 'gran', 'travessera', 'passatge'],
    ...['north', 'south', 'east', 'west', 'n', 's', 'e', 'w', 'd', 'l'],
    ...['northwest', 'northeast', 'southwest', 'southeast'],
    ...['nw', 'ne', 'sw', 'se'],
  };
}

/// Portion de rue, avec de quoi l'écarter vite.
class _Block {
  _Block(this.street, this.block, {required this.curbOffset})
    : word = CityStreets._word(street) {
    for (final point in block.points) {
      _south = math.min(_south, point.latitude);
      _north = math.max(_north, point.latitude);
      _west = math.min(_west, point.longitude);
      _east = math.max(_east, point.longitude);
    }
  }

  final String? street;
  final String? word;
  final CurbBlock block;

  /// Mètres du milieu de la rue aux voitures garées.
  final double curbOffset;

  double _south = 90, _north = -90, _west = 180, _east = -180;

  /// Un peu plus que la portée, jusqu'au 70e parallèle.
  static const double _marginDegrees = 0.0003;

  bool isNear(LatLng point) =>
      block.points.length > 1 &&
      point.latitude > _south - _marginDegrees &&
      point.latitude < _north + _marginDegrees &&
      point.longitude > _west - _marginDegrees * 3 &&
      point.longitude < _east + _marginDegrees * 3;

  LineFoot footFrom(LocalPlane plane) => plane.footOn(block.points);
}

/// Trottoir d'une portion de rue.
class _Side {
  const _Side({
    required this.block,
    required this.bearing,
    required this.isRight,
    required this.first,
    required this.last,
  });

  final _Block block;

  /// Direction de la rue vers le trottoir.
  final double bearing;
  final bool isRight;

  /// Mètres depuis le début de la portion, aux deux bouts du tracé.
  final double first;
  final double last;

  double get start => math.min(first, last);
  double get end => math.max(first, last);

  /// Vrai si la ville a dessiné le trottoir dans l'autre sens que la rue.
  bool get isBackward => last < first;
}

class _Placed {
  const _Placed(this.curb, this.side);

  final CityCurb curb;

  /// Où il se trouve ; null si aucune rue connue ne passe devant.
  final _Side? side;
}
