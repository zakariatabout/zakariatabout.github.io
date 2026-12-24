import 'package:latlong2/latlong.dart';

import '../../models/street_source.dart';
import '../curb_rules.dart';
import '../local_plane.dart';
import 'city_feed.dart';
import 'curb_week.dart';
import 'geo_box.dart';

/// Prague : chaque emplacement des zones payantes, et les heures et le prix de
/// la section dont il fait partie.
class Prague extends CityFeed {
  const Prague();

  @override
  StreetSource get source => const StreetSource(
    id: 'prg',
    city: 'Praha',
    publisher: 'IPR Praha',
    url: 'https://geoportalpraha.cz/',
    license: 'CC BY',
    // Le nettoyage n'est annoncé que par des panneaux posés dans la rue.
    gaps: {
      StreetSourceGap.bans,
      StreetSourceGap.cleaning,
      StreetSourceGap.holidays,
    },
  );

  @override
  GeoBox get area =>
      const GeoBox(south: 49.94, west: 14.22, north: 50.18, east: 14.71);

  static const _layers =
      'https://mp.iprpraha.cz/arcgis/rest/services/Hosted/DOP_CUR_DOP_ZPS_';

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async {
    final [bays, sections] = await Future.wait([
      reader.arcgis(
        '${_layers}USEKY_P/FeatureServer/0',
        window,
        fields: const ['zps_id', 'typzony', 'tariftab', 'ps_zps'],
      ),
      reader.arcgis(
        '${_layers}PARKUSEKY_P/FeatureServer/0',
        window,
        fields: const ['code', 'tariftext'],
      ),
    ]);
    return curbsOf(bays: bays, sections: sections);
  }

  static List<CityCurb> curbsOf({
    required List<CityFeature> bays,
    required List<CityFeature> sections,
  }) {
    final tariffs = {
      for (final (fields: row, lines: _) in sections)
        row['code']: textOf(row['tariftext']),
    };
    return [
      for (final (fields: row, :lines) in bays)
        for (final (index, outline) in lines.indexed)
          ?_curb(
            '${row['zps_id']}-$index',
            _axis(outline),
            row,
            tariffs[row['tariftab']],
          ),
    ];
  }

  static CityCurb? _curb(
    String id,
    List<LatLng> points,
    Json row,
    String? tariff,
  ) {
    // « jiná regulace » : la ville ne dit pas laquelle.
    final kind = switch (row['typzony']) {
      '1' => 'rezidentní úsek',
      '2' => 'smíšený úsek',
      '3' => 'návštěvnický úsek',
      _ => null,
    };
    if (kind == null) return null;
    // Un visiteur peut payer dans toutes ces zones, et sa durée suit le genre
    // de la zone : « for one hour in the city centre or up to three hours
    // outside the centre » chez les résidents, « a maximum of 24 hours » en
    // zone mixte (parking.praha.eu). Ailleurs, seul le panneau la donne.
    final stay = switch (row['typzony']) {
      '1' when tariff != null && !tariff.contains('max.') =>
        '${row['tariftab']}'.startsWith('P1-') ? '1 hour' : '3 hours',
      '2' => '24 hours',
      _ => null,
    };
    final hours = tariff == null ? null : _hoursOf(tariff, stay);
    // Sans tarif, rien ne dit qu'un visiteur puisse payer chez les résidents.
    final usual = row['typzony'] == '1'
        ? const CurbTerm.reserved('residents')
        : const CurbTerm.paid();
    return CityCurb.of(
      [
        ...?hours,
        // Ce que la ville ne dit pas, des heures ou une durée, se lit sur
        // place.
        if (hours == null)
          const CurbTerm.free().during(kind)
        else if (stay == null)
          const CurbTerm.paid().during(kind),
      ],
      // « Outside the indicated time, parking is free and unlimited for all
      // vehicles » (parking.praha.eu).
      otherwise: hours == null ? usual : const CurbTerm.free(),
      isPriceOnly: hours != null,
      id: id,
      points: points,
      regime: hours == null ? CityCurb.regimeOf([usual]) : null,
      capacity: switch (numberOf(row['ps_zps'])?.round()) {
        final count? when count > 0 => count,
        _ => null,
      },
      isCounted: true,
      rawRules: [
        [kind, ?tariff?.replaceAll('<br/>', ' · ')].join(' · '),
      ],
    );
  }

