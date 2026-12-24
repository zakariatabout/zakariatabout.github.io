import 'package:latlong2/latlong.dart';

import '../../models/street_source.dart';
import '../curb_rules.dart';
import 'city_feed.dart';
import 'curb_week.dart';
import 'geo_box.dart';

typedef _Slot = ({Set<int> days, int from, int to, double rate});

/// Côtés de rue de Seattle : gratuits, payants, limités, interdits.
///
/// Un côté de rue n'a ici qu'une règle, la principale : ce qu'elle interdit au
/// milieu (arrêt de bus, livraisons) n'est que sur les panneaux.
class Seattle extends CityFeed {
  const Seattle();

  @override
  StreetSource get source => const StreetSource(
    id: 'seattle',
    city: 'Seattle',
    publisher: 'SDOT',
    url: 'https://data.seattle.gov/stories/s/Data-Policy/6ukr-wvup/',
    license: 'City of Seattle Open Data',
    gaps: {
      StreetSourceGap.cleaning,
      StreetSourceGap.bans,
      StreetSourceGap.holidays,
    },
  );

  @override
  GeoBox get area => const GeoBox(
    south: 47.480,
    west: -122.450,
    north: 47.740,
    east: -122.220,
  );

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async =>
      curbsOf(
        await reader.arcgis(
          'https://services.arcgis.com/ZOyb2t4B0UYuYNYH/arcgis/rest/services/'
          'Blockface/FeatureServer/1',
          window,
          // « None » : la ville n'en sait rien.
          where: "PARKING_CATEGORY<>'None'",
          fields: [
            ...['ELMNTKEY', 'UNITDESC', 'PARKING_CATEGORY', 'PARKING_SPACES'],
            ...['PAID_SPACES', 'PARKING_TIME_LIMIT', 'PEAK_HOUR', 'RPZ_ZONE'],
            for (final days in _days.keys)
              for (var slot = 1; slot <= 3; slot++)
                for (final part in const ['RATE', 'START', 'END'])
                  '${days}_$part$slot',
          ],
        ),
      );

  static const _days = {
    'WKD': {0, 1, 2, 3, 4},
    'SAT': {5},
    'SUN': {6},
  };

  static List<CityCurb> curbsOf(List<CityFeature> faces) => [
    for (final (:fields, :lines) in faces)
      if (lines.isNotEmpty) ?_curb(fields, lines.first),
  ];

  static CityCurb? _curb(Json fields, List<LatLng> points) {
    final id = textOf(fields['ELMNTKEY']);
    final category = textOf(fields['PARKING_CATEGORY']);
    if (id == null || category == null) return null;
    final minutes = numberOf(fields['PARKING_TIME_LIMIT'])?.round() ?? 0;
    final stay = minutes > 0 ? '$minutes minutes' : null;
    final zone = textOf(fields['RPZ_ZONE']);
    final isResidential = category == 'Restricted Parking Zone';
    final isPaid =
        category == 'Paid Parking' ||
        isResidential && (numberOf(fields['PAID_SPACES']) ?? 0) > 0;
    // Ailleurs, un tarif est celui du quartier, pas du trottoir.
    final slots = isPaid ? _slots(fields) : const <_Slot>[];

    final week = CurbWeek();
    for (final (:days, :from, :to, :rate) in slots) {
      week.add(
        CurbTerm.paid(price: rate > 0 ? hourly(r'$', rate) : null, stay: stay),
        days: days,
        from: from,
        to: to,
      );
    }
    _addPeaks(week, textOf(fields['PEAK_HOUR']));
    // La ville ne dit pas à quelles heures la zone limite les visiteurs, ni la
    // durée si elle manque.
    if (isResidential) {
      week.addUnread(
        const CurbTerm.reserved('residents'),
        [
          '$category ${zone ?? ''}'.trim(),
          if (stay != null) '$minutes min',
        ].join(' · '),
      );
    } else if (stay == null &&
        const {'Time Limited Parking', 'Paid Parking'}.contains(category)) {
      week.addUnread(const CurbTerm.forbidden(), category);
    }
    return CityCurb.of(
      week.terms,
      id: id,
      points: points,
      otherwise: switch (category) {
        'Paid Parking' when slots.isEmpty => CurbTerm.paid(stay: stay),
        'Paid Parking' => const CurbTerm.free(),
        'Unrestricted Parking' ||
        'Time Limited Parking' => CurbTerm.free(stay: stay),
        // « 2 hour parking except by permit » : la durée est celle des
        // visiteurs. Sans elle, la place est aux résidents.
        'Restricted Parking Zone' when stay != null => CurbTerm.free(
          stay: stay,
        ),
        'Restricted Parking Zone' => const CurbTerm.reserved('residents'),
        'No Parking Allowed' => const CurbTerm.forbidden(),
        _ => const CurbTerm.reserved('other'),
      },
      isPriceOnly: isPaid,
      // « E PINE ST BETWEEN BROADWAY AND HARVARD AVE ».
      streetName: textOf(fields['UNITDESC'])?.split(' BETWEEN ').first,
      stretch: textOf(fields['UNITDESC']),
      capacity: numberOf(fields['PARKING_SPACES'])?.round(),
      zone: zone,
      rawRules: week.unread,
    );
  }

  /// Jusqu'à trois tranches par jour type, en minutes depuis minuit.
  static List<_Slot> _slots(Json fields) => [
    for (final MapEntry(key: name, value: days) in _days.entries)
      for (var slot = 1; slot <= 3; slot++)
        if ((
              numberOf(fields['${name}_START$slot']),
              numberOf(fields['${name}_END$slot']),
            )
            case (final from?, final to?) when to > from)
          (
            days: days,
            from: from.round(),
            // La fin est comprise : 659, c'est 11 h (et 657, une fois, aussi).
            to: ((to + 1) / 15).ceil() * 15,
            rate: numberOf(fields['${name}_RATE$slot']) ?? 0,
          ),
  ];

  static final _peak = RegExp(r'^(\d{1,2})-(\d{1,2})([AP])M$');

  /// « 7-9AM 4-6PM » : fourrière. La ville ne dit pas les jours : l'app les
  /// interdit tous.
  static void _addPeaks(CurbWeek week, String? text) {
    if (text == null) return;
    final matches = [
      for (final part in text.split(' ')) _peak.firstMatch(part),
    ];
    if (matches.contains(null)) {
      week.addUnread(const CurbTerm.forbidden(), text);
    }
    for (final match in matches.nonNulls) {
      final noon = match[3] == 'P' ? 12 : 0;
      week.add(
        const CurbTerm.forbidden(),
        days: const [0, 1, 2, 3, 4, 5, 6],
        from: (int.parse(match[1]!) % 12 + noon) * 60,
        to: (int.parse(match[2]!) % 12 + noon) * 60,
      );
    }
  }
}
