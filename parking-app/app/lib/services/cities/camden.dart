import 'dart:convert';

import 'package:latlong2/latlong.dart';

import '../../models/parking_spot.dart';
import '../../models/street_source.dart';
import '../curb_rules.dart';
import '../local_plane.dart';
import '../weekly_schedule.dart';
import 'city_feed.dart';
import 'geo_box.dart';

/// Camden, au centre de Londres, décrit chaque emplacement marqué au sol : à
/// qui il sert, à quelles heures, combien de temps.
class Camden extends CityFeed {
  const Camden();

  @override
  StreetSource get source => const StreetSource(
    id: 'camden',
    city: 'London',
    publisher: 'London Borough of Camden',
    url: 'https://opendata.camden.gov.uk/d/7hiv-3r9k',
    license: 'OGL v3.0',
    notice:
        'Contains public sector information licensed under the Open '
        'Government Licence v3.0.',
    // Le prix dépend du véhicule : électrique, essence, diesel, émissions.
    gaps: {StreetSourceGap.prices, StreetSourceGap.bans},
  );

  @override
  GeoBox get area =>
      const GeoBox(south: 51.510, west: -0.215, north: 51.575, east: -0.103);

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async {
    final box = [
      for (final edge in [window.north, window.west, window.south, window.east])
        edge.toStringAsFixed(5),
    ].join(',');
    final rows = await reader.socrata(
      'opendata.camden.gov.uk',
      '7hiv-3r9k',
      select:
          'unique_identifier,restriction_type,parking_spaces,'
          'times_of_operation,maximum_stay,road_name,'
          'controlled_parking_zone,epsg_4326_geojson_geometry',
      where: 'within_box(location,$box)',
    );
    return curbsOf(rows);
  }

  static List<CityCurb> curbsOf(List<Json> rows) => [
    for (final row in rows) ?_bay(row),
  ];

  static CityCurb? _bay(Json row) {
    final id = textOf(row['unique_identifier']);
    final points = _kerb(row['epsg_4326_geojson_geometry']);
    if (id == null || points == null) return null;
    final (:term, :isOpenLater, :regime) = _use(row);
    final text = textOf(row['times_of_operation']);
    final hours = isOpenLater ? hoursIn(text) : null;
    final isAlways = text == null || text.toLowerCase() == 'at any time';
    // Sans horaire sûr, la règle vaut à toute heure ; le panneau dira le reste.
    final unread = isAlways || hours != null ? null : text;
    return CityCurb.of(
      [
        if (unread != null) const CurbTerm.free().during(unread),
        // « Bank holidays : do parking restrictions apply? No. »
        if (!isAlways && hours != null) term.during('$hours; PH off'),
      ],
      otherwise: isAlways || hours == null ? term : const CurbTerm.free(),
      id: id,
      points: points,
      regime: regime ?? CityCurb.regimeOf([term]),
      streetName: textOf(row['road_name']),
      capacity: numberOf(row['parking_spaces'])?.round(),
      isPriceOnly: true,
      zone: textOf(row['controlled_parking_zone']),
      rawRules: [?unread],
    );
  }

