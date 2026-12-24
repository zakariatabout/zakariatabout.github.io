import '../../models/parking_spot.dart';
import '../../models/street_source.dart';
import '../curb_rules.dart';
import 'city_feed.dart';
import 'curb_week.dart';
import 'geo_box.dart';

/// San Francisco décrit chaque bout de trottoir, heure par heure : tarif,
/// durée, nettoyage, livraisons, interdictions.
class SanFrancisco extends CityFeed {
  const SanFrancisco();

  @override
  StreetSource get source => const StreetSource(
    id: 'sf',
    city: 'San Francisco',
    publisher: 'SFMTA',
    url: 'https://data.sf.gov/d/wntw-x37e',
    license: 'PDDL',
    isComplete: true,
    gaps: {StreetSourceGap.holidays},
  );

  @override
  GeoBox get area => const GeoBox(
    south: 37.700,
    west: -122.530,
    north: 37.835,
    east: -122.350,
  );

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async {
    final rows = await reader.socrata(
      'data.sf.gov',
      'wntw-x37e',
      select:
          'curb_zone_id,street_name,num_spaces,policy_category,days_of_week,'
          'weeks_of_month,time_of_day_start,time_of_day_end,max_stay,'
          'max_stay_unit,purpose,rate,shape',
      // Le permis des résidents les dispense de la durée maximale, écrite à
      // part : il ne change rien pour les autres.
      where:
          "intersects(shape,'${window.wkt}') and policy_category not in"
          "('Driveway','Crosswalk','Residential Permit Parking')",
    );
    return curbsOf(rows);
  }

  static List<CityCurb> curbsOf(List<Json> rows) {
    final zones = <String, List<Json>>{};
    for (final row in rows) {
      if (textOf(row['curb_zone_id']) case final id?) {
        zones.putIfAbsent(id, () => []).add(row);
      }
    }
    return [
      for (final MapEntry(key: id, value: rows) in zones.entries)
        ?_curb(id, rows),
    ];
  }

  static CityCurb? _curb(String id, List<Json> rows) {
    final points = linesOf(rows.first['shape']).firstOrNull;
    if (points == null) return null;
    final week = CurbWeek();
    for (final row in rows) {
      final days = CurbWeek.daysIn(textOf(row['days_of_week']));
      final from = CurbWeek.minutesOf(textOf(row['time_of_day_start']));
      final to = CurbWeek.minutesOf(textOf(row['time_of_day_end']));
      final weeks = textOf(row['weeks_of_month']);
      if (days == null ||
          from == null ||
          to == null ||
          !CurbWeek.areWeeks(weeks)) {
        week.addUnread(
          _term(row),
          '${row['policy_category']} · ${row['days_of_week']} '
          '${row['time_of_day_start']}–${row['time_of_day_end']}',
        );
      } else {
        week.add(_term(row), days: days, from: from, to: to, weeks: weeks);
      }
    }
    return CityCurb.of(
      week.terms,
      id: id,
      points: points,
      regime: _regime({for (final row in rows) '${row['policy_category']}'}),
      streetName: textOf(rows.first['street_name']),
      capacity: numberOf(rows.first['num_spaces'])?.round(),
      rawRules: week.unread,
    );
  }

  static CurbTerm _term(Json row) {
    final stay = switch ((textOf(row['max_stay']), row['max_stay_unit'])) {
      (final amount?, final String unit) when unit != 'NONE' => '$amount $unit',
      _ => null,
    };
    switch (row['policy_category']) {
      case 'General Parking' || 'Motorcycle Parking':
        // En cents de l'heure. Quelques lignes portent un nombre absurde
        // (« 2.25 ») : payant, sans prix, plutôt qu'un prix faux.
        final cents = numberOf(row['rate']) ?? 0;
        if (cents <= 0) return CurbTerm.free(stay: stay);
        return CurbTerm.paid(
          price: cents < 25 ? null : hourly(r'$', cents / 100),
          stay: stay,
        );
      case 'No Parking' || 'No Parking Some Time' || 'No Parking Anytime':
        return CurbTerm.forbidden(
          isCleaning: '${row['purpose']}'.contains('cleaning'),
        );
      case 'Commercial Loading' ||
          'General Loading' ||
          'Six Wheeled Truck Loading' ||
          'Six Wheeled Truck Parking':
        return const CurbTerm.reserved('loading_only');
      case 'Passenger Loading' || 'Accessible Passenger Loading':
        return const CurbTerm.reserved('passenger_loading');
      case 'Transit Vehicle Loading' ||
          'Tour Bus Loading' ||
          'Commuter Shuttle Loading':
        return const CurbTerm.reserved('bus_stop');
      case 'Taxi Stand':
        return const CurbTerm.reserved('taxi');
      case 'Accessible Parking':
        return const CurbTerm.reserved('disabled');
      case 'Car Share Parking':
        return const CurbTerm.reserved('car_sharing');
      case 'Special Permit Parking':
        return const CurbTerm.reserved('permit');
      default:
        return const CurbTerm.reserved('other');
    }
  }

  /// Usage particulier du trottoir, si aucun autre n'y a sa place.
  static ParkingRegime? _regime(Set<String> categories) {
    final uses = categories.where((use) => !use.startsWith('No Parking'));
    bool only(Set<String> wanted) =>
        uses.isNotEmpty && uses.every(wanted.contains);
    if (only({'Accessible Parking'})) return ParkingRegime.handicap;
    if (only({'Motorcycle Parking'})) return ParkingRegime.moto;
    if (only({'Bikeshare Parking', 'General Bicycle Parking'})) {
      return ParkingRegime.velo;
    }
    if (only({'Taxi Stand'})) return ParkingRegime.taxi;
    return null;
  }
}
