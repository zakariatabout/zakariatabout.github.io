import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/osm_area.dart';
import 'package:parking_app/services/osm_area_service.dart';
import 'package:parking_app/services/osm_garage_parser.dart';

/// Place de la Bastille : repère public utilisé pour valider la requête.
const bastille = LatLng(48.8532, 2.3692);

/// Position au décimètre, telle que la donne un GPS.
const precise = LatLng(48.856613579, 2.352221987);

/// Réponse réelle d'Overpass (overpass-api.de) à la requête du service,
/// 1 000 m autour de la place de la Bastille, relevée le 13/11/2026 :
/// 16 éléments (12 parkings souterrains, 4 entrées). Seules les balises
/// sans intérêt ici (`source`, wikidata…) ont été retirées.
const List<Map<String, Object?>> bastilleElements = [
  {
    'type': 'node',
    'id': 247347521,
    'lat': 48.8496532,
    'lon': 2.3682517,
    'tags': {
      'access': 'yes',
      'amenity': 'parking',
      'fee': 'yes',
      'layer': '-1',
      'name': 'Parking Bastille',
      'parking': 'underground',
    },
  },
  {
    'type': 'node',
    'id': 534918694,
    'lat': 48.8470632,
    'lon': 2.3766059,
    'tags': {
      'access': 'customers',
      'amenity': 'parking',
      'fee': 'yes',
      'layer': '-7',
      'name': 'Hector Malot',
      'parking': 'underground',
    },
  },
  {
    'type': 'node',
    'id': 616877672,
    'lat': 48.8493264,
    'lon': 2.3715393,
    'tags': {
      'access': 'yes',
      'amenity': 'parking',
      'brand': 'Q-Park',
      'entrance': 'yes',
      'fee': 'yes',
      'layer': '-1',
      'name': 'Q-Park Opéra Bastille',
      'operator': 'Q-Park',
      'parking': 'underground',
      'website':
          'https://www.q-park.fr/fr-fr/villes/paris/bastille-saint-antoine/',
    },
  },
  {
    'type': 'node',
    'id': 699080637,
    'lat': 48.8551516,
    'lon': 2.3569687,
    'tags': {'access': 'customers', 'amenity': 'parking_entrance'},
  },
  {
    'type': 'node',
    'id': 1326762316,
    'lat': 48.8538126,
    'lon': 2.3774346,
    'tags': {
      'access': 'yes',
      'addr:housenumber': '121',
      'addr:street': 'Avenue Ledru-Rollin',
      'amenity': 'parking_entrance',
    },
  },
  {
    'type': 'node',
    'id': 1352887547,
    'lat': 48.8507343,
    'lon': 2.375437,
    'tags': {
      'access': 'yes',
      'amenity': 'parking',
      'fee': 'yes',
      'layer': '-1',
      'name': 'Faubourg Saint-Antoine',
      'parking': 'underground',
    },
  },
  {
    'type': 'node',
    'id': 1381775678,
    'lat': 48.8540962,
    'lon': 2.3578955,
    'tags': {'amenity': 'parking', 'layer': '-1', 'parking': 'underground'},
  },
  {
    'type': 'node',
    'id': 1528113242,
    'lat': 48.8543455,
    'lon': 2.3561847,
    'tags': {
      'access': 'yes',
      'amenity': 'parking',
      'brand': 'Indigo',
      'fee': 'yes',
      'name': 'Pont Marie',
      'opening_hours': '24/7',
      'operator': 'Indigo',
      'operator:type': 'private',
      'parking': 'underground',
    },
  },
  {
    'type': 'node',
    'id': 1528113317,
    'lat': 48.8543109,
    'lon': 2.3561029,
    'tags': {
      'access': 'yes',
      'amenity': 'parking_entrance',
      'covered': 'yes',
      'fee': 'yes',
      'operator': 'Indigo',
      'parking': 'underground',
    },
  },
  {
    'type': 'node',
    'id': 2923543701,
    'lat': 48.8551291,
    'lon': 2.373062,
    'tags': {
      'access': 'customers',
      'amenity': 'parking',
      'contact:city': 'Paris',
      'contact:housenumber': '33',
      'contact:phone:FR': '08 11 69 06 06',
      'contact:postcode': '75011',
      'contact:street': 'Rue de la Roquette',
      'contact:website': 'https://zenpark.com/parkings/paris-bastille',
      'fee': 'yes',
      'name': 'Parking Zenpark Bastille',
      'parking': 'underground',
    },
  },
  {
    'type': 'node',
    'id': 3891929772,
    'lat': 48.8541004,
    'lon': 2.3735901,
    'tags': {
      'access': 'customers',
      'amenity': 'parking',
      'capacity': '10',
      'contact:city': 'Paris',
      'contact:housenumber': '15',
      'contact:phone': '+33 1 85 39 09 09',
      'contact:postcode': '75011',
      'contact:street': 'Passage Thiéré',
      'contact:website': 'https://zenpark.com/parkings/paris-bastille-thiere',
      'fee': 'yes',
      'layer': '-1',
      'name': 'Parking Zenpark Paris - Bastille - Thiéré',
      'operator': 'Zenpark',
      'parking': 'underground',
    },
  },
  {
    'type': 'node',
    'id': 3992830925,
    'lat': 48.8523781,
    'lon': 2.3724078,
    'tags': {
      'access': 'yes',
      'amenity': 'parking',
      'brand': 'Q-Park',
      'fee': 'yes',
      'layer': '-1',
      'name': 'Q-Park Bastille Saint Antoine',
      'operator': 'Q-Park',
      'parking': 'underground',
      'website':
          'https://www.q-park.fr/fr-fr/villes/paris/bastille-saint-antoine/',
    },
  },
  {
    'type': 'node',
    'id': 8642635736,
    'lat': 48.8551988,
    'lon': 2.3570254,
    'tags': {
      'access': 'customers',
      'amenity': 'parking_entrance',
      'covered': 'yes',
      'fee': 'yes',
      'operator': 'Paris Parkings',
      'parking': 'underground',
    },
  },
  {
    'type': 'node',
    'id': 9896315787,
    'lat': 48.8539883,
    'lon': 2.3771359,
    'tags': {
      'access': 'yes',
      'amenity': 'parking',
      'fee': 'yes',
      'layer': '-1',
      'name': 'Parking Ledru Rollin',
      'parking': 'underground',
      'website': 'https://parkingledrurollin.fr/',
    },
  },
  {
    'type': 'node',
    'id': 13835971842,
    'lat': 48.8538291,
    'lon': 2.3774152,
    'tags': {
      'access': 'yes',
      'amenity': 'parking',
      'fee': 'yes',
      'layer': '-1',
      'name': 'Parking Ledru Rollin',
      'opening_hours': '24/7',
      'parking': 'underground',
    },
  },
  {
    'type': 'relation',
    'id': 17891063,
    'center': {'lat': 48.8486738, 'lon': 2.3567772},
    'tags': {
      'amenity': 'parking',
      'layer': '-1',
      'parking': 'underground',
      'type': 'multipolygon',
    },
  },
];