  static const _days = ['Po', 'Út', 'St', 'Čt', 'Pá', 'So', 'Ne'];

  /// « Po-Čt 08:00-05:59 40Kč/hod (max. 180 Kč) »
  static final _line = RegExp(
    '^(${_days.join('|')})(?:-(${_days.join('|')}))? '
    r'(\d\d:\d\d)-(\d\d:\d\d) (\d+)Kč/hod(?: \(max\. (\d+) Kč\))?$',
  );

  /// Les périodes payantes d'une section ; null si l'une d'elles ne se lit
  /// pas.
  static List<CurbTerm>? _hoursOf(String tariff, String? stay) {
    final week = CurbWeek();
    for (final text in tariff.split('<br/>')) {
      final match = _line.firstMatch(text.trim());
      final from = CurbWeek.minutesOf(match?[3]);
      final last = CurbWeek.minutesOf(match?[4]);
      if (match == null || from == null || last == null) return null;
      final first = _days.indexOf(match[1]!);
      final count = (_days.indexOf(match[2] ?? match[1]!) - first) % 7 + 1;
      final days = {for (var i = 0; i < count; i++) (first + i) % 7};
      // La dernière minute est comprise : « 19:59 » dit vingt heures.
      final to = last % 60 == 0 ? last : last + 1;
      final term = CurbTerm.paid(price: _priceOf(match), stay: stay);
      if (to > from) {
        week.add(term, days: days, from: from, to: to);
      } else {
        // « Po-Pá 08:00-05:59 » : la ville ne dit pas si la nuit compte pour
        // le jour où elle commence ou pour celui où elle finit. L'app dit les
        // deux payantes.
        week
          ..add(term, days: days, from: from, to: 24 * 60)
          ..add(
            term,
            days: {...days, for (final day in days) (day + 1) % 7},
            from: 0,
            to: to,
          );
      }
    }
    return week.terms;
  }

  /// « 40 CZK /h; max 180 CZK » ; null si le plafond n'atteint pas une
  /// heure : c'est alors une durée que la ville limite ainsi.
  static String? _priceOf(RegExpMatch match) {
    final amount = int.parse(match[5]!);
    final most = int.tryParse(match[6] ?? '');
    if (amount == 0 || most != null && most < amount) return null;
    return '$amount CZK /h${most == null ? '' : '; max $most CZK'}';
  }

  /// L'axe d'un emplacement, bande étroite le long du trottoir : le milieu de
  /// ses deux bords, d'un bout à l'autre.
  static List<LatLng> _axis(List<LatLng> outline) {
    if (outline.length < 4) return outline;
    final ring = outline.sublist(1);
    final plane = LocalPlane(ring.first);
    var (start, end, longest) = (0, 0, 0.0);
    for (var i = 0; i < ring.length; i++) {
      for (var j = i + 1; j < ring.length; j++) {
        final length = plane.length([ring[i], ring[j]]);
        if (length > longest) (start, end, longest) = (i, j, length);
      }
    }
    final left = ring.sublist(start, end + 1);
    final right = [
      ...ring.sublist(end),
      ...ring.sublist(0, start + 1),
    ].reversed.toList();
    LatLng at(List<LatLng> edge, double part) =>
        plane.trim(edge, plane.length(edge) * part, 0)?.first ?? edge.last;
    return [
      for (final part in const [0.0, 0.25, 0.5, 0.75, 1.0])
        LatLng(
          (at(left, part).latitude + at(right, part).latitude) / 2,
          (at(left, part).longitude + at(right, part).longitude) / 2,
        ),
    ];
  }
}
