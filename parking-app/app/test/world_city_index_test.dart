import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/l10n/l10n.dart';
import 'package:parking_app/services/place_context.dart';
import 'package:parking_app/services/text_fold.dart';
import 'package:parking_app/services/world_cities.dart';
import 'package:parking_app/services/world_city_index.dart';

void main() {
  final index = WorldCityIndex.shared;
  String? first(String query) =>
      index.suggest(query).map((item) => item.city.displayName).firstOrNull;

  test('les grandes villes du monde se trouvent sans réseau', () {
    expect(first('Paris'), 'Paris, France');
    expect(first('londres'), 'Londres, Royaume-Uni');
    expect(first('London'), 'Londres, Royaume-Uni');
    expect(first('new y'), 'New York, États-Unis');
    expect(first('barcel'), 'Barcelone, Espagne');
    expect(first('sao paulo'), 'São Paulo, Brésil');
    expect(first('CASABLANCA'), 'Casablanca, Maroc');
    expect(first('dubai'), 'Dubaï, Émirats arabes unis');
    expect(first('venezia'), 'Venise, Italie');
    expect(first('bombay'), 'Mumbai, Inde');
    expect(first('caire'), 'Le Caire, Égypte');
    expect(first('zzzz'), isNull);
    expect(first('p'), isNull);
  });

  test('chacun écrit la ville dans sa langue, et la lit de même', () {
    for (final (language, query, name) in [
      (AppLanguage.german, 'mailand', 'Mailand, Italien'),
      (AppLanguage.spanish, 'nueva y', 'Nueva York, Estados Unidos'),
      (AppLanguage.italian, 'parigi', 'Parigi, Francia'),
      (AppLanguage.portuguese, 'londres', 'Londres, Reino Unido'),
      (AppLanguage.english, 'londres', 'London, United Kingdom'),
      (AppLanguage.english, 'münchen', 'Munich, Germany'),
    ]) {
      useLanguage(language);
      expect(first(query), name, reason: language.label);
    }
  });

  test('entre homonymes, celle du pays du conducteur d’abord', () {
    List<String?> countries(String query) => [
      for (final it in index.suggest(query)) it.city.countryCode,
    ];
    useLanguage(AppLanguage.english, region: 'GB');
    expect(countries('london').take(2), ['GB', 'CA']);
    expect(countries('birmingham').take(2), ['GB', 'US']);
    useLanguage(AppLanguage.english, region: 'CA');
    expect(countries('london').take(2), ['CA', 'GB']);
    useLanguage(AppLanguage.english, region: 'US');
    expect(countries('birmingham').take(2), ['US', 'GB']);
    // « Alessandria » : la ville du Piémont, avant Alexandrie d'Égypte.
    useLanguage(AppLanguage.italian);
    expect(countries('alessandria').take(2), ['IT', 'EG']);
    expect(index.mentionedIn('via roma alessandria')?.city.countryCode, 'IT');
    expect(index.mentionedIn('torre eiffel parigi')?.city.countryCode, 'FR');
  });

  test('un pays contesté ou identique à la ville n’est pas écrit', () {
    expect(first('singapour'), 'Singapour');
    expect(first('luxembourg'), 'Luxembourg');
    expect(first('monaco'), 'Monaco');
    expect(first('hong kong'), 'Hong Kong');
    expect(first('macau'), 'Macao');
    expect(first('jérusalem'), 'Jérusalem');
    expect(first('sébastopol'), 'Sébastopol');
  });

  test('un territoire garde son nom', () {
    final names = index
        .suggest('saint-denis', near: const LatLng(48.85, 2.35))
        .map((item) => item.city.displayName);
    expect(names, ['Saint-Denis, France', 'Saint-Denis de La Réunion, France']);
    expect(
      index.areaOf(const LatLng(18.4655, -66.1057))?.displayName,
      'San Juan, Porto Rico',
    );
  });

  test('la plus grande ville d’un pays, où ouvrir la carte', () {
    expect(index.largestIn('DE')?.name, 'Berlin');
    expect(index.largestIn('jp')?.name, 'Tokyo');
    expect(index.largestIn('MA')?.name, 'Casablanca');
    expect(index.largestIn('US')?.name, 'New York');
    expect(index.largestIn('ZZ'), isNull);
  });

  test('« riv » ne met pas Riverside en première ligne à Paris', () {
    bool leads(String query, String home) =>
        index.suggest(query).first.isProminent(homeCountry: home);
    expect(leads('riv', 'FR'), isFalse);
    expect(leads('lond', 'FR'), isTrue);
    expect(leads('barcel', 'FR'), isTrue);
    expect(leads('montp', 'FR'), isTrue);
    expect(leads('londres', 'FR'), isTrue);
  });

  test('la ville citée donne le contexte de la recherche', () {
    CityMention mention(String query) => index.mentionedIn(query)!;
    expect(mention('350 5th avenue new york').city.name, 'New York');
    expect(mention('350 5th avenue new york').rest, ['350', '5th', 'avenue']);
    expect(mention('10 Downing Street, London').city.name, 'Londres');
    expect(mention('oxford street london uk').city.name, 'Londres');
    expect(mention('Berlin Hauptbahnhof').rest, ['hauptbahnhof']);
    expect(mention('place bellecour lyon').city.name, 'Lyon');
    expect(mention('Rabat').isWholeQuery, isTrue);
  });

  test('« rue de Londres » ne cite pas Londres', () {
    for (final query in [
      'rue de londres',
      '12 avenue de new york',
      'gare de lyon',
      'jardin du luxembourg',
      'place de tokyo 75116',
    ]) {
      expect(index.mentionedIn(query), isNull, reason: query);
    }
    expect(index.mentionedIn('10 rue de new york paris')!.city.name, 'Paris');
  });

  test('un point dépend de la grande ville qui l’attire', () {
    String? area(double lat, double lon) =>
        index.areaOf(LatLng(lat, lon))?.name;
    expect(area(48.8584, 2.2945), 'Paris');
    expect(area(48.8846, 2.2697), 'Paris', reason: 'Neuilly-sur-Seine');
    expect(area(48.8397, 2.2399), 'Boulogne-Billancourt');
    expect(area(52.4870, 13.4250), 'Berlin');
    expect(area(40.7580, -73.9855), 'New York');
    expect(area(30, -40), isNull, reason: 'plein Atlantique');
  });

  test('chaque ville est lisible, placée, et connaît son heure', () {
    expect(index.length, greaterThan(7000));
    var checked = 0;
    final withoutHour = <String>[];
    for (final MapEntry(key: country, value: rows) in worldCities.entries) {
      if (country.isNotEmpty) {
        expect(countryName(country), isNotNull, reason: country);
      }
      for (final row in rows.split(';')) {
        final parts = row.split('@');
        expect(parts, hasLength(2), reason: row);
        expect(foldText(parts.first.split('|').first), isNotEmpty);
        final [lat, lon, population] = [
          for (final value in parts.last.split(',')) int.parse(value),
        ];
        expect(lat.abs(), lessThanOrEqualTo(900000), reason: row);
        expect(lon.abs(), lessThanOrEqualTo(1800000), reason: row);
        expect(population, greaterThan(0), reason: row);
        if (population < 200) continue;
        checked++;
        final place = PlaceContext.of(LatLng(lat / 10000, lon / 10000));
        if (place.timeZoneId == null) withoutHour.add(row);
      }
    }
    // À une frontière entre deux heures, l'app préfère ne rien affirmer.
    printOnFailure(withoutHour.join('\n'));
    expect(withoutHour.length / checked, lessThan(0.02));
  });
}
