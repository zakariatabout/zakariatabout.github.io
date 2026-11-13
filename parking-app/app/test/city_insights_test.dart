import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/services/paris_time.dart';

// Extraits réels de Paris Data, relevés le 13/11/2026 (champs utiles
// uniquement).

const hotelDeVille = LatLng(48.8566, 2.3522);

Map<String, dynamic> garageRecord() => {
  'id': '75104-P-010',
  'nom': 'NOTRE DAME ILE DE LA CITE',
  'adresse': '1 ter boulevard du palais, 75004, Paris',
  'url': 'https://fr.parkindigo.com/parking/paris-75004/lutece-75040700',
  'type_usagers': 'tous',
  'gratuit': 0,
  'nb_places': 292,
  'nb_pmr': 6,
  'nb_voitures_electriques': null,
  'nb_2_rm': 66,
  'hauteur_max': 190,
  'tarif_1h': 4.5,
  'tarif_2h': 9.0,
  'tarif_24h': 40.5,
  'tf_15mn_e': 1.15,
  'tf_30mn_e': 2.3,
  'horaire_na': '24h / 24',
  'deleg': 'INDIGO',
  'tel': '0140469561',
  'mis_a_jour': '2026-06-01T02:00:00+00:00',
  'parc_relai': 'NON',
  'info': [
    'tarif petit rouleur -40 % = contacter le parc',
    'tarif PMR = 2,25 euros',
  ],
  'geo_point_2d': {'lon': 2.346124739830171, 'lat': 48.85543437984084},
};

Map<String, dynamic> subscriberGarageRecord() => {
  'id': '75115-P-157',
  'nom': 'FREMICOURT',
  'type_usagers': 'abonnés',
  'gratuit': 0,
  'nb_places': 195,
  'hauteur_max': 190,
  'tarif_1h': null,
  'tarif_2h': null,
  'tarif_24h': null,
  'tf_15mn_e': null,
  'tf_30mn_e': null,
  'horaire_na': 'POUR ABONNES',
  'parc_relai': 'NON',
  'info': null,
  'geo_point_2d': {'lon': 2.2985, 'lat': 48.8489},
};

/// Parking Bastille (Indigo), tel que publié le 13/11/2026 avec toute sa
/// grille horaire.
Map<String, dynamic> bastilleRecord() => {
  'id': '75112-P-029',
  'nom': 'BASTILLE',
  'adresse': '29 boulevard de la bastille, 75012, Paris',
  'url': 'https://fr.parkindigo.com/parking/paris-75012/bastille-75121100',
  'type_usagers': 'tous',
  'gratuit': 0,
  'nb_places': 442,
  'nb_pmr': 5,
  'nb_voitures_electriques': null,
  'nb_2_rm': 27,
  'nb_velo': 80,
  'hauteur_max': 190,
  'tf_15mn_e': 1.2,
  'tf_30mn_e': 2.4,
  'tarif_1h': 4.8,
  'tf_1h30_e': 7.2,
  'tarif_2h': 9.6,
  'tarif_3h': 14.4,
  'tarif_4h': 19.2,
  'tf_7h_e': 33.6,
  'tf_8h_e': 38.4,
  'tf_9h_e': 43.2,
  'tf_10h_e': 43.2,
  'tf_11h_e': 43.2,
  'tf_12h_e': 43.2,
  'tarif_24h': 43.2,
  'tf_15mn_mo': 0.45,
  'tf_30mn_mo': 0.85,
  'tmoto_1ehe': 1.65,
  'tf_24h_mot': 14.85,
  'pass_2rm_1h': 0.8,
  'abo_resident': 175.0,
  'abo_non_resident': 219.0,
  'date_th': '2026-02-01T01:00:00+00:00',
  'horaire_na': '24h / 24',
  'deleg': 'INDIGO',
  'tel': '0143467415',
  'mis_a_jour': '2026-06-01T02:00:00+00:00',
  'parc_relai': 'NON',
  'info': [
    'tarif petit rouleur -40 % : contacter le parc',
    'tarif PMR = 2,40 euros',
  ],
  'geo_point_2d': {'lon': 2.3681824501021067, 'lat': 48.8494860342755},
};

/// Parc Hector Malot (Saemes), réservé aux abonnés : aucune grille horaire,
/// une date de grille sentinelle, deux abonnements mensuels.
Map<String, dynamic> hectorMalotRecord() => {
  'id': '75112-P-115',
  'nom': 'HECTOR MALOT',
  'adresse': '61 quater avenue daumesnil, 75012, Paris',
  'url': 'https://www.saemes.fr/fr/parking/parking-hector-malot',
  'type_usagers': 'abonnés',
  'gratuit': 0,
  'nb_places': 438,
  'nb_pmr': 6,
  'nb_2_rm': 43,
  'nb_velo': 7,
  'hauteur_max': 200,
  'tarif_1h': null,
  'tarif_24h': null,
  'tmoto_1ehe': null,
  'pass_2rm_1h': null,
  'abo_resident': 110.0,
  'abo_non_resident': 159.0,
  'date_th': '1900-01-01T00:09:21+00:00',
  'horaire_na': 'POUR ABONNES',
  'deleg': 'SAEMES',
  'tel': '0144829999',
  'mis_a_jour': '2026-06-01T02:00:00+00:00',
  'parc_relai': 'NON',
  'info': null,
  'geo_point_2d': {'lon': 2.376331922012288, 'lat': 48.84690130645877},
};

/// Élément OpenStreetMap tel que rendu par Overpass (`out center tags`).
Map<String, dynamic> osmNode(
  int id,
  Map<String, Object?> tags, {
  double lat = 48.8527,
  double lon = 2.3725,
}) => {'type': 'node', 'id': id, 'lat': lat, 'lon': lon, 'tags': tags};

/// Q-Park Bastille Saint Antoine, relevé à Overpass le 13/11/2026.
Map<String, dynamic> osmQPark() => osmNode(3992830925, {
  'access': 'yes',
  'amenity': 'parking',
  'brand': 'Q-Park',
  'fee': 'yes',
  'layer': '-1',
  'name': 'Q-Park Bastille Saint Antoine',
  'operator': 'Q-Park',
  'parking': 'underground',
  'website': 'https://www.q-park.fr/fr-fr/villes/paris/bastille-saint-antoine/',
});

Map<String, dynamic> chargingRecord(
  String id,
  String status, {
  String? address = '4 Rue de Lobau 75004 Paris',
  String updated = '2026-11-13T03:30:10+00:00',
  Object? position = const {'lon': 2.3538697, 'lat': 48.856796},
}) => {
  'id_pdc': id,
  'statut_pdc': status,
  'last_updated': updated,
  'adresse_station': address,
  'coordonneesxy': position,
};

Map<String, dynamic> roadworkRecord({
  String? id = 'CP002958',
  String? street = 'pont Saint Michel',
  String? subject = 'CREATION_RESEAUX',
  String? impact = 'RESTREINTE',
  String? detail = 'Travaux par phase avec circulation restreinte -',
  String? status = 'En cours',
  String? start = '2026-07-15',
  String? end = '2026-12-16',
  Object? position = const {'lon': 2.344411485730561, 'lat': 48.8539674108},
}) => {
  'identifiant': id,
  'voie': street,
  'objet': subject,
  'description': null,
  'precision_localisation': null,
  'date_debut': start,
  'date_fin': end,
  'impact_circulation': impact,
  'impact_circulation_detail': detail,
  'niveau_perturbation': 'Très perturbant',
  'statut': status,
  'geo_point_2d': position,
};