/// Les neuf parkings de la Ville (jeu `stationnement-en-ouvrage`) à moins de
/// 1 200 m de la place de la Bastille, relevés le même jour ; champs utiles
/// à la fusion uniquement.
const List<Map<String, Object?>> bastilleCityRecords = [
  {
    'id': '75112-P-164',
    'nom': 'VELOSTATION VAN GOGH',
    'url': 'https://www.saemes.fr/fr/parking/velostation-van-gogh',
    'type_usagers': 'abonnés',
    'nb_places': 0,
    'nb_2_rm': 0,
    'tarif_1h': null,
    'deleg': 'SAEMES',
    'geo_point_2d': {'lon': 2.37125674571118, 'lat': 48.843695087061434},
  },
  {
    'id': '75112-P-101',
    'nom': 'MEDITERRANEE',
    'url': 'https://www.saemes.fr/fr/parking/parking-mediterranee-gare-de-lyon',
    'type_usagers': 'tous',
    'nb_places': 1409,
    'nb_2_rm': 379,
    'tarif_1h': 5.5,
    'deleg': 'SAEMES',
    'geo_point_2d': {'lon': 2.375746789018631, 'lat': 48.84497657034854},
  },
  {
    'id': '75112-P-103',
    'nom': 'FAUBOURG SAINT ANTOINE',
    'url':
        'https://fr.parkindigo.com/parking/paris-75012/faubourg-saint-antoine-75120200',
    'type_usagers': 'tous',
    'nb_places': 329,
    'nb_2_rm': 35,
    'tarif_1h': 5.4,
    'deleg': 'INDIGO',
    'geo_point_2d': {'lon': 2.375561286479554, 'lat': 48.850842047814744},
  },
  {
    'id': '75104-P-124',
    'nom': 'BAUDOYER',
    'url': 'http://realpark.fr/parking/baudoyer.html',
    'type_usagers': 'tous',
    'nb_places': 317,
    'nb_2_rm': 11,
    'tarif_1h': 5.2,
    'deleg': 'REALPARK S.A.',
    'geo_point_2d': {'lon': 2.3553993637059274, 'lat': 48.85647646118244},
  },
  {
    'id': '75104-P-025',
    'nom': 'MARAIS - LOBAU',
    'url':
        'https://www.sags-parking.fr/parking/66/paris-lobau-marais-hotel-de-ville',
    'type_usagers': 'tous',
    'nb_places': 726,
    'nb_2_rm': 122,
    'tarif_1h': 4.85,
    'deleg': 'SAGS',
    'geo_point_2d': {'lon': 2.3534098472209912, 'lat': 48.85610166098035},
  },
  {
    'id': '75112-P-029',
    'nom': 'BASTILLE',
    'url': 'https://fr.parkindigo.com/parking/paris-75012/bastille-75121100',
    'type_usagers': 'tous',
    'nb_places': 442,
    'nb_2_rm': 27,
    'tarif_1h': 4.8,
    'deleg': 'INDIGO',
    'geo_point_2d': {'lon': 2.3681824501021067, 'lat': 48.8494860342755},
  },
  {
    'id': '75112-P-115',
    'nom': 'HECTOR MALOT',
    'url': 'https://www.saemes.fr/fr/parking/parking-hector-malot',
    'type_usagers': 'abonnés',
    'nb_places': 438,
    'nb_2_rm': 43,
    'tarif_1h': null,
    'deleg': 'SAEMES',
    'geo_point_2d': {'lon': 2.376331922012288, 'lat': 48.84690130645877},
  },
  {
    'id': '75112-P-100',
    'nom': 'VAN GOGH',
    'url': 'https://fr.parkindigo.com',
    'type_usagers': 'abonnés',
    'nb_places': 175,
    'nb_2_rm': 0,
    'tarif_1h': null,
    'deleg': 'INDIGO',
    'geo_point_2d': {'lon': 2.371853465558223, 'lat': 48.84467523182838},
  },
  {
    'id': '75112-P-127',
    'nom': 'LYON DIDEROT',
    'url':
        'https://www.effia.com/parking/parking-paris-gare-de-lyon-diderot-effia',
    'type_usagers': 'tous',
    'nb_places': 305,
    'nb_2_rm': 78,
    'tarif_1h': 5.3,
    'deleg': 'SAEMES',
    'geo_point_2d': {'lon': 2.3721699240728196, 'lat': 48.84468165061534},
  },
];

