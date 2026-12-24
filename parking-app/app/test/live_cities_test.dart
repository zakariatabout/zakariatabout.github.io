import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/services/garage_summary.dart';
import 'package:parking_app/services/live/dutch_garages.dart';
import 'package:parking_app/services/live/live_feed.dart';
import 'package:parking_app/services/live/live_feeds.dart';
import 'package:parking_app/services/live/singapore_live.dart';
import 'package:parking_app/services/live_parking_service.dart';

import 'support/live.dart';

/// Vraies réponses des villes, enregistrées ensemble le 24/12/2026.
final christmasEve = DateTime.utc(2026, 12, 24, 20, 20, 46);

const bordeaux = LatLng(44.8378, -0.5792);
const toulouse = LatLng(43.6045, 1.4442);
const lyon = LatLng(45.7578, 4.8320);
const singapore = LatLng(1.2840, 103.8430);
const rotterdam = LatLng(51.9200, 4.4750);
const amsterdam = LatLng(52.3731, 4.8926);
const luxembourg = LatLng(49.6100, 6.1300);
const grenoble = LatLng(45.1885, 5.7245);

http.Response ok(Object? data) => http.Response.bytes(
  utf8.encode(data is String ? data : jsonEncode(data)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response recordedAnswer(http.Request request) {
  final url = request.url;
  if (url.host == 'npropendata.rdw.nl') {
    final all = jsonDecode(recorded('netherlands')) as Map<String, dynamic>;
    return ok(all[url.pathSegments.last]);
  }
  return ok(
    recorded(switch (url.host) {
      'opendata.bordeaux-metropole.fr' => 'bordeaux',
      'data.toulouse-metropole.fr' => 'toulouse',
      'data.orleans-metropole.fr' => 'orleans',
      'data.bs.ch' => 'basel',
      'opendata.comune.bologna.it' => 'bologna',
      'open-data.dortmund.de' => 'dortmund',
      'download.data.grandlyon.com' => 'lyon_counts',
      'data.grandlyon.com' => 'lyon_cards',
      'data.lillemetropole.fr' => 'lille',
      'portail-api-data.montpellier.fr' => 'montpellier',
      'data.mobilites-m.fr' when url.path.contains('dyn') => 'grenoble_counts',
      'data.mobilites-m.fr' => 'grenoble_cards',
      'datigis.comune.fi.it' => 'firenze',
      'geoportal.valencia.es' => 'valencia',
      'services6.arcgis.com' => 'brno',
      'data.edmonton.ca' => 'edmonton',
      'api.data.gov.sg' => 'singapore_counts',
      'data.gov.sg' => 'singapore_cards',
      'feed.vdl.lu' => 'luxembourg',
      _ => throw StateError('Source inattendue : $url'),
    }),
  );
}

({LiveParkingService service, List<Uri> requests}) fake({
  FutureOr<http.Response> Function(http.Request request)? respond,
  DateTime Function()? clock,
}) {
  final requests = <Uri>[];
  final service = LiveParkingService(
    client: MockClient((request) async {
      requests.add(request.url);
      return (respond ?? recordedAnswer)(request);
    }),
    clock: clock ?? () => christmasEve,
  );
  addTearDown(service.close);
  return (service: service, requests: requests);
}

ParkingGarage named(LiveParkings parkings, String name) =>
    parkings.garages.singleWhere(
      (garage) => garage.name == name,
      orElse: () => fail(
        '$name absent de ${parkings.garages.map((g) => g.name).toList()}',
      ),
    );

/// « 368 places libres sur 624 », tel que l'app le dit.
String said(ParkingGarage garage) {
  final summary = GarageSummary.of(
    garage,
    destination: garage.position,
    now: christmasEve,
  );
  return '${summary.availability ?? 'rien'} sur ${garage.totalSpaces}';
}

String at(ParkingGarage garage) =>
    garage.live!.asOf.toUtc().toIso8601String().substring(0, 19);

void main() {
  group('chaque ville, d’après sa vraie réponse', () {
    for (final (name, place, garages, live, credit) in const [
      ('Bordeaux', bordeaux, 20, 13, 'Bordeaux Métropole (Licence Ouverte)'),
      ('Toulouse', toulouse, 15, 0, 'Toulouse Métropole (Licence Ouverte)'),
      ('Orléans', LatLng(47.9025, 1.9090), 13, 12, 'Orléans Métropole'),
      ('Bâle', LatLng(47.5576, 7.5880), 15, 14, 'Kanton Basel-Stadt'),
      ('Bologne', LatLng(44.4949, 11.3426), 3, 3, 'Comune di Bologna'),
      ('Dortmund', LatLng(51.5139, 7.4653), 20, 14, 'Stadt Dortmund'),
      ('Lyon', lyon, 20, 16, 'Métropole de Lyon, LPA (Licence Ouverte)'),
      ('Lille', LatLng(50.6372, 3.0633), 17, 17, 'Métropole européenne'),
      ('Montpellier', LatLng(43.6085, 3.8797), 11, 10, 'Montpellier Médi'),
      ('Grenoble', grenoble, 15, 13, 'M, mobilités de l’aire grenobloise'),
      ('Florence', LatLng(43.7731, 11.2560), 10, 10, 'Comune di Firenze'),
      ('Valence', LatLng(39.4699, -0.3763), 14, 6, 'Ajuntament de València'),
      ('Brno', LatLng(49.1951, 16.6068), 6, 6, 'Statutární město Brno'),
      ('Edmonton', LatLng(53.5444, -113.4909), 4, 4, 'City of Edmonton'),
      ('Singapour', singapore, 36, 24, 'HDB, data.gov.sg'),
      ('Luxembourg', luxembourg, 20, 18, 'Ville de Luxembourg (CC BY)'),
      ('Rotterdam', rotterdam, 9, 8, 'Open data parkeren (CC0)'),
      ('Amsterdam', amsterdam, 9, 9, 'Open data parkeren (CC0)'),
    ]) {
      test(name, () async {
        final parkings = await fake().service.fetch(place);

        expect(LiveParkingService.covers(place), isTrue);
        expect(parkings.garages, hasLength(garages));
        expect(
          parkings.garages.where((garage) => garage.live != null),
          hasLength(live),
        );
        expect(parkings.attributions.single, startsWith(credit));
        expect({
          for (final garage in parkings.garages) garage.id,
        }, hasLength(garages));
      });
    }
  });

  group('Bordeaux', () {
    test('places, tarifs, hauteur et genre', () async {
      final parkings = await fake().service.fetch(bordeaux);

      final victor = named(parkings, 'Victor Hugo');
      expect(said(victor), '368 places libres sur 624');
      expect(victor.heightLimitCm, 180);
      expect(victor.carRates.first.price, 0.8);
      expect(garagePriceLabel(victor), '3,20\u00A0€/h');
      expect(named(parkings, 'Camille Jullian').kind, GarageKind.underground);
      // La ville écrit « Allees De Chartres ».
      named(parkings, 'Allees de Chartres');
    });

    test('un compteur débranché ne compte pas', () async {
      // La ville corrige la fiche d'un parking débranché : sa date est
      // fraîche, son nombre de places ne l'est pas.
      final answer = jsonDecode(recorded('bordeaux')) as Map<String, dynamic>;
      for (final row in answer['results'] as List<dynamic>) {
        if ((row as Map<String, dynamic>)['nom'] != 'Tourny') continue;
        expect(row['connecte'], 0);
        row['libres'] = 640;
        row['mdate'] = '2026-12-24T20:16:00+00:00';
      }
      final parkings = await fake(
        respond: (_) => ok(answer),
      ).service.fetch(bordeaux);

      final tourny = named(parkings, 'Tourny');
      expect(tourny.live, isNull);
      expect(tourny.carRates, isNotEmpty);
    });

    test('abonnés, travaux, autocars', () async {
      final parkings = await fake().service.fetch(bordeaux);

      final reserved = named(parkings, 'Alsace Lorraine');
      expect(said(reserved), startsWith('Abonnés uniquement'));
      expect(said(named(parkings, 'Front du Medoc')), startsWith('Fermé'));
      expect(
        parkings.garages.where((garage) => garage.name.contains('Tourisme')),
        isEmpty,
      );
    });
  });

  group('Toulouse', () {
    test('des prix par durée, sans places libres inventées', () async {
      final parkings = await fake().service.fetch(toulouse);

      final carmes = named(parkings, 'Carmes');
      expect(said(carmes), 'rien sur 488');
      expect(carmes.heightLimitCm, 180);
      expect(carmes.kind, GarageKind.multiStorey);
      expect(garagePriceLabel(carmes), '3,50\u00A0€/h');
      expect(
        [for (final rate in carmes.carRates) rate.price],
        [3.5, 6.5, 9.1, 11.6, 33.3],
      );
      expect(named(parkings, 'Capitole').kind, GarageKind.underground);
      // La ville écrit « JEANNE D'ARC ».
      named(parkings, "Jeanne d'Arc");
    });
  });

  group('Lyon', () {
    test('compteurs et fiches se rejoignent', () async {
      final parkings = await fake().service.fetch(lyon);

      final terreaux = named(parkings, 'Parking Terreaux');
      expect(said(terreaux), '404 places libres sur 497');
      expect(terreaux.heightLimitCm, 190);
      expect(terreaux.hoursLabel, '24/7');
      expect(terreaux.kind, GarageKind.underground);
      expect(garagePriceLabel(terreaux), '0,85\u00A0€ les 15\u00A0min');
      expect(
        said(named(parkings, 'Parking Bourse')),
        startsWith('Abonnés uniquement'),
      );
    });

    test('un premier quart d’heure gratuit n’est pas le prix', () async {
      final perrache = named(
        await fake().service.fetch(lyon),
        'Parking Perrache',
      );

      expect(garagePriceLabel(perrache), 'Payant');
    });

    test('les fiches se demandent une fois par jour', () async {
      var now = christmasEve;
      final api = fake(clock: () => now);
      await api.service.fetch(lyon);
      expect(api.requests, hasLength(2));

      now = now.add(const Duration(minutes: 5));
      await api.service.fetch(lyon);
      expect(api.requests, hasLength(3));
      expect(api.requests.last.host, 'download.data.grandlyon.com');
    });
  });

  group('des heures locales publiées comme UTC', () {
    for (final (name, place, garage, time) in const [
      ('Lille', LatLng(50.6372, 3.0633), 'Opéra', '2026-12-24T20:14:00'),
      (
        'Bologne',
        LatLng(44.4949, 11.3426),
        'VIII Agosto',
        '2026-12-24T20:19:00',
      ),
      (
        'Brno',
        LatLng(49.1951, 16.6068),
        'Parkoviště Veveří',
        '2026-12-24T20:10:00',
      ),
      (
        'Edmonton',
        LatLng(53.5444, -113.4909),
        'City Hall Parkade',
        '2026-12-24T20:20:05',
      ),
      ('Florence', LatLng(43.7731, 11.2560), 'Beccaria', '2026-12-24T20:20:00'),
      ('Singapour', singapore, 'Blk 87 Zion Road', '2026-12-24T20:12:56'),
    ]) {
      test(name, () async {
        expect(at(named(await fake().service.fetch(place), garage)), time);
      });
    }

    test('en été aussi', () {
      expect(
        wallTimeOf('2026-07-14 12:00', 'Europe/Paris'),
        DateTime.utc(2026, 7, 14, 10),
      );
      expect(
        wallTimeOf('2026-07-14T12:00:30.000Z', 'America/Edmonton'),
        DateTime.utc(2026, 7, 14, 18, 0, 30),
      );
      expect(wallTimeOf('hier', 'Europe/Paris'), isNull);
    });
  });

  test('Orléans : fermé pour travaux, malgré 315 places « libres »', () async {
    final parkings = await fake().service.fetch(const LatLng(47.9025, 1.9090));

    expect(said(named(parkings, 'Halles Charpenterie')), 'Fermé sur 485');
    expect(named(parkings, 'Münster').heightLimitCm, 190);
  });

  test('Bâle : fermé depuis un mois, donc sans relevé récent', () async {
    final parkings = await fake().service.fetch(const LatLng(47.5576, 7.5880));

    final messe = named(parkings, 'Parkhaus Messe');
    expect(messe.live, isNull);
    final summary = GarageSummary.of(
      messe,
      destination: messe.position,
      now: christmasEve,
      wall: DateTime.utc(2026, 12, 24, 21, 20),
    );
    expect(summary.isUsable, isFalse);
    expect(summary.hours, isNull);
    expect(
      said(named(parkings, 'Parkhaus Post Basel')),
      '77 places libres sur null',
    );
  });

  test('Dortmund : zéro y veut dire « pas de capteur »', () async {
    final parkings = await fake().service.fetch(const LatLng(51.5139, 7.4653));

    expect(named(parkings, 'CineStar').live, isNull);
    final doc = named(parkings, 'Doc');
    expect(said(doc), '248 places libres sur 250');
    expect(garageHoursLabel(doc), contains('sam.'));
    expect(garageHoursLabel(named(parkings, 'Kuckelke')), '24\u00A0h/24');
  });

  test('Grenoble : tarifs, et pas de compteur sans nombre', () async {
    final parkings = await fake().service.fetch(grenoble);

    final estacade = named(parkings, 'Estacade');
    expect(said(estacade), '301 places libres sur 581');
    expect(estacade.heightLimitCm, 240);
    expect(garagePriceLabel(estacade), '2\u00A0€/h');
    expect(said(named(parkings, 'Gare Routiere')), startsWith('Complet'));
    expect(named(parkings, 'Vallier-Catane').live, isNull);
    // Les fiches de toute la région ne débordent pas du quartier.
    for (final garage in parkings.garages) {
      expect(garage.distanceTo(grenoble), lessThan(2300));
    }
  });

  test('Valence : un relevé figé depuis 2025 n’est pas du direct', () async {
    final parkings = await fake().service.fetch(const LatLng(39.4699, -0.3763));

    expect(named(parkings, 'Ruzafa').live, isNull);
    expect(named(parkings, 'Dr. Waksman').live, isNull);
    expect(said(named(parkings, 'Reina')), '60 places libres sur 207');
    expect(said(named(parkings, 'Santa María Micaela')), startsWith('Complet'));
  });

  test('Luxembourg : un compteur en panne n’est pas « complet »', () async {
    final parkings = await fake().service.fetch(luxembourg);

    // « Gare » publie 0 place et « panne ».
    expect(named(parkings, 'Gare').live, isNull);
    expect(said(named(parkings, 'Nobilis')), startsWith('Fermé'));
    final glacis = named(parkings, 'Glacis');
    expect(said(glacis), '1070 places libres sur 1150');
    expect(at(glacis), '2026-12-24T20:19:00');
    expect(garageHoursLabel(glacis), '24\u00A0h/24');
    final bouillon = named(parkings, 'Bouillon');
    expect(bouillon.isParkAndRide, isTrue);
    expect(bouillon.heightLimitCm, 200);
    // Gratuit la première journée, payant ensuite : ni l'un ni l'autre.
    expect(garagePriceLabel(bouillon), isNull);
  });

  group('Pays-Bas', () {
    Map<String, dynamic> status(Map<String, dynamic> fields) => {
      'parkingFacilityDynamicInformation': {
        'facilityActualStatus': {
          'open': true,
          'full': false,
          'parkingCapacity': 200,
          'vacantSpaces': 50,
          'lastUpdated': christmasEve.millisecondsSinceEpoch ~/ 1000 - 60,
          ...fields,
        },
      },
    };

    Future<ParkingGarage> first(Map<String, dynamic> fields) async =>
        (await fake(
          respond: (_) => ok(status(fields)),
        ).service.fetch(rotterdam)).garages.first;

    test('deux garages l’un sur l’autre restent deux garages', () async {
      final parkings = await fake().service.fetch(rotterdam);

      final one = named(parkings, 'Garage Schouwburgplein 1');
      final two = named(parkings, 'Garage Schouwburgplein 2');
      expect(one.distanceTo(two.position), lessThan(30));
      expect(one.totalSpaces, 504);
      expect(two.totalSpaces, 421);
    });

    test('la source se contredit ou s’égare : rien', () async {
      expect(said(await first({})), '50 places libres sur 200');
      // « Complet », avec 190 places libres.
      expect((await first({'full': true, 'vacantSpaces': 190})).live, isNull);
      expect(
        (await first({'full': true, 'vacantSpaces': 3})).live!.isFull,
        isTrue,
      );
      expect(
        (await first({'parkingCapacity': 0, 'vacantSpaces': 0})).live,
        isNull,
      );
      expect((await first({'parkingCapacity': 59461})).live, isNull);
      expect((await first({'vacantSpaces': 30352})).live, isNull);
      expect((await first({'vacantSpaces': -3622})).live, isNull);
      expect((await first({'open': false})).live!.isClosed, isTrue);
    });

    test('un parking qui ne répond pas n’efface pas les autres', () async {
      final parkings = await fake(
        respond: (request) =>
            request.url.path.endsWith('bae90cb2-90cc-4ef7-9752-672ef216a52c')
            ? http.Response('', 500)
            : recordedAnswer(request),
      ).service.fetch(rotterdam);

      expect(named(parkings, 'Garage Schouwburgplein 2').live, isNull);
      expect(named(parkings, 'Garage Meent').live, isNotNull);
    });

    test('rien à demander loin de tout parking connu', () async {
      final api = fake();
      final antwerp = await api.service.fetch(const LatLng(51.2194, 4.4025));

      expect(antwerp.garages, isEmpty);
      expect(antwerp.attributions, isEmpty);
      expect(api.requests, isEmpty);
    });

    test('la liste embarquée est propre', () {
      expect(dutchGarages.length, greaterThan(200));
      expect({
        for (final garage in dutchGarages) garage.id,
      }, hasLength(dutchGarages.length));
      for (final garage in dutchGarages) {
        expect(garage.name, isNot(matches(r'^GAR\d|\(|  |^$')));
        expect(garage.latitude, inInclusiveRange(50.7, 53.6));
        expect(garage.longitude, inInclusiveRange(3.3, 7.3));
        expect(garage.height ?? 200, inInclusiveRange(150, 600));
      }
    });
  });

  group('Singapour', () {
    test('horaires des visiteurs, abonnés, hauteur, genre', () async {
      final parkings = await fake().service.fetch(singapore);

      final cantonment = named(parkings, 'Blk 1 Cantonment Road');
      expect(said(cantonment), '1057 places libres sur 1095');
      expect(garageHoursLabel(cantonment), '7\u00A0h–22\u00A0h\u00A030');
      expect(cantonment.heightLimitCm, 210);
      expect(cantonment.kind, GarageKind.underground);
      expect(
        said(named(parkings, 'Blk 1/7 Everton Park')),
        startsWith('Abonnés uniquement'),
      );
      // « BLK 96 HAVELOCK ROAD MSCP » : à étages, dit à part.
      expect(
        named(parkings, 'Blk 96 Havelock Road').kind,
        GarageKind.multiStorey,
      );
    });

    test('la grille SVY21 se convertit au mètre près', () {
      // Origine de la grille, puis trois parkings calculés à part.
      for (final (x, y, latitude, longitude) in const [
        ('28001.642', '38744.572', 1.3666667, 103.8333333),
        ('27996.7913', '29911.548', 1.286784, 103.83329),
        ('28873.2635', '29983.8819', 1.287438, 103.841165),
        ('28733.8679', '28847.7781', 1.277164, 103.839913),
      ]) {
        final position = SingaporeGarages.positionOf(x, y)!;
        expect(
          const Distance()(position, LatLng(latitude, longitude)),
          lessThan(1),
        );
      }
      expect(SingaporeGarages.positionOf('0', '0'), isNull);
      expect(SingaporeGarages.positionOf(null, '29911'), isNull);
    });
  });

  group('un relevé', () {
    const source = LiveSource(
      id: 'x',
      place: 'X',
      provider: 'X',
      license: 'X',
      url: 'https://example.org',
    );

    LiveOccupancy? reading({int? free, int? total}) =>
        occupancyOf(source, christmasEve, free: free, total: total);

    test('dépasse un peu la capacité, ou beaucoup trop', () {
      expect(reading(free: 105, total: 100)!.freeSpaces, 100);
      expect(reading(free: 300, total: 100), isNull);
      expect(reading(free: 300)!.freeSpaces, 300);
    });

    test('sans heure ou sans nombre, ne dit rien', () {
      expect(occupancyOf(source, null, free: 12), isNull);
      expect(reading(total: 100), isNull);
      expect(reading(free: 0, total: 100)!.isFull, isTrue);
    });

    test('nombres en texte, négatifs, absents', () {
      expect(countOf('12'), 12);
      expect(countOf(-1), isNull);
      expect(countOf(''), isNull);
      expect(capacityOf('0'), isNull);
      expect(heightOf('2,00 m'), 200);
      expect(heightOf(1.85), 185);
      expect(heightOf('190'), 190);
      expect(heightOf('N/A'), isNull);
      expect(heightOf('0.00'), isNull);
    });
  });

  test('un nom tout en capitales se relit', () {
    expect(calmName('HOCHE - CENTRE'), 'Hoche - Centre');
    expect(
      calmName('AVENIDA OESTE - S. AGUSTÍN'),
      'Avenida Oeste - S. Agustín',
    );
    expect(calmName('SAINTE-CLAIRE LES HALLES'), 'Sainte-Claire les Halles');
    expect(calmName('GARE DE L’OUEST'), 'Gare de l’Ouest');
    expect(calmName('BLK 6A EVERTON ROAD'), 'Blk 6A Everton Road');
    expect(calmName('Rihour- Printemps'), 'Rihour - Printemps');
    expect(calmName('Parc Des Pins'), 'Parc des Pins');
    expect(calmName('Place d’Arc'), 'Place d’Arc');
  });

  group('registre', () {
    test('chaque source se nomme, se date et se cite', () {
      expect({
        for (final feed in liveFeeds) feed.source.id,
      }, hasLength(liveFeeds.length));
      for (final feed in liveFeeds) {
        expect(feed.source.provider, isNotEmpty);
        expect(feed.source.license, isNotEmpty);
        expect(Uri.parse(feed.source.url).isScheme('https'), isTrue);
      }
    });

    test('aucune demande ne porte la position exacte', () async {
      for (final feed in liveFeeds) {
        final area = feed.area;
        final north = (area.south + area.north) / 2;
        final east = (area.west + area.east) / 2;
        Future<List<Uri>> ask(double shift) async {
          final api = fake(respond: (_) => http.Response('', 404));
          final point = LatLng(
            double.parse(north.toStringAsFixed(4)) + shift,
            double.parse(east.toStringAsFixed(4)) + shift,
          );
          await api.service.fetch(point).then((_) {}, onError: (_) {});
          return api.requests..sort((a, b) => '$a'.compareTo('$b'));
        }

        // Deux points à cinq mètres l'un de l'autre se confondent.
        final requests = await ask(0.00001);
        expect(requests, await ask(-0.00003), reason: feed.source.id);
        if (feed.source.id != 'nl') {
          expect(requests, isNotEmpty, reason: feed.source.id);
        }
      }
    });
  });
}