Map<String, dynamic> tariffZone1Record() => {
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

Map<String, dynamic> tariffZone2Record() => {
  'zone': '2',
  'vis_vl_h1_lv': 4.0,
  'vis_vl_h2_lv': 4.0,
  'vis_vl_h3_lv': 8.0,
  'vis_vl_h4_lv': 10.0,
  'vis_vl_h5_lv': 12.0,
  'vis_vl_h6_lv': 12.0,
  'vis_vl_h1_s': 4.0,
  'vis_vl_h2_s': 4.0,
  'vis_vl_h3_s': 8.0,
  'vis_vl_h4_s': 10.0,
  'vis_vl_h5_s': 12.0,
  'vis_vl_h6_s': 12.0,
  'vis_2rm_h1_lv': 2.0,
  'vis_2rm_h2_lv': 2.0,
  'vis_2rm_h3_lv': 4.0,
  'vis_2rm_h4_lv': 5.0,
  'vis_2rm_h5_lv': 6.0,
  'vis_2rm_h6_lv': 6.0,
  'vis_2rm_h1_s': 2.0,
  'vis_2rm_h2_s': 2.0,
  'vis_2rm_h3_s': 4.0,
  'vis_2rm_h4_s': 5.0,
  'vis_2rm_h5_s': 6.0,
  'vis_2rm_h6_s': 6.0,
  'vis_suv_h1': 12.0,
  'vis_suv_h2': 12.0,
  'vis_suv_h3': 24.0,
  'vis_suv_h4': 30.0,
  'vis_suv_h5': 36.0,
  'vis_suv_h6': 36.0,
};

/// Marché Ledru-Rollin : jeudi 07:00–13:30 et samedi 07:00–14:30.
Map<String, dynamic> marketRecord() => {
  'id_marche': 22,
  'nom_court': 'LEDRU ROLLIN',
  'nom_long': 'MARCHÉ LEDRU ROLLIN',
  'produit': 'Alimentaire',
  'localisation':
      'avenue Ledru-Rollin, coté pair, entre les rues de Lyon et de Bercy',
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
  'geo_point_2d': {'lon': 2.3704187659243154, 'lat': 48.84729072928233},
};

Map<String, dynamic> meterRecord() => {
  'numhoro': '13190101',
  'adresse': '10 RUE DE BROSSE',
  'regime': 'MIXTE',
  'acces_pmr': 'Oui',
  'paiement': 'CB + CB sans contact',
  'tarifhor_voiture': 6.0,
  'tarifhor_2r': 3.0,
  'geo_point_2d': {'lon': 2.3539731593345974, 'lat': 48.85536931983225},
};

/// Heure civile de Paris en novembre 2026 (UTC+1). Le 12 est un jeudi.
DateTime parisNovember(int day, int hour, [int minute = 0]) =>
    atParis(DateTime.utc(2026, 11, day, hour - 1, minute));

Matcher sameMomentAs(DateTime expected) => predicate<DateTime>(
  (actual) => actual.isAtSameMomentAs(expected),
  'même instant que $expected',
);

void main() {
  group('ParkingGarage', () {
    test('lit un parking public réel', () {
      final garage = ParkingGarage.fromRecord(garageRecord())!;

      expect(garage.id, '75104-P-010');
      expect(garage.name, 'NOTRE DAME ILE DE LA CITE');
      expect(garage.address, '1 ter boulevard du palais, 75004, Paris');
      expect(garage.position.latitude, closeTo(48.855434, 1e-6));
      expect(garage.position.longitude, closeTo(2.346125, 1e-6));
      expect(garage.isPublic, isTrue);
      expect(garage.isFree, isFalse);
      expect(garage.totalSpaces, 292);
      expect(garage.pmrSpaces, 6);
      expect(garage.evSpaces, isNull);
      expect(garage.motorbikeSpaces, 66);
      expect(garage.heightLimitCm, 190);
      expect(garage.price15min, 1.15);
      expect(garage.price30min, 2.3);
      expect(garage.price1h, 4.5);
      expect(garage.price2h, 9.0);
      expect(garage.price24h, 40.5);
      expect(garage.hoursLabel, '24h / 24');
      expect(garage.operatorName, 'INDIGO');
      expect(garage.phone, '0140469561');
      expect(garage.url, startsWith('https://fr.parkindigo.com/'));
      expect(garage.isParkAndRide, isFalse);
      expect(garage.notes, hasLength(2));
      expect(garage.notes.last, 'tarif PMR = 2,25 euros');
      expect(garage.sourceUpdatedAt, DateTime.utc(2026, 6, 1, 2));
    });

    test(
      'un parc réservé aux abonnés n est pas public et n a pas de tarif',
      () {
        final garage = ParkingGarage.fromRecord(subscriberGarageRecord())!;

        expect(garage.isPublic, isFalse);
        expect(garage.price1h, isNull);
        expect(garage.price24h, isNull);
        expect(garage.hoursLabel, 'POUR ABONNES');
        expect(garage.notes, isEmpty);
      },
    );

    test('reconnaît un parc relais et la gratuité', () {
      final garage = ParkingGarage.fromRecord(
        garageRecord()..addAll({'parc_relai': 'OUI', 'gratuit': 1}),
      )!;

      expect(garage.isParkAndRide, isTrue);
      expect(garage.isFree, isTrue);
    });

    test('position ou identité manquante : null, jamais d exception', () {
      expect(
        ParkingGarage.fromRecord(garageRecord()..remove('geo_point_2d')),
        isNull,
      );
      expect(
        ParkingGarage.fromRecord(garageRecord()..['geo_point_2d'] = 'oops'),
        isNull,
      );
      expect(
        ParkingGarage.fromRecord(
          garageRecord()..['geo_point_2d'] = {'lon': 2.35, 'lat': 148.0},
        ),
        isNull,
      );
      expect(
        ParkingGarage.fromRecord(
          garageRecord()
            ..remove('id')
            ..remove('nom'),
        ),
        isNull,
      );
      expect(ParkingGarage.fromRecord(const {}), isNull);
    });

    test('valeurs de mauvais type : champs ignorés sans exception', () {
      final garage = ParkingGarage.fromRecord(
        garageRecord()..addAll({
          'nb_places': 'beaucoup',
          'nb_pmr': -3,
          'tarif_1h': {'eur': 4},
          'hauteur_max': 0,
          'info': 'remarque unique',
          'mis_a_jour': 'hier',
          'url': 'javascript:alert(1)',
          'type_usagers': 42,
        }),
      )!;

      expect(garage.totalSpaces, isNull);
      expect(garage.pmrSpaces, isNull);
      expect(garage.price1h, isNull);
      expect(garage.heightLimitCm, isNull);
      expect(garage.notes, ['remarque unique']);
      expect(garage.sourceUpdatedAt, isNull);
      expect(garage.url, isNull);
      expect(garage.isPublic, isFalse);
    });

    test('lit toute la grille publiée : exploitant, paliers, moto, dates', () {
      final garage = ParkingGarage.fromRecord(bastilleRecord())!;

      expect(garage.source, GarageSource.parisData);
      expect(garage.operatorName, 'INDIGO');
      expect(garage.operatorLabel, 'Indigo');
      expect(garage.url, endsWith('/bastille-75121100'));
      expect(garage.phone, '0143467415');
      expect(garage.isPublic, isTrue);
      expect(garage.isSubscribersOnly, isFalse);
      expect(garage.isCustomersOnly, isFalse);
      expect(garage.bikeSpaces, 80);
      expect(garage.pmrSpaces, 5);
      expect(garage.motorbikeSpaces, 27);
      expect(garage.hasMotorVehicleSpaces, isTrue);

      // Grille voiture ordonnée, du palier le plus court au plus long.
      expect(garage.carRates.map((rate) => rate.duration.inMinutes), [
        15,
        30,
        60,
        90,
        120,
        180,
        240,
        420,
        480,
        540,
        600,
        660,
        720,
        1440,
      ]);
      expect(garage.carRates.map((rate) => rate.price), [
        1.2,
        2.4,
        4.8,
        7.2,
        9.6,
        14.4,
        19.2,
        33.6,
        38.4,
        43.2,
        43.2,
        43.2,
        43.2,
        43.2,
      ]);
      expect(garage.rates(), same(garage.carRates));
      expect(garage.motorbikeRates, const [
        GarageRate(Duration(minutes: 15), 0.45),
        GarageRate(Duration(minutes: 30), 0.85),
        GarageRate(Duration(hours: 1), 1.65),
        GarageRate(Duration(hours: 24), 14.85),
      ]);
      expect(garage.rates(moto: true), same(garage.motorbikeRates));
      expect(garage.motorbikePassHourly, 0.8);
      expect(garage.monthlyResident, 175);
      expect(garage.monthlyNonResident, 219);
      // « 2026-02-01T01:00:00+00:00 » : 1er février à Paris.
      expect(garage.ratesDate, DateTime.utc(2026, 2, 1));
      expect(garage.sourceUpdatedAt, DateTime.utc(2026, 6, 1, 2));
      // Les champs historiques gardent leur sens.
      expect(garage.price15min, 1.2);
      expect(garage.price1h, 4.8);
      expect(garage.price24h, 43.2);
    });

    test('GarageRate : égalité par valeur', () {
      const rate = GarageRate(Duration(hours: 1), 4.8);

      expect(rate, const GarageRate(Duration(minutes: 60), 4.8));
      expect(rate.hashCode, const GarageRate(Duration(hours: 1), 4.8).hashCode);
      expect(rate, isNot(const GarageRate(Duration(hours: 1), 4.5)));
      expect(rate, isNot(const GarageRate(Duration(hours: 2), 4.8)));
      expect('$rate', 'GarageRate(60 min, 4.8 €)');
    });

    test('la date de grille est le jour civil de Paris', () {
      // 31 janvier 23 h UTC = 1er février 0 h à Paris.
      final garage = ParkingGarage.fromRecord(
        bastilleRecord()..['date_th'] = '2026-01-31T23:00:00+00:00',
      )!;

      expect(garage.ratesDate, DateTime.utc(2026, 2, 1));
    });

    group('costFor', () {
      final garage = ParkingGarage.fromRecord(bastilleRecord())!;

      test('rend le prix publié du palier exact', () {
        expect(garage.costFor(const Duration(minutes: 15)), 1.2);
        expect(garage.costFor(const Duration(hours: 1)), 4.8);
        expect(garage.costFor(const Duration(hours: 4)), 19.2);
        expect(garage.costFor(const Duration(hours: 24)), 43.2);
      });

      test('entre deux paliers : le palier supérieur, sans interpolation', () {
        // 20 min → palier 30 min ; 1 h 05 → palier 1 h 30.
        expect(garage.costFor(const Duration(minutes: 20)), 2.4);
        expect(garage.costFor(const Duration(minutes: 65)), 7.2);
        // 5 h et 6 h ne sont pas publiés : c'est le prix de 7 h, jamais une
        // règle de trois entre 4 h (19,20 €) et 7 h (33,60 €).
        expect(garage.costFor(const Duration(hours: 5)), 33.6);
        expect(garage.costFor(const Duration(hours: 6)), 33.6);
        expect(garage.costFor(const Duration(hours: 13)), 43.2);
        expect(
          garage.rateCovering(const Duration(hours: 5)),
          const GarageRate(Duration(hours: 7), 33.6),
        );
      });

      test('au-delà de la grille ou durée négative : null', () {
        expect(garage.costFor(const Duration(hours: 24, minutes: 1)), isNull);
        expect(garage.costFor(const Duration(days: 3)), isNull);
        expect(garage.costFor(const Duration(minutes: -5)), isNull);
        expect(garage.rateCovering(const Duration(minutes: -5)), isNull);
        expect(garage.rateCovering(const Duration(days: 2)), isNull);
      });

      test('durée nulle : le premier palier publié', () {
        expect(garage.costFor(Duration.zero), 1.2);
      });

      test('moto : la grille moto, jamais celle des voitures', () {
        expect(garage.costFor(const Duration(minutes: 30), moto: true), 0.85);
        expect(garage.costFor(const Duration(hours: 1), moto: true), 1.65);
        // Au-delà d'une heure, seul le palier 24 h est publié.
        expect(garage.costFor(const Duration(hours: 2), moto: true), 14.85);
        expect(garage.costFor(const Duration(hours: 25), moto: true), isNull);

        final carOnly = ParkingGarage.fromRecord(
          bastilleRecord()..addAll({
            'tf_15mn_mo': null,
            'tf_30mn_mo': null,
            'tmoto_1ehe': null,
            'tf_24h_mot': null,
          }),
        )!;
        expect(carOnly.motorbikeRates, isEmpty);
        expect(carOnly.costFor(const Duration(hours: 1), moto: true), isNull);
        expect(carOnly.costFor(const Duration(hours: 1)), 4.8);
        // Le tarif Pass 2RM est réservé à ses titulaires : jamais un prix
        // visiteur.
        expect(carOnly.motorbikePassHourly, 0.8);
      });

      test('priceAt ne rend que les paliers publiés', () {
        expect(garage.priceAt(const Duration(hours: 2)), 9.6);
        expect(garage.priceAt(const Duration(hours: 5)), isNull);
        expect(garage.priceAt(const Duration(hours: 1), moto: true), 1.65);
        expect(garage.priceAt(const Duration(hours: 2), moto: true), isNull);
      });

      test('parc déclaré gratuit : 0, quelle que soit la durée', () {
        final free = ParkingGarage.fromRecord(
          bastilleRecord()..['gratuit'] = 1,
        )!;

        expect(free.costFor(const Duration(hours: 3)), 0);
        expect(free.costFor(const Duration(days: 3)), 0);
        expect(free.costFor(const Duration(minutes: -1)), isNull);
      });

      test('sans grille publiée : null', () {
        const unknown = ParkingGarage(
          id: 'x',
          name: 'X',
          position: hotelDeVille,
        );

        expect(unknown.rates(), isEmpty);
        expect(unknown.costFor(const Duration(hours: 1)), isNull);
        expect(unknown.priceAt(const Duration(hours: 1)), isNull);
      });

      test('fiche construite avec les seuls champs historiques', () {
        const legacy = ParkingGarage(
          id: 'g',
          name: 'G',
          position: hotelDeVille,
          price1h: 4.4,
          price24h: 36,
        );

        expect(legacy.rates(), const [
          GarageRate(Duration(hours: 1), 4.4),
          GarageRate(Duration(hours: 24), 36),
        ]);
        expect(legacy.costFor(const Duration(minutes: 45)), 4.4);
        expect(legacy.costFor(const Duration(hours: 2)), 36);
        expect(legacy.priceAt(const Duration(hours: 2)), isNull);
      });
    });

    test('abonnés uniquement : dit clairement, sans tarif de passage', () {
      final garage = ParkingGarage.fromRecord(hectorMalotRecord())!;

      expect(garage.isSubscribersOnly, isTrue);
      expect(garage.isPublic, isFalse);
      expect(garage.operatorLabel, 'Saemes');
      expect(garage.carRates, isEmpty);
      expect(garage.motorbikeRates, isEmpty);
      expect(garage.costFor(const Duration(hours: 1)), isNull);
      expect(garage.monthlyResident, 110);
      expect(garage.monthlyNonResident, 159);
      // « 1900-01-01 » est une date sentinelle, pas une date de grille.
      expect(garage.ratesDate, isNull);
    });

    test('paliers à 0 € après un palier payant : écartés, pas corrigés', () {
      // Cas réel (Wagram Courcelles, 13/11/2026) : 9 h à 50,40 € puis 10 h,
      // 11 h et 12 h publiés à 0 €.
      final garage = ParkingGarage.fromRecord(
        bastilleRecord()..addAll({
          'tf_9h_e': 50.4,
          'tf_10h_e': 0.0,
          'tf_11h_e': 0.0,
          'tf_12h_e': 0.0,
          'tarif_24h': 50.4,
        }),
      )!;

      expect(
        garage.carRates.map((rate) => rate.duration.inHours),
        isNot(contains(anyOf(10, 11, 12))),
      );
      expect(garage.priceAt(const Duration(hours: 10)), isNull);
      // 10 h retombe sur le palier cohérent suivant : 24 h.
      expect(garage.costFor(const Duration(hours: 10)), 50.4);
      expect(garage.costFor(const Duration(hours: 9)), 50.4);
    });

    test('grille entièrement à 0 € sans gratuité déclarée : non publiée', () {
      final zeros = {
        for (final field in [
          'tf_15mn_e',
          'tf_30mn_e',
          'tarif_1h',
          'tf_1h30_e',
          'tarif_2h',
          'tarif_3h',
          'tarif_4h',
          'tf_7h_e',
          'tf_8h_e',
          'tf_9h_e',
          'tf_10h_e',
          'tf_11h_e',
          'tf_12h_e',
          'tarif_24h',
        ])
          field: 0,
      };
      final unfilled = ParkingGarage.fromRecord(
        bastilleRecord()..addAll(zeros),
      )!;
      final free = ParkingGarage.fromRecord(
        bastilleRecord()
          ..addAll(zeros)
          ..['gratuit'] = 1,
      )!;

      expect(unfilled.carRates, isEmpty);
      expect(unfilled.costFor(const Duration(hours: 1)), isNull);
      expect(free.carRates, hasLength(14));
      expect(free.costFor(const Duration(hours: 1)), 0);
    });

    test('un premier quart d heure gratuit reste un palier publié', () {
      final garage = ParkingGarage.fromRecord(
        bastilleRecord()..['tf_15mn_e'] = 0,
      )!;

      expect(garage.costFor(const Duration(minutes: 10)), 0);
      expect(garage.costFor(const Duration(minutes: 30)), 2.4);
    });

    test('nouveaux champs malformés : ignorés sans exception', () {
      final garage = ParkingGarage.fromRecord(
        bastilleRecord()..addAll({
          'tf_7h_e': 'trente',
          'tarif_3h': -4,
          'tf_30mn_mo': [0.85],
          'pass_2rm_1h': 0,
          'abo_resident': 'sur devis',
          'abo_non_resident': -1,
          'nb_velo': 'beaucoup',
          'date_th': 42,
          'deleg': {'nom': 'INDIGO'},
          'info': ['0', '  ', 'tarif PMR = 2,40 euros', 12],
        }),
      )!;

      expect(garage.priceAt(const Duration(hours: 7)), isNull);
      expect(garage.priceAt(const Duration(hours: 3)), isNull);
      expect(garage.costFor(const Duration(hours: 3)), 19.2);
      expect(garage.priceAt(const Duration(minutes: 30), moto: true), isNull);
      expect(garage.motorbikePassHourly, isNull);
      expect(garage.monthlyResident, isNull);
      expect(garage.monthlyNonResident, isNull);
      expect(garage.bikeSpaces, isNull);
      expect(garage.ratesDate, isNull);
      expect(garage.operatorName, isNull);
      expect(garage.operatorLabel, isNull);
      // La remarque « 0 » (cas réel) et le nombre isolé ne disent rien.
      expect(garage.notes, ['tarif PMR = 2,40 euros']);
    });

    test('exploitants : nom d affichage propre', () {
      String? label(String? raw) => ParkingGarage.operatorLabelFor(raw);

      // Les sept délégataires du jeu de la Ville.
      expect(label('INDIGO'), 'Indigo');
      expect(label('SAEMES'), 'Saemes');
      expect(label('SAGS'), 'SAGS');
      expect(label('Q PARK'), 'Q-Park');
      expect(label('INTERPARKING'), 'Interparking');
      expect(label('REALPARK S.A.'), 'Realpark');
      expect(label('SIM'), 'SIM');
      // Variantes rencontrées dans OpenStreetMap.
      expect(label('Q-Park'), 'Q-Park');
      expect(label('Effia Stationnement'), 'Effia');
      expect(label('Zenpark'), 'Zenpark');
      expect(label('Sorbonne Université'), 'Sorbonne Université');
      expect(label('PARIS PARKINGS'), 'Paris Parkings');
      expect(label('  '), isNull);
      expect(label('?'), isNull);
      expect(label(null), isNull);
    });

    test('une vélostation n a ni place voiture ni place moto', () {
      // Cas réel : « VELOSTATION VAN GOGH », 0 place, 200 vélos.
      final station = ParkingGarage.fromRecord(
        hectorMalotRecord()..addAll({
          'nom': 'VELOSTATION VAN GOGH',
          'nb_places': 0,
          'nb_2_rm': 0,
          'nb_velo': 200,
        }),
      )!;
      const unknown = ParkingGarage(id: 'x', name: 'X', position: hotelDeVille);

      expect(station.hasMotorVehicleSpaces, isFalse);
      expect(station.bikeSpaces, 200);
      // Sans effectif publié, on ne conclut rien.
      expect(unknown.hasMotorVehicleSpaces, isTrue);
    });
  });

  group('ParkingGarage.fromOsmElement', () {
    test('lit un parking privé réel, sans inventer de tarif', () {
      final garage = ParkingGarage.fromOsmElement(osmQPark())!;

      expect(garage.id, 'osm:node/3992830925');
      expect(garage.source, GarageSource.openStreetMap);
      expect(garage.name, 'Q-Park Bastille Saint Antoine');
      expect(garage.operatorName, 'Q-Park');
      expect(garage.operatorLabel, 'Q-Park');
      expect(garage.position, const LatLng(48.8527, 2.3725));
      expect(garage.isPublic, isTrue);
      expect(garage.isCustomersOnly, isFalse);
      expect(garage.isSubscribersOnly, isFalse);
      expect(garage.url, startsWith('https://www.q-park.fr/'));
      // « fee=yes » dit seulement que c'est payant : aucun prix.
      expect(garage.isFree, isFalse);
      expect(garage.rates(), isEmpty);
      expect(garage.rates(moto: true), isEmpty);
      expect(garage.costFor(const Duration(hours: 1)), isNull);
      expect(garage.price1h, isNull);
      expect(garage.totalSpaces, isNull);
      expect(garage.hoursLabel, isNull);
      expect(garage.ratesDate, isNull);
      expect(garage.notes, isEmpty);
    });

    test('lit capacité, hauteur, horaires, contact et adresse', () {
      final garage = ParkingGarage.fromOsmElement({
        'type': 'way',
        'id': 517221110,
        'center': {'lat': 48.8571, 'lon': 2.3531},
        'tags': {
          'amenity': 'parking',
          'parking': 'multi-storey',
          'access': 'permissive',
          'operator': 'Zenpark',
          'capacity': '120',
          'capacity:disabled': '4',
          'capacity:charging': '6',
          'capacity:motorcycle': '10',
          'maxheight': '1.9',
          'opening_hours': 'Mo-Fr 07:00-20:00; Sa 08:00-13:00',
          'contact:website': 'https://zenpark.com/parkings/paris-bastille',
          'contact:phone': '+33 1 85 39 09 09',
          'contact:housenumber': '33',
          'contact:street': 'Rue de la Roquette',
          'contact:postcode': '75011',
          'contact:city': 'Paris',
          'charge': '2.50 EUR/hour',
        },
      })!;

      expect(garage.id, 'osm:way/517221110');
      // Sans nom : l'exploitant en tient lieu.
      expect(garage.name, 'Parking Zenpark');
      expect(garage.position, const LatLng(48.8571, 2.3531));
      expect(garage.isPublic, isTrue);
      expect(garage.totalSpaces, 120);
      expect(garage.pmrSpaces, 4);
      expect(garage.evSpaces, 6);
      expect(garage.motorbikeSpaces, 10);
      expect(garage.heightLimitCm, 190);
      // Horaires : texte brut, non interprété.
      expect(garage.hoursLabel, 'Mo-Fr 07:00-20:00; Sa 08:00-13:00');
      expect(garage.url, 'https://zenpark.com/parkings/paris-bastille');
      expect(garage.phone, '+33 1 85 39 09 09');
      expect(garage.address, '33 Rue de la Roquette, 75011 Paris');
      // Le tarif saisi par un contributeur reste un texte brut.
      expect(garage.notes, ['Tarif indiqué par OpenStreetMap : 2.50 EUR/hour']);
      expect(garage.costFor(const Duration(hours: 1)), isNull);
    });

    test('accès : privé écarté, clients étiquetés, inconnu non public', () {
      ParkingGarage? withAccess(String? access, {String? name = 'Parking X'}) =>
          ParkingGarage.fromOsmElement(
            osmNode(1, {
              'amenity': 'parking',
              'parking': 'underground',
              'access': ?access,
              'name': ?name,
            }),
          );

      for (final closed in [
        'private',
        'no',
        'permit',
        'delivery',
        'residents',
        'employees',
      ]) {
        expect(withAccess(closed), isNull, reason: closed);
      }

      final customers = withAccess('customers')!;
      expect(customers.isCustomersOnly, isTrue);
      expect(customers.isPublic, isFalse);

      expect(withAccess('yes')!.isPublic, isTrue);
      expect(withAccess('YES')!.isPublic, isTrue);

      // Accès non précisé : gardé s'il est identifiable, mais jamais
      // présenté comme ouvert au public.
      final unknown = withAccess(null)!;
      expect(unknown.isPublic, isFalse);
      expect(unknown.isCustomersOnly, isFalse);
      expect(withAccess(null, name: null), isNull);
    });

    test('entrées de parking : accès explicite exigé, sorties écartées', () {
      ParkingGarage? entrance(Map<String, Object?> tags) =>
          ParkingGarage.fromOsmElement(
            osmNode(2, {'amenity': 'parking_entrance', ...tags}),
          );

      final open = entrance({'access': 'yes', 'fee': 'yes'})!;
      expect(open.name, 'Parking couvert');
      expect(open.isPublic, isTrue);
      expect(
        entrance({'access': 'yes', 'parking': 'underground'})!.name,
        'Parking souterrain',
      );
      expect(
        entrance({'access': 'customers', 'operator': 'Paris Parkings'})!.name,
        'Parking Paris Parkings',
      );
      // La plupart des entrées cartographiées sont des portes d'immeubles.
      expect(entrance({'name': 'Baudoyer'}), isNull);
      expect(entrance({'access': 'yes', 'entrance': 'exit'}), isNull);
    });

    test('ce qui n est pas un parking couvert est écarté', () {
      ParkingGarage? of(Map<String, Object?> tags) =>
          ParkingGarage.fromOsmElement(osmNode(3, tags));

      expect(
        of({'amenity': 'parking', 'parking': 'surface', 'access': 'yes'}),
        isNull,
      );
      expect(of({'amenity': 'parking', 'access': 'yes'}), isNull);
      expect(
        of({'amenity': 'parking', 'parking': 'street_side', 'access': 'yes'}),
        isNull,
      );
      expect(of({'amenity': 'bicycle_parking', 'access': 'yes'}), isNull);
    });

    test('gratuité, horaires 24/7 et valeurs illisibles', () {
      final garage = ParkingGarage.fromOsmElement(
        osmNode(4, {
          'amenity': 'parking',
          'parking': 'underground',
          'access': 'yes',
          'fee': 'no',
          'opening_hours': '24/7',
          'capacity': 'yes',
          'capacity:disabled': 'yes',
          'maxheight': 'default',
          'website': 'javascript:alert(1)',
          'url': 'ftp://exemple.org/parking',
        }),
      )!;

      expect(garage.name, 'Parking souterrain');
      // « fee=no » d'un contributeur : une remarque, jamais un prix de 0 €.
      expect(garage.isFree, isFalse);
      expect(garage.costFor(const Duration(hours: 2)), isNull);
      expect(garage.notes, [
        'Gratuit d’après OpenStreetMap, à vérifier sur place',
      ]);
      expect(garage.hoursLabel, '24h / 24');
      expect(garage.totalSpaces, isNull);
      expect(garage.pmrSpaces, isNull);
      expect(garage.heightLimitCm, isNull);
      expect(garage.url, isNull);
      expect(garage.address, isNull);
    });

    test('hauteur : mètres par défaut, valeurs douteuses ignorées', () {
      int? height(String raw) => ParkingGarage.fromOsmElement(
        osmNode(5, {
          'amenity': 'parking',
          'parking': 'underground',
          'access': 'yes',
          'maxheight': raw,
        }),
      )!.heightLimitCm;

      expect(height('1.9'), 190);
      expect(height('2,10'), 210);
      expect(height('1.85 m'), 185);
      expect(height('190 cm'), 190);
      expect(height('2'), 200);
      // « 190 » sans unité serait 190 m : on ne devine pas.
      expect(height('190'), isNull);
      expect(height("6'6\""), isNull);
      expect(height('none'), isNull);
      expect(height('0.5'), isNull);
    });

    test('adresse : voie seule, puis « addr » avant « contact »', () {
      String? address(Map<String, Object?> tags) =>
          ParkingGarage.fromOsmElement(
            osmNode(6, {
              'amenity': 'parking',
              'parking': 'underground',
              'access': 'yes',
              ...tags,
            }),
          )!.address;

      expect(address({'addr:street': 'Rue de Chalon'}), 'Rue de Chalon');
      expect(
        address({
          'addr:housenumber': '26',
          'addr:street': 'Rue de Chalon',
          'addr:postcode': '75012',
          'contact:street': 'Rue Ailleurs',
        }),
        '26 Rue de Chalon, 75012',
      );
      expect(address({'addr:housenumber': '26'}), isNull);
    });

    test('élément malformé : null, jamais d exception', () {
      final good = osmQPark();

      expect(ParkingGarage.fromOsmElement(const {}), isNull);
      expect(ParkingGarage.fromOsmElement({...good, 'tags': 'oops'}), isNull);
      expect(ParkingGarage.fromOsmElement({...good}..remove('tags')), isNull);
      expect(ParkingGarage.fromOsmElement({...good, 'id': null}), isNull);
      expect(ParkingGarage.fromOsmElement({...good, 'id': 'abc'}), isNull);
      expect(ParkingGarage.fromOsmElement({...good}..remove('type')), isNull);
      expect(ParkingGarage.fromOsmElement({...good, 'lat': 148.0}), isNull);
      expect(
        ParkingGarage.fromOsmElement(
          {...good}
            ..remove('lat')
            ..remove('lon'),
        ),
        isNull,
      );
      // Un chemin sans « center » n'a pas de position exploitable.
      expect(
        ParkingGarage.fromOsmElement(
          {...good, 'type': 'way'}
            ..remove('lat')
            ..remove('lon'),
        ),
        isNull,
      );
      // Valeurs de mauvais type dans les tags : ignorées.
      final odd = ParkingGarage.fromOsmElement({
        ...good,
        'tags': {
          ...good['tags'] as Map,
          'name': ['liste'],
          'capacity': {'n': 3},
          'website': 42,
        },
      })!;
      expect(odd.name, 'Parking Q-Park');
      expect(odd.totalSpaces, isNull);
      expect(odd.url, isNull);
    });
  });

  group('doublons et fusion des parkings', () {
    final bastille = ParkingGarage.fromRecord(bastilleRecord())!;

    ParkingGarage osm(
      int id,
      String? name, {
      required double lat,
      required double lon,
      String? operator,
      String? website,
    }) => ParkingGarage.fromOsmElement(
      osmNode(
        id,
        {
          'amenity': 'parking',
          'parking': 'underground',
          'access': 'yes',
          'name': ?name,
          'operator': ?operator,
          'website': ?website,
        },
        lat: lat,
        lon: lon,
      ),
    )!;

    test('même ouvrage : à moins de 80 m', () {
      // Relevé réel : « Parking Bastille » à 19 m de la fiche de la Ville.
      final near = osm(247347521, 'Autre nom', lat: 48.84962, lon: 2.36802);
      final away = osm(1, 'Autre nom', lat: 48.8506, lon: 2.3681);

      expect(bastille.distanceTo(near.position), lessThan(80));
      expect(bastille.isSameFacilityAs(near), isTrue);
      expect(near.isSameFacilityAs(bastille), isTrue);
      expect(bastille.distanceTo(away.position), greaterThan(80));
      expect(bastille.isSameFacilityAs(away), isFalse);
      // Le seuil est réglable.
      expect(bastille.isSameFacilityAs(away, maxDistanceMeters: 200), isTrue);
    });

    test('même ouvrage : même nom une fois normalisé', () {
      // À ~125 m : seul le nom rapproche les deux fiches.
      final sameName = osm(
        2,
        'Parking de la Bastille',
        lat: 48.8506,
        lon: 2.3681,
      );

      expect(bastille.isSameFacilityAs(sameName), isTrue);
      expect(sameName.isSameFacilityAs(bastille), isTrue);
    });

    test('un autre exploitant ou un autre nom : ouvrage distinct', () {
      // « Zenpark Bastille » n'est pas le parc « BASTILLE » d'Indigo.
      final zenpark = osm(
        3,
        'Parking Zenpark Bastille',
        lat: 48.8506,
        lon: 2.3681,
      );
      final rival = osm(
        4,
        'Bastille',
        lat: 48.8506,
        lon: 2.3681,
        operator: 'Q-Park',
      );
      final sameBrand = osm(
        5,
        'Bastille',
        lat: 48.8506,
        lon: 2.3681,
        operator: 'Indigo',
      );
      // Deux fiches sans nom distinctif ne se confondent pas par leur nom.
      final anonymousA = osm(6, null, lat: 48.8520, lon: 2.3700);
      final anonymousB = osm(7, null, lat: 48.8535, lon: 2.3700);

      expect(bastille.isSameFacilityAs(zenpark), isFalse);
      expect(bastille.isSameFacilityAs(rival), isFalse);
      expect(bastille.isSameFacilityAs(sameBrand), isTrue);
      expect(anonymousA.name, anonymousB.name);
      expect(anonymousA.isSameFacilityAs(anonymousB), isFalse);
    });

    test('même nom mais trop loin : homonymes', () {
      // ~1 km plus au nord.
      final homonym = osm(8, 'Bastille', lat: 48.8585, lon: 2.3681);

      expect(bastille.distanceTo(homonym.position), greaterThan(500));
      expect(bastille.isSameFacilityAs(homonym), isFalse);
    });

    test('même page d exploitant : même ouvrage', () {
      // Relevé réel : deux fiches Q-Park à ~220 m, même page web.
      const page =
          'https://www.q-park.fr/fr-fr/villes/paris/bastille-saint-antoine/';
      final opera = osm(
        616877672,
        'Q-Park Opéra Bastille',
        lat: 48.8514,
        lon: 2.3751,
        website: 'https://q-park.fr/fr-fr/villes/paris/Bastille-Saint-Antoine',
      );
      final saintAntoine = osm(
        3992830925,
        'Q-Park Bastille Saint Antoine',
        lat: 48.8527,
        lon: 2.3725,
        website: page,
      );
      // Une page d'accueil ne désigne aucun ouvrage en particulier.
      final homeA = osm(
        9,
        'Parking A',
        lat: 48.8514,
        lon: 2.3751,
        website: 'https://www.saemes.fr/fr',
      );
      final homeB = osm(
        10,
        'Parking B',
        lat: 48.8527,
        lon: 2.3725,
        website: 'https://www.saemes.fr/fr',
      );

      expect(opera.distanceTo(saintAntoine.position), greaterThan(80));
      expect(opera.isSameFacilityAs(saintAntoine), isTrue);
      expect(homeA.isSameFacilityAs(homeB), isFalse);
    });

    test('mergeGarages garde la Ville et ajoute les seuls nouveaux', () {
      final hectorMalot = ParkingGarage.fromRecord(hectorMalotRecord())!;
      final duplicate = osm(
        247347521,
        'Parking Bastille',
        lat: 48.84962,
        lon: 2.36802,
      );
      final qPark = ParkingGarage.fromOsmElement(osmQPark())!;
      final ledruA = osm(
        9896315787,
        'Parking Ledru Rollin',
        lat: 48.8500,
        lon: 2.3760,
      );
      final ledruB = osm(
        13835971842,
        'Parking Ledru Rollin',
        lat: 48.8502,
        lon: 2.3762,
      );

      final merged = mergeGarages(
        [bastille, hectorMalot],
        [duplicate, qPark, ledruA, ledruB],
      );

      // Ville d'abord et au complet, puis les nouveaux dans l'ordre reçu ;
      // la seconde fiche « Ledru Rollin » doublonne la première.
      expect(merged, [bastille, hectorMalot, qPark, ledruA]);
      expect(() => merged.add(qPark), throwsUnsupportedError);
    });

    test('mergeGarages trie par distance quand une origine est donnée', () {
      const placeDeLaBastille = LatLng(48.8532, 2.3692);
      final qPark = ParkingGarage.fromOsmElement(osmQPark())!;

      final merged = mergeGarages(
        [bastille],
        [qPark],
        origin: placeDeLaBastille,
      );

      expect(merged, [qPark, bastille]);
      expect(mergeGarages(const [], const []), isEmpty);
      expect(mergeGarages(const [], [qPark]), [qPark]);
      expect(mergeGarages([bastille], const []), [bastille]);
    });

    test('la Ville ne se dédoublonne jamais elle-même', () {
      // Cas réel : « SAINT GERMAIN DES PRES » (public) et « SAINT GERMAIN
      // (GARAGE) » (abonnés) sont publiés à 1 m l'un de l'autre.
      final twin = ParkingGarage.fromRecord(
        hectorMalotRecord()
          ..['geo_point_2d'] = bastilleRecord()['geo_point_2d'],
      )!;

      expect(mergeGarages([bastille, twin], const []), [bastille, twin]);
    });
  });

  group('ChargingStation', () {
    test('agrège les points de charge par station', () {
      final stations = ChargingStation.fromRecords([
        chargingRecord('LOB*1', 'Disponible'),
        chargingRecord(
          'LOB*2',
          'Occupé (en charge)',
          updated: '2026-11-13T12:06:39+00:00',
        ),
        chargingRecord('LOB*3', 'Disponible'),
        chargingRecord('LOB*4', 'En maintenance'),
        chargingRecord(
          'FLE*1',
          'Inconnu',
          address: '23 Quai aux Fleurs 75004 Paris',
          position: const {'lon': 2.3505278, 'lat': 48.854847},
        ),
        chargingRecord(
          'FLE*2',
          'Mise en service planifiée',
          address: '23 Quai aux Fleurs 75004 Paris',
          position: const {'lon': 2.3505278, 'lat': 48.854847},
        ),
      ]);

      expect(stations, hasLength(2));
      final lobau = stations.first;
      expect(lobau.address, '4 Rue de Lobau 75004 Paris');
      expect(lobau.totalPoints, 4);
      expect(lobau.availablePoints, 2);
      expect(lobau.occupiedPoints, 1);
      expect(lobau.unavailablePoints, 1);
      expect(lobau.hasAvailablePoint, isTrue);
      expect(lobau.lastUpdated, DateTime.utc(2026, 11, 13, 12, 6, 39));

      final fleurs = stations.last;
      expect(fleurs.totalPoints, 2);
      expect(fleurs.availablePoints, 0);
      expect(fleurs.occupiedPoints, 0);
      expect(fleurs.unavailablePoints, 2);
      expect(fleurs.hasAvailablePoint, isFalse);
    });

    test('regroupe malgré une casse ou des espaces différents', () {
      final stations = ChargingStation.fromRecords([
        chargingRecord('A', 'Disponible'),
        chargingRecord(
          'B',
          'Disponible',
          address: ' 4 rue de lobau 75004 PARIS ',
        ),
      ]);

      expect(stations.single.totalPoints, 2);
    });

    test('ignore un point sans adresse ni position (cas réel)', () {
      final stations = ChargingStation.fromRecords([
        chargingRecord(
          'EPX18*65*6*1',
          'Mise en service planifiée',
          address: null,
          position: null,
        ),
        chargingRecord('LOB*1', 'Disponible'),
      ]);

      expect(stations.single.totalPoints, 1);
      expect(
        ChargingStation.fromRecord(
          chargingRecord('X', 'Disponible', position: null),
        ),
        isNull,
      );
    });

    test('un statut inattendu compte comme indisponible', () {
      final point = ChargingPoint.fromRecord(chargingRecord('X', 'Réservé'))!;

      expect(point.status, ChargingPointStatus.unavailable);
      expect(point.rawStatus, 'Réservé');
      expect(
        ChargingStation.fromRecord(
          chargingRecord('X', 'Disponible'),
        )!.availablePoints,
        1,
      );
    });
  });

  group('Roadwork', () {
    test('lit un chantier réel et nettoie les textes', () {
      final roadwork = Roadwork.fromRecord(roadworkRecord())!;

      expect(roadwork.id, 'CP002958');
      expect(roadwork.streets, 'pont Saint Michel');
      expect(roadwork.subject, 'Création de réseaux');
      expect(roadwork.rawImpact, 'RESTREINTE');
      expect(roadwork.impactLabel, 'Circulation restreinte');
      expect(
        roadwork.impactDetail,
        'Travaux par phase avec circulation restreinte',
      );
      expect(roadwork.isRoadClosed, isFalse);
      expect(roadwork.level, 'Très perturbant');
      expect(roadwork.status, 'En cours');
      expect(roadwork.startDate, DateTime.utc(2026, 7, 15));
      expect(roadwork.endDate, DateTime.utc(2026, 12, 16));
      expect(roadwork.position.latitude, closeTo(48.853967, 1e-6));
    });

    test('libellés d impact en français', () {
      expect(Roadwork.impactLabelFor('RESTREINTE'), 'Circulation restreinte');
      expect(Roadwork.impactLabelFor('BARRAGE_TOTAL'), 'Rue barrée');
      expect(Roadwork.impactLabelFor('IMPASSE'), 'Impasse');
      expect(Roadwork.impactLabelFor('SENS_UNIQUE'), 'Sens unique');
      expect(Roadwork.impactLabelFor(' sens unique '), 'Sens unique');
      expect(
        Roadwork.impactLabelFor('DEVIATION_POIDS_LOURDS'),
        'Deviation poids lourds',
      );
      expect(Roadwork.impactLabelFor(null), isNull);
      expect(Roadwork.impactLabelFor('  '), isNull);
    });

    test('un barrage total marque la rue comme fermée', () {
      final roadwork = Roadwork.fromRecord(
        roadworkRecord(
          impact: 'BARRAGE_TOTAL',
          detail:
              'fermeture de la rue sauf BUS.\n'
              "renvoi de vélos sur la rue de l'Aqueduc.",
        ),
      )!;

      expect(roadwork.isRoadClosed, isTrue);
      expect(roadwork.impactLabel, 'Rue barrée');
      expect(
        roadwork.impactDetail,
        'fermeture de la rue sauf BUS. · '
        "renvoi de vélos sur la rue de l'Aqueduc.",
      );
    });

    test('sans impact publié : pas de libellé inventé', () {
      final roadwork = Roadwork.fromRecord(
        roadworkRecord(impact: null, subject: 'CODE_INCONNU'),
      )!;

      expect(roadwork.impactLabel, isNull);
      expect(roadwork.isRoadClosed, isFalse);
      expect(roadwork.subject, 'Code inconnu');
    });

    test('nettoie le suffixe parasite des voies', () {
      final roadwork = Roadwork.fromRecord(
        roadworkRecord(street: 'Place Louis Lépine 75004_'),
      )!;

      expect(roadwork.streets, 'Place Louis Lépine 75004');
    });

    group('isActiveOn', () {
      final day = DateTime.utc(2026, 11, 13, 9);

      Roadwork build({String? status, String? start, String? end}) =>
          Roadwork.fromRecord(
            roadworkRecord(status: status, start: start, end: end),
          )!;

      test('à venir, pas encore commencé : inactif', () {
        final roadwork = build(
          status: 'A venir',
          start: '2026-11-16',
          end: '2031-03-31',
        );

        expect(roadwork.isActiveOn(day), isFalse);
      });

      test('statut « A venir » en retard mais dates en cours : actif', () {
        // Cas réel : rue du Théâtre, début le 09/11, encore « A venir » le 13.
        final roadwork = build(
          status: 'A venir',
          start: '2026-11-09',
          end: '2026-12-18',
        );

        expect(roadwork.isActiveOn(day), isTrue);
      });

      test('bornes de dates incluses', () {
        final roadwork = build(
          status: 'A venir',
          start: '2026-11-13',
          end: '2026-11-13',
        );

        expect(roadwork.isActiveOn(DateTime.utc(2026, 11, 12, 12)), isFalse);
        expect(roadwork.isActiveOn(day), isTrue);
        expect(roadwork.isActiveOn(DateTime.utc(2026, 11, 14, 12)), isFalse);
      });

      test('terminé sans statut actif : inactif', () {
        final roadwork = build(
          status: null,
          start: '2026-01-05',
          end: '2026-10-31',
        );

        expect(roadwork.isActiveOn(day), isFalse);
      });

      test('« En cours » ou « Prolongé » : actif même date de fin passée', () {
        expect(
          build(
            status: 'En cours',
            start: '2026-01-05',
            end: '2026-11-06',
          ).isActiveOn(day),
          isTrue,
        );
        expect(
          build(
            status: 'Prolongé',
            start: '2018-07-23',
            end: '2026-10-01',
          ).isActiveOn(day),
          isTrue,
        );
      });

      test('sans date de début ni statut actif : inactif', () {
        expect(
          build(
            status: 'A venir',
            start: null,
            end: '2027-01-01',
          ).isActiveOn(day),
          isFalse,
        );
      });

      test('début passé et fin non publiée : actif', () {
        expect(
          build(
            status: 'A venir',
            start: '2026-11-01',
            end: null,
          ).isActiveOn(day),
          isTrue,
        );
      });

      test('raisonne sur le jour de Paris, pas sur le jour UTC', () {
        final roadwork = build(
          status: 'A venir',
          start: '2026-11-16',
          end: '2026-11-20',
        );

        // 15/11 23 h 30 UTC = 16/11 00 h 30 à Paris.
        expect(roadwork.isActiveOn(DateTime.utc(2026, 11, 15, 23, 30)), isTrue);
        expect(
          roadwork.isActiveOn(DateTime.utc(2026, 11, 15, 22, 30)),
          isFalse,
        );
      });
    });

    test('identifiant absent (cas réel) : identifiant dérivé stable', () {
      final record = roadworkRecord(
        id: null,
        street: 'rue de Vaugirard',
        start: '2026-11-12',
        end: '2026-12-16',
      );

      final roadwork = Roadwork.fromRecord(record)!;

      expect(roadwork.id, 'rue de Vaugirard|2026-11-12|2026-12-16');
      expect(Roadwork.fromRecord(record)!.id, roadwork.id);
    });

    test('ni identifiant ni voie, ou pas de position : null', () {
      expect(
        Roadwork.fromRecord(roadworkRecord(id: null, street: null)),
        isNull,
      );
      expect(Roadwork.fromRecord(roadworkRecord(position: null)), isNull);
      expect(
        Roadwork.fromRecord(roadworkRecord(position: const [2.35, 48.85])),
        isNull,
      );
    });

    test('date illisible : ignorée sans exception', () {
      final roadwork = Roadwork.fromRecord(
        roadworkRecord(start: '31/12/2026', end: '2026-02-31'),
      )!;

      expect(roadwork.startDate, isNull);
      expect(roadwork.endDate, isNull);
    });
  });

  group('StreetParkingTariff', () {
    final zone1 = StreetParkingTariff.fromRecord(tariffZone1Record())!;
    final zone2 = StreetParkingTariff.fromRecord(tariffZone2Record())!;

    test('lit la grille réelle de la zone 1', () {
      expect(zone1.zone, '1');
      expect(zone1.hourlyCarWeekday, [6, 6, 12, 15, 18, 18]);
      expect(zone1.hourlyCarSaturday, [6, 6, 12, 15, 18, 18]);
      expect(zone1.hourlyMotorbikeWeekday, [3, 3, 6, 7.5, 9, 9]);
      expect(zone1.hourlyMotorbikeSaturday, [3, 3, 6, 7.5, 9, 9]);
      expect(zone1.hourlyHeavyVehicle, [18, 18, 36, 45, 54, 54]);
    });

    test('voiture en zone 1 : 2 h = 12 €, 6 h = 75 €', () {
      expect(zone1.costFor(const Duration(hours: 1)), 6);
      expect(zone1.costFor(const Duration(hours: 2)), 12);
      expect(zone1.costFor(const Duration(hours: 3)), 24);
      expect(zone1.costFor(const Duration(hours: 6)), 75);
    });

    test('au-delà de 6 h : null, la donnée ne couvre pas', () {
      expect(zone1.costFor(const Duration(hours: 6, minutes: 1)), isNull);
      expect(zone1.costFor(const Duration(hours: 7)), isNull);
      expect(zone1.costFor(const Duration(days: 1)), isNull);
    });

    test('toute heure entamée est comptée entière', () {
      expect(zone1.costFor(const Duration(minutes: 15)), 6);
      expect(zone1.costFor(const Duration(hours: 1, minutes: 1)), 12);
      expect(zone1.costFor(const Duration(hours: 5, minutes: 30)), 75);
    });

    test('durée nulle : 0 € ; durée négative : null', () {
      expect(zone1.costFor(Duration.zero), 0);
      expect(zone1.costFor(const Duration(minutes: -5)), isNull);
    });

    test('samedi', () {
      expect(zone1.costFor(const Duration(hours: 2), saturday: true), 12);
      expect(zone2.costFor(const Duration(hours: 6), saturday: true), 50);
    });

    test('deux-roues motorisé', () {
      expect(
        zone1.costFor(
          const Duration(hours: 2),
          vehicle: TariffVehicle.motorbike,
        ),
        6,
      );
      expect(
        zone1.costFor(
          const Duration(hours: 4),
          vehicle: TariffVehicle.motorbike,
        ),
        19.5,
      );
      expect(
        zone1.costFor(
          const Duration(hours: 6),
          vehicle: TariffVehicle.motorbike,
          saturday: true,
        ),
        37.5,
      );
    });

    test('véhicule lourd : même grille du lundi au samedi', () {
      expect(
        zone1.costFor(const Duration(hours: 3), vehicle: TariffVehicle.heavy),
        72,
      );
      expect(
        zone1.costFor(
          const Duration(hours: 3),
          vehicle: TariffVehicle.heavy,
          saturday: true,
        ),
        72,
      );
      expect(
        zone1.costFor(const Duration(hours: 6), vehicle: TariffVehicle.heavy),
        225,
      );
    });

    test('zone 2', () {
      expect(zone2.zone, '2');
      expect(zone2.costFor(const Duration(hours: 2)), 8);
      expect(zone2.costFor(const Duration(hours: 6)), 50);
      expect(
        zone2.costFor(const Duration(hours: 6), vehicle: TariffVehicle.heavy),
        150,
      );
    });

    test('grille incomplète : catégorie inconnue, pas de coût inventé', () {
      final tariff = StreetParkingTariff.fromRecord(
        tariffZone1Record()..['vis_vl_h3_lv'] = null,
      )!;

      expect(tariff.hourlyCarWeekday, isEmpty);
      expect(tariff.costFor(const Duration(hours: 1)), isNull);
      expect(tariff.costFor(const Duration(hours: 2), saturday: true), 12);
    });

    test('zone absente ou aucune grille : null', () {
      expect(
        StreetParkingTariff.fromRecord(tariffZone1Record()..remove('zone')),
        isNull,
      );
      expect(StreetParkingTariff.fromRecord(const {'zone': '1'}), isNull);
    });

    test('les grilles sont immuables', () {
      expect(() => zone1.hourlyCarWeekday.add(1), throwsUnsupportedError);
    });
  });

  group('StreetMarket', () {
    final market = StreetMarket.fromRecord(marketRecord())!;

    test('lit un marché réel', () {
      expect(market.id, '22');
      expect(market.name, 'MARCHÉ LEDRU ROLLIN');
      expect(market.shortName, 'LEDRU ROLLIN');
      expect(market.product, 'Alimentaire');
      expect(market.locationText, startsWith('avenue Ledru-Rollin'));
      expect(market.daysLabel, 'jeudi, samedi');
      expect(market.weekdays, {DateTime.thursday, DateTime.saturday});
      expect(market.weekdayHours!.label, '07:00 – 13:30');
      expect(market.saturdayHours!.label, '07:00 – 14:30');
      expect(market.sundayHours, isNull);
      expect(market.position.longitude, closeTo(2.370419, 1e-6));
    });

    test('isHeldOn', () {
      expect(market.isHeldOn(DateTime.thursday), isTrue);
      expect(market.isHeldOn(DateTime.saturday), isTrue);
      expect(market.isHeldOn(DateTime.monday), isFalse);
      expect(market.isHeldOn(DateTime.sunday), isFalse);
      expect(market.hoursOn(DateTime.friday), isNull);
    });

    test('nextSession : créneau en cours', () {
      final now = parisNovember(12, 10); // jeudi 10 h
      final session = market.nextSession(now)!;

      expect(session.start, sameMomentAs(parisNovember(12, 7)));
      expect(session.end, sameMomentAs(parisNovember(12, 13, 30)));
      expect(session.isOngoingAt(now), isTrue);
      expect(session.weekday, DateTime.thursday);
      expect(session.start.hour, 7);
    });

    test('nextSession : plus tard aujourd hui', () {
      final now = parisNovember(12, 6); // jeudi 6 h
      final session = market.nextSession(now)!;

      expect(session.start, sameMomentAs(parisNovember(12, 7)));
      expect(session.isOngoingAt(now), isFalse);
    });

    test('nextSession : prochain jour de tenue', () {
      final now = parisNovember(12, 14); // jeudi 14 h, séance terminée
      final session = market.nextSession(now)!;

      expect(session.start, sameMomentAs(parisNovember(14, 7)));
      expect(session.end, sameMomentAs(parisNovember(14, 14, 30)));
      expect(session.weekday, DateTime.saturday);
    });

    test('nextSession : à l heure de fermeture, la séance est finie', () {
      final session = market.nextSession(parisNovember(12, 13, 30))!;

      expect(session.weekday, DateTime.saturday);
    });

    test('nextSession : passage à la semaine suivante', () {
      final now = parisNovember(14, 15); // samedi 15 h
      final session = market.nextSession(now)!;

      expect(session.start, sameMomentAs(parisNovember(19, 7)));
      expect(session.weekday, DateTime.thursday);
    });

    test('nextSession : même jour, une semaine plus tard', () {
      final sundayOnly = StreetMarket.fromRecord(
        marketRecord()..addAll({
          'jeudi': 0,
          'samedi': 0,
          'dimanche': 1,
          'h_deb_dim': '07:00',
          'h_fin_dim': '14:30',
        }),
      )!;

      final session = sundayOnly.nextSession(parisNovember(15, 15))!;

      expect(session.start, sameMomentAs(parisNovember(22, 7)));
      expect(session.weekday, DateTime.sunday);
    });

    test('nextSession : un instant UTC donne le même créneau', () {
      // Jeudi 12/11 09 h UTC = 10 h à Paris.
      final session = market.nextSession(DateTime.utc(2026, 11, 12, 9))!;

      expect(session.start, sameMomentAs(DateTime.utc(2026, 11, 12, 6)));
      expect(session.isOngoingAt(DateTime.utc(2026, 11, 12, 9)), isTrue);
    });

    test('nextSession : respecte le passage à l heure d hiver', () {
      // Samedi 24/10/2026 15 h (UTC+2) ; l'heure d'hiver commence le 25.
      final now = atParis(DateTime.utc(2026, 10, 24, 13));
      final session = market.nextSession(now)!;

      // Jeudi 29/10 à 07:00 heure d'hiver = 06:00 UTC.
      expect(session.start, sameMomentAs(DateTime.utc(2026, 10, 29, 6)));
      expect(session.start.hour, 7);
      expect(session.start.day, 29);
    });

    test('nextSession : null sans jour de tenue ou sans horaires', () {
      final noDays = StreetMarket.fromRecord(
        marketRecord()..addAll({'jeudi': 0, 'samedi': 0}),
      )!;
      final noHours = StreetMarket.fromRecord(
        marketRecord()..addAll({
          'h_deb_sem_1': null,
          'h_fin_sem_1': null,
          'h_deb_sam': null,
          'h_fin_sam': null,
        }),
      )!;

      expect(noDays.nextSession(parisNovember(12, 10)), isNull);
      expect(noHours.nextSession(parisNovember(12, 10)), isNull);
    });

    test('nextSession : un jour tenu sans horaires est sauté', () {
      final thursdayWithoutHours = StreetMarket.fromRecord(
        marketRecord()..addAll({'h_deb_sem_1': null, 'h_fin_sem_1': 'midi'}),
      )!;

      final session = thursdayWithoutHours.nextSession(parisNovember(12, 6))!;

      expect(session.weekday, DateTime.saturday);
    });

    test('MarketSession.isOngoingAt : début inclus, fin exclue', () {
      final session = MarketSession(
        start: parisNovember(12, 7),
        end: parisNovember(12, 13, 30),
      );

      expect(session.isOngoingAt(parisNovember(12, 6, 59)), isFalse);
      expect(session.isOngoingAt(parisNovember(12, 7)), isTrue);
      expect(session.isOngoingAt(parisNovember(12, 13, 29)), isTrue);
      expect(session.isOngoingAt(parisNovember(12, 13, 30)), isFalse);
    });

    test('MarketHours.tryParse est défensif', () {
      expect(MarketHours.tryParse('07:00', '13:30')!.startMinutes, 420);
      expect(MarketHours.tryParse('7h', '13h30')!.endMinutes, 810);
      expect(MarketHours.tryParse(null, '13:30'), isNull);
      expect(MarketHours.tryParse('25:00', '26:00'), isNull);
      expect(MarketHours.tryParse('13:30', '07:00'), isNull);
      expect(MarketHours.tryParse(7, 13), isNull);
    });

    test('position ou identité manquante : null', () {
      expect(
        StreetMarket.fromRecord(marketRecord()..remove('geo_point_2d')),
        isNull,
      );
      expect(
        StreetMarket.fromRecord(
          marketRecord()
            ..remove('id_marche')
            ..remove('nom_court')
            ..remove('nom_long'),
        ),
        isNull,
      );
    });
  });

  group('RestrictedZone', () {
    test('zone à trafic limité réelle', () {
      final zone = RestrictedZone.fromRecord(const {
        'id': 'ZTL_1',
        'arrete': '2024P16495',
        'url_arrete':
            'https://bovp.apps.paris.fr/doc_num_data.php?explnum_id=31507',
      }, kind: RestrictedZoneKind.limitedTraffic)!;

      expect(zone.kind, RestrictedZoneKind.limitedTraffic);
      expect(zone.name, 'Zone à trafic limité');
      expect(zone.summary, 'Zone à trafic limité · arrêté 2024P16495');
      expect(zone.url, contains('explnum_id=31507'));
      expect(zone.rawDaysCode, isNull);
    });

    test('Paris Respire : résumé fidèle, code des jours conservé brut', () {
      final zone = RestrictedZone.fromRecord(const {
        'nom': 'Aligre',
        'type_secteurs': 'Toute l’année',
        'jours': '01',
        'horaires_annee': 'de 10h à 14h',
        'periode_estivale': null,
        'horaires_ete': null,
        'dates_specifiques': null,
        'url': null,
      }, kind: RestrictedZoneKind.parisRespire)!;

      expect(zone.kind, RestrictedZoneKind.parisRespire);
      expect(zone.name, 'Paris Respire Aligre');
      expect(
        zone.summary,
        "Paris Respire Aligre · de 10h à 14h · toute l'année",
      );
      expect(zone.rawDaysCode, '01');
      expect(zone.url, isNull);
    });

    test('Paris Respire : période estivale ajoutée telle que publiée', () {
      final zone = RestrictedZone.fromParisRespireRecord(const {
        'nom': 'MARAIS',
        'type_secteurs': 'Toute l’année',
        'jours': '01',
        'horaires_annee': 'de 10h à 18h',
        'periode_estivale': 'avril-septembre (sauf 1er dimanche du mois)',
        'horaires_ete': 'de 10h à 19h30',
        'dates_specifiques': null,
        'url':
            'https://cdn.paris.fr/paris/2019/07/24/'
            '5632de2c642963c31f664000fd10bf92.pdf',
      })!;

      expect(
        zone.summary,
        "Paris Respire MARAIS · de 10h à 18h · toute l'année · "
        'période estivale avril-septembre (sauf 1er dimanche du mois) : '
        'de 10h à 19h30',
      );
      expect(zone.url, endsWith('.pdf'));
    });

    test('Paris Respire : secteur estival sans horaires annuels', () {
      final zone = RestrictedZone.fromParisRespireRecord(const {
        'nom': 'Luxembourg',
        'type_secteurs': 'Estival',
        'jours': '01',
        'horaires_annee': null,
        'periode_estivale': 'dernier dimanche de mars à fin novembre',
        'horaires_ete': 'de 10h à 18h',
      })!;

      expect(
        zone.summary,
        'Paris Respire Luxembourg · estival · période estivale '
        'dernier dimanche de mars à fin novembre : de 10h à 18h',
      );
    });

    test('Paris Respire : dates spécifiques reprises telles quelles', () {
      final zone = RestrictedZone.fromParisRespireRecord(const {
        'nom': 'Lavigerie / Laperrine',
        'type_secteurs': 'Dates spécifiques',
        'jours': '03',
        'horaires_annee': '12h-1h / 12h-23h',
        'dates_specifiques': 'Pendant la Foire du Trône',
      })!;

      expect(
        zone.summary,
        'Paris Respire Lavigerie / Laperrine · 12h-1h / 12h-23h · '
        'dates spécifiques · Pendant la Foire du Trône',
      );
      expect(zone.rawDaysCode, '03');
    });

    test('identité manquante : null', () {
      expect(
        RestrictedZone.fromRecord(const {
          'horaires_annee': 'de 10h à 14h',
        }, kind: RestrictedZoneKind.parisRespire),
        isNull,
      );
      expect(
        RestrictedZone.fromRecord(const {
          'url_arrete': 'https://example.org',
        }, kind: RestrictedZoneKind.limitedTraffic),
        isNull,
      );
    });
  });

  group('ParkingMeter', () {
    test('lit un horodateur réel', () {
      final meter = ParkingMeter.fromRecord(meterRecord())!;

      expect(meter.id, '13190101');
      expect(meter.address, '10 RUE DE BROSSE');
      expect(meter.regime, 'MIXTE');
      expect(meter.paymentModes, ['CB', 'CB sans contact']);
      expect(meter.paymentLabel, 'CB + CB sans contact');
      expect(meter.hourlyCarRate, 6.0);
      expect(meter.hourlyMotorbikeRate, 3.0);
      expect(meter.pmrAccessible, isTrue);
      expect(meter.position.latitude, closeTo(48.855369, 1e-6));
    });

    test('accessibilité « Non » ou non renseignée', () {
      expect(
        ParkingMeter.fromRecord(
          meterRecord()..['acces_pmr'] = 'Non',
        )!.pmrAccessible,
        isFalse,
      );
      final sparse = ParkingMeter.fromRecord(
        meterRecord()
          ..remove('acces_pmr')
          ..remove('paiement'),
      )!;
      expect(sparse.pmrAccessible, isNull);
      expect(sparse.paymentModes, isEmpty);
    });

    test('numéro ou position manquant : null', () {
      expect(ParkingMeter.fromRecord(meterRecord()..remove('numhoro')), isNull);
      expect(
        ParkingMeter.fromRecord(meterRecord()..['geo_point_2d'] = null),
        isNull,
      );
    });
  });

  group('CityInsights', () {
    final near = ParkingGarage.fromRecord(garageRecord())!;
    final far = ParkingGarage.fromRecord(
      garageRecord()..addAll({
        'id': '75101-P-104',
        'nom': 'CROIX DES PETITS CHAMPS',
        'geo_point_2d': {'lon': 2.3396104742664696, 'lat': 48.86307152867238},
      }),
    )!;
    final subscribers = ParkingGarage.fromRecord(
      subscriberGarageRecord()
        ..['geo_point_2d'] = {'lon': 2.3523, 'lat': 48.8567},
    )!;

    test('empty : agrégat vide et constant', () {
      const insights = CityInsights.empty();

      expect(insights.garages, isEmpty);
      expect(insights.chargingStations, isEmpty);
      expect(insights.roadworks, isEmpty);
      expect(insights.tariff, isNull);
      expect(insights.markets, isEmpty);
      expect(insights.restrictedZones, isEmpty);
      expect(insights.residentialSector, isNull);
      expect(insights.meters, isEmpty);
      expect(insights.unavailableSources, isEmpty);
      expect(insights.fetchedAt, isNull);
      expect(insights.publicGarages, isEmpty);
      expect(insights.availableChargingPoints, 0);
      expect(insights.nearestPublicGarage(hotelDeVille), isNull);
    });

    test('publicGarages écarte les parcs réservés aux abonnés', () {
      final insights = CityInsights(garages: [subscribers, far, near]);

      expect(insights.publicGarages, [far, near]);
    });

    test('garagesByDistance trie du plus proche au plus éloigné', () {
      final insights = CityInsights(garages: [far, subscribers, near]);

      expect(insights.garagesByDistance(hotelDeVille), [near, far]);
      expect(insights.garagesByDistance(hotelDeVille, publicOnly: false), [
        subscribers,
        near,
        far,
      ]);
      // Depuis le Palais-Royal, l'ordre s'inverse.
      expect(insights.garagesByDistance(const LatLng(48.8637, 2.3371)), [
        far,
        near,
      ]);
    });

    test('nearestPublicGarage ignore un parc abonnés plus proche', () {
      final insights = CityInsights(garages: [far, subscribers, near]);

      expect(insights.nearestPublicGarage(hotelDeVille), near);
    });

    test('un parking réservé aux clients n est jamais « le plus proche »', () {
      final customers = ParkingGarage.fromOsmElement(
        osmNode(
          2923543701,
          {
            'access': 'customers',
            'amenity': 'parking',
            'fee': 'yes',
            'name': 'Parking Zenpark Bastille',
            'parking': 'underground',
          },
          lat: 48.8566,
          lon: 2.3522,
        ),
      )!;
      final insights = CityInsights(garages: [customers, subscribers, far]);

      expect(subscribers.isSubscribersOnly, isTrue);
      expect(insights.publicGarages, [far]);
      expect(insights.nearestPublicGarage(hotelDeVille), far);
      expect(
        insights.garagesByDistance(hotelDeVille, publicOnly: false).first,
        customers,
      );
    });

    test('availableChargingPoints additionne les stations', () {
      final insights = CityInsights(
        chargingStations: ChargingStation.fromRecords([
          chargingRecord('A1', 'Disponible'),
          chargingRecord('A2', 'Disponible'),
          chargingRecord('A3', 'Occupé (en charge)'),
          chargingRecord('B1', 'Disponible', address: '36 Rue du Temple'),
          chargingRecord('B2', 'Inconnu', address: '36 Rue du Temple'),
        ]),
      );

      expect(insights.chargingStations, hasLength(2));
      expect(insights.availableChargingPoints, 3);
    });

    test('isAvailable reflète les sources en panne', () {
      const insights = CityInsights(
        unavailableSources: {CityDataSource.roadworks},
      );

      expect(insights.isAvailable(CityDataSource.roadworks), isFalse);
      expect(insights.isAvailable(CityDataSource.garages), isTrue);
    });
  });
}
