import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/config.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/services/network_client.dart';
import 'package:parking_app/services/paris_city_data_service.dart';

const paris = LatLng(48.8566, 2.3522); // Hôtel de Ville
const ailleurs = LatLng(43.2965, 5.3698); // Marseille
const parisPoint = "geom'POINT(2.3522 48.8566)'";

const garages = ParisCityDataService.garagesDataset;
const charging = ParisCityDataService.chargingDataset;
const roadworks = ParisCityDataService.roadworksDataset;
const tariff = ParisCityDataService.tariffDataset;
const markets = ParisCityDataService.marketsDataset;
const limitedTraffic = ParisCityDataService.limitedTrafficDataset;
const parisRespire = ParisCityDataService.parisRespireDataset;
const residential = ParisCityDataService.residentialDataset;
const meters = ParisCityDataService.metersDataset;

/// Vendredi 13/11/2026, 10 h à Paris.
final now = DateTime.utc(2026, 11, 13, 9);

Map<String, dynamic> garage(
  String id,
  double lat,
  double lon, {
  String users = 'tous',
}) => {
  'id': id,
  'nom': 'PARKING $id',
  'adresse': '1 rue de test, 75004, Paris',
  'url': 'https://example.org/$id',
  'type_usagers': users,
  'gratuit': 0,
  'nb_places': 292,
  'nb_pmr': 6,
  'nb_voitures_electriques': null,
  'nb_2_rm': 66,
  'hauteur_max': 190,
  'tarif_1h': users == 'tous' ? 4.5 : null,
  'tarif_2h': users == 'tous' ? 9.0 : null,
  'tarif_24h': users == 'tous' ? 40.5 : null,
  'tf_15mn_e': users == 'tous' ? 1.15 : null,
  'tf_30mn_e': users == 'tous' ? 2.3 : null,
  'horaire_na': users == 'tous' ? '24h / 24' : 'POUR ABONNES',
  'deleg': 'INDIGO',
  'tel': '0140469561',
  'mis_a_jour': '2026-06-01T02:00:00+00:00',
  'parc_relai': 'NON',
  'info': ['tarif PMR = 2,25 euros'],
  'geo_point_2d': {'lon': lon, 'lat': lat},
};

Map<String, dynamic> chargingPoint(
  String id,
  String status, {
  String address = '4 Rue de Lobau 75004 Paris',
  double lat = 48.856796,
  double lon = 2.3538697,
  String updated = '2026-11-13T03:30:10+00:00',
}) => {
  'id_pdc': id,
  'statut_pdc': status,
  'last_updated': updated,
  'adresse_station': address,
  'coordonneesxy': {'lon': lon, 'lat': lat},
};

Map<String, dynamic> roadwork(
  String id, {
  String status = 'En cours',
  String start = '2026-07-15',
  String end = '2026-12-16',
  String? impact = 'RESTREINTE',
  double lat = 48.8539674,
  double lon = 2.3444115,
}) => {
  'identifiant': id,
  'voie': 'voie $id',
  'objet': 'CREATION_RESEAUX',
  'description': null,
  'precision_localisation': null,
  'date_debut': start,
  'date_fin': end,
  'impact_circulation': impact,
  'impact_circulation_detail': 'Travaux par phase -',
  'niveau_perturbation': 'Perturbant',
  'statut': status,
  'geo_point_2d': {'lon': lon, 'lat': lat},
};

const tariffZone1 = <String, dynamic>{
  'zone': '1',
  'vis_vl_h1_lv': 6.0,
  'vis_vl_h2_lv': 6.0,
  'vis_vl_h3_lv': 12.0,
  'vis_vl_h4_lv': 15.0,
  'vis_vl_h5_lv': 18.0,
  'vis_vl_h6_lv': 18.0,
  'vis_vl_h1_s': 6.0,
  'vis_vl_h2_s': 6.0,
  'vis_vl_h3_s': 12.0,
  'vis_vl_h4_s': 15.0,
  'vis_vl_h5_s': 18.0,
  'vis_vl_h6_s': 18.0,
  'vis_2rm_h1_lv': 3.0,
  'vis_2rm_h2_lv': 3.0,
  'vis_2rm_h3_lv': 6.0,
  'vis_2rm_h4_lv': 7.5,
  'vis_2rm_h5_lv': 9.0,
  'vis_2rm_h6_lv': 9.0,
  'vis_2rm_h1_s': 3.0,
  'vis_2rm_h2_s': 3.0,
  'vis_2rm_h3_s': 6.0,
  'vis_2rm_h4_s': 7.5,
  'vis_2rm_h5_s': 9.0,
  'vis_2rm_h6_s': 9.0,
  'vis_suv_h1': 18.0,
  'vis_suv_h2': 18.0,
  'vis_suv_h3': 36.0,
  'vis_suv_h4': 45.0,
  'vis_suv_h5': 54.0,
  'vis_suv_h6': 54.0,
};

