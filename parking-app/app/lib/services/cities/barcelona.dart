import 'package:latlong2/latlong.dart';

import '../../models/parking_spot.dart';
import '../../models/street_source.dart';
import '../curb_rules.dart';
import '../local_plane.dart';
import '../weekly_schedule.dart';
import 'city_feed.dart';
import 'geo_box.dart';

/// Barcelone décrit ses places réglementées (« AREA ») : bleues et vertes,
/// payantes ; de livraison ; de résidents.
class Barcelona extends CityFeed {
  const Barcelona();

  @override
  StreetSource get source => const StreetSource(
    id: 'bcn',
    city: 'Barcelona',
    publisher: 'Ajuntament de Barcelona',
    url:
        'https://opendata-ajuntament.barcelona.cat/data/dataset/'
        'trams-aparcament-superficie',
    license: 'CC BY 4.0',
    // Le prix dépend de l'étiquette environnementale du véhicule. La ville
    // ne publie que celui des « ECO » : le montrer tromperait les autres.
    gaps: {
      StreetSourceGap.prices,
      StreetSourceGap.cleaning,
      StreetSourceGap.bans,
    },
  );

  @override
  GeoBox get area =>
      const GeoBox(south: 41.34, west: 2.09, north: 41.47, east: 2.23);

  static const _trams = '26f6ecdd-b0ac-46c4-84f0-a312640913ca';
  static const _tarifes = '30c5d684-fd4a-4229-9ec4-101fde46e512';
  static const _horaris = '3e8b6626-e221-428c-8bec-3238fee1fe1e';

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async {
    String degrees(double value) => value.toStringAsFixed(5);
    final rows = await reader.ckan(
      'https://opendata-ajuntament.barcelona.cat/data/api/3/action',
      'SELECT t."ID_TRAM", t."TIPUS_TRAM", t."PLACES", t."ADREÇA", '
          't."LATITUD_I", t."LONGITUD_I", t."LATITUD_F", t."LONGITUD_F", '
          'p."TIPUS_FRACCIO", p."TEMPS_MAXIM", h."DESCRIPCIO", '
          'h."INCLUS_FESTIUS", h."PARQUING_SOLS_DINS_HORARI" '
          'FROM "$_trams" t '
          'LEFT JOIN "$_tarifes" p ON p."ID_TARIFA" = t."ID_TARIFA" '
          'LEFT JOIN "$_horaris" h ON h."ID_HORARI" = t."ID_HORARIO" '
          'WHERE t."LATITUD_I" BETWEEN ${degrees(window.south)} '
          'AND ${degrees(window.north)} '
          'AND t."LONGITUD_I" BETWEEN ${degrees(window.west)} '
          'AND ${degrees(window.east)}',
    );
    return curbsOf(rows);
  }

  static List<CityCurb> curbsOf(List<Json> rows) {
    final trams = <String, List<Json>>{};
    for (final row in rows) {
      if (textOf(row['ID_TRAM']) case final id?) {
        trams.putIfAbsent(id, () => []).add(row);
      }
    }
    final residents = [
      for (final row in rows)
        if (row['TIPUS_TRAM'] == 'VR' && '${row['DESCRIPCIO']}'.contains('DUM'))
          ?_line(row),
    ];
    return [
      for (final MapEntry(key: id, value: rows) in trams.entries)
        ..._tram(id, rows, residents),
    ];
  }

  /// Un tronçon est écrit en plusieurs morceaux, entre lesquels passent les
  /// garages : chacun répète le nombre de places de l'ensemble.
  static List<CityCurb> _tram(
    String id,
    List<Json> rows,
    List<List<LatLng>> residents,
  ) {
    final row = rows.first;
    final kind = row['TIPUS_TRAM'];
    final pieces = _pieces(rows);
    final (:otherwise, :terms, :unread) = _rules(
      row,
      isShared:
          kind == 'DUM' &&
          pieces.any(
            (piece) => residents.any((line) => _isBeside(piece, line)),
          ),
    );
    final places = numberOf(row['PLACES'])?.round();
    final total = pieces.fold(0.0, (sum, piece) => sum + _length(piece));
    var walked = 0.0;
    var given = 0;
    int? share(List<LatLng> piece) {
      if (places == null || total == 0) return places;
      walked += _length(piece);
      final before = given;
      given = (places * walked / total).round();
      return given - before;
    }

    return [
      for (final (index, piece) in pieces.indexed)
        CityCurb.of(
          terms,
          otherwise: otherwise,
          id: '$id-$index',
          points: piece,
          regime: kind == 'BUS'
              ? ParkingRegime.autocar
              : unread == null
              ? null
              : CityCurb.regimeOf([otherwise]),
          streetName: _street(textOf(row['ADREÇA'])),
          stretch: id,
          capacity: share(piece),
          isPriceOnly: true,
          rawRules: [?unread],
        ),
    ];
  }