  /// À qui sert un emplacement à ses heures.
  ///
  /// `isOpenLater` : ensuite, il est « available to anyone, free of charge »
  /// (Camden, « Business parking guide »). La ville ne l'écrit que des places
  /// payantes et à permis : pas des livraisons, ni des taxis.
  static ({CurbTerm term, bool isOpenLater, ParkingRegime? regime}) _use(
    Json row,
  ) {
    final stay = switch (textOf(row['maximum_stay'])) {
      'N/A' => null,
      final text => text,
    };
    ({CurbTerm term, bool isOpenLater, ParkingRegime? regime}) reserved(
      String use, [
      ParkingRegime? regime,
    ]) => (term: CurbTerm.reserved(use), isOpenLater: false, regime: regime);

    final type = textOf(row['restriction_type'])?.toLowerCase() ?? '';
    return switch (type) {
      'paid-for' ||
      'paid-for / permit holders' ||
      'paid-for / resident permit holders' => (
        term: CurbTerm.paid(stay: stay),
        isOpenLater: true,
        regime: null,
      ),
      'permit holders only' => (
        term: const CurbTerm.reserved('permit'),
        isOpenLater: true,
        regime: null,
      ),
      'resident permit holders only' => (
        term: const CurbTerm.reserved('residents'),
        isOpenLater: true,
        regime: null,
      ),
      'free' => (
        term: CurbTerm.free(stay: stay),
        isOpenLater: false,
        regime: null,
      ),
      'paid-for (solo motorcycles only)' => (
        term: CurbTerm.paid(stay: stay),
        isOpenLater: true,
        regime: ParkingRegime.moto,
      ),
      'solo motorcycles' => (
        term: CurbTerm.allowed(stay: stay),
        isOpenLater: false,
        regime: ParkingRegime.moto,
      ),
      'disabled (blue badge)' => reserved('disabled', ParkingRegime.handicap),
      // La place d'une seule personne, ou celle d'un permis de Camden : la
      // carte européenne n'y donne pas droit.
      'disabled (dedicated)' || 'disabled (green permit)' => reserved('permit'),
      'permit holders ev charging only' => reserved('permit'),
      'electric vehicle recharging' => reserved(
        'charging_only',
        ParkingRegime.autre,
      ),
      'car club' => reserved('car_sharing'),
      'taxi rank' => reserved('taxi', ParkingRegime.taxi),
      'cycle hire' ||
      'dockless bike hire' ||
      'free (bicycles)' => reserved('other', ParkingRegime.velo),
      'free (buses)' ||
      'paid-for (buses)' => reserved('bus_stop', ParkingRegime.autocar),
      // Partagé avec des livraisons, sans que l'on sache à quelles heures.
      _ when type.contains('loading') => reserved('loading_only'),
      _ => reserved('other'),
    };
  }

  /// « mon-fri 08:30-23:00 & sat-sun at any time » →
  /// « Mo-Fr 08:30-23:00,Sa-Su 00:00-24:00 » ; null si le texte dit autre
  /// chose.
  static String? hoursIn(String? english) {
    final text = (english ?? '')
        .toLowerCase()
        .replaceAll('at any time', '00:00-24:00')
        .replaceAllMapped(
          RegExp(r'\b(mon|tue|wed|thu|fri|sat|sun)[a-z]*'),
          (day) => titled(day[1]!.substring(0, 2)),
        )
        .replaceAll(RegExp(r'\s*(?:,|&|\band\b)\s*'), ',')
        .replaceAll(RegExp(r'\s*-\s*'), '-');
    return WeeklySchedule.tryParse(text) == null ? null : text;
  }

  /// Le côté long d'un emplacement. La ville dessine son contour, ouvert sur
  /// le trottoir, et un trait de plus par place en épi.
  static List<LatLng>? _kerb(Object? geometry) {
    final lines = linesOf(_decoded(geometry));
    if (lines.isEmpty) return null;
    if (lines case [final outline]) {
      return outline.length > 3
          ? outline.sublist(1, outline.length - 1)
          : outline;
    }
    final middles = [
      for (final line in lines)
        LatLng(
          (line.first.latitude + line.last.latitude) / 2,
          (line.first.longitude + line.last.longitude) / 2,
        ),
    ];
    final plane = LocalPlane(middles.first);
    LatLng farthest(LatLng from) => middles.reduce(
      (a, b) => plane.length([from, b]) > plane.length([from, a]) ? b : a,
    );
    final start = farthest(middles.first);
    return [start, farthest(start)];
  }

  /// Le tracé est écrit en texte.
  static Object? _decoded(Object? geometry) {
    try {
      return geometry is String ? jsonDecode(geometry) : geometry;
    } on FormatException {
      return null;
    }
  }
}
