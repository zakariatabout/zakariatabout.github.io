import '../../models/parking_spot.dart';
import '../../models/street_source.dart';
import '../curb_rules.dart';
import '../weekly_schedule.dart';
import 'city_feed.dart';
import 'geo_box.dart';

typedef _Rule = ({CurbTerm term, String? hours, ParkingRegime? regime});

/// Les axes rouges de Londres : Transport for London y décrit chaque bout de
/// trottoir, l'arrêt interdit comme les rares places.
class TransportForLondon extends CityFeed {
  const TransportForLondon();

  @override
  StreetSource get source => const StreetSource(
    id: 'tfl',
    city: 'London',
    publisher: 'Transport for London',
    url: 'https://gis-tfl.opendata.arcgis.com/',
    license: 'TfL Transport Data Service',
    notice:
        'Powered by TfL Open Data. Contains OS data © Crown copyright and '
        'database rights 2016 and Geomni UK Map data © and database rights '
        '[2019].',
    gaps: {StreetSourceGap.prices, StreetSourceGap.holidays},
  );

  /// Tout le Grand Londres.
  @override
  GeoBox get area =>
      const GeoBox(south: 51.28, west: -0.52, north: 51.70, east: 0.34);

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async =>
      curbsOf(
        await reader.arcgis(
          'https://services1.arcgis.com/YswvgzOodUvqkoCN/arcgis/rest/services/'
          'TfL_Red_Route_Controls/FeatureServer/1',
          window,
          fields: const [
            'OBJECTID',
            'ORDER_TYPE',
            'PROHIBITION',
            'DAY_TIME',
            'EXEMPTION',
            'STREET_NAME',
          ],
        ),
      );

  static List<CityCurb> curbsOf(List<CityFeature> features) => [
    for (final feature in features) ..._controls(feature),
  ];

  static List<CityCurb> _controls(CityFeature feature) {
    final (fields: row, :lines) = feature;
    // TfL y laisse la règle à l'arrondissement, sans la dire.
    if (const {
      'Borough Bays',
      'Red Route / Clearway Exemption',
    }.contains(row['ORDER_TYPE'])) {
      return const [];
    }
    final (:term, :hours, :regime) = _ruleOf(row);
    // Une heure que l'app ne sait pas lire, ou dont TfL ne dit pas ce qui la
    // suit : la règle vaut toujours, et son texte est montré.
    final unread = hours == null
        ? [
            for (final column in ['PROHIBITION', 'DAY_TIME', 'EXEMPTION'])
              ?textOf(row[column]),
          ].join(' · ')
        : null;
    // Une place n'est promise qu'à ses heures : « must not use the parking bay
    // outside of the hours shown on the sign » (tfl.gov.uk).
    final otherwise =
        hours == _always || hours == null && term.restriction != 'none'
        ? term
        : const CurbTerm.forbidden();
    return [
      for (final (index, line) in lines.indexed)
        CityCurb.of(
          [
            if (unread != null) const CurbTerm.allowed().during(unread),
            if (hours != null && hours != _always) term.during(hours),
          ],
          otherwise: otherwise,
          id: '${row['OBJECTID']}-$index',
          points: line,
          regime:
              regime ?? CityCurb.regimeOf([otherwise, if (hours != null) term]),
          // « A202 KENNINGTON LANE », « (KENNINGTON LANE) ».
          streetName: textOf(
            textOf(
              row['STREET_NAME'],
            )?.replaceAll(RegExp(r'^A\d+\s+|[()]'), ''),
          ),
          rawRules: [?unread],
        ),
    ];
  }

  static const _always = '24/7';

