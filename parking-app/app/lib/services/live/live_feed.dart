import 'package:latlong2/latlong.dart';

import '../../models/city_insights.dart';
import '../cities/city_feed.dart';
import '../cities/geo_box.dart';
import '../network_client.dart';
import '../place_context.dart';
import '../ttl_cache.dart';

/// Parkings d'une source en direct, et comment la citer.
class LiveParkings {
  const LiveParkings({required this.garages, required this.attributions});

  static const none = LiveParkings(garages: [], attributions: []);

  final List<ParkingGarage> garages;
  final List<String> attributions;
}

/// Qui publie les places libres d'une ville.
class LiveSource {
  const LiveSource({
    required this.id,
    required this.place,
    required this.provider,
    required this.license,
    required this.url,
    this.notice,
  });

  /// Court et stable : il commence l'identifiant de chaque parking.
  final String id;

  /// « Lyon », dans la langue de la ville.
  final String place;

  /// Nom à montrer près d'un relevé : « Nantes Métropole ».
  final String provider;

  /// « ODbL », « CC BY 4.0 ».
  final String license;

  /// Page des données ou de leur licence.
  final String url;

  /// Mention que la licence demande mot pour mot.
  final String? notice;

  String get credit => '$provider ($license)';
}

/// Une source en direct et la zone qu'elle couvre.
abstract class LiveFeed {
  const LiveFeed({required this.source, required this.area});

  final LiveSource source;
  final GeoBox area;

  /// Vrai si la source réunit plusieurs exploitants, qui publient parfois le
  /// même parking. Dans le registre d'une ville, deux lignes sont deux
  /// parkings, même l'un sur l'autre.
  bool get mayRepeat => false;

  Future<LiveParkings> fetch(LiveReader reader, LatLng center);
}

/// Source qui rend une ligne par parking.
class LiveRows extends LiveFeed {
  const LiveRows({
    required super.source,
    required super.area,
    required this.rows,
    required this.read,
  });

  final Future<Iterable<Json>> Function(LiveReader reader, LatLng center) rows;
  final ParkingGarage? Function(Json row, LiveSource source) read;

  @override
  Future<LiveParkings> fetch(LiveReader reader, LatLng center) async =>
      LiveParkings(
        garages: [
          for (final row in await rows(reader, center)) ?read(row, source),
        ],
        attributions: [source.credit],
      );
}

/// Lit les sources en direct, et garde ce qui ne change pas d'une minute à
/// l'autre.
class LiveReader extends CityReader {
  LiveReader(super.network, {DateTime Function()? clock})
    : _lasting = TtlCache(
        ttl: const Duration(hours: 24),
        maxEntries: 6,
        clock: clock,
      );

  /// Rayon utile autour d'une destination : on finit à pied.
  static const int radiusMeters = 1500;

  final TtlCache<String, Object?> _lasting;

  /// Les fiches (nom, adresse, hauteur) : demandées une fois par jour.
  Future<Object?> lasting(Uri uri) async {
    final key = '$uri';
    if (_lasting.get(key) case final known?) return known;
    final answer = await json(uri);
    _lasting.set(key, answer);
    return answer;
  }

  /// Jusqu'à cent parkings d'un jeu Opendatasoft autour de [center].
  Future<List<Json>> around(
    LatLng center, {
    required String host,
    required String dataset,
    required String position,
  }) async {
    final uri =
        Uri.https(host, '/api/explore/v2.1/catalog/datasets/$dataset/records', {
          'where':
              'within_distance($position, '
              "geom'POINT(${center.longitude} ${center.latitude})', "
              '${radiusMeters}m)',
          'limit': '100',
        });
    return listIn(await json(uri), 'results', uri);
  }

  /// Lignes rangées sous [field].
  static List<Json> listIn(Object? data, String field, Uri uri) =>
      switch (data) {
        Map() => CityReader.rows(data[field], uri),
        _ => throw NetworkPayloadException(
          'Le champ $field est invalide',
          uri: uri,
        ),
      };
}

/// Relevé d'un parking ; null si la source n'en dit ni l'heure ni l'état.
///
/// Un compteur dépasse parfois un peu la capacité : il vaut alors la capacité.
/// Bien au-delà, il se trompe.
LiveOccupancy? occupancyOf(
  LiveSource source,
  DateTime? asOf, {
  int? free,
  int? total,
  bool isClosed = false,
  bool isFull = false,
}) {
  final count = switch ((free, total)) {
    (final free?, final total?) when free > total =>
      free <= total * 1.1 ? total : null,
    _ => free,
  };
  if (asOf == null || (count == null && !isClosed && !isFull)) return null;
  return LiveOccupancy(
    asOf: asOf,
    provider: source.provider,
    freeSpaces: isClosed ? null : count,
    isClosed: isClosed,
    isFull: !isClosed && (isFull || count == 0),
  );
}

