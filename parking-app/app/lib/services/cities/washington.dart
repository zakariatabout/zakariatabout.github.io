import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../models/street_source.dart';
import '../curb_rules.dart';
import 'city_feed.dart';
import 'curb_week.dart';
import 'geo_box.dart';

/// Jours (0 pour lundi) et minutes depuis minuit.
typedef _Slot = ({Set<int> days, int from, int to, CurbTerm term});

/// Côtés de rue payants de Washington : heures, durée et tarif.
///
/// La ville décrit aussi les autres côtés de rue, par un code qu'elle
/// n'explique pas : l'app n'en dit rien.
class Washington extends CityFeed {
  const Washington();

  @override
  StreetSource get source => const StreetSource(
    id: 'dc',
    city: 'Washington',
    publisher: 'DDOT',
    url:
        'https://www.arcgis.com/home/item.html?id=4329fa3d576f43ca9085a0e4a7ea6d10',
    license: 'CC BY 4.0',
    notice: 'District Department of Transportation.',
    gaps: {
      StreetSourceGap.cleaning,
      StreetSourceGap.bans,
      StreetSourceGap.holidays,
    },
  );

  @override
  GeoBox get area =>
      const GeoBox(south: 38.790, west: -77.120, north: 38.996, east: -76.909);

  static const _paid = 1;

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async =>
      curbsOf(
        await reader.arcgis(
          'https://maps2.dcgis.dc.gov/dcgis/rest/services/DCGIS_DATA/'
          'Transportation_Parking_WebMercator/MapServer/0',
          window,
          where: 'PRK_POL=$_paid',
          fields: const [
            'GLOBALID',
            'BLOCK_ADDRESS',
            'BLOCK_SIDE',
            'PARKING_SPACES',
            'PTP_POLICY_DESC',
          ],
        ),
      );

  /// La ville trace les deux côtés d'une rue à trois mètres de son milieu, quelle
  /// que soit sa largeur : l'app place le trottoir d'après ce côté.
  static const _facing = {'N': 0.0, 'E': 90.0, 'S': 180.0, 'W': 270.0};

  static List<CityCurb> curbsOf(List<CityFeature> faces) => [
    for (final (:fields, :lines) in faces) ..._curbs(fields, lines),
  ];

  static Iterable<CityCurb> _curbs(
    Json fields,
    List<List<LatLng>> lines,
  ) sync* {
    final id = textOf(fields['GLOBALID']);
    if (id == null) return;
    final block = textOf(fields['BLOCK_ADDRESS']);
    final text = textOf(fields['PTP_POLICY_DESC']);
    final slots = _slots(text);
    final week = CurbWeek();
    for (final (:days, :from, :to, :term) in [
      ...?slots,
      if (slots != null) ..._silences(slots),
    ]) {
      week.add(term, days: days, from: from, to: to);
    }
    // Soirs de match, fautes de frappe : payant, sans heure ni prix.
    if (slots == null && text != null) {
      week.addUnread(const CurbTerm.forbidden(), text);
    }
    // Un côté de rue coupé par un carrefour a deux morceaux ; la ville y joint
    // parfois un tracé sans longueur.
    final pieces = lines.where((points) => points.toSet().length > 1).toList();
    for (final (index, points) in pieces.indexed) {
      yield CityCurb.of(
        week.terms,
        id: index == 0 ? id : '$id-$index',
        points: points,
        facing: _facing[textOf(fields['BLOCK_SIDE'])],
        otherwise: slots == null
            ? const CurbTerm.paid()
            : const CurbTerm.free(),
        isPriceOnly: true,
        // « 2000 R ST NW » : la rue, et sa portion.
        streetName: block?.replaceFirst(RegExp(r'^\d+ '), ''),
        stretch: block,
        // Les places sont celles des morceaux réunis.
        capacity: pieces.length > 1
            ? null
            : numberOf(fields['PARKING_SPACES'])?.round(),
        rawRules: week.unread,
      );
    }
  }

  static final _slot = RegExp(
    r'^(\d\d):(\d\d)([AP])M-(\d\d):(\d\d)([AP])M '
    r'([A-Z]{3})(?:-([A-Z]{3}))? \$(\d+(?:\.\d\d)?) (\d+|NO LIMIT)$',
  );

  /// « 07:00AM-06:30PM Mon-Sat $2.30 120,06:30PM-10:00PM Mon-Sat $2.30 210 » :
  /// heures, jours, prix de l'heure, minutes permises. Null si un mot échappe.
  static List<_Slot>? _slots(String? text) {
    if (text == null) return null;
    final slots = <_Slot>[];
    for (final part in text.toUpperCase().split(RegExp('[,;]'))) {
      final match = _slot.firstMatch(part.trim());
      if (match == null) return null;
      final first = CurbWeek.daysIn(match[7])?.single;
      final last = CurbWeek.daysIn(match[8] ?? match[7])?.single;
      final from = _minutes(match[1]!, match[2]!, match[3]!);
      final to = switch (_minutes(match[4]!, match[5]!, match[6]!)) {
        0 => 24 * 60,
        final end => end,
      };
      if (first == null || last == null || last < first || to <= from) {
        return null;
      }
      final price = double.parse(match[9]!);
      final stay = int.tryParse(match[10]!);
      slots.add((
        days: {for (var day = first; day <= last; day++) day},
        from: from,
        to: to,
        term: CurbTerm.paid(
          // 0,25 $ de l'heure, sur dix rues d'une ville à 2,30 $ : trop beau
          // pour être montré.
          price: price < 0.5 ? null : hourly(r'$', price),
          stay: stay == null ? null : '$stay minutes',
        ),
      ));
    }
    return slots;
  }

  /// « 12:00AM », « 00:00AM » et « 24:00AM » valent minuit : 0.
  static int _minutes(String hour, String minute, String half) =>
      int.parse(hour) % 12 * 60 +
      int.parse(minute) +
      (half == 'P' ? 12 * 60 : 0);

  /// Presque partout, un parcmètre tourne au moins de 7 h à 18 h 30.
  static const _usual = (from: 7 * 60, to: 18 * 60 + 30);

  /// Heures dont la ville ne dit rien, là où le parcmètre s'arrête en pleine
  /// journée, ou tourne aux mêmes heures un autre jour de la semaine : l'heure
  /// de pointe, et la fourrière. Les dire gratuites serait un piège.
  static Iterable<_Slot> _silences(List<_Slot> slots) sync* {
    for (var day = 0; day < 7; day++) {
      final today = [
        for (final slot in slots)
          if (slot.days.contains(day)) slot,
      ]..sort((a, b) => a.from.compareTo(b.from));
      // Le week-end a ses propres heures, ou aucune.
      final frame = day < 5 ? slots : today;
      if (frame.isEmpty) continue;
      final closing = frame.map((slot) => slot.to).fold(_usual.to, math.max);
      var reached = frame.map((slot) => slot.from).fold(_usual.from, math.min);
      const term = CurbTerm.reserved('other');
      for (final (from, to) in [
        for (final slot in today) (slot.from, slot.to),
        (closing, closing),
      ]) {
        if (from > reached) {
          yield (days: {day}, from: reached, to: from, term: term);
        }
        reached = math.max(reached, to);
      }
    }
  }
}