  /// À qui sert un tronçon, et quand ; sans heures sûres, `hours` est null.
  static _Rule _ruleOf(Json row) {
    final prohibition = '${row['PROHIBITION']}'.toLowerCase();
    final dayTime = textOf(row['DAY_TIME']);
    final exemption = textOf(row['EXEMPTION'])?.toLowerCase() ?? '';
    final isAnyTime = dayTime == null && prohibition.contains('any time');

    /// Aux heures de l'exception, sinon à celles du panneau.
    String? open(RegExpMatch? exception) {
      final days = isAnyTime
          ? 'Any Day '
          : dayTime?.split(RegExp(r'(?=\d)')).first;
      return switch (exception?[1]) {
        _ when days == null => null,
        final spans? => hoursIn('$days$spans'),
        null => isAnyTime ? _always : hoursIn(dayTime!),
      };
    }

    // Un usage qui n'est pas celui d'un visiteur ne s'ouvre jamais à lui.
    final hours = dayTime == null && !exemption.contains(RegExp(r'\d'))
        ? _always
        : null;
    _Rule closed(CurbTerm term, [ParkingRegime? regime]) =>
        (term: term, hours: hours, regime: regime);

    switch (row['ORDER_TYPE']) {
      case 'Parking & Disabled Persons Vehicles':
        final match = _parking.firstMatch(exemption);
        if (match != null || exemption.isEmpty) {
          return (
            term: CurbTerm.allowed(stay: match?[2]),
            hours: open(match),
            regime: null,
          );
        }
      case 'Loading and Unloading Only' ||
          "Loading/Unloading & Disabled Persons' Vehicles":
        final match = _loading.firstMatch(exemption);
        return (
          term: const CurbTerm.reserved('loading_only'),
          hours: match == null ? null : open(match),
          regime: null,
        );
      case 'Solo Motor Bicycles Only':
        return prohibition.startsWith('parking')
            ? (
                term: const CurbTerm.allowed(),
                hours: open(null),
                regime: ParkingRegime.moto,
              )
            : closed(const CurbTerm.forbidden(), ParkingRegime.moto);
      case "Disabled Persons' Vehicles Only":
        return closed(
          const CurbTerm.reserved('disabled'),
          ParkingRegime.handicap,
        );
      case 'Licensed Taxi Cabs Only':
        return closed(const CurbTerm.reserved('taxi'), ParkingRegime.taxi);
      case 'Bus Stop Cage' || 'Bus Stand':
        return closed(const CurbTerm.reserved('bus_stop'));
      case "Ambulances' Only" ||
          "Doctors' Vehicles Only" ||
          'Police Vehicles Only':
        return closed(const CurbTerm.reserved('other'));
    }
    return closed(const CurbTerm.forbidden());
  }

  static const _span = r'\d+[ap]m(?: ?- ?| to )\d+[ap]m';

  /// « except 10am-4pm parking 30 mins no return within 1 hour »
  static final _parking = RegExp(
    '^(?:except (?:($_span(?: and $_span)?) )?parking |parking )?'
    r'(\d+ (?:mins|hours?)) no return (?:within )?\d+ (?:mins|hours?)$',
  );

  /// « except loading max 20 mins and disabled persons' vehicles max 3 hours »
  static final _loading = RegExp(
    '^except (?:($_span(?: and $_span)?) )?'
    r'loading max \d+ (?:mins|hours?)'
    r"(?: and disabled person'?s'? vehicles max \d+ (?:mins|hours?))?$",
  );

  /// « Mon-Sat 7am - 10am and 4pm - 7pm » → « Mo-Sa 07:00-10:00,16:00-19:00 »
  static String? hoursIn(String english) {
    final text = english
        .replaceFirst('Any Day', 'Mo-Su')
        .replaceFirst('Mon-Sat', 'Mo-Sa')
        .replaceFirst('Mon-Fri', 'Mo-Fr')
        .replaceAllMapped(RegExp(r'\b(\d+)([ap])m\b'), (clock) {
          final hour = int.parse(clock[1]!) % 12 + (clock[2] == 'p' ? 12 : 0);
          return '${'$hour'.padLeft(2, '0')}:00';
        })
        .replaceAll(RegExp(' ?- ?| to '), '-')
        .replaceAll(' and ', ',');
    return WeeklySchedule.tryParse(text) == null ? null : text;
  }
}
