import 'package:latlong2/latlong.dart';

import '../../models/street_source.dart';
import '../curb_rules.dart';
import '../local_plane.dart';
import '../network_client.dart';
import '../street_names.dart';
import 'city_feed.dart';
import 'geo_box.dart';

/// Toulouse décrit ses rues tronçon par tronçon : combien de places, de quel
/// côté, sous quelle réglementation. Les heures payantes et les prix sont ceux
/// de ses horodateurs, ceux des zones bleues d'une liste à part.
///
/// Un tronçon suit le milieu de la rue, et la ville nomme ses côtés « pair » et
/// « impair » : ses numéros de rue disent lequel est lequel.
class Toulouse extends CityFeed {
  const Toulouse();

  static const _host = 'data.toulouse-metropole.fr';

  @override
  StreetSource get source => const StreetSource(
    id: 'tls',
    city: 'Toulouse',
    publisher: 'Toulouse Métropole',
    url:
        'https://data.toulouse-metropole.fr/explore/dataset/'
        'stationnement-sur-voierie/',
    license: 'Licence Ouverte 2.0',
    gaps: {StreetSourceGap.bans, StreetSourceGap.cleaning},
  );

  @override
  GeoBox get area =>
      const GeoBox(south: 43.48, west: 1.16, north: 43.80, east: 1.65);

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async {
    final box = window.bounds.split(',');
    final frame =
        'in_bbox(geo_point_2d,${box[1]},${box[0]},${box[3]},${box[2]})';
    final segments = await reader.opendatasoft(
      _host,
      'stationnement-sur-voierie',
      select:
          'id_seg_sta,codsti,id_reglement,zone_libelle,nb_voitures,'
          'nb_voit_pair,nb_voit_impair,neutr_nb_place,date_maj,geo_shape',
      where: "$frame and nb_voitures>0 and public='T'",
    );
    if (segments.isEmpty) return const [];
    final [numbers, meters, zones] = await Future.wait([
      reader.opendatasoft(
        _host,
        'numero-de-rue',
        select: 'numero,sti,libelle,geo_point_2d',
        where: frame,
      ),
      _optional(
        reader.opendatasoft(
          _host,
          'horodateurs',
          select:
              'id_reglementation,horaire,tarif_horaire,duree_max_sta,'
              'bareme_tarifaire',
          where: 'id_reglementation is not null',
        ),
      ),
      _optional(
        reader.opendatasoft(
          _host,
          'reglementation_visiteurs',
          select: 'nom,type,tarifs,plage_horaire',
          where: 'type is not null',
        ),
      ),
    ]);
    return curbsOf(segments, numbers, meters: meters, zones: zones);
  }

  /// Sans les horodateurs ou les zones bleues, le reste se lit encore.
  static Future<List<Json>> _optional(Future<List<Json>> rows) async {
    try {
      return await rows;
    } on NetworkException {
      return const [];
    }
  }

  /// Trottoirs que décrivent [segments] ; [numbers] : numéros de rue ;
  /// [meters] : horodateurs ; [zones] : prix des zones payantes, heures des
  /// zones bleues.
  static List<CityCurb> curbsOf(
    List<Json> segments,
    List<Json> numbers, {
    required List<Json> meters,
    required List<Json> zones,
  }) {
    final streets = <String, List<Json>>{};
    for (final number in numbers) {
      streets.putIfAbsent('${number['sti']}', () => []).add(number);
    }
    final tariffs = _tariffsOf(meters, zones);
    final hours = {
      for (final zone in zones)
        if (zone['type'] == 'Zone bleue')
          ?textOf(zone['nom']): textOf(zone['plage_horaire']),
    };
    return [
      for (final segment in segments)
        ..._sidesOf(
          segment,
          streets['${segment['codsti']}'] ?? const [],
          _rulesOf(segment, tariffs, hours),
        ),
    ];
  }