const marketLedruRollin = <String, dynamic>{
  'id_marche': 22,
  'nom_court': 'LEDRU ROLLIN',
  'nom_long': 'MARCHÉ LEDRU ROLLIN',
  'produit': 'Alimentaire',
  'localisation': 'avenue Ledru-Rollin, coté pair',
  'jours_tenue': 'jeudi, samedi',
  'lundi': 0,
  'mardi': 0,
  'mercredi': 0,
  'jeudi': 1,
  'vendredi': 0,
  'samedi': 1,
  'dimanche': 0,
  'h_deb_sem_1': '07:00',
  'h_fin_sem_1': '13:30',
  'h_deb_sam': '07:00',
  'h_fin_sam': '14:30',
  'h_deb_dim': null,
  'h_fin_dim': null,
  'geo_point_2d': {'lon': 2.3545, 'lat': 48.8570},
};

const ztlRecord = <String, dynamic>{
  'id': 'ZTL_1',
  'arrete': '2024P16495',
  'url_arrete': 'https://bovp.apps.paris.fr/doc_num_data.php?explnum_id=31507',
};

const respireRecord = <String, dynamic>{
  'nom': 'MARAIS',
  'type_secteurs': 'Toute l’année',
  'jours': '01',
  'horaires_annee': 'de 10h à 18h',
  'periode_estivale': 'avril-septembre (sauf 1er dimanche du mois)',
  'horaires_ete': 'de 10h à 19h30',
  'dates_specifiques': null,
  'url': 'https://cdn.paris.fr/paris/2019/07/24/5632de2c.pdf',
};

Map<String, dynamic> meter(String id, double lat, double lon) => {
  'numhoro': id,
  'adresse': '10 RUE DE BROSSE',
  'regime': 'MIXTE',
  'acces_pmr': 'Oui',
  'paiement': 'CB + CB sans contact',
  'tarifhor_voiture': 6.0,
  'tarifhor_2r': 3.0,
  'geo_point_2d': {'lon': lon, 'lat': lat},
};

/// Un quartier complet et réaliste autour de l'Hôtel de Ville.
Map<String, List<Object?>> fullNeighbourhood() => {
  garages: [
    garage('LOIN', 48.8631, 2.3396),
    garage('ABONNES', 48.8567, 2.3523, users: 'abonnés'),
    garage('PROCHE', 48.8554, 2.3461),
  ],
  charging: [
    chargingPoint('LOB*1', 'Disponible'),
    chargingPoint(
      'LOB*2',
      'Occupé (en charge)',
      updated: '2026-11-13T08:50:00+00:00',
    ),
    chargingPoint('LOB*3', 'En maintenance'),
    chargingPoint(
      'TEM*1',
      'Disponible',
      address: '36 Rue du Temple 75004 Paris',
      lat: 48.8590,
      lon: 2.3540,
    ),
  ],
  roadworks: [
    roadwork('CP-EN-COURS'),
    roadwork('CP-A-VENIR', status: 'A venir', start: '2026-11-16'),
    roadwork('CP-BARRE', impact: 'BARRAGE_TOTAL', lat: 48.8567, lon: 2.3523),
  ],
  tariff: [tariffZone1],
  markets: [marketLedruRollin],
  limitedTraffic: [ztlRecord],
  parisRespire: [respireRecord],
  residential: [
    {'nom': '4E'},
  ],
  meters: [
    meter('13190101', 48.8554, 2.3540),
    meter('4200201', 48.8579, 2.3545),
  ],
};

String datasetOf(Uri url) => url.pathSegments[url.pathSegments.length - 2];