/// Horaires d'un parking que sa ville dit fermé jusqu'à nouvel ordre.
const closedHours = 'Mo-Su off';

/// Nombre entier publié, en chiffres ou en texte ; null s'il est négatif, ce
/// qui veut dire « pas de donnée ».
int? countOf(Object? raw) => switch (numberOf(raw)) {
  final number? when number >= 0 && number.isFinite => number.round(),
  _ => null,
};

/// Capacité publiée ; une capacité nulle veut dire « pas renseignée ».
int? capacityOf(Object? raw) => switch (countOf(raw)) {
  0 => null,
  final count => count,
};

/// Hauteur maximale en centimètres, publiée en mètres (« 2,10 m », 1.9) ou en
/// centimètres (« 190 ») ; null si elle n'a pas de sens pour une voiture.
int? heightOf(Object? raw) {
  final number = numberOf(
    textOf(raw)?.replaceAll(',', '.').replaceFirst(RegExp(r'\s*c?m$'), ''),
  );
  if (number == null) return null;
  final centimeters = (number < 10 ? number * 100 : number).round();
  return centimeters < 100 || centimeters > 600 ? null : centimeters;
}

LatLng? pointOf(Object? latitude, Object? longitude) {
  final (north, east) = (numberOf(latitude), numberOf(longitude));
  if (north == null || east == null) return null;
  if (north.abs() > 90 || east.abs() > 180) return null;
  return LatLng(north, east);
}

/// Position `{lat, lon}` d'Opendatasoft.
LatLng? spotOf(Object? raw) =>
    raw is Map ? pointOf(raw['lat'], raw['lon']) : null;

String? webPageOf(Object? raw) {
  final uri = Uri.tryParse(textOf(raw) ?? '');
  return uri != null && (uri.isScheme('https') || uri.isScheme('http'))
      ? uri.toString()
      : null;
}

/// « GARE DE L’OUEST » → « Gare de l’Ouest », « Parc Des Pins » → « Parc des
/// Pins » : un nom tout en capitales, ou sans petits mots, se lit mal.
String calmName(String name) {
  final text = name
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(RegExp(r'(\S)- '), (match) => '${match[1]} - ');
  if (text != text.toUpperCase()) {
    return text.replaceAllMapped(
      RegExp(r' (?:De|Du|Des|Et) '),
      (match) => match[0]!.toLowerCase(),
    );
  }
  return text.toLowerCase().replaceAllMapped(_word, (match) {
    final word = match[0]!;
    if (match.start > 0 && _smallWords.contains(word)) return word;
    return word[0].toUpperCase() + word.substring(1);
  });
}

final _word = RegExp(r'\p{L}[\p{L}\p{M}]*', unicode: true);

const _smallWords = {
  ...['de', 'du', 'des', 'd', 'la', 'le', 'les', 'l', 'et', 'à', 'au', 'aux'],
  ...['del', 'della', 'di', 'da', 'e', 'y', 'el', 'los', 'las', 'dels', 'i'],
  ...['van', 'der', 'den', 'und', 'am', 'an', 'im'],
};

/// Instant d'une heure murale (« 2026-12-22 22:54:18 ») du fuseau [zone],
/// quel que soit le décalage que la source y accole à tort.
DateTime? wallTimeOf(Object? raw, String zone) {
  final text = textOf(raw);
  if (text == null || text.length < 16) return null;
  final clock = text.length < 19 ? '${text.substring(0, 16)}:00' : text;
  final wall = DateTime.tryParse(
    '${clock.substring(0, 19).replaceFirst(' ', 'T')}Z',
  );
  if (wall == null) return null;
  // Le décalage lu à l'heure approchée est le bon, sauf dans l'heure d'un
  // changement d'heure : le relevé serait alors écarté comme trop vieux.
  return wall.subtract(atZone(wall, zone).timeZoneOffset);
}

/// Grille horaire, en euros : un champ par durée. Un prix absent ou nul ne
/// compte pas, et un palier plus long ne coûte jamais moins.
List<GarageRate> ratesOf(Json row, Map<String, Duration> fields) {
  final rates = <GarageRate>[];
  for (final MapEntry(key: field, value: duration) in fields.entries) {
    final price = numberOf(row[field]);
    if (price == null || price <= 0) continue;
    if (rates.isNotEmpty && price < rates.last.price) return const [];
    rates.add(GarageRate(duration, price));
  }
  return rates;
}