  static Iterable<CityCurb> _sidesOf(
    Json segment,
    List<Json> numbers,
    ({List<CurbTerm> terms, CurbTerm otherwise, List<String> raw})? rules,
  ) sync* {
    final id = textOf(segment['id_seg_sta']);
    final points = linesOf(
      (segment['geo_shape'] as Json?)?['geometry'],
    ).firstOrNull;
    if (id == null || points == null || points.length < 2 || rules == null) {
      return;
    }
    int count(String column) => numberOf(segment[column])?.round() ?? 0;
    final neutralized = count('neutr_nb_place');
    if (neutralized >= count('nb_voitures')) return;
    final even = _evenSideOf(points, numbers);
    if (even == null) return;
    for (final (name, places, facing) in [
      ('pair', count('nb_voit_pair'), even),
      ('impair', count('nb_voit_impair'), even + 180),
    ]) {
      // Ni pair ni impair : la ville compte les places sans dire de quel côté.
      if (places == 0) continue;
      yield CityCurb.of(
        rules.terms,
        otherwise: rules.otherwise,
        rawRules: rules.raw,
        id: '$id:$name',
        points: points,
        facing: facing,
        streetName: switch (textOf(numbers.first['libelle'])) {
          final name? => prettyStreetName(name),
          null => null,
        },
        // Une terrasse ou un chantier en prend, d'un côté que la ville tait.
        capacity: neutralized > 0 ? null : places,
        isCounted: neutralized <= 0,
        updatedAt: _dayOf(segment['date_maj']),
      );
    }
  }

  /// Direction du trottoir des numéros pairs, en degrés ; null si les numéros
  /// ne tranchent pas.
  static double? _evenSideOf(List<LatLng> points, List<Json> numbers) {
    var right = 0;
    var left = 0;
    for (final row in numbers) {
      final number = numberOf(row['numero'])?.round() ?? 0;
      if (row['geo_point_2d'] case {
        'lat': final num y,
        'lon': final num x,
      } when number > 0) {
        final plane = LocalPlane(LatLng(y.toDouble(), x.toDouble()));
        final foot = plane.footOn(points);
        // Au-delà des bouts, le numéro est celui d'un autre tronçon.
        final isBeside =
            foot.distance < 40 &&
            foot.along > 0 &&
            foot.along < plane.length(points);
        if (!isBeside) continue;
        foot.isRight == number.isEven ? right++ : left++;
      }
    }
    if (right + left < 2) return null;
    final heading = LocalPlane(points.first).bearing(points);
    return switch (right / (right + left)) {
      >= 0.9 => heading + 90,
      <= 0.1 => heading - 90,
      _ => null,
    };
  }

  /// Règle des horodateurs, par réglementation ; aucune si deux d'entre eux se
  /// contredisent.
  static Map<String, CurbTerm> _tariffsOf(List<Json> meters, List<Json> zones) {
    final prices = <String, Set<String?>>{};
    for (final zone in zones) {
      prices
          .putIfAbsent('${zone['type']}', () => {})
          .add(tiersIn(textOf(zone['tarifs'])));
    }
    final tariffs = <String, Set<CurbTerm?>>{};
    for (final meter in meters) {
      final code = textOf(meter['id_reglementation']);
      if (code == null || code == '0') continue;
      final tiers = prices[_zoneOf[meter['bareme_tarifaire']]] ?? const {};
      tariffs
          .putIfAbsent(code, () => {})
          .add(_tariffOf(meter, tiers.length == 1 ? tiers.single : null));
    }
    return {
      for (final MapEntry(key: code, value: terms) in tariffs.entries)
        if (terms.length == 1) code: ?terms.single,
    };
  }

  /// Zone dont la ville publie les prix, par barème d'horodateur.
  static const _zoneOf = {
    'CV': 'Zone Centre-Ville',
    'FG': 'Zone Faubourgs',
    'F_COM': 'Faubourgs commerçants',
    'CCV': 'Zone Moyenne Durée',
  };

  static final _tier = RegExp(r'^(\d) ?h(?:eure)? ?= ?(\d+(?:\.\d+)?) ?€$');
  static final _raise = RegExp(
    r"^de \d ?h? à \d ?h(?:\d\d)? ?= ?majoration tarifaire jusqu'à (\d+) ?€$",
  );

  /// « 1heure=1€, 2h=2€, 3h=4€, de 3 à 5h= majoration tarifaire jusqu'à 30€ »
  /// → « 1 h €1.00; 2 h €2.00; 3 h €4.00; max €30.00 » ; null si le texte dit
  /// autre chose.
  static String? tiersIn(String? text) {
    String euros(String amount) =>
        '€${double.parse(amount).toStringAsFixed(2)}';
    final terms = [
      for (final part in (text ?? '').split(', '))
        if (part == 'une 1/2 heure gratuite par demi-journée')
          '30 minutes free'
        else if (_tier.firstMatch(part) case final match?)
          '${match[1]} h ${euros(match[2]!)}'
        else if (_raise.firstMatch(part) case final match?)
          'max ${euros(match[1]!)}'
        else
          null,
    ];
    return terms.contains(null) ? null : terms.join('; ');
  }

  static final _opening = RegExp(r'^(\d{1,2})H-(\d{1,2})H$');