Map<String, Object?> parking(
  int id, {
  double lat = 48.8566,
  double lon = 2.3522,
  String? name,
  String? access = 'yes',
  Map<String, Object?> tags = const {},
}) => {
  'type': 'node',
  'id': id,
  'lat': lat,
  'lon': lon,
  'tags': {
    'amenity': 'parking',
    'parking': 'underground',
    'access': ?access,
    'name': ?name,
    ...tags,
  },
};

/// Lit [elements] (format Overpass) comme le fait l'app à Paris : parkings
/// couverts seulement, sauf [everywhere].
List<ParkingGarage> parse(
  List<Object?> elements,
  LatLng center, {
  bool everywhere = false,
}) => OsmGarageParser.parse(
  OsmArea(
    center: center,
    features: OsmAreaService.parseOverpass({'elements': elements}),
  ),
  center,
  coveredOnly: !everywhere,
);

void main() {
  group('lecture de la réponse', () {
    test('réponse réelle autour de la Bastille : 9 parkings sur 16 éléments, '
        'aucun tarif', () {
      final parkings = parse(bastilleElements, bastille);

      // Du plus proche au plus éloigné ; les fiches en double (deux Q-Park
      // de même page web, deux « Parking Ledru Rollin », les entrées
      // voisines d'un ouvrage) sont réunies, le parking anonyme sans accès
      // précisé est écarté.
      expect(parkings.map((g) => g.name), [
        'Q-Park Bastille Saint Antoine',
        'Parking Zenpark Paris - Bastille - Thiéré',
        'Parking Zenpark Bastille',
        'Parking Bastille',
        'Faubourg Saint-Antoine',
        'Parking Ledru Rollin',
        'Hector Malot',
        'Paris Parkings',
        'Pont Marie',
      ]);
      expect(parkings.map((g) => g.id), [
        'osm:node/3992830925',
        'osm:node/3891929772',
        'osm:node/2923543701',
        'osm:node/247347521',
        'osm:node/1352887547',
        'osm:node/9896315787',
        'osm:node/534918694',
        'osm:node/8642635736',
        'osm:node/1528113242',
      ]);
      expect(
        parkings.every((g) => g.source == GarageSource.openStreetMap),
        isTrue,
      );
      final distances = [for (final g in parkings) g.distanceTo(bastille)];
      expect(distances, [...distances]..sort());
      expect(distances.last, lessThan(1000));

      // Ouverts au public de passage, ou réservés aux clients et étiquetés.
      expect(parkings.where((g) => g.isPublic).map((g) => g.name), [
        'Q-Park Bastille Saint Antoine',
        'Parking Bastille',
        'Faubourg Saint-Antoine',
        'Parking Ledru Rollin',
        'Pont Marie',
      ]);
      expect(parkings.where((g) => g.isCustomersOnly).map((g) => g.name), [
        'Parking Zenpark Paris - Bastille - Thiéré',
        'Parking Zenpark Bastille',
        'Hector Malot',
        'Paris Parkings',
      ]);
      expect(parkings.any((g) => g.isSubscribersOnly), isFalse);

      // OpenStreetMap ne publie ici AUCUN tarif : rien n'est inventé.
      for (final garage in parkings) {
        expect(garage.rates(), isEmpty, reason: garage.name);
        expect(garage.rates(moto: true), isEmpty, reason: garage.name);
        expect(
          garage.costFor(const Duration(hours: 1)),
          isNull,
          reason: garage.name,
        );
        expect(garage.isFree, isFalse, reason: garage.name);
        expect(garage.notes, isEmpty, reason: garage.name);
      }

      final qPark = parkings.first;
      expect(qPark.operatorLabel, 'Q-Park');
      expect(qPark.url, contains('q-park.fr'));
      final thiere = parkings[1];
      expect(thiere.operatorLabel, 'Zenpark');
      expect(thiere.totalSpaces, 10);
      expect(thiere.address, '15 Passage Thiéré, 75011 Paris');
      expect(thiere.phone, '+33 1 85 39 09 09');
      expect(thiere.url, 'https://zenpark.com/parkings/paris-bastille-thiere');
      final pontMarie = parkings.last;
      expect(pontMarie.operatorLabel, 'Indigo');
      expect(pontMarie.hoursLabel, '24h / 24');
      expect(() => parkings.add(qPark), throwsUnsupportedError);
    });

    test('fusion réelle autour de la Bastille : les 9 parkings de la Ville, '
        'plus 6 privés', () {
      final city = [
        for (final record in bastilleCityRecords)
          ParkingGarage.fromRecord({...record})!,
      ];
      final osm = parse(bastilleElements, bastille);

      final merged = mergeGarages(city, osm, origin: bastille);

      expect(city, hasLength(9));
      expect(merged.map((g) => g.name), [
        'Q-Park Bastille Saint Antoine',
        'Parking Zenpark Paris - Bastille - Thiéré',
        'Parking Zenpark Bastille',
        'Parking Bastille',
        'Parking Faubourg Saint Antoine',
        'Parking Ledru Rollin',
        'Parking Hector Malot',
        'Paris Parkings',
        'Pont Marie',
        'Parking Van Gogh',
        'Parking Lyon Diderot',
        'Parking Méditerranée',
        'Vélostation Van Gogh',
        'Parking Baudoyer',
        'Parking Marais - Lobau',
      ]);
      // Trois fiches OpenStreetMap doublonnaient la Ville : « Parking
      // Bastille », « Faubourg Saint-Antoine » et « Hector Malot ». C'est la
      // fiche officielle, avec ses tarifs, qui reste.
      final added = merged.where((g) => g.source == GarageSource.openStreetMap);
      expect(added, hasLength(6));
      expect(
        merged.where((g) => g.source == GarageSource.parisData),
        unorderedEquals(city),
      );
      expect(
        merged.singleWhere((g) => g.name == 'Parking Bastille').price1h,
        4.8,
      );
      // Seuls les parkings de la Ville publient un tarif.
      expect(
        merged
            .where((g) => g.costFor(const Duration(hours: 1)) != null)
            .map((g) => g.name),
        [
          'Parking Bastille',
          'Parking Faubourg Saint Antoine',
          'Parking Lyon Diderot',
          'Parking Méditerranée',
          'Parking Baudoyer',
          'Parking Marais - Lobau',
        ],
      );
      // Ouverts au public de passage : six de la Ville, trois privés.
      expect(merged.where((g) => g.isPublic), hasLength(9));
      expect(merged.where((g) => g.isSubscribersOnly).map((g) => g.name), [
        'Parking Hector Malot',
        'Parking Van Gogh',
        'Vélostation Van Gogh',
      ]);
      expect(merged.where((g) => g.isCustomersOnly), hasLength(3));
    });

    test('un ouvrage et son entrée : une seule fiche, la plus renseignée', () {
      final parkings = parse([
        // L'entrée est listée en premier et plus près du centre…
        {
          'type': 'node',
          'id': 1528113317,
          'lat': 48.85661,
          'lon': 2.35221,
          'tags': {
            'access': 'yes',
            'amenity': 'parking_entrance',
            'fee': 'yes',
            'operator': 'Indigo',
            'parking': 'underground',
          },
        },
        // … mais c'est l'ouvrage, nommé, qui est gardé.
        parking(
          1528113242,
          lat: 48.85668,
          lon: 2.35228,
          name: 'Pont Marie',
          tags: const {'operator': 'Indigo', 'opening_hours': '24/7'},
        ),
      ], precise);

      expect(parkings.single.id, 'osm:node/1528113242');
      expect(parkings.single.name, 'Pont Marie');
    });

    test('deux fiches du même nom : la plus détaillée est gardée', () {
      final parkings = parse([
        parking(1, lat: 48.8570, lon: 2.3530, name: 'Parking Ledru Rollin'),
        parking(
          2,
          lat: 48.8580,
          lon: 2.3530,
          name: 'Parking Ledru Rollin',
          tags: const {
            'website': 'https://parkingledrurollin.fr/',
            'capacity': '80',
            'opening_hours': '24/7',
          },
        ),
        parking(3, lat: 48.8600, lon: 2.3522, name: 'Parking du Temple'),
      ], precise);

      expect(parkings.map((g) => g.id), ['osm:node/2', 'osm:node/3']);
      expect(parkings.first.totalSpaces, 80);
    });

    test('accès privé ou restreint : jamais rendu', () {
      final parkings = parse([
        for (final (index, access) in const [
          'private',
          'no',
          'permit',
          'delivery',
          'residents',
        ].indexed)
          parking(
            10 + index,
            lat: 48.8566 + index * 0.002,
            name: 'Parking $access',
            access: access,
          ),
        // Sans accès précisé ni nom ni exploitant : rien à en dire.
        parking(20, lat: 48.8700, access: null),
        // Parking de surface : hors sujet.
        {
          'type': 'way',
          'id': 21,
          'center': {'lat': 48.8720, 'lon': 2.3522},
          'tags': {'amenity': 'parking', 'parking': 'surface', 'access': 'yes'},
        },
      ], precise);

      expect(parkings, isEmpty);
    });

    test('chemins et relations : position lue dans « center »', () {
      final parkings = parse([
        {
          'type': 'relation',
          'id': 7510227,
          'center': {'lat': 48.8565, 'lon': 2.3554},
          'tags': {
            'amenity': 'parking',
            'fee': 'yes',
            'name': 'parking Baudoyer',
            'operator': 'Realpark',
            'parking': 'underground',
            'type': 'site',
          },
        },
        {
          'type': 'way',
          'id': 99,
          'center': {'lat': 48.8600, 'lon': 2.3500},
          'tags': {
            'amenity': 'parking',
            'parking': 'multi-storey',
            'access': 'yes',
          },
        },
      ], precise);

      expect(parkings.map((g) => g.id), ['osm:relation/7510227', 'osm:way/99']);
      // Accès non précisé : gardé parce qu'identifiable, pas « public ».
      expect(parkings.first.isPublic, isFalse);
      expect(parkings.first.operatorLabel, 'Realpark');
      expect(parkings.last.name, 'Parking à étages');
      expect(parkings.last.isPublic, isTrue);
    });

    test('élément malformé : ignoré, les autres sont gardés', () {
      final parkings = parse([
        'oops',
        null,
        42,
        const <String, Object?>{},
        {'type': 'node', 'id': 1, 'tags': 'oops'},
        {
          'type': 'node',
          'id': 2,
          'tags': {'amenity': 'parking', 'parking': 'underground'},
        },
        {
          'type': 'node',
          'id': 'trois',
          'lat': 48.8566,
          'lon': 2.3522,
          'tags': {
            'amenity': 'parking',
            'parking': 'underground',
            'access': 'yes',
          },
        },
        {
          1: 'clé non textuelle',
          'type': 'node',
          'id': 4,
          'lat': 48.8566,
          'lon': 2.3522,
        },
        parking(5, name: 'Parking valide'),
      ], precise);

      expect(parkings.single.name, 'Parking valide');
    });

    test('gratuité déclarée et tarif saisi : de simples déclarations', () {
      final parkings = parse([
        parking(
          1,
          name: 'Parking du Marché',
          access: 'customers',
          tags: const {'fee': 'no'},
        ),
        parking(
          2,
          lat: 48.8600,
          name: 'Parking Temple',
          tags: const {'fee': 'yes', 'charge': '3 EUR/hour'},
        ),
      ], precise);

      // Ni la gratuité ni le tarif d'un contributeur ne deviennent un prix.
      expect(parkings.first.isCustomersOnly, isTrue);
      expect(parkings.first.isFree, isFalse);
      expect(parkings.first.costFor(const Duration(hours: 1)), isNull);
      expect(parkings.first.hasFee, isFalse);
      expect(parkings.last.chargeLabel, '3 EUR/hour');
      expect(parkings.last.costFor(const Duration(hours: 1)), isNull);
    });
  });

  group('hors de Paris : tous les parkings', () {
    Map<String, Object?> lot(int id, double lat, Map<String, Object?> tags) => {
      'type': 'way',
      'id': id,
      'center': {'lat': lat, 'lon': 2.3522},
      'tags': {'amenity': 'parking', ...tags},
    };

    test('un parking en surface est gardé, sans être dit public', () {
      final elements = [
        lot(1, 48.8570, const {'parking': 'surface'}),
        lot(2, 48.8590, const {'parking': 'surface', 'access': 'yes'}),
        lot(3, 48.8610, const {}),
      ];
      final parkings = parse(elements, precise, everywhere: true);

      expect(parkings.map((g) => g.name), [
        'Parking en surface',
        'Parking en surface',
        'Parking',
      ]);
      expect(parkings.map((g) => g.isPublic), [false, true, false]);
      expect(parkings.map((g) => g.isAccessKnown), [false, true, false]);
      expect(parkings.first.kind, GarageKind.surface);
      // À Paris, la même réponse ne garde que les parkings couverts.
      expect(parse(elements, precise), isEmpty);
    });

    test('un box, un carport ou un parking privé reste écarté', () {
      final parkings = parse(
        [
          lot(1, 48.8570, const {'parking': 'garage_boxes', 'access': 'yes'}),
          lot(2, 48.8590, const {'parking': 'carports'}),
          lot(3, 48.8610, const {'parking': 'surface', 'access': 'private'}),
          // Un ouvrage couvert anonyme : peut-être un garage d'immeuble.
          lot(4, 48.8630, const {'parking': 'underground'}),
        ],
        precise,
        everywhere: true,
      );

      expect(parkings, isEmpty);
    });

    test('payant, gratuit ou non précisé : la déclaration, pas un prix', () {
      final parkings = parse(
        [
          lot(1, 48.8570, const {'fee': 'yes', 'charge': 'US\$4/hour'}),
          lot(2, 48.8590, const {'fee': 'no'}),
          lot(3, 48.8610, const {}),
        ],
        precise,
        everywhere: true,
      );

      expect(parkings.map((g) => g.hasFee), [true, false, null]);
      expect(parkings.first.chargeLabel, r'US$4/hour');
      expect(parkings.every((g) => !g.isFree), isTrue);
      expect(
        parkings.every((g) => g.costFor(const Duration(hours: 1)) == null),
        isTrue,
      );
    });

    test('sans nom lisible : l’exploitant et la rue situent le parking', () {
      OsmFeature street(int id, String name, double north) => OsmFeature(
        type: 'way',
        id: id,
        tags: {'highway': 'residential', 'name': name},
        lines: [
          [
            LatLng(35.6595 + north, 139.7000),
            LatLng(35.6595 + north, 139.7020),
          ],
        ],
      );
      OsmFeature park(int id, Map<String, String> tags, {double north = 0}) =>
          OsmFeature(
            type: 'node',
            id: id,
            tags: {'amenity': 'parking', 'fee': 'yes', ...tags},
            lines: [
              [LatLng(35.6595 + north, 139.7010)],
            ],
          );
      const center = LatLng(35.6595, 139.7010);
      List<ParkingGarage> read(List<OsmFeature> features) =>
          OsmGarageParser.parse(
            OsmArea(center: center, features: features),
            center,
          );
      final streets = [
        street(1, 'Cat Street', 0.0002),
        street(2, 'Far Street', 0.0010),
      ];

      // La rue la plus proche, à moins de 60 m.
      final anonymous = read([...streets, park(10, const {})]).single;
      expect(anonymous.name, 'Parking · Cat Street');
      expect(anonymous.isNameGenerated, isTrue);
      expect(anonymous.localName, isNull);

      // Une enseigne illisible pour nous reste donnée : elle est sur place.
      final local = read([
        ...streets,
        park(11, const {'name': '渋谷駐車場', 'operator': 'Times'}),
      ]).single;
      expect(local.name, 'Parking Times · Cat Street');
      final chain = read([
        ...streets,
        park(12, const {'operator': 'NCP Car Park London Portman Square'}),
      ]).single;
      expect(chain.name, 'NCP Car Park London Portman Square · Cat Street');
      expect(local.localName, '渋谷駐車場');

      // Un vrai nom passe toujours devant.
      final named = read([
        ...streets,
        park(12, const {'name': 'Shibuya Park', 'operator': 'Times'}),
      ]).single;
      expect(named.name, 'Shibuya Park');
      expect(named.isNameGenerated, isFalse);

      // Aucune rue assez proche : rien d'inventé.
      expect(
        read([...streets, park(13, const {}, north: -0.0010)]).single.name,
        'Parking',
      );
      expect(
        read([
          ...streets,
          park(14, const {'name': '渋谷駐車場'}, north: -0.0010),
        ]).single.name,
        '渋谷駐車場',
      );
    });

    test('au-delà du rayon demandé, rien', () {
      expect(
        parse([lot(1, 48.8700, const {})], precise, everywhere: true),
        isEmpty,
      );
    });
  });
}