  /// La règle d'un tronçon : à ses heures, puis en dehors.
  static ({CurbTerm otherwise, List<CurbTerm> terms, String? unread}) _rules(
    Json row, {
    required bool isShared,
  }) {
    final stay = numberOf(row['TIPUS_FRACCIO']) == 1
        ? textOf(row['TEMPS_MAXIM'])
        // Des minutes ou des jours, pour les livraisons et les résidents.
        : null;
    final term = switch (row['TIPUS_TRAM']) {
      'AZL' || 'VM' => CurbTerm.paid(stay: stay == null ? null : '$stay hours'),
      'DUM' => const CurbTerm.reserved('loading_only'),
      _ => null,
    };
    if (term == null) {
      return (
        otherwise: CurbTerm.reserved(
          row['TIPUS_TRAM'] == 'VR' ? 'residents' : 'other',
        ),
        terms: const [],
        unread: null,
      );
    }
    // « Stationnement seulement dans l'horaire » : ensuite, la voie sert à
    // autre chose.
    final outside = numberOf(row['PARQUING_SOLS_DINS_HORARI']) != 0
        ? const CurbTerm.forbidden()
        : isShared
        ? const CurbTerm.reserved('residents')
        : const CurbTerm.free();
    final text = textOf(row['DESCRIPCIO']);
    final hours = hoursIn(text);
    if (hours == null) {
      // Sans horaire lisible, la règle vaut à toute heure.
      return (
        otherwise: term,
        terms: [if (text != null) outside.during(text)],
        unread: text,
      );
    }
    final isEveryDay = numberOf(row['INCLUS_FESTIUS']) == 1;
    return (
      otherwise: outside,
      terms: [term.during(isEveryDay ? hours : '$hours; PH off')],
      unread: null,
    );
  }

  static const _days = {
    'dl': 'Mo',
    'dt': 'Tu',
    'dc': 'We',
    'dj': 'Th',
    'dv': 'Fr',
    'ds': 'Sa',
    'dg': 'Su',
  };

  /// « de Dl a Dv de 08:00 a 20:00, Ds de 08:00 a 14:00 » →
  /// « Mo-Fr 08:00-20:00, Sa 08:00-14:00 » ; null si le texte dit autre chose.
  static String? hoursIn(String? catalan) {
    final text = (catalan ?? '')
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(RegExp(r'[ ,-]+inclòs festius$'), '')
        .replaceAllMapped(RegExp(r'\bd[ltcjvsg]\b'), (day) => _days[day[0]]!)
        .replaceAll(' i de ', ',')
        .replaceAll('de ', '')
        .replaceAll(' a ', '-')
        // « 17:000 », une faute de frappe de la ville.
        .replaceAll(RegExp(r'(?<=:\d\d)0\b'), '');
    return WeeklySchedule.tryParse(text) == null ? null : text;
  }

  /// « 3461.- VILADOMAT, 66, C » → « VILADOMAT ».
  static String? _street(String? address) =>
      textOf(address?.replaceFirst(RegExp(r'^\d+\.-\s*'), '').split(',').first);

  static List<LatLng>? _line(Json row) {
    LatLng? point(String latitude, String longitude) =>
        switch ((numberOf(row[latitude]), numberOf(row[longitude]))) {
          (final y?, final x?) => LatLng(y, x),
          _ => null,
        };
    final start = point('LATITUD_I', 'LONGITUD_I');
    final end = point('LATITUD_F', 'LONGITUD_F');
    return start == null || end == null ? null : [start, end];
  }

  /// Les morceaux d'un tronçon, du plus long au plus court, sans ceux que la
  /// ville a dessinés deux fois.
  static List<List<LatLng>> _pieces(List<Json> rows) {
    final lines = [for (final row in rows) ?_line(row)]
      ..sort((a, b) => _length(b).compareTo(_length(a)));
    final kept = <List<LatLng>>[];
    for (final line in lines) {
      if (kept.every((other) => _distance(line, other) > 1.5)) kept.add(line);
    }
    return kept;
  }

  static double _length(List<LatLng> line) =>
      LocalPlane(line.first).length(line);

  /// Mètres du milieu de [line] à [other].
  static double _distance(List<LatLng> line, List<LatLng> other) {
    final [start, end] = line;
    final middle = LatLng(
      (start.latitude + end.latitude) / 2,
      (start.longitude + end.longitude) / 2,
    );
    return LocalPlane(middle).footOn(other).distance;
  }

  /// Une place de livraison que ses résidents reprennent ensuite est écrite
  /// deux fois, à quelques mètres près : « exclusiu resident fora horari DUM ».
  static bool _isBeside(List<LatLng> line, List<LatLng> other) =>
      _distance(line, other) < 15 || _distance(other, line) < 15;
}