  /// « 9H-19H », « 1.00€ », « 5h ». Les jours sont les mêmes pour toutes les
  /// zones de la ville : « du lundi au samedi, sauf dimanches et jours fériés ».
  static CurbTerm? _tariffOf(Json meter, String? tiers) {
    final hours = _opening.firstMatch(textOf(meter['horaire']) ?? '');
    if (hours == null) return null;
    final price = numberOf(textOf(meter['tarif_horaire'])?.replaceAll('€', ''));
    // Le prix monte avec la durée. Sans les paliers de la zone, ou s'ils
    // contredisent l'horodateur, seule la première heure est sûre.
    final first = price == null ? null : '1 h €${price.toStringAsFixed(2)}';
    final steps = tiers != null && tiers.split('; ').contains(first)
        ? tiers
        : first;
    return CurbTerm.paid(
      price: price == null || price <= 0
          ? null
          : '${hourly('€', price)}; $steps',
      stay: _stayOf(textOf(meter['duree_max_sta'])),
    ).during(
      'Mo-Sa ${hours[1]!.padLeft(2, '0')}:00-${hours[2]!.padLeft(2, '0')}:00'
      '; PH[FR] off',
    );
  }

  /// « 2h30 » → « 150 minutes ».
  static String? _stayOf(String? text) {
    final match = RegExp(r'^(\d{1,2})h(\d{2})?$').firstMatch(text ?? '');
    if (match == null) return null;
    final minutes = int.parse(match[1]!) * 60 + int.parse(match[2] ?? '0');
    return minutes == 0 ? null : '$minutes minutes';
  }

  static ({List<CurbTerm> terms, CurbTerm otherwise, List<String> raw})?
  _rulesOf(
    Json segment,
    Map<String, CurbTerm> tariffs,
    Map<String, String?> discs,
  ) {
    final code = textOf(segment['id_reglement']);
    const free = CurbTerm.free();
    if (code == '0') return (terms: const [], otherwise: free, raw: const []);
    // « Résidant 24h/24 » ou « de 18h à 9h » : quand l'abonnement vaut. Les
    // autres paient les mêmes heures partout.
    if (tariffs[code] case final paid?) {
      return (terms: [paid], otherwise: free, raw: const []);
    }
    if (code == null || !RegExp(r'^6\d\d$').hasMatch(code)) return null;
    final text = discs[textOf(segment['zone_libelle'])];
    if (_discOf(text) case final disc?) {
      return (terms: [disc], otherwise: free, raw: const []);
    }
    final sign = text ?? 'Zone bleue';
    return (
      terms: [CurbTerm.forbidden(when: sign)],
      otherwise: CurbTerm.free(stay: _stayOf(_stay.firstMatch(sign)?[1])),
      raw: [sign],
    );
  }

  static final _stay = RegExp(r'durée maximale : (\d{1,2}h\d{0,2})$');

  static final _disc = RegExp(
    '^(du lundi au samedi|du lundi au vendredi|tous les jours)'
    r'( sauf jours fériés)? : (\d{1,2}h(?:\d\d)?-\d{1,2}h(?:\d\d)?)'
    r'(?: et (\d{1,2}h(?:\d\d)?-\d{1,2}h(?:\d\d)?))?, durée maximale : ',
    caseSensitive: false,
  );

  /// « Du lundi au samedi : 9h-12h et 14h-19h, durée maximale : 1h30 » ; null
  /// si la phrase est tournée autrement.
  static CurbTerm? _discOf(String? text) {
    final match = _disc.firstMatch(text ?? '');
    final stay = _stayOf(_stay.firstMatch(text ?? '')?[1]);
    if (match == null || stay == null) return null;
    final days = switch (match[1]!.toLowerCase()) {
      'du lundi au samedi' => 'Mo-Sa',
      'du lundi au vendredi' => 'Mo-Fr',
      _ => 'Mo-Su',
    };
    final hours = [
      for (final span in [match[3]!, ?match[4]])
        span.split('-').map(_clockOf).join('-'),
    ].join(',');
    return CurbTerm.free(
      stay: stay,
    ).during('$days $hours${match[2] == null ? '' : '; PH[FR] off'}');
  }

  /// « 8h30 » → « 08:30 ».
  static String _clockOf(String text) {
    final [hour, minute] = text.split('h');
    return '${hour.padLeft(2, '0')}:${minute.padRight(2, '0')}';
  }

  /// « 2023-10-27+02:00 » : un jour, et le fuseau de Paris.
  static DateTime? _dayOf(Object? raw) =>
      DateTime.tryParse((textOf(raw) ?? '').split('+').first);
}