http.Response jsonResponse(Object? body, [int status = 200]) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// Faux Paris Data : répond par jeu de données, journalise les requêtes et
/// renvoie 404 (non rejoué par le client réseau) pour les jeux en panne.
class FakeParisData {
  FakeParisData(this.payloads, {Set<String>? failing})
    : failing = failing ?? <String>{};

  final Map<String, List<Object?>> payloads;
  final Set<String> failing;
  final List<http.Request> requests = [];

  http.Client get client => MockClient((request) async {
    requests.add(request);
    final dataset = datasetOf(request.url);
    if (failing.contains(dataset)) {
      return jsonResponse({'error_code': 'ODSQLError'}, 404);
    }
    final results = payloads[dataset] ?? const [];
    return jsonResponse({'total_count': results.length, 'results': results});
  });

  List<String> get datasets => [
    for (final request in requests) datasetOf(request.url),
  ];

  http.Request requestFor(String dataset) =>
      requests.singleWhere((request) => datasetOf(request.url) == dataset);

  String whereOf(String dataset) =>
      requestFor(dataset).url.queryParameters['where']!;

  int countFor(String dataset) =>
      datasets.where((name) => name == dataset).length;
}

void main() {
  group('fetchInsights', () {
    test('assemble les huit sources autour de la destination', () async {
      final api = FakeParisData(fullNeighbourhood());
      final service = ParisCityDataService(
        client: api.client,
        clock: () => now,
      );

      final insights = await service.fetchInsights(paris);

      expect(insights.unavailableSources, isEmpty);
      expect(insights.fetchedAt, now);

      // Parkings triés par distance, abonnés compris.
      expect(insights.garages.map((g) => g.id), ['ABONNES', 'PROCHE', 'LOIN']);
      expect(insights.publicGarages.map((g) => g.id), ['PROCHE', 'LOIN']);
      expect(insights.nearestPublicGarage(paris)!.id, 'PROCHE');
      expect(insights.garages[1].price1h, 4.5);

      // Belib' agrégé par station.
      expect(insights.chargingStations, hasLength(2));
      final lobau = insights.chargingStations.first;
      expect(lobau.address, '4 Rue de Lobau 75004 Paris');
      expect(lobau.totalPoints, 3);
      expect(lobau.availablePoints, 1);
      expect(lobau.occupiedPoints, 1);
      expect(lobau.unavailablePoints, 1);
      expect(lobau.lastUpdated, DateTime.utc(2026, 11, 13, 8, 50));
      expect(insights.availableChargingPoints, 2);

      // Seuls les chantiers actifs le 13/11 sont gardés, le plus proche
      // d'abord.
      expect(insights.roadworks.map((r) => r.id), ['CP-BARRE', 'CP-EN-COURS']);
      expect(insights.roadworks.first.isRoadClosed, isTrue);
      expect(insights.roadworks.last.impactLabel, 'Circulation restreinte');

      expect(insights.tariff!.zone, '1');
      expect(insights.tariff!.costFor(const Duration(hours: 2)), 12);

      expect(insights.markets.single.name, 'MARCHÉ LEDRU ROLLIN');
      expect(insights.markets.single.isHeldOn(DateTime.saturday), isTrue);

      expect(insights.restrictedZones.map((z) => z.kind), [
        RestrictedZoneKind.limitedTraffic,
        RestrictedZoneKind.parisRespire,
      ]);
      expect(
        insights.restrictedZones.first.summary,
        'Zone à trafic limité · arrêté 2024P16495',
      );
      expect(insights.restrictedZones.last.name, 'Paris Respire MARAIS');
      expect(insights.restrictedZones.last.rawDaysCode, '01');

      expect(insights.residentialSector, '4E');

      expect(insights.meters.map((m) => m.id), ['13190101', '4200201']);
      expect(insights.meters.first.paymentModes, ['CB', 'CB sans contact']);

      // Une requête par jeu de données (neuf jeux pour huit sources).
      expect(api.datasets.toSet(), {
        garages,
        charging,
        roadworks,
        tariff,
        markets,
        limitedTraffic,
        parisRespire,
        residential,
        meters,
      });
      expect(api.requests, hasLength(9));
    });

    test(
      'interroge le bon jeu, le bon filtre et les bonnes coordonnées',
      () async {
        final api = FakeParisData(fullNeighbourhood());
        final service = ParisCityDataService(
          client: api.client,
          clock: () => now,
        );

        await service.fetchInsights(paris);

        expect(
          api.whereOf(garages),
          'within_distance(geo_point_2d, $parisPoint, 1200m)',
        );
        expect(
          api.whereOf(charging),
          'within_distance(coordonneesxy, $parisPoint, 500m)',
        );
        expect(
          api.whereOf(roadworks),
          'within_distance(geo_shape, $parisPoint, 700m)',
        );
        expect(
          api.whereOf(markets),
          'within_distance(geo_shape, $parisPoint, 400m)',
        );
        expect(
          api.whereOf(meters),
          'within_distance(geo_point_2d, $parisPoint, 250m)',
        );
        for (final dataset in [
          tariff,
          limitedTraffic,
          parisRespire,
          residential,
        ]) {
          expect(
            api.whereOf(dataset),
            'intersects(geo_shape, $parisPoint)',
            reason: dataset,
          );
        }

        for (final request in api.requests) {
          final dataset = datasetOf(request.url);
          expect(
            request.url.path,
            '/api/explore/v2.1/catalog/datasets/$dataset/records',
          );
          expect(request.url.host, 'opendata.paris.fr');
          expect(request.method, 'GET');
          expect(request.headers['User-Agent'], kUserAgent);
          // Les polygones ne sont pas téléchargés, sauf l'emprise des
          // marchés : elle sert à mesurer, sur l'appareil, si la voiture
          // garée est dessus.
          final select = request.url.queryParameters['select']!;
          expect(
            select.split(',').contains('geo_shape'),
            dataset == ParisCityDataService.marketsDataset,
            reason: dataset,
          );
          expect(request.url.queryParameters['offset'], '0');
        }

        expect(
          api.requestFor(garages).url.queryParameters['select'],
          contains('tf_15mn_e'),
        );
        expect(
          api.requestFor(charging).url.queryParameters['select'],
          'id_pdc,statut_pdc,last_updated,adresse_station,coordonneesxy',
        );
        expect(
          api.requestFor(tariff).url.queryParameters['select'],
          allOf(contains('vis_vl_h6_lv'), contains('vis_suv_h6')),
        );

        // Horodateurs : tri serveur par distance et troncature aux plus proches.
        final meterQuery = api.requestFor(meters).url.queryParameters;
        expect(meterQuery['order_by'], 'distance(geo_point_2d, $parisPoint)');
        expect(meterQuery['limit'], '5');
        expect(api.requestFor(garages).url.queryParameters['limit'], '100');
        expect(
          api.requestFor(garages).url.queryParameters.containsKey('order_by'),
          isFalse,
        );
        // Belib : ordre stable pour une pagination sans doublon.
        expect(
          api.requestFor(charging).url.queryParameters['order_by'],
          'id_pdc',
        );
      },
    );

    test(
      'une source en panne est listée sans faire échouer les autres',
      () async {
        final api = FakeParisData(fullNeighbourhood(), failing: {roadworks});
        final service = ParisCityDataService(
          client: api.client,
          clock: () => now,
        );

        final insights = await service.fetchInsights(paris);

        expect(insights.unavailableSources, {CityDataSource.roadworks});
        expect(insights.isAvailable(CityDataSource.roadworks), isFalse);
        expect(insights.roadworks, isEmpty);
        expect(insights.garages, hasLength(3));
        expect(insights.chargingStations, hasLength(2));
        expect(insights.tariff, isNotNull);
        expect(insights.markets, hasLength(1));
        expect(insights.restrictedZones, hasLength(2));
        expect(insights.residentialSector, '4E');
        expect(insights.meters, hasLength(2));
      },
    );

    test('chaque source peut tomber seule', () async {
      const datasetBySource = {
        CityDataSource.garages: garages,
        CityDataSource.charging: charging,
        CityDataSource.roadworks: roadworks,
        CityDataSource.tariff: tariff,
        CityDataSource.markets: markets,
        CityDataSource.restrictedZones: parisRespire,
        CityDataSource.residentialSector: residential,
        CityDataSource.meters: meters,
      };
      expect(datasetBySource.keys.toSet(), CityDataSource.values.toSet());

      for (final entry in datasetBySource.entries) {
        final api = FakeParisData(fullNeighbourhood(), failing: {entry.value});
        final service = ParisCityDataService(
          client: api.client,
          clock: () => now,
        );

        final insights = await service.fetchInsights(paris);

        expect(insights.unavailableSources, {entry.key}, reason: entry.value);
      }
    });

    test(
      'ZTL en panne : toute la source « zones » est marquée inconnue',
      () async {
        final api = FakeParisData(
          fullNeighbourhood(),
          failing: {limitedTraffic},
        );
        final service = ParisCityDataService(
          client: api.client,
          clock: () => now,
        );

        final insights = await service.fetchInsights(paris);

        expect(insights.unavailableSources, {CityDataSource.restrictedZones});
        expect(insights.restrictedZones, isEmpty);
      },
    );

    test(
      'tout en panne : aucune exception, huit sources indisponibles',
      () async {
        final service = ParisCityDataService(
          client: MockClient(
            (_) async => http.Response('<html>oups</html>', 200),
          ),
          clock: () => now,
        );

        final insights = await service.fetchInsights(paris);

        expect(insights.unavailableSources, CityDataSource.values.toSet());
        expect(insights.garages, isEmpty);
        expect(insights.tariff, isNull);
        expect(insights.residentialSector, isNull);
        expect(insights.fetchedAt, now);
      },
    );

    test('service fermé : aucune exception non plus', () async {
      final api = FakeParisData(fullNeighbourhood());
      final service = ParisCityDataService(client: api.client)..close();

      final insights = await service.fetchInsights(paris);

      expect(insights.unavailableSources, CityDataSource.values.toSet());
      expect(api.requests, isEmpty);
    });

    test('hors de Paris : agrégat vide, aucun appel réseau', () async {
      final api = FakeParisData(fullNeighbourhood());
      final service = ParisCityDataService(client: api.client);

      final insights = await service.fetchInsights(ailleurs);

      expect(insights.garages, isEmpty);
      expect(insights.tariff, isNull);
      expect(insights.unavailableSources, isEmpty);
      expect(insights.fetchedAt, isNull);
      expect(await service.fetchGarages(ailleurs), isEmpty);
      expect(await service.fetchChargingStations(ailleurs), isEmpty);
      expect(await service.fetchRoadworks(ailleurs), isEmpty);
      expect(await service.fetchTariff(ailleurs), isNull);
      expect(await service.fetchMarkets(ailleurs), isEmpty);
      expect(await service.fetchRestrictedZones(ailleurs), isEmpty);
      expect(await service.fetchResidentialSector(ailleurs), isNull);
      expect(await service.fetchMeters(ailleurs), isEmpty);
      expect(api.requests, isEmpty);
    });
  });

  group('cache', () {
    test('un deuxième appel ne déclenche aucune requête', () async {
      final api = FakeParisData(fullNeighbourhood());
      final service = ParisCityDataService(
        client: api.client,
        clock: () => now,
      );

      final first = await service.fetchInsights(paris);
      final second = await service.fetchInsights(paris);

      expect(api.requests, hasLength(9));
      expect(second.garages.map((g) => g.id), first.garages.map((g) => g.id));
      expect(second.residentialSector, '4E');
      expect(second.unavailableSources, isEmpty);
    });

    test('la clé absorbe le bruit de géocodage (4 décimales)', () async {
      final api = FakeParisData(fullNeighbourhood());
      final service = ParisCityDataService(
        client: api.client,
        clock: () => now,
      );

      await service.fetchInsights(paris);
      await service.fetchInsights(const LatLng(48.85661, 2.35219));
      expect(api.requests, hasLength(9));

      await service.fetchInsights(const LatLng(48.8576, 2.3522));
      expect(api.requests, hasLength(18));
    });

    test('Belib expire après 90 s, le reste après 10 min', () async {
      var current = now;
      final api = FakeParisData(fullNeighbourhood());
      final service = ParisCityDataService(
        client: api.client,
        clock: () => current,
      );

      await service.fetchInsights(paris);
      expect(api.requests, hasLength(9));

      current = now.add(const Duration(seconds: 89));
      await service.fetchInsights(paris);
      expect(api.requests, hasLength(9));

      current = now.add(const Duration(seconds: 91));
      await service.fetchInsights(paris);
      expect(api.requests, hasLength(10));
      expect(api.countFor(charging), 2);

      // 10 min 01 s après le premier chargement : tout est rechargé, y
      // compris Belib (rechargé à +91 s, donc expiré depuis longtemps).
      current = now.add(const Duration(minutes: 10, seconds: 1));
      await service.fetchInsights(paris);
      expect(api.requests, hasLength(19));
      expect(api.countFor(charging), 3);
      expect(api.countFor(garages), 2);
    });

    test('durées de vie configurables', () async {
      var current = now;
      final api = FakeParisData(fullNeighbourhood());
      final service = ParisCityDataService(
        client: api.client,
        cacheTtl: const Duration(hours: 1),
        liveCacheTtl: const Duration(seconds: 10),
        clock: () => current,
      );

      await service.fetchChargingStations(paris);
      await service.fetchGarages(paris);
      current = now.add(const Duration(seconds: 11));
      await service.fetchChargingStations(paris);
      await service.fetchGarages(paris);

      expect(api.countFor(charging), 2);
      expect(api.countFor(garages), 1);
    });

    test('une erreur n est jamais mémorisée', () async {
      final api = FakeParisData(fullNeighbourhood(), failing: {roadworks});
      final service = ParisCityDataService(
        client: api.client,
        clock: () => now,
      );

      final broken = await service.fetchInsights(paris);
      expect(broken.unavailableSources, {CityDataSource.roadworks});

      api.failing.clear();
      final repaired = await service.fetchInsights(paris);

      expect(repaired.unavailableSources, isEmpty);
      expect(repaired.roadworks, hasLength(2));
      // Seule la source en panne est redemandée.
      expect(api.requests, hasLength(10));
      expect(api.countFor(roadworks), 2);
    });

    test('une réponse vide ou nulle est mémorisée elle aussi', () async {
      final api = FakeParisData({});
      final service = ParisCityDataService(
        client: api.client,
        clock: () => now,
      );

      expect(await service.fetchTariff(paris), isNull);
      expect(await service.fetchTariff(paris), isNull);
      expect(await service.fetchResidentialSector(paris), isNull);
      expect(await service.fetchResidentialSector(paris), isNull);
      expect(await service.fetchRestrictedZones(paris), isEmpty);
      expect(await service.fetchRestrictedZones(paris), isEmpty);

      expect(api.countFor(tariff), 1);
      expect(api.countFor(residential), 1);
      expect(api.countFor(limitedTraffic), 1);
      expect(api.countFor(parisRespire), 1);
    });

    test('deux appels simultanés partagent la même requête', () async {
      final api = FakeParisData(fullNeighbourhood());
      final service = ParisCityDataService(
        client: api.client,
        clock: () => now,
      );

      final results = await Future.wait([
        service.fetchGarages(paris),
        service.fetchGarages(paris),
      ]);

      expect(api.countFor(garages), 1);
      expect(results.first.map((g) => g.id), results.last.map((g) => g.id));
    });

    test('le rayon fait partie de la clé', () async {
      final api = FakeParisData(fullNeighbourhood());
      final service = ParisCityDataService(
        client: api.client,
        clock: () => now,
      );

      await service.fetchGarages(paris);
      await service.fetchGarages(paris, radiusMeters: 600);

      expect(api.countFor(garages), 2);
      expect(
        api.requests.last.url.queryParameters['where'],
        'within_distance(geo_point_2d, $parisPoint, 600m)',
      );
    });
  });

  group('sources', () {
    test('une ligne malformée est ignorée, les autres sont gardées', () async {
      final api = FakeParisData({
        garages: [
          'oops',
          null,
          42,
          {'id': 'SANS-POSITION', 'nom': 'X'},
          {
            'geo_point_2d': {'lon': 2.35, 'lat': 48.85},
          },
          garage('BON', 48.8554, 2.3461),
        ],
        charging: [
          chargingPoint('LOB*1', 'Disponible'),
          {
            'id_pdc': 'EPX18*65*6*1',
            'statut_pdc': 'Mise en service planifiée',
            'last_updated': '2026-11-13T03:30:10+00:00',
            'adresse_station': null,
            'coordonneesxy': null,
          },
        ],
        roadworks: [
          {'identifiant': 'CP-SANS-POSITION', 'voie': 'rue X'},
          roadwork('CP-BON'),
        ],
        tariff: [
          {'zone': null},
          tariffZone1,
        ],
        markets: [
          {'id_marche': 1, 'nom_court': 'SANS POSITION'},
          marketLedruRollin,
        ],
        limitedTraffic: [
          {'url_arrete': 'https://example.org'},
          ztlRecord,
        ],
        parisRespire: [
          {'horaires_annee': 'de 10h à 18h'},
        ],
        residential: [
          {'nom': '  '},
          {'nom': 42},
          {'nom': '20M'},
        ],
        meters: [
          {'numhoro': null, 'adresse': 'X'},
          meter('BON', 48.8554, 2.3540),
        ],
      });
      final service = ParisCityDataService(
        client: api.client,
        clock: () => now,
      );

      final insights = await service.fetchInsights(paris);

      expect(insights.unavailableSources, isEmpty);
      expect(insights.garages.single.id, 'BON');
      expect(insights.chargingStations.single.totalPoints, 1);
      expect(insights.roadworks.single.id, 'CP-BON');
      expect(insights.tariff!.zone, '1');
      expect(insights.markets.single.id, '22');
      expect(
        insights.restrictedZones.single.kind,
        RestrictedZoneKind.limitedTraffic,
      );
      expect(insights.residentialSector, '20M');
      expect(insights.meters.single.id, 'BON');
    });

    test('Belib : charge toutes les pages puis agrège', () async {
      final points = [
        for (var i = 0; i < 150; i++)
          chargingPoint(
            'PDC-$i',
            i.isEven ? 'Disponible' : 'Occupé (en charge)',
            address: 'Station ${i ~/ 50}',
            lat: 48.8566 + (i ~/ 50) * 0.001,
          ),
      ];
      final offsets = <String?>[];
      final service = ParisCityDataService(
        client: MockClient((request) async {
          final offset = int.parse(request.url.queryParameters['offset']!);
          offsets.add(request.url.queryParameters['offset']);
          expect(request.url.queryParameters['limit'], '100');
          return jsonResponse({
            'total_count': points.length,
            'results': points.skip(offset).take(100).toList(),
          });
        }),
        clock: () => now,
      );

      final stations = await service.fetchChargingStations(paris);

      expect(offsets, ['0', '100']);
      expect(stations.map((s) => s.address), [
        'Station 0',
        'Station 1',
        'Station 2',
      ]);
      expect(stations.map((s) => s.totalPoints), [50, 50, 50]);
      expect(stations.map((s) => s.availablePoints), [25, 25, 25]);
      expect(stations.map((s) => s.occupiedPoints), [25, 25, 25]);
    });

    test('chantiers : filtre par date, sans nouvelle requête', () async {
      final api = FakeParisData({
        roadworks: [
          roadwork('EN-COURS', start: '2026-07-15', end: '2026-12-16'),
          roadwork(
            'A-VENIR',
            status: 'A venir',
            start: '2026-11-16',
            end: '2026-11-20',
          ),
          roadwork(
            'RETARD-DE-STATUT',
            status: 'A venir',
            start: '2026-11-09',
            end: '2026-12-18',
          ),
          roadwork(
            'PROLONGE',
            status: 'Prolongé',
            start: '2018-07-23',
            end: '2026-10-01',
          ),
        ],
      });
      final service = ParisCityDataService(
        client: api.client,
        clock: () => now,
      );

      final today = await service.fetchRoadworks(paris);
      final nextWeek = await service.fetchRoadworks(
        paris,
        at: DateTime.utc(2026, 11, 17, 9),
      );
      final nextYear = await service.fetchRoadworks(
        paris,
        at: DateTime.utc(2027, 6, 1, 9),
      );

      expect(today.map((r) => r.id).toSet(), {
        'EN-COURS',
        'RETARD-DE-STATUT',
        'PROLONGE',
      });
      expect(nextWeek.map((r) => r.id).toSet(), {
        'EN-COURS',
        'A-VENIR',
        'RETARD-DE-STATUT',
        'PROLONGE',
      });
      // Les statuts « En cours » / « Prolongé » priment sur la date de fin.
      expect(nextYear.map((r) => r.id).toSet(), {'EN-COURS', 'PROLONGE'});
      expect(api.countFor(roadworks), 1);
    });

    test('horodateurs : garde les plus proches, triés', () async {
      final api = FakeParisData({
        meters: [
          meter('LOIN', 48.8580, 2.3545),
          meter('PROCHE', 48.8567, 2.3523),
          meter('MOYEN', 48.8560, 2.3530),
        ],
      });
      final service = ParisCityDataService(
        client: api.client,
        clock: () => now,
      );

      final found = await service.fetchMeters(paris, maxResults: 3);

      expect(found.map((m) => m.id), ['PROCHE', 'MOYEN', 'LOIN']);
      expect(api.requestFor(meters).url.queryParameters['limit'], '3');
    });

    test('tarif et secteur résidentiel par point', () async {
      final api = FakeParisData({
        tariff: [tariffZone1],
        residential: [
          {'nom': '4E'},
        ],
      });
      final service = ParisCityDataService(
        client: api.client,
        clock: () => now,
      );

      final zone = await service.fetchTariff(paris);
      final sector = await service.fetchResidentialSector(paris);

      expect(zone!.costFor(const Duration(hours: 6)), 75);
      expect(sector, '4E');
      expect(api.whereOf(tariff), 'intersects(geo_shape, $parisPoint)');
      expect(api.whereOf(residential), 'intersects(geo_shape, $parisPoint)');
    });

    test('erreur HTTP : NetworkHttpException typée', () async {
      final api = FakeParisData(fullNeighbourhood(), failing: {garages});
      final service = ParisCityDataService(client: api.client);

      await expectLater(
        service.fetchGarages(paris),
        throwsA(
          isA<NetworkHttpException>().having(
            (error) => error.statusCode,
            'statusCode',
            404,
          ),
        ),
      );
    });

    test('charge utile invalide : NetworkPayloadException typée', () async {
      final notJson = ParisCityDataService(
        client: MockClient((_) async => http.Response('<html>', 200)),
      );
      final wrongShape = ParisCityDataService(
        client: MockClient((_) async => jsonResponse({'results': 'oops'})),
      );
      final notAnObject = ParisCityDataService(
        client: MockClient((_) async => jsonResponse([1, 2, 3])),
      );

      await expectLater(
        notJson.fetchMarkets(paris),
        throwsA(isA<NetworkPayloadException>()),
      );
      await expectLater(
        wrongShape.fetchTariff(paris),
        throwsA(isA<NetworkPayloadException>()),
      );
      await expectLater(
        notAnObject.fetchMeters(paris),
        throwsA(isA<NetworkPayloadException>()),
      );
      await expectLater(
        wrongShape.fetchRestrictedZones(paris),
        throwsA(isA<NetworkPayloadException>()),
      );
      await expectLater(
        wrongShape.fetchResidentialSector(paris),
        throwsA(isA<NetworkPayloadException>()),
      );
      await expectLater(
        wrongShape.fetchChargingStations(paris),
        throwsA(isA<NetworkPayloadException>()),
      );
      await expectLater(
        wrongShape.fetchRoadworks(paris),
        throwsA(isA<NetworkPayloadException>()),
      );
    });

    test('rayon invalide : ArgumentError, aucun appel réseau', () async {
      final api = FakeParisData({});
      final service = ParisCityDataService(client: api.client);

      await expectLater(
        service.fetchGarages(paris, radiusMeters: 0),
        throwsArgumentError,
      );
      await expectLater(
        service.fetchMeters(paris, maxResults: -1),
        throwsArgumentError,
      );
      expect(api.requests, isEmpty);
    });
  });

  group('configuration', () {
    test('baseUrl remplaçable, barre finale tolérée', () async {
      final api = FakeParisData(fullNeighbourhood());
      final service = ParisCityDataService(
        client: api.client,
        baseUrl: 'https://paris.example.test/catalog/datasets/',
      );

      await service.fetchGarages(paris);

      expect(
        api.requests.single.url.toString(),
        startsWith(
          'https://paris.example.test/catalog/datasets/$garages/records?',
        ),
      );
    });

    test('baseUrl non sécurisée refusée', () {
      expect(
        () => ParisCityDataService(baseUrl: 'http://opendata.paris.fr/api'),
        throwsA(isA<NetworkConfigurationException>()),
      );
    });

    test(
      'après close, les méthodes par source lèvent une erreur typée',
      () async {
        final service = ParisCityDataService(client: FakeParisData({}).client)
          ..close();

        await expectLater(
          service.fetchGarages(paris),
          throwsA(isA<NetworkClientClosedException>()),
        );
      },
    );
  });
}
