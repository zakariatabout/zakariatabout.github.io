// Données de quartier autour d'une destination.
//
// À Paris, elles viennent des jeux officiels Paris Data (Opendatasoft Explore
// v2.1) : parkings en ouvrage, bornes Belib', chantiers perturbants, zone
// tarifaire, marchés découverts, zones à circulation restreinte, secteur
// résidentiel et horodateurs. Partout ailleurs : parkings et bornes
// d'OpenStreetMap, et places libres en direct là où la ville les publie.
//
// Ce fichier ne contient que des modèles immuables et de la logique pure :
// aucun appel réseau, aucune règle qui ne figure pas dans la donnée publiée.
// Le chargement est assuré par `ParisCityDataService` et
// `WorldCityDataService`.

import 'dart:math' as math;

import 'package:latlong2/latlong.dart';
import 'package:timezone/timezone.dart' as timezone;

import '../l10n/l10n.dart';
import '../services/paris_time.dart';
import '../services/readable_name.dart';
import '../services/street_names.dart';
import '../services/weekly_schedule.dart';
import 'osm_area.dart';

/// Sources agrégées dans [CityInsights] : les jeux officiels de la Ville,
/// plus OpenStreetMap pour les parkings privés.
enum CityDataSource {
  /// Parkings concédés de la Ville (jeu `stationnement-en-ouvrage`).
  garages,
  charging,
  roadworks,
  tariff,
  markets,
  restrictedZones,
  residentialSector,
  meters,

  /// Parkings relevés dans OpenStreetMap : à Paris les parkings privés hors
  /// concession, ailleurs tous les parkings. (Ajoutée après les sources
  /// officielles de Paris : leur ordre est inchangé.)
  osmGarages,

  /// Places libres publiées en direct par la ville ou les exploitants.
  liveOccupancy,
}

/// Catégorie de véhicule visiteur de la grille tarifaire de voirie.
enum TariffVehicle {
  /// Véhicule léger (`vis_vl_*`).
  car,

  /// Deux-roues motorisé (`vis_2rm_*`).
  motorbike,

  /// Véhicule lourd, libellé « SUV » dans le jeu (`vis_suv_*`).
  heavy,
}

/// Nature d'une zone à circulation restreinte.
enum RestrictedZoneKind {
  /// Zone à trafic limité (jeu `ztl`).
  limitedTraffic,

  /// Secteur Paris Respire (jeu `secteurs-paris-respire`).
  parisRespire,
}

/// État d'un point de charge Belib', ramené à trois familles.
enum ChargingPointStatus {
  /// « Disponible ».
  available,

  /// « Occupé (en charge) ».
  occupied,

  /// « En maintenance », « Inconnu », « Mise en service planifiée » ou toute
  /// valeur non reconnue : le point ne peut pas être promis à l'utilisateur.
  unavailable,
}

// ── Parkings en ouvrage ────────────────────────────────────────────────────

/// Provenance de la fiche d'un parking.
enum GarageSource {
  /// Jeu `stationnement-en-ouvrage` de la Ville de Paris : parcs concédés.
  parisData,

  /// OpenStreetMap : tous les autres parkings, dans le monde entier. Les
  /// contributeurs n'y publient presque jamais de tarif.
  openStreetMap,

  /// Jeu en direct d'une ville ou d'un exploitant (voir [LiveOccupancy]).
  liveFeed,
}

/// Où se trouvent les places d'un parking.
enum GarageKind { surface, multiStorey, underground, rooftop }

/// Places libres d'un parking, telles que la source les publie à [asOf].
class LiveOccupancy {
  const LiveOccupancy({
    required this.asOf,
    required this.provider,
    this.freeSpaces,
    this.isFull = false,
    this.isClosed = false,
  });

  /// Heure du relevé, publiée par la source.
  final DateTime asOf;

  /// Nom de la source, prêt à afficher (« Nantes Métropole »).
  final String provider;

  /// Places libres ; null si la source ne dit que « ouvert » ou « complet ».
  final int? freeSpaces;
  final bool isFull;
  final bool isClosed;

  /// Au-delà de cet âge, un relevé ne décrit plus le parking où l'on arrive.
  static const Duration maxAge = Duration(minutes: 15);

  /// Vrai si le relevé peut être présenté comme actuel à [now]. Une horloge
  /// de téléphone un peu en retard sur la source est tolérée.
  bool isCurrentAt(DateTime now) {
    final age = now.difference(asOf);
    return age <= maxAge && age > const Duration(minutes: -5);
  }
}

/// Palier d'une grille tarifaire : prix TOTAL publié pour une durée de
/// stationnement (ce n'est pas un prix à l'heure).
class GarageRate {
  const GarageRate(this.duration, this.price);

  final Duration duration;

  /// Prix en euros TTC pour [duration].
  final double price;

  @override
  bool operator ==(Object other) =>
      other is GarageRate && other.duration == duration && other.price == price;

  @override
  int get hashCode => Object.hash(duration, price);

  @override
  String toString() =>
      'GarageRate(${duration.inMinutes}\u00A0min, $price\u00A0€)';
}

/// Ce qu'on sait d'un parking dont la source ne donne pas de nom lisible, et
/// qui lui en tient lieu.
class GarageDescription {
  const GarageDescription({
    this.operator,
    this.street,
    this.kind,
    this.isEntrance = false,
  });

  final String? operator;
  final String? street;
  final GarageKind? kind;

  /// Vrai si la source n'en décrit qu'une entrée.
  final bool isEntrance;

  /// Vrai si [label] dit déjà où sont les places.
  bool get saysKind => operator == null && street == null && kind != null;

  /// « Parking Times · Cat Street », « Parking souterrain ».
  String get label {
    if (operator != null || street != null) {
      return [
        operator == null ? tr('Parking') : withParkingWord(operator!),
        ?street,
      ].join(' · ');
    }
    return switch (kind) {
      GarageKind.multiStorey => tr('Parking à étages'),
      GarageKind.underground => tr('Parking souterrain'),
      GarageKind.rooftop => tr('Parking sur toit'),
      GarageKind.surface => tr('Parking en surface'),
      null => isEntrance ? tr('Parking couvert') : tr('Parking'),
    };
  }
}

/// Parking hors voirie : parc concédé du jeu `stationnement-en-ouvrage` de la
/// Ville de Paris, parking relevé dans OpenStreetMap, ou parking d'une ville
/// qui publie ses places libres (voir [source]).
class ParkingGarage {
  const ParkingGarage({
    required this.id,
    required String? name,
    this.description,
    required this.position,
    this.address,
    this.isPublic = false,
    this.isFree = false,
    this.totalSpaces,
    this.pmrSpaces,
    this.evSpaces,
    this.motorbikeSpaces,
    this.heightLimitCm,
    this.price15min,
    this.price30min,
    this.price1h,
    this.price2h,
    this.price24h,
    this.hoursLabel,
    this.operatorName,
    this.phone,
    this.url,
    this.isParkAndRide = false,
    this.notes = const [],
    this.sourceUpdatedAt,
    this.source = GarageSource.parisData,
    this.isSubscribersOnly = false,
    this.isCustomersOnly = false,
    this.bikeSpaces,
    this.carRates = const [],
    this.motorbikeRates = const [],
    this.motorbikePassHourly,
    this.monthlyResident,
    this.monthlyNonResident,
    this.ratesDate,
    this.kind,
    this.hasFee,
    this.chargeLabel,
    this.live,
    this.localName,
  }) : assert(name != null || description != null, 'Un parking a un nom.'),
       _name = name;

  /// Deux fiches à moins de cette distance décrivent le même ouvrage.
  static const double duplicateRadiusMeters = 80;

  /// Au-delà, un même nom ou une même page web ne suffit plus à conclure
  /// qu'il s'agit du même ouvrage.
  static const double sameNameMaxDistanceMeters = 500;

  final String id;
  final String? _name;

  /// Ce qui tient lieu de nom ; null si la source en donne un lisible.
  final GarageDescription? description;

  /// Vrai si la source publie un nom.
  bool get hasOwnName => _name != null;

  /// Nom publié ou, à défaut, une description dans la langue en cours.
  String get name => _name ?? description!.label;

  final String? address;
  final LatLng position;

  /// Vrai si le parc accueille le public de passage : `type_usagers` vaut
  /// « tous » (Paris Data) ou `access` vaut `yes` / `permissive`
  /// (OpenStreetMap). Faux pour un parc réservé aux abonnés
  /// ([isSubscribersOnly]) ou aux clients ([isCustomersOnly]), et quand
  /// l'accès n'est pas précisé.
  final bool isPublic;

  /// Vrai si le champ `gratuit` vaut 1 (Paris Data). Jamais déduit
  /// d'OpenStreetMap : un `fee=no` de contributeur n'est pas assez fiable
  /// (relevé du 13/11/2026 : un parc payant de la Ville y est noté gratuit)
  /// et n'est repris que dans [hasFee].
  final bool isFree;

  final int? totalSpaces;
  final int? pmrSpaces;

  /// `nb_voitures_electriques` : non renseigné sur la plupart des parcs.
  final int? evSpaces;
  final int? motorbikeSpaces;

  /// Hauteur maximale admise, en centimètres (`hauteur_max`).
  final int? heightLimitCm;

  /// Tarifs visiteurs en euros ; `null` quand le parc est réservé aux abonnés
  /// ou que la valeur n'est pas publiée.
  final double? price15min;
  final double? price30min;
  final double? price1h;
  final double? price2h;
  final double? price24h;

  /// Libellé d'ouverture tel que publié (« 24h / 24 », « 07h / 23h »,
  /// « POUR ABONNES »). Pour OpenStreetMap : `opening_hours` brut.
  final String? hoursLabel;

  /// Exploitant tel que publié (`deleg` : « INDIGO », « Q PARK »… ; ou
  /// `operator` / `brand` d'OpenStreetMap). Pour l'affichage, voir
  /// [operatorLabel].
  final String? operatorName;
  final String? phone;

  /// Page de l'exploitant : uniquement http(s).
  final String? url;
  final bool isParkAndRide;

  /// Remarques libres de la source (`info`).
  final List<String> notes;

  /// Date métier `mis_a_jour` publiée par la source.
  final DateTime? sourceUpdatedAt;

  /// Provenance de la fiche.
  final GarageSource source;

  /// Vrai si `type_usagers` vaut « abonnés » : le parc n'est PAS ouvert au
  /// public de passage et ne doit jamais être proposé comme solution.
  final bool isSubscribersOnly;

  /// Vrai si OpenStreetMap indique `access=customers` : réservé aux clients
  /// (hôtel, commerce, réservation en ligne).
  final bool isCustomersOnly;

  /// `nb_velo` : places de vélo.
  final int? bikeSpaces;

  /// Grille horaire voiture publiée, du palier le plus court au plus long
  /// (15 min, 30 min, 1 h, 1 h 30, 2 h, 3 h, 4 h, 7 h … 12 h, 24 h). Vide si
  /// rien n'est publié. Pour la grille effective, voir [rates].
  final List<GarageRate> carRates;

  /// Grille horaire deux-roues motorisé publiée (15 min, 30 min, 1 h, 24 h).
  final List<GarageRate> motorbikeRates;

  /// `pass_2rm_1h` : tarif horaire préférentiel réservé aux titulaires du
  /// Pass 2RM. Jamais utilisé par [costFor].
  final double? motorbikePassHourly;

  /// Abonnements mensuels types (`abo_resident`, `abo_non_resident`).
  final double? monthlyResident;
  final double? monthlyNonResident;

  /// Jour d'application de la grille horaire (`date_th`), jour civil de
  /// Paris stocké à minuit UTC ; `null` si la source ne le publie pas.
  final DateTime? ratesDate;

  /// Surface, à étages, souterrain… ; null si la source ne le dit pas.
  final GarageKind? kind;

  /// Vrai si la source dit le parking payant, faux si elle le dit gratuit,
  /// null si elle n'en dit rien. Une déclaration, pas un tarif.
  final bool? hasFee;

  /// Tarif tel qu'écrit par la source, dans sa monnaie (« 3 EUR/hour »).
  final String? chargeLabel;

  /// Places libres publiées en direct, ou null.
  final LiveOccupancy? live;

  /// Vrai si la source ne donne pas de nom lisible : [name] est alors une
  /// description (« Parking · Adalbertstraße »), que deux parkings distincts
  /// peuvent partager.
  bool get isNameGenerated => _name == null;

  /// Nom écrit dans un autre alphabet (« 高木ビル有料駐車場 ») et remplacé par
  /// une description : c'est celui de l'enseigne, à reconnaître sur place.
  final String? localName;

  /// Horaires publiés, quand l'app sait les lire ; null s'ils manquent ou
  /// s'écrivent trop librement ([hoursLabel] les montre alors tels quels).
  WeeklySchedule? get schedule => switch (hoursLabel) {
    final hours? => WeeklySchedule.tryParse(hours),
    null => null,
  };

  /// Vrai si la source dit à qui le parking est ouvert.
  bool get isAccessKnown => isPublic || isCustomersOnly || isSubscribersOnly;

  /// Complète cette fiche avec ce que [other], fiche du même parking dans une
  /// autre source, est seule à publier (hauteur, horaires, adresse…).
  ParkingGarage completedBy(ParkingGarage other) => ParkingGarage(
    id: id,
    name: _name,
    description: description,
    position: position,
    address: address ?? other.address,
    isPublic: isPublic,
    isFree: isFree,
    totalSpaces: totalSpaces ?? other.totalSpaces,
    pmrSpaces: pmrSpaces ?? other.pmrSpaces,
    evSpaces: evSpaces ?? other.evSpaces,
    motorbikeSpaces: motorbikeSpaces ?? other.motorbikeSpaces,
    heightLimitCm: heightLimitCm ?? other.heightLimitCm,
    price15min: price15min,
    price30min: price30min,
    price1h: price1h,
    price2h: price2h,
    price24h: price24h,
    hoursLabel: hoursLabel ?? other.hoursLabel,
    operatorName: operatorName ?? other.operatorName,
    phone: phone ?? other.phone,
    url: url ?? other.url,
    isParkAndRide: isParkAndRide || other.isParkAndRide,
    notes: notes.isEmpty ? other.notes : notes,
    sourceUpdatedAt: sourceUpdatedAt,
    source: source,
    isSubscribersOnly: isSubscribersOnly,
    isCustomersOnly: isCustomersOnly,
    bikeSpaces: bikeSpaces ?? other.bikeSpaces,
    carRates: carRates,
    motorbikeRates: motorbikeRates,
    motorbikePassHourly: motorbikePassHourly,
    monthlyResident: monthlyResident,
    monthlyNonResident: monthlyNonResident,
    ratesDate: ratesDate,
    kind: kind ?? other.kind,
    hasFee: hasFee ?? other.hasFee,
    chargeLabel: chargeLabel ?? other.chargeLabel,
    live: live ?? other.live,
    localName: localName ?? other.localName,
  );

  /// Distance à vol d'oiseau, en mètres.
  double distanceTo(LatLng origin) => _distance(origin, position);

  /// Exploitant prêt à afficher (« Indigo », « Saemes », « SAGS »,
  /// « Q-Park »…) ; `null` s'il n'est pas publié.
  String? get operatorLabel => operatorLabelFor(operatorName);

  /// Faux quand la source annonce zéro place voiture ET zéro place moto
  /// (cas réel : les vélostations du jeu de la Ville).
  bool get hasMotorVehicleSpaces =>
      !(totalSpaces == 0 && (motorbikeSpaces ?? 0) == 0);

  /// Grille horaire publiée pour une voiture, ou pour un deux-roues motorisé
  /// si [moto] est vrai, du palier le plus court au plus long. La grille
  /// moto n'est jamais remplacée par la grille voiture.
  List<GarageRate> rates({bool moto = false}) {
    if (moto) return motorbikeRates;
    if (carRates.isNotEmpty) return carRates;
    // Fiche construite à la main avec les seuls champs historiques.
    return _coherentRates([
      if (price15min case final price?)
        GarageRate(const Duration(minutes: 15), price),
      if (price30min case final price?)
        GarageRate(const Duration(minutes: 30), price),
      if (price1h case final price?)
        GarageRate(const Duration(hours: 1), price),
      if (price2h case final price?)
        GarageRate(const Duration(hours: 2), price),
      if (price24h case final price?)
        GarageRate(const Duration(hours: 24), price),
    ], isFree: isFree);
  }

  /// Prix publié pour le palier exact [duration] (« 1 h », « 24 h »…) ;
  /// `null` si ce palier n'est pas publié.
  double? priceAt(Duration duration, {bool moto = false}) {
    for (final rate in rates(moto: moto)) {
      if (rate.duration == duration) return rate.price;
    }
    return null;
  }

  /// Plus petit palier publié couvrant un stationnement de [stay] ; `null`
  /// si la grille ne va pas jusque-là, ou pour une durée négative.
  GarageRate? rateCovering(Duration stay, {bool moto = false}) {
    if (stay.isNegative) return null;
    for (final rate in rates(moto: moto)) {
      if (rate.duration >= stay) return rate;
    }
    return null;
  }

  /// Prix publié du plus petit palier couvrant [stay], en euros : 0 pour un
  /// parc que la Ville déclare gratuit, `null` si la grille ne couvre pas la
  /// durée (ou n'est pas publiée, cas des parkings OpenStreetMap).
  ///
  /// Rien n'est interpolé : entre deux paliers, c'est le prix du palier
  /// SUPÉRIEUR qui est rendu (5 h → prix publié pour 7 h). C'est donc un
  /// plafond, pas forcément le montant exact à payer.
  double? costFor(Duration stay, {bool moto = false}) {
    if (stay.isNegative) return null;
    if (isFree) return 0;
    return rateCovering(stay, moto: moto)?.price;
  }

  /// Vrai si [other] désigne très probablement le même ouvrage : à moins de
  /// [maxDistanceMeters], ou — dans un rayon de
  /// [sameNameMaxDistanceMeters] — même page d'exploitant ou même nom une
  /// fois normalisé (sans exploitants contradictoires).
  bool isSameFacilityAs(
    ParkingGarage other, {
    double maxDistanceMeters = duplicateRadiusMeters,
  }) {
    final distance = distanceTo(other.position);
    if (distance < maxDistanceMeters) return true;
    if (distance > sameNameMaxDistanceMeters) return false;
    final page = _pageKey(url);
    if (page != null && page == _pageKey(other.url)) return true;
    if (isNameGenerated || other.isNameGenerated) return false;
    final key = _garageNameKey(name);
    if (key.isEmpty || key != _garageNameKey(other.name)) return false;
    final mine = operatorLabel;
    final theirs = other.operatorLabel;
    return mine == null || theirs == null || mine == theirs;
  }

  /// Nom d'exploitant prêt à afficher : marques connues normalisées
  /// (« Q PARK » → « Q-Park », « REALPARK S.A. » → « Realpark »), nom tout
  /// en capitales remis en casse de titre, autre valeur inchangée.
  static String? operatorLabelFor(String? raw) {
    final text = _text(raw);
    if (text == null) return null;
    final key = _fold(text).replaceAll(RegExp('[^a-z0-9]'), '');
    if (key.isEmpty) return null;
    if (key == 'sim') return 'SIM';
    for (final MapEntry(key: prefix, value: label) in _operatorBrands.entries) {
      if (key.startsWith(prefix)) return label;
    }
    if (text != text.toUpperCase()) return text;
    return text
        .split(RegExp(r'\s+'))
        .map(
          (word) => word.length <= 3 || word.contains('.')
              ? word
              : word[0] + word.substring(1).toLowerCase(),
        )
        .join(' ');
  }

  static const _operatorBrands = {
    'indigo': 'Indigo',
    'saemes': 'Saemes',
    'sags': 'SAGS',
    'qpark': 'Q-Park',
    'interparking': 'Interparking',
    'realpark': 'Realpark',
    'effia': 'Effia',
    'zenpark': 'Zenpark',
    'onepark': 'Onepark',
    'urbispark': 'Urbispark',
  };

  static const _carRateFields = <(Duration, String)>[
    (Duration(minutes: 15), 'tf_15mn_e'),
    (Duration(minutes: 30), 'tf_30mn_e'),
    (Duration(hours: 1), 'tarif_1h'),
    (Duration(minutes: 90), 'tf_1h30_e'),
    (Duration(hours: 2), 'tarif_2h'),
    (Duration(hours: 3), 'tarif_3h'),
    (Duration(hours: 4), 'tarif_4h'),
    (Duration(hours: 7), 'tf_7h_e'),
    (Duration(hours: 8), 'tf_8h_e'),
    (Duration(hours: 9), 'tf_9h_e'),
    (Duration(hours: 10), 'tf_10h_e'),
    (Duration(hours: 11), 'tf_11h_e'),
    (Duration(hours: 12), 'tf_12h_e'),
    (Duration(hours: 24), 'tarif_24h'),
  ];

  static const _motorbikeRateFields = <(Duration, String)>[
    (Duration(minutes: 15), 'tf_15mn_mo'),
    (Duration(minutes: 30), 'tf_30mn_mo'),
    (Duration(hours: 1), 'tmoto_1ehe'),
    (Duration(hours: 24), 'tf_24h_mot'),
  ];

  static List<GarageRate> _publishedRates(
    Map<String, dynamic> record,
    List<(Duration, String)> fields, {
    required bool isFree,
  }) {
    return _coherentRates([
      for (final (duration, field) in fields)
        if (_amount(record[field]) case final price?)
          GarageRate(duration, price),
    ], isFree: isFree);
  }

  /// Écarte les paliers manifestement non renseignés, sans jamais en
  /// corriger ni en inventer :
  /// - un palier moins cher qu'un palier plus court (cas réel : 10 h, 11 h
  ///   et 12 h publiés à 0 € après 9 h à 50,40 €) ;
  /// - une grille entièrement à 0 € pour un parc qui n'est pas déclaré
  ///   gratuit.
  static List<GarageRate> _coherentRates(
    List<GarageRate> rates, {
    required bool isFree,
  }) {
    final kept = <GarageRate>[];
    var highest = 0.0;
    for (final rate in rates) {
      if (rate.price < highest) continue;
      highest = rate.price;
      kept.add(rate);
    }
    if (!isFree && highest == 0) return const [];
    return List.unmodifiable(kept);
  }

  /// Retourne `null` si l'identité ou la position manque.
  static ParkingGarage? fromRecord(Map<String, dynamic> record) {
    final position = _point(record['geo_point_2d']);
    if (position == null) return null;
    final rawId = _text(record['id']);
    final rawName = _text(record['nom']);
    final id = rawId ?? rawName;
    if (id == null) return null;
    final name = rawName == null ? 'Parking $rawId' : prettyGarageName(rawName);
    final users = _fold(_text(record['type_usagers']) ?? '');
    final isFree = _flag(record['gratuit']) ?? false;
    return ParkingGarage(
      id: id,
      name: name,
      position: position,
      address: _text(record['adresse']),
      isPublic: users == 'tous',
      isFree: isFree,
      totalSpaces: _count(record['nb_places']),
      pmrSpaces: _count(record['nb_pmr']),
      evSpaces: _count(record['nb_voitures_electriques']),
      motorbikeSpaces: _count(record['nb_2_rm']),
      heightLimitCm: _positiveCount(record['hauteur_max']),
      price15min: _amount(record['tf_15mn_e']),
      price30min: _amount(record['tf_30mn_e']),
      price1h: _amount(record['tarif_1h']),
      price2h: _amount(record['tarif_2h']),
      price24h: _amount(record['tarif_24h']),
      hoursLabel: _text(record['horaire_na']),
      operatorName: _text(record['deleg']),
      phone: _text(record['tel']),
      url: _httpUrl(record['url']),
      isParkAndRide: _flag(record['parc_relai']) ?? false,
      notes: _noteList(record['info']),
      sourceUpdatedAt: _instant(record['mis_a_jour']),
      isSubscribersOnly: users.startsWith('abonn'),
      bikeSpaces: _count(record['nb_velo']),
      carRates: _publishedRates(record, _carRateFields, isFree: isFree),
      motorbikeRates: _publishedRates(
        record,
        _motorbikeRateFields,
        isFree: isFree,
      ),
      motorbikePassHourly: _positiveAmount(record['pass_2rm_1h']),
      monthlyResident: _positiveAmount(record['abo_resident']),
      monthlyNonResident: _positiveAmount(record['abo_non_resident']),
      ratesDate: _parisDay(record['date_th']),
    );
  }

  /// Parking hors voirie décrit dans OpenStreetMap : `amenity=parking` ou
  /// `amenity=parking_entrance`.
  ///
  /// Retourne `null` — jamais d'exception — si l'objet n'est pas un parking
  /// hors voirie, ou n'est pas ouvert au public de passage :
  /// - `access=yes` / `permissive` : ouvert à tous ([isPublic]) ;
  /// - `access=customers` : gardé, étiqueté [isCustomersOnly] ;
  /// - accès non précisé : gardé seulement si quelque chose l'identifie, sans
  ///   être présenté comme public ;
  /// - toute autre valeur (`private`, `no`, `permit`, `residents`…) : écarté.
  ///
  /// Avec [coveredOnly], seuls les parkings souterrains ou à étages sont
  /// gardés (Paris, où la surface est l'affaire de l'inventaire de voirie).
  ///
  /// Aucun prix n'est déduit : sans grille publiée, [costFor] rend `null`.
  /// Un tarif (`charge`) ou une gratuité (`fee=no`) saisis par un
  /// contributeur ne sont repris que comme déclarations, en clair.
  ///
  /// [street] situe un parking sans nom : « Parking · Adalbertstraße ».
  static ParkingGarage? fromOsm(
    OsmFeature feature, {
    bool coveredOnly = false,
    String? street,
  }) {
    String? tag(String key) => _text(feature.tags[key]);

    final amenity = tag('amenity');
    final isEntrance = amenity == 'parking_entrance';
    if (amenity != 'parking' && !isEntrance) return null;
    final rawKind = tag('parking');
    final kind = switch (rawKind) {
      'underground' => GarageKind.underground,
      'multi-storey' => GarageKind.multiStorey,
      'rooftop' => GarageKind.rooftop,
      'surface' => GarageKind.surface,
      _ => null,
    };
    // Boxes, carports, places le long d'une rue : pas un parking public.
    if (kind == null && rawKind != null && !isEntrance) return null;
    if (isEntrance) {
      if (tag('entrance') == 'exit') return null;
    } else if (coveredOnly &&
        kind != GarageKind.underground &&
        kind != GarageKind.multiStorey) {
      return null;
    }

    final operatorName =
        _text(readableTag(feature.tags, 'operator')) ??
        _text(readableTag(feature.tags, 'brand'));
    final writtenName = _text(feature.name);
    final hasFee = switch (_fold(tag('fee') ?? '')) {
      'yes' => true,
      'no' => false,
      _ => null,
    };
    final bool isPublic;
    final bool isCustomersOnly;
    switch (_fold(tag('access') ?? '')) {
      case 'yes' || 'permissive' || 'public':
        isPublic = true;
        isCustomersOnly = false;
      case 'customers':
        isPublic = false;
        isCustomersOnly = true;
      case '':
        // Une simple entrée, ou un ouvrage couvert sans nom ni exploitant :
        // rien ne permet de dire qu'un visiteur peut y entrer. À l'air
        // libre, le parking se voit de la rue : il est gardé, sans être
        // présenté comme public.
        final isAnonymous = writtenName == null && operatorName == null;
        final isObvious =
            !coveredOnly &&
            (kind == null || kind == GarageKind.surface || hasFee == true);
        if (isEntrance || (isAnonymous && !isObvious)) return null;
        isPublic = false;
        isCustomersOnly = false;
      default:
        return null;
    }

    String? legible(String? text) =>
        text == null || hasForeignScript(text) ? null : text;
    final operatorLabel = legible(operatorLabelFor(operatorName));
    final streetLabel = legible(street);
    // Une enseigne que l'on ne sait pas lire : la rue situe mieux le parking.
    final name = writtenName == null
        ? null
        : !hasForeignScript(writtenName) ||
              (operatorLabel == null && streetLabel == null)
        ? calmCapitals(writtenName)
        : null;
    return ParkingGarage(
      id: 'osm:${feature.ref}',
      name: name,
      description: name != null
          ? null
          : GarageDescription(
              operator: operatorLabel,
              street: streetLabel,
              kind: kind,
              isEntrance: isEntrance,
            ),
      position: feature.center,
      address: _osmAddress(tag),
      isPublic: isPublic,
      totalSpaces: _positiveCount(tag('capacity')),
      pmrSpaces: _positiveCount(tag('capacity:disabled')),
      evSpaces: _positiveCount(tag('capacity:charging')),
      motorbikeSpaces: _positiveCount(tag('capacity:motorcycle')),
      heightLimitCm: _osmHeightCm(tag('maxheight')),
      hoursLabel: switch (tag('opening_hours')) {
        '24/7' => '24h / 24',
        final hours => hours,
      },
      operatorName: operatorName,
      phone: tag('phone') ?? tag('contact:phone'),
      url:
          _httpUrl(tag('website')) ??
          _httpUrl(tag('contact:website')) ??
          _httpUrl(tag('url')),
      isParkAndRide: const {
        'yes',
        'bus',
        'train',
        'tram',
        'metro',
      }.contains(tag('park_ride')),
      source: GarageSource.openStreetMap,
      isCustomersOnly: isCustomersOnly,
      kind: kind,
      hasFee: hasFee,
      chargeLabel: tag('charge'),
      localName: name == null ? writtenName : null,
    );
  }
}

/// Réunit les parkings de la ville ([official], tous gardés) et ceux d'une
/// source complémentaire ([others], OpenStreetMap) : un parking de [others]
/// n'est ajouté que s'il ne doublonne ni un parking de la ville, ni un
/// parking complémentaire déjà retenu (voir
/// [ParkingGarage.isSameFacilityAs]).
///
/// Avec [completing], la fiche de la ville reçoit ce que son doublon est seul
/// à publier (hauteur maximale, horaires, site…).
///
/// Avec [origin], le résultat est trié du plus proche au plus éloigné ;
/// sinon l'ordre d'entrée est conservé, la ville d'abord.
List<ParkingGarage> mergeGarages(
  List<ParkingGarage> official,
  List<ParkingGarage> others, {
  LatLng? origin,
  double duplicateRadiusMeters = ParkingGarage.duplicateRadiusMeters,
  bool completing = false,
}) {
  final merged = [...official];
  for (final candidate in others) {
    final index = merged.indexWhere(
      (kept) => kept.isSameFacilityAs(
        candidate,
        maxDistanceMeters: duplicateRadiusMeters,
      ),
    );
    if (index < 0) {
      merged.add(candidate);
    } else if (completing && index < official.length) {
      merged[index] = merged[index].completedBy(candidate);
    }
  }
  if (origin != null) {
    final distances = {
      for (final garage in merged) garage: garage.distanceTo(origin),
    };
    merged.sort((a, b) => distances[a]!.compareTo(distances[b]!));
  }
  return List.unmodifiable(merged);
}

// ── Bornes de recharge ─────────────────────────────────────────────────────

/// Un point de charge Belib' (une ligne du jeu temps réel).
class ChargingPoint {
  const ChargingPoint({
    required this.id,
    required this.stationAddress,
    required this.position,
    required this.status,
    this.rawStatus,
    this.lastUpdated,
  });

  final String id;
  final String stationAddress;
  final LatLng position;
  final ChargingPointStatus status;

  /// Valeur brute de `statut_pdc`.
  final String? rawStatus;

  /// Date de relevé `last_updated` du point.
  final DateTime? lastUpdated;

  /// Retourne `null` si l'adresse de station ou la position manque (cas réel
  /// des points « Mise en service planifiée » pas encore localisés).
  static ChargingPoint? fromRecord(Map<String, dynamic> record) {
    final position = _point(record['coordonneesxy']);
    final address = _text(record['adresse_station']);
    if (position == null || address == null) return null;
    final rawStatus = _text(record['statut_pdc']);
    return ChargingPoint(
      id: _text(record['id_pdc']) ?? address,
      stationAddress: address,
      position: position,
      status: _statusOf(rawStatus),
      rawStatus: rawStatus,
      lastUpdated: _instant(record['last_updated']),
    );
  }

  static ChargingPointStatus _statusOf(String? raw) {
    final status = _fold(raw ?? '');
    if (status.startsWith('disponible')) return ChargingPointStatus.available;
    if (status.startsWith('occup')) return ChargingPointStatus.occupied;
    return ChargingPointStatus.unavailable;
  }
}

/// Station de recharge : à Paris, agrégat des points Belib' partageant la même
/// `adresse_station` ; ailleurs, borne relevée dans OpenStreetMap, sans état
/// en direct ([hasLiveStatus] faux).
class ChargingStation {
  const ChargingStation({
    required this._address,
    required this.position,
    required this.totalPoints,
    required this.availablePoints,
    required this.occupiedPoints,
    required this.unavailablePoints,
    this.lastUpdated,
    this.hasLiveStatus = true,
    this.connectors = const [],
    this.maxPowerKw,
    this.operatorName,
  });

  final String? _address;

  /// Adresse à Paris ; ailleurs, la rue de la borne, ou à défaut son nom.
  String get address => _address ?? tr('Borne de recharge');

  /// Nom ou exploitant de la borne, s'il n'est pas déjà dans [address].
  final String? operatorName;
  final LatLng position;

  /// Nombre de points de charge ; 0 si la source ne le publie pas.
  final int totalPoints;
  final int availablePoints;
  final int occupiedPoints;

  /// Points en maintenance, d'état inconnu ou pas encore en service.
  final int unavailablePoints;

  /// Relevé le plus récent parmi les points de la station.
  final DateTime? lastUpdated;

  /// Faux quand la source ne dit pas si les points sont libres.
  final bool hasLiveStatus;

  /// Prises déclarées (« Type 2 », « CCS »…).
  final List<String> connectors;

  /// Puissance la plus haute déclarée, en kilowatts.
  final double? maxPowerKw;

  bool get hasAvailablePoint => availablePoints > 0;

  /// [connectors] dans la langue en cours : les normes gardent leur nom.
  Iterable<String> get connectorLabels => connectors.map(
    (connector) => switch (connector) {
      _cableConnector => tr('Type 2 avec câble'),
      _householdSocket => tr('Prise domestique'),
      _ => connector,
    },
  );

  static const _cableConnector = 'Type 2 avec câble';
  static const _householdSocket = 'Prise domestique';

  /// Distance à vol d'oiseau, en mètres.
  double distanceTo(LatLng origin) => _distance(origin, position);

  /// Station réduite à un seul point de charge. Pour une station complète,
  /// utiliser [fromRecords].
  static ChargingStation? fromRecord(Map<String, dynamic> record) {
    final point = ChargingPoint.fromRecord(record);
    return point == null ? null : fromPoints([point]).single;
  }

  /// Agrège des lignes brutes par station ; les lignes malformées sont
  /// ignorées.
  static List<ChargingStation> fromRecords(
    Iterable<Map<String, dynamic>> records,
  ) {
    return fromPoints([
      for (final record in records) ?ChargingPoint.fromRecord(record),
    ]);
  }

  /// Agrège des points de charge par adresse de station, dans l'ordre de
  /// première apparition.
  static List<ChargingStation> fromPoints(Iterable<ChargingPoint> points) {
    final groups = <String, List<ChargingPoint>>{};
    for (final point in points) {
      groups.putIfAbsent(_fold(point.stationAddress), () => []).add(point);
    }
    return List.unmodifiable([
      for (final group in groups.values) _aggregate(group),
    ]);
  }

  /// Borne pour voitures décrite dans OpenStreetMap ; null si elle est
  /// privée ou réservée aux vélos. [street] est la rue où elle se trouve.
  static ChargingStation? fromOsm(OsmFeature feature, {String? street}) {
    final tags = feature.tags;
    if (tags['amenity'] != 'charging_station') return null;
    if (const {'private', 'no', 'residents'}.contains(tags['access'])) {
      return null;
    }
    final cars = tags['motorcar'] ?? tags['car'];
    if (cars == 'no' || (tags['bicycle'] == 'yes' && cars == null)) return null;
    final connectors = <String>{};
    double? power;
    for (final MapEntry(:key, :value) in tags.entries) {
      if (!key.startsWith('socket:') || value == 'no' || value == '0') continue;
      final parts = key.split(':');
      if (parts.length == 2) {
        if (_connectorLabels[parts[1]] case final label?) connectors.add(label);
      } else if (parts.length == 3 && parts[2] == 'output') {
        final match = RegExp(
          r'^(\d+(?:[.,]\d+)?)\s*(kw|kva)?$',
          caseSensitive: false,
        ).firstMatch(value.trim());
        final kw = double.tryParse(
          (match?.group(1) ?? '').replaceAll(',', '.'),
        );
        if (kw != null && kw <= 400 && (power == null || kw > power)) {
          power = kw;
        }
      }
    }
    final name =
        _text(feature.name) ??
        _text(readableTag(tags, 'operator')) ??
        _text(readableTag(tags, 'network')) ??
        _text(readableTag(tags, 'brand'));
    return ChargingStation(
      address: street ?? name,
      operatorName: street == null ? null : name,
      position: feature.center,
      totalPoints: _positiveCount(tags['capacity']) ?? 0,
      availablePoints: 0,
      occupiedPoints: 0,
      unavailablePoints: 0,
      hasLiveStatus: false,
      connectors: List.unmodifiable(connectors),
      maxPowerKw: power,
    );
  }

  static const _connectorLabels = {
    'type2': 'Type 2',
    'type2_cable': _cableConnector,
    'type2_combo': 'CCS',
    'type1': 'Type 1',
    'type1_combo': 'CCS',
    'chademo': 'CHAdeMO',
    'nacs': 'NACS',
    'tesla_supercharger': 'Tesla',
    'tesla_supercharger_ccs': 'CCS',
    'tesla_destination': 'Tesla',
    'gb_ac': 'GB/T',
    'gb_dc': 'GB/T',
    'schuko': _householdSocket,
    'typee': _householdSocket,
    'bs1363': _householdSocket,
    'nema_5_15': _householdSocket,
  };

  static ChargingStation _aggregate(List<ChargingPoint> points) {
    var available = 0;
    var occupied = 0;
    DateTime? latest;
    for (final point in points) {
      switch (point.status) {
        case ChargingPointStatus.available:
          available++;
        case ChargingPointStatus.occupied:
          occupied++;
        case ChargingPointStatus.unavailable:
          break;
      }
      final updated = point.lastUpdated;
      if (updated != null && (latest == null || _isAfter(updated, latest))) {
        latest = updated;
      }
    }
    return ChargingStation(
      // « 8 boulevard Richard Lenoir 75011 Paris » : on sait où l'on est.
      address: points.first.stationAddress.replaceFirst(
        RegExp(r',?\s+75\d{3}\s+Paris$', caseSensitive: false),
        '',
      ),
      position: points.first.position,
      totalPoints: points.length,
      availablePoints: available,
      occupiedPoints: occupied,
      unavailablePoints: points.length - available - occupied,
      lastUpdated: latest,
    );
  }
}

// ── Chantiers perturbants ──────────────────────────────────────────────────

/// Chantier du jeu `chantiers-perturbants`.
class Roadwork {
  const Roadwork({
    required this.id,
    required this.streets,
    required this.position,
    this.subject,
    this.description,
    this.locationDetail,
    this.rawImpact,
    this.impactDetail,
    this.isRoadClosed = false,
    this.level,
    this.status,
    this.startDate,
    this.endDate,
  });

  final String id;

  /// Voie(s) concernée(s), telles que publiées (`voie`).
  final String streets;
  final LatLng position;

  /// Objet du chantier en clair (« Réaménagement de voirie »…).
  final String? subject;
  final String? description;

  /// Précision de localisation (`precision_localisation`).
  final String? locationDetail;

  /// Code brut `impact_circulation` (« RESTREINTE », « BARRAGE_TOTAL »…).
  final String? rawImpact;

  /// Impact en clair ; `null` si la source n'en publie pas.
  String? get impactLabel => impactLabelFor(rawImpact);
  final String? impactDetail;

  /// Vrai pour un barrage total (`BARRAGE_TOTAL`).
  final bool isRoadClosed;

  /// Niveau de perturbation publié (« Perturbant », « Très perturbant »).
  final String? level;

  /// Statut publié (« En cours », « A venir », « Prolongé »).
  final String? status;

  /// Dates de début et de fin (jours civils, stockés à minuit UTC).
  final DateTime? startDate;
  final DateTime? endDate;

  /// Distance à vol d'oiseau, en mètres.
  double distanceTo(LatLng origin) => _distance(origin, position);

  /// Vrai si le chantier est actif le jour parisien de [instant] : statut
  /// « En cours » ou « Prolongé », ou date comprise entre le début et la fin
  /// (bornes incluses ; une fin non publiée est considérée ouverte).
  bool isActiveOn(DateTime instant) {
    final foldedStatus = _fold(status ?? '');
    if (foldedStatus.startsWith('en cours') ||
        foldedStatus.startsWith('prolong')) {
      return true;
    }
    final start = startDate;
    if (start == null) return false;
    final paris = _toParis(instant);
    final day = DateTime.utc(paris.year, paris.month, paris.day);
    if (_isBefore(day, start)) return false;
    final end = endDate;
    return end == null || !_isAfter(day, end);
  }

  /// Libellé d'un code `impact_circulation` ; à défaut de
  /// correspondance connue, le texte brut nettoyé.
  static String? impactLabelFor(String? rawImpact) {
    final code = _code(rawImpact);
    if (code == null) return null;
    return switch (code) {
      'RESTREINTE' => tr('Circulation restreinte'),
      'BARRAGE_TOTAL' => tr('Rue barrée'),
      'IMPASSE' => tr('Impasse'),
      'SENS_UNIQUE' => tr('Sens unique'),
      _ => _humanize(rawImpact),
    };
  }

  /// Libellé français d'un code `objet` ; à défaut de correspondance connue,
  /// le texte brut nettoyé.
  static String? subjectLabelFor(String? rawSubject) {
    final code = _code(rawSubject);
    if (code == null) return null;
    return switch (code) {
      'CONSTRUCTION_IMMEUBLE' => "Construction d'immeuble",
      'CREATION_ENTRETIEN_OUVRAGE_ART' =>
        "Création ou entretien d'ouvrage d'art",
      'CREATION_RESEAUX' => 'Création de réseaux',
      'ENTRETIEN_RESEAU' => 'Entretien de réseau',
      'RACCORDEMENT_RESEAU' => 'Raccordement de réseau',
      'REAMENAGEMENT_SECTEUR' => 'Réaménagement de secteur',
      'REAMENAGEMENT_VOIRIE' => 'Réaménagement de voirie',
      'REHABILITATION_IMMEUBLE' => "Réhabilitation d'immeuble",
      'TRAVAUX_OUVRAGE' => 'Travaux sur ouvrage',
      'TRAVAUX_TRAMWAY' => 'Travaux de tramway',
      'TRAVAUX_URGENCE' => "Travaux d'urgence",
      _ => _humanize(rawSubject),
    };
  }

  /// Retourne `null` si la position manque, ou si ni l'identifiant ni la
  /// voie ne sont publiés. Un chantier sans `identifiant` (cas réel) reçoit
  /// un identifiant dérivé de sa voie et de ses dates.
  static Roadwork? fromRecord(Map<String, dynamic> record) {
    final position = _point(record['geo_point_2d']);
    if (position == null) return null;
    final identifier = _text(record['identifiant']);
    final street = _cleanText(record['voie']);
    if (identifier == null && street == null) return null;
    final rawStart = _text(record['date_debut']);
    final rawEnd = _text(record['date_fin']);
    final rawImpact = _text(record['impact_circulation']);
    return Roadwork(
      id: identifier ?? '$street|${rawStart ?? ''}|${rawEnd ?? ''}',
      streets: street ?? identifier!,
      position: position,
      subject: subjectLabelFor(_text(record['objet'])),
      description: _cleanText(record['description']),
      locationDetail: _cleanText(record['precision_localisation']),
      rawImpact: rawImpact,
      impactDetail: _cleanText(record['impact_circulation_detail']),
      isRoadClosed: _code(rawImpact) == 'BARRAGE_TOTAL',
      level: _text(record['niveau_perturbation']),
      status: _text(record['statut']),
      startDate: _dateOnly(rawStart),
      endDate: _dateOnly(rawEnd),
    );
  }
}

// ── Tarifs de voirie ───────────────────────────────────────────────────────

/// Grille visiteur d'une zone du jeu
/// `stationnement-sur-voie-publique-zones-tarifaires`.
///
/// Chaque liste contient le prix MARGINAL de la 1re à la 6e heure (6
/// valeurs), ou est vide si la catégorie n'est pas publiée. Le jeu ne décrit
/// ni les horaires payants, ni les jours fériés, ni aucune gratuité : ce
/// modèle n'en déduit donc aucune.
class StreetParkingTariff {
  const StreetParkingTariff({
    required this.zone,
    this.hourlyCarWeekday = const [],
    this.hourlyCarSaturday = const [],
    this.hourlyMotorbikeWeekday = const [],
    this.hourlyMotorbikeSaturday = const [],
    this.hourlyHeavyVehicle = const [],
  });

  /// Durée maximale couverte par la grille publiée.
  static const Duration maxCoveredDuration = Duration(hours: 6);

  /// Zone tarifaire (« 1 » ou « 2 »).
  final String zone;

  /// Voiture, du lundi au vendredi.
  final List<double> hourlyCarWeekday;

  /// Voiture, le samedi.
  final List<double> hourlyCarSaturday;

  /// Deux-roues motorisé, du lundi au vendredi.
  final List<double> hourlyMotorbikeWeekday;

  /// Deux-roues motorisé, le samedi.
  final List<double> hourlyMotorbikeSaturday;

  /// Véhicule lourd : grille unique « du lundi au samedi » dans la source.
  final List<double> hourlyHeavyVehicle;

  /// Prix marginaux horaires applicables à [vehicle].
  List<double> hourlyRates({
    TariffVehicle vehicle = TariffVehicle.car,
    bool saturday = false,
  }) {
    return switch (vehicle) {
      TariffVehicle.car => saturday ? hourlyCarSaturday : hourlyCarWeekday,
      TariffVehicle.motorbike =>
        saturday ? hourlyMotorbikeSaturday : hourlyMotorbikeWeekday,
      TariffVehicle.heavy => hourlyHeavyVehicle,
    };
  }

  /// Coût en euros d'un stationnement visiteur de [duration].
  ///
  /// Le jeu ne publie qu'un prix par heure, sans grain plus fin : toute
  /// heure entamée est donc comptée entière (1 h 05 = 2 heures). Retourne
  /// `null` au-delà de 6 h, pour une durée négative ou si la grille de la
  /// catégorie demandée est absente : la donnée ne couvre pas ces cas.
  double? costFor(
    Duration duration, {
    TariffVehicle vehicle = TariffVehicle.car,
    bool saturday = false,
  }) {
    if (duration.isNegative || duration > maxCoveredDuration) return null;
    final hours = (duration.inMicroseconds / Duration.microsecondsPerHour)
        .ceil();
    final rates = hourlyRates(vehicle: vehicle, saturday: saturday);
    if (rates.length < hours) return null;
    var total = 0.0;
    for (var hour = 0; hour < hours; hour++) {
      total += rates[hour];
    }
    return total;
  }

  /// Retourne `null` si la zone manque ou si aucune grille n'est publiée.
  static StreetParkingTariff? fromRecord(Map<String, dynamic> record) {
    final zone = _text(record['zone']);
    if (zone == null) return null;
    final tariff = StreetParkingTariff(
      zone: zone,
      hourlyCarWeekday: _hourly(record, 'vis_vl_h', '_lv'),
      hourlyCarSaturday: _hourly(record, 'vis_vl_h', '_s'),
      hourlyMotorbikeWeekday: _hourly(record, 'vis_2rm_h', '_lv'),
      hourlyMotorbikeSaturday: _hourly(record, 'vis_2rm_h', '_s'),
      hourlyHeavyVehicle: _hourly(record, 'vis_suv_h', ''),
    );
    final hasGrid =
        tariff.hourlyCarWeekday.isNotEmpty ||
        tariff.hourlyCarSaturday.isNotEmpty ||
        tariff.hourlyMotorbikeWeekday.isNotEmpty ||
        tariff.hourlyMotorbikeSaturday.isNotEmpty ||
        tariff.hourlyHeavyVehicle.isNotEmpty;
    return hasGrid ? tariff : null;
  }

  /// Six valeurs consécutives, ou liste vide si l'une d'elles manque.
  static List<double> _hourly(
    Map<String, dynamic> record,
    String prefix,
    String suffix,
  ) {
    final values = <double>[];
    for (var hour = 1; hour <= 6; hour++) {
      final value = _amount(record['$prefix$hour$suffix']);
      if (value == null) return const [];
      values.add(value);
    }
    return List.unmodifiable(values);
  }
}

// ── Marchés découverts ─────────────────────────────────────────────────────

/// Plage horaire d'un marché, en minutes depuis minuit (heure de Paris).
class MarketHours {
  const MarketHours({required this.startMinutes, required this.endMinutes});

  final int startMinutes;
  final int endMinutes;

  /// Libellé « 07:00 – 13:30 ».
  String get label => '${_clock(startMinutes)} – ${_clock(endMinutes)}';

  /// Retourne `null` si l'une des deux heures manque, est illisible, ou si
  /// la fin ne suit pas le début.
  static MarketHours? tryParse(Object? start, Object? end) {
    final startMinutes = _minutesOfDay(start);
    final endMinutes = _minutesOfDay(end);
    if (startMinutes == null || endMinutes == null) return null;
    if (endMinutes <= startMinutes) return null;
    return MarketHours(startMinutes: startMinutes, endMinutes: endMinutes);
  }

  static String _clock(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
      '${(minutes % 60).toString().padLeft(2, '0')}';
}

/// Créneau de tenue d'un marché, en heure de Paris.
class MarketSession {
  const MarketSession({required this.start, required this.end});

  final DateTime start;
  final DateTime end;

  /// Jour de la semaine du créneau (1 = lundi … 7 = dimanche).
  int get weekday => start.weekday;

  /// Vrai si [instant] tombe dans le créneau (début inclus, fin exclue).
  bool isOngoingAt(DateTime instant) =>
      !_isBefore(instant, start) && _isBefore(instant, end);
}

/// Marché du jeu `marches-decouverts`.
class StreetMarket {
  const StreetMarket({
    required this.id,
    required this.name,
    required this.position,
    this.shortName,
    this.product,
    this.locationText,
    this.daysLabel,
    this.weekdays = const {},
    this.weekdayHours,
    this.saturdayHours,
    this.sundayHours,
    this.footprint = const [],
  });

  final String id;

  /// Nom complet (`nom_long`), à défaut nom court.
  final String name;
  final String? shortName;
  final LatLng position;

  /// Type de produits (« Alimentaire », « Fleurs », « Puces »…).
  final String? product;

  /// Emprise décrite en clair (`localisation`).
  final String? locationText;

  /// Jours de tenue tels que publiés (`jours_tenue`), pour affichage.
  final String? daysLabel;

  /// Jours de tenue : 1 = lundi … 7 = dimanche.
  final Set<int> weekdays;

  /// Horaires du lundi au vendredi, du samedi et du dimanche.
  final MarketHours? weekdayHours;
  final MarketHours? saturdayHours;
  final MarketHours? sundayHours;

  /// Emprise publiée (`geo_shape`) : contour extérieur de chaque polygone.
  /// Vide si la Ville ne publie que le point central.
  final List<List<LatLng>> footprint;

  /// Distance à vol d'oiseau jusqu'au point central, en mètres.
  double distanceTo(LatLng origin) => _distance(origin, position);

  /// Distance jusqu'à l'emprise publiée, en mètres : 0 à l'intérieur d'un
  /// polygone, sinon la distance au bord le plus proche. Sans emprise
  /// publiée, c'est la distance au point central — qui peut être loin du
  /// bord réel d'un marché de plusieurs centaines de mètres.
  double distanceToFootprint(LatLng origin) {
    if (footprint.isEmpty) return distanceTo(origin);
    var best = double.infinity;
    for (final ring in footprint) {
      final distance = _distanceToRing(origin, ring);
      if (distance < best) best = distance;
    }
    return best.isFinite ? best : distanceTo(origin);
  }

  /// Vrai si le marché se tient ce jour (1 = lundi … 7 = dimanche).
  bool isHeldOn(int weekday) => weekdays.contains(weekday);

  /// Horaires applicables un jour donné ; `null` si le marché ne se tient
  /// pas ce jour ou si ses horaires ne sont pas publiés.
  MarketHours? hoursOn(int weekday) {
    if (!isHeldOn(weekday)) return null;
    return switch (weekday) {
      DateTime.saturday => saturdayHours,
      DateTime.sunday => sundayHours,
      _ => weekdayHours,
    };
  }

  /// Créneau en cours à [nowParis], sinon le prochain créneau dans les sept
  /// jours ; `null` si aucun jour de tenue avec horaires n'est publié.
  ///
  /// [nowParis] est un instant : il est converti à l'heure de Paris, de sorte
  /// qu'un `DateTime` UTC ou local donne le même résultat.
  MarketSession? nextSession(DateTime nowParis) {
    final now = _toParis(nowParis);
    for (var offset = 0; offset <= 7; offset++) {
      final weekday = DateTime.utc(
        now.year,
        now.month,
        now.day + offset,
      ).weekday;
      final hours = hoursOn(weekday);
      if (hours == null) continue;
      final end = _parisTime(now, offset, hours.endMinutes);
      // Séance du jour déjà terminée : on passe au jour de tenue suivant.
      if (!_isAfter(end, now)) continue;
      return MarketSession(
        start: _parisTime(now, offset, hours.startMinutes),
        end: end,
      );
    }
    return null;
  }

  /// Retourne `null` si la position manque, ou si ni l'identifiant ni le nom
  /// ne sont publiés.
  static StreetMarket? fromRecord(Map<String, dynamic> record) {
    final position = _point(record['geo_point_2d']);
    if (position == null) return null;
    final shortName = _text(record['nom_court']);
    final name = _text(record['nom_long']) ?? shortName;
    final id = _text(record['id_marche']) ?? name;
    if (id == null) return null;
    const dayFields = [
      'lundi',
      'mardi',
      'mercredi',
      'jeudi',
      'vendredi',
      'samedi',
      'dimanche',
    ];
    return StreetMarket(
      id: id,
      name: name ?? id,
      shortName: shortName,
      position: position,
      product: _text(record['produit']),
      locationText: _text(record['localisation']),
      daysLabel: _text(record['jours_tenue']),
      weekdays: Set.unmodifiable({
        for (var index = 0; index < dayFields.length; index++)
          if (_flag(record[dayFields[index]]) ?? false) index + 1,
      }),
      weekdayHours: MarketHours.tryParse(
        record['h_deb_sem_1'],
        record['h_fin_sem_1'],
      ),
      saturdayHours: MarketHours.tryParse(
        record['h_deb_sam'],
        record['h_fin_sam'],
      ),
      sundayHours: MarketHours.tryParse(
        record['h_deb_dim'],
        record['h_fin_dim'],
      ),
      footprint: _polygonRings(record['geo_shape']),
    );
  }

  /// Forme compacte gardée sur l'appareil avec la voiture garée : de quoi
  /// recalculer le prochain créneau sans rien redemander. L'emprise n'est
  /// pas conservée : la distance à la voiture est mesurée une fois, au
  /// moment de se garer.
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'position': [_round6(position.latitude), _round6(position.longitude)],
    'weekdays': weekdays.toList()..sort(),
    if (weekdayHours case final hours?)
      'weekdayHours': [hours.startMinutes, hours.endMinutes],
    if (saturdayHours case final hours?)
      'saturdayHours': [hours.startMinutes, hours.endMinutes],
    if (sundayHours case final hours?)
      'sundayHours': [hours.startMinutes, hours.endMinutes],
  };

  /// Jamais d'exception : une donnée malformée donne `null`.
  static StreetMarket? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final name = _text(raw['name']);
    final position = _storedPoint(raw['position']);
    if (id == null || name == null || position == null) return null;
    final rawWeekdays = raw['weekdays'];
    return StreetMarket(
      id: id,
      name: name,
      position: position,
      weekdays: Set.unmodifiable({
        if (rawWeekdays is List)
          for (final day in rawWeekdays)
            if (day is int && day >= 1 && day <= 7) day,
      }),
      weekdayHours: _storedHours(raw['weekdayHours']),
      saturdayHours: _storedHours(raw['saturdayHours']),
      sundayHours: _storedHours(raw['sundayHours']),
    );
  }

  static MarketHours? _storedHours(Object? raw) {
    if (raw is! List || raw.length != 2) return null;
    final start = raw[0];
    final end = raw[1];
    if (start is! int || end is! int) return null;
    if (start < 0 || end > 24 * 60 || end <= start) return null;
    return MarketHours(startMinutes: start, endMinutes: end);
  }

  static LatLng? _storedPoint(Object? raw) {
    if (raw is! List || raw.length != 2) return null;
    final latitude = _number(raw[0]);
    final longitude = _number(raw[1]);
    if (latitude == null || longitude == null) return null;
    if (latitude < -90 || latitude > 90) return null;
    if (longitude < -180 || longitude > 180) return null;
    return LatLng(latitude, longitude);
  }
}

// ── Zones à circulation restreinte ─────────────────────────────────────────

/// Zone contenant le point demandé : zone à trafic limité ou secteur Paris
/// Respire.
class RestrictedZone {
  const RestrictedZone({
    required this.kind,
    this.sector,
    this.decree,
    this.yearHours,
    this.sectorType,
    this.summerPeriod,
    this.summerHours,
    this.specificDates,
    this.url,
    this.rawDaysCode,
  });

  final RestrictedZoneKind kind;

  /// Secteur Paris Respire (« Aligre »).
  final String? sector;

  /// Numéro de l'arrêté d'une zone à trafic limité.
  final String? decree;

  /// Champs d'un secteur Paris Respire, tels que publiés.
  final String? yearHours;
  final String? sectorType;
  final String? summerPeriod;
  final String? summerHours;
  final String? specificDates;

  String get name => switch (kind) {
    RestrictedZoneKind.limitedTraffic => tr('Zone à trafic limité'),
    RestrictedZoneKind.parisRespire => 'Paris Respire $sector',
  };

  /// Résumé fidèle aux champs publiés, sans interprétation.
  String get summary => [
    name,
    if (decree case final decree?) tr('arrêté {decree}', {'decree': decree}),
    ?yearHours,
    if (sectorType case final type?) _lowerFirst(type),
    ?_summer,
    ?specificDates,
  ].map(_plainApostrophes).join(' · ');

  String? get _summer {
    final values = {'period': summerPeriod, 'hours': summerHours};
    return switch ((summerPeriod, summerHours)) {
      (null, null) => null,
      (final _?, final _?) => tr(
        'période estivale {period}\u00A0: {hours}',
        values,
      ),
      (null, _) => tr('période estivale\u00A0: {hours}', values),
      (_, null) => tr('période estivale {period}', values),
    };
  }

  /// Arrêté (ZTL) ou plan du secteur (Paris Respire), si publié.
  final String? url;

  /// Paris Respire : code `jours` conservé brut (« 01 », « 11 »…). Sa
  /// signification n'est pas documentée par la source : ne pas l'interpréter.
  final String? rawDaysCode;

  static RestrictedZone? fromRecord(
    Map<String, dynamic> record, {
    required RestrictedZoneKind kind,
  }) {
    return switch (kind) {
      RestrictedZoneKind.limitedTraffic => fromLimitedTrafficRecord(record),
      RestrictedZoneKind.parisRespire => fromParisRespireRecord(record),
    };
  }

  /// Jeu `ztl`. Retourne `null` si ni l'identifiant ni l'arrêté ne sont
  /// publiés.
  static RestrictedZone? fromLimitedTrafficRecord(Map<String, dynamic> record) {
    final id = _text(record['id']);
    final decree = _text(record['arrete']);
    if (id == null && decree == null) return null;
    return RestrictedZone(
      kind: RestrictedZoneKind.limitedTraffic,
      decree: decree,
      url: _httpUrl(record['url_arrete']),
    );
  }

  /// Jeu `secteurs-paris-respire`. Retourne `null` si le nom manque.
  static RestrictedZone? fromParisRespireRecord(Map<String, dynamic> record) {
    final sector = _text(record['nom']);
    if (sector == null) return null;
    return RestrictedZone(
      kind: RestrictedZoneKind.parisRespire,
      sector: sector,
      yearHours: _text(record['horaires_annee']),
      sectorType: _text(record['type_secteurs']),
      summerPeriod: _text(record['periode_estivale']),
      summerHours: _text(record['horaires_ete']),
      specificDates: _text(record['dates_specifiques']),
      url: _httpUrl(record['url']),
      rawDaysCode: _text(record['jours']),
    );
  }
}

// ── Horodateurs ────────────────────────────────────────────────────────────

/// Horodateur du jeu `horodateurs-mobiliers` (jeu daté : dernière
/// publication en février 2024).
class ParkingMeter {
  const ParkingMeter({
    required this.id,
    required this.position,
    this.address,
    this.regime,
    this.paymentModes = const [],
    this.hourlyCarRate,
    this.hourlyMotorbikeRate,
    this.pmrAccessible,
  });

  final String id;
  final String? address;
  final LatLng position;

  /// Régime publié (« ROTATIF », « MIXTE »…).
  final String? regime;

  /// Moyens de paiement (« CB », « Paris Carte », « CB sans contact »).
  final List<String> paymentModes;

  /// Tarifs horaires publiés par l'horodateur, en euros.
  final double? hourlyCarRate;
  final double? hourlyMotorbikeRate;

  /// `null` si l'accessibilité n'est pas renseignée.
  final bool? pmrAccessible;

  /// Moyens de paiement en une ligne (« CB + Paris Carte »).
  String get paymentLabel => paymentModes.join(' + ');

  /// Distance à vol d'oiseau, en mètres.
  double distanceTo(LatLng origin) => _distance(origin, position);

  /// Retourne `null` si le numéro ou la position manque.
  static ParkingMeter? fromRecord(Map<String, dynamic> record) {
    final position = _point(record['geo_point_2d']);
    final id = _text(record['numhoro']);
    if (position == null || id == null) return null;
    return ParkingMeter(
      id: id,
      position: position,
      address: _text(record['adresse']),
      regime: _text(record['regime']),
      paymentModes: List.unmodifiable([
        for (final mode in (_text(record['paiement']) ?? '').split('+'))
          if (mode.trim().isNotEmpty) mode.trim(),
      ]),
      hourlyCarRate: _amount(record['tarifhor_voiture']),
      hourlyMotorbikeRate: _amount(record['tarifhor_2r']),
      pmrAccessible: _flag(record['acces_pmr']),
    );
  }
}

// ── Agrégat ────────────────────────────────────────────────────────────────

/// Photographie immuable des données de quartier autour d'une destination.
class CityInsights {
  const CityInsights({
    this.garages = const [],
    this.chargingStations = const [],
    this.roadworks = const [],
    this.tariff,
    this.otherTariffs = const [],
    this.markets = const [],
    this.restrictedZones = const [],
    this.residentialSector,
    this.meters = const [],
    this.unavailableSources = const {},
    this.fetchedAt,
    this.attributions = const [],
  });

  /// Agrégat vide, avant tout chargement.
  const CityInsights.empty() : this();

  final List<ParkingGarage> garages;
  final List<ChargingStation> chargingStations;

  /// Chantiers actifs à la date du chargement.
  final List<Roadwork> roadworks;

  /// Grille de la zone tarifaire contenant la destination.
  final StreetParkingTariff? tariff;

  /// Grilles des autres zones de la ville : à deux pas de la destination, le
  /// prix peut changer.
  final List<StreetParkingTariff> otherTariffs;
  final List<StreetMarket> markets;
  final List<RestrictedZone> restrictedZones;

  /// Secteur de stationnement résidentiel contenant la destination
  /// (« 4E », « 20M »…).
  final String? residentialSector;
  final List<ParkingMeter> meters;

  /// Sources en panne lors du chargement : leurs champs sont vides parce que
  /// la donnée est INCONNUE, pas parce qu'il n'y a rien.
  final Set<CityDataSource> unavailableSources;

  /// Instant du chargement ; `null` pour [CityInsights.empty].
  final DateTime? fetchedAt;

  /// Sources à citer à l'écran (« Nantes Métropole, ODbL »), hors Paris Data
  /// et OpenStreetMap, déjà cités par la carte.
  final List<String> attributions;

  /// Grilles connues, toutes zones confondues.
  List<StreetParkingTariff> get tariffs => [?tariff, ...otherTariffs];

  /// Parkings où un visiteur peut entrer, ou dont l'accès n'est pas précisé :
  /// ni abonnés seulement, ni clients seulement.
  List<ParkingGarage> get visitorGarages => List.unmodifiable(
    garages.where(
      (garage) => !garage.isSubscribersOnly && !garage.isCustomersOnly,
    ),
  );

  /// Vrai si la source a répondu (une liste vide est alors une vraie
  /// absence).
  bool isAvailable(CityDataSource source) =>
      !unavailableSources.contains(source);

  /// Parkings ouverts aux visiteurs, dans l'ordre de [garages].
  List<ParkingGarage> get publicGarages =>
      List.unmodifiable(garages.where((garage) => garage.isPublic));

  /// Parkings triés du plus proche au plus éloigné de [origin] ; par défaut
  /// limités aux parkings ouverts aux visiteurs.
  List<ParkingGarage> garagesByDistance(
    LatLng origin, {
    bool publicOnly = true,
  }) {
    final distances = {
      for (final garage in garages)
        if (!publicOnly || garage.isPublic) garage: garage.distanceTo(origin),
    };
    final sorted = distances.keys.toList()
      ..sort((a, b) => distances[a]!.compareTo(distances[b]!));
    return List.unmodifiable(sorted);
  }

  /// Parking ouvert aux visiteurs le plus proche de [origin].
  ParkingGarage? nearestPublicGarage(LatLng origin) {
    final sorted = garagesByDistance(origin);
    return sorted.isEmpty ? null : sorted.first;
  }

  /// Nombre total de points de charge disponibles alentour.
  int get availableChargingPoints => chargingStations.fold(
    0,
    (total, station) => total + station.availablePoints,
  );
}

// ── Parsing défensif ───────────────────────────────────────────────────────

const Distance _distance = Distance(roundResult: false);

String? _text(Object? raw) {
  if (raw == null || raw is Map || raw is List) return null;
  final text = '$raw'.trim();
  return text.isEmpty ? null : text;
}

List<String> _textList(Object? raw) {
  if (raw is! List) {
    final single = _text(raw);
    return single == null ? const [] : List.unmodifiable([single]);
  }
  return List.unmodifiable([for (final item in raw) ?_text(item)]);
}

double? _number(Object? raw) {
  final value = raw is num
      ? raw.toDouble()
      : double.tryParse((_text(raw) ?? '').replaceAll(',', '.'));
  return value != null && value.isFinite ? value : null;
}

/// Montant en euros : nombre fini et non négatif.
double? _amount(Object? raw) {
  final value = _number(raw);
  return value != null && value >= 0 ? value : null;
}

/// Effectif : entier non négatif.
int? _count(Object? raw) {
  final value = _number(raw);
  return value != null && value >= 0 ? value.round() : null;
}

int? _positiveCount(Object? raw) {
  final value = _count(raw);
  return value != null && value > 0 ? value : null;
}

// ── Utilitaires des parkings couverts ──────────────────────────────────────

/// Montant en euros strictement positif (un abonnement à 0 € n'est pas un
/// prix publié).
double? _positiveAmount(Object? raw) {
  final value = _amount(raw);
  return value != null && value > 0 ? value : null;
}

/// Remarques d'un parking : les entrées sans aucune lettre sont écartées
/// (cas réel : une remarque « 0 »).
List<String> _noteList(Object? raw) => List.unmodifiable(
  _textList(raw).where((note) => RegExp('[A-Za-zÀ-ÿ]').hasMatch(note)),
);

/// Jour civil de Paris d'un instant publié, stocké à minuit UTC. Les dates
/// sentinelles (cas réel : « 1900-01-01 » pour les parcs sans grille
/// horaire) sont ignorées.
DateTime? _parisDay(Object? raw) {
  final instant = _instant(raw);
  if (instant == null || instant.year < 2000) return null;
  final paris = _toParis(instant);
  return DateTime.utc(paris.year, paris.month, paris.day);
}

/// Adresse d'un élément OpenStreetMap (« 33 Rue de la Roquette, 75011
/// Paris »), lue dans `addr:*` puis `contact:*` ; `null` sans nom de voie.
String? _osmAddress(String? Function(String key) tag) {
  for (final prefix in const ['addr', 'contact']) {
    final street = tag('$prefix:street');
    if (street == null) continue;
    final number = tag('$prefix:housenumber');
    final postcode = tag('$prefix:postcode');
    final city = tag('$prefix:city');
    return [
      if (number == null) street else '$number $street',
      if (postcode != null || city != null) [?postcode, ?city].join(' '),
    ].join(', ');
  }
  return null;
}

/// `maxheight` d'OpenStreetMap, en centimètres. La valeur est en mètres par
/// défaut (« 1.9 », « 2,10 », « 1.90 m ») ; les valeurs sans mesure
/// (« default », « none ») ou hors de 1,5 – 5 m sont ignorées plutôt que
/// devinées.
int? _osmHeightCm(String? raw) {
  if (raw == null) return null;
  final match = RegExp(
    r'^(\d+(?:[.,]\d+)?)\s*(m|cm)?$',
    caseSensitive: false,
  ).firstMatch(raw.trim());
  if (match == null) return null;
  final value = double.parse(match.group(1)!.replaceAll(',', '.'));
  final centimeters = match.group(2)?.toLowerCase() == 'cm'
      ? value
      : value * 100;
  return centimeters >= 150 && centimeters <= 500 ? centimeters.round() : null;
}

/// Nom de parking ramené à ses mots distinctifs (« Parking de la
/// Bastille » → « bastille »), pour repérer deux fiches du même ouvrage. Les
/// noms d'exploitant sont gardés : « Zenpark Bastille » n'est pas
/// « Bastille ».
String _garageNameKey(String name) {
  const generic = {
    'parking',
    'parkings',
    'parc',
    'garage',
    'stationnement',
    'souterrain',
    'couvert',
    'etages',
    'public',
    'paris',
    'de',
    'du',
    'des',
    'la',
    'le',
    'les',
    'l',
    'd',
    'a',
    'au',
    'aux',
    'et',
    // Allemand, anglais, néerlandais, espagnol, portugais, italien.
    'parkhaus',
    'parkgarage',
    'tiefgarage',
    'parkplatz',
    'car',
    'park',
    'carpark',
    'lot',
    'parkeergarage',
    'estacionamiento',
    'aparcamiento',
    'estacionamento',
    'parcheggio',
  };
  return _fold(name)
      .split(RegExp('[^a-z0-9]+'))
      .where((word) => word.isNotEmpty && !generic.contains(word))
      .join(' ');
}

/// Clé d'une page d'exploitant (hôte sans « www. » + chemin) ; `null` pour
/// une page trop générique (accueil ou rubrique de premier niveau) pour
/// désigner un ouvrage précis.
String? _pageKey(String? url) {
  if (url == null) return null;
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return null;
  final segments = [
    for (final segment in uri.pathSegments)
      if (segment.isNotEmpty) segment.toLowerCase(),
  ];
  if (segments.length < 2) return null;
  final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
  return '$host/${segments.join('/')}';
}

/// Booléen publié sous forme 0/1, « OUI »/« NON » ou vrai/faux.
bool? _flag(Object? raw) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  return switch (_fold(_text(raw) ?? '')) {
    '1' || 'oui' || 'true' || 'vrai' => true,
    '0' || 'non' || 'false' || 'faux' => false,
    _ => null,
  };
}

double _round6(double value) => (value * 1e6).roundToDouble() / 1e6;

/// Contours extérieurs d'un Polygon ou MultiPolygon GeoJSON (objet Feature
/// d'Opendatasoft ou géométrie nue). Les trous sont ignorés : pour savoir si
/// une voiture est près d'un marché, l'enveloppe suffit. Liste vide si la
/// forme manque ou n'est pas surfacique.
List<List<LatLng>> _polygonRings(Object? raw) {
  if (raw is! Map) return const [];
  final geometry = raw['geometry'] is Map ? raw['geometry'] as Map : raw;
  final coordinates = geometry['coordinates'];
  if (coordinates is! List) return const [];
  final polygons = switch (geometry['type']) {
    'Polygon' => [coordinates],
    'MultiPolygon' => coordinates,
    _ => const <Object?>[],
  };
  final rings = <List<LatLng>>[];
  for (final polygon in polygons) {
    if (polygon is! List || polygon.isEmpty) continue;
    final outer = polygon.first;
    if (outer is! List) continue;
    final ring = <LatLng>[];
    for (final pair in outer) {
      if (pair is! List || pair.length < 2) continue;
      final longitude = _number(pair[0]);
      final latitude = _number(pair[1]);
      if (latitude == null || longitude == null) continue;
      if (latitude < -90 || latitude > 90) continue;
      if (longitude < -180 || longitude > 180) continue;
      ring.add(LatLng(latitude, longitude));
    }
    if (ring.length >= 3) rings.add(List.unmodifiable(ring));
  }
  return List.unmodifiable(rings);
}

/// Distance en mètres de [origin] au polygone [ring] : 0 à l'intérieur.
///
/// Le calcul se fait dans un plan local centré sur [origin] (projection
/// équirectangulaire), exact au mètre près à l'échelle d'un quartier.
double _distanceToRing(LatLng origin, List<LatLng> ring) {
  if (ring.length < 3) return double.infinity;
  const metersPerDegree = 111320.0;
  final scaleX = metersPerDegree * math.cos(origin.latitude * math.pi / 180);
  final xs = <double>[];
  final ys = <double>[];
  for (final point in ring) {
    xs.add((point.longitude - origin.longitude) * scaleX);
    ys.add((point.latitude - origin.latitude) * metersPerDegree);
  }
  var inside = false;
  var best = double.infinity;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final ax = xs[j];
    final ay = ys[j];
    final bx = xs[i];
    final by = ys[i];
    // Lancer de rayon vers l'est depuis l'origine (0, 0).
    if ((ay > 0) != (by > 0) && (bx - ax) * (0 - ay) / (by - ay) + ax > 0) {
      inside = !inside;
    }
    final dx = bx - ax;
    final dy = by - ay;
    final lengthSquared = dx * dx + dy * dy;
    final t = lengthSquared == 0
        ? 0.0
        : ((-ax * dx - ay * dy) / lengthSquared).clamp(0.0, 1.0);
    final px = ax + t * dx;
    final py = ay + t * dy;
    final distance = math.sqrt(px * px + py * py);
    if (distance < best) best = distance;
  }
  return inside ? 0 : best;
}

/// Point `{lon, lat}` d'Opendatasoft (tolère aussi un Point GeoJSON).
LatLng? _point(Object? raw) {
  double? latitude;
  double? longitude;
  if (raw is Map) {
    final geometry = raw['geometry'];
    final coordinates = geometry is Map
        ? geometry['coordinates']
        : raw['coordinates'];
    if (coordinates is List && coordinates.length >= 2) {
      longitude = _number(coordinates[0]);
      latitude = _number(coordinates[1]);
    } else {
      longitude = _number(raw['lon']);
      latitude = _number(raw['lat']);
    }
  }
  if (latitude == null || longitude == null) return null;
  if (latitude < -90 || latitude > 90) return null;
  if (longitude < -180 || longitude > 180) return null;
  return LatLng(latitude, longitude);
}

/// Instant ISO 8601, ramené en UTC.
DateTime? _instant(Object? raw) {
  final text = _text(raw);
  return text == null ? null : DateTime.tryParse(text)?.toUtc();
}

/// Jour civil « AAAA-MM-JJ » (l'éventuelle heure qui suit est ignorée),
/// stocké à minuit UTC.
DateTime? _dateOnly(Object? raw) {
  final text = _text(raw);
  if (text == null) return null;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(text);
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final date = DateTime.utc(year, month, day);
  // Rejette une date impossible (« 2026-02-31 ») que DateTime normaliserait.
  return date.month == month && date.day == day ? date : null;
}

/// Heure « 07:00 » (tolère « 7h » et « 07h30 ») en minutes depuis minuit.
int? _minutesOfDay(Object? raw) {
  final text = _text(raw);
  if (text == null) return null;
  final match = RegExp(
    r'^(\d{1,2})\s*[:hH]\s*(\d{2})?(?::\d{2})?$',
  ).firstMatch(text);
  if (match == null) return null;
  final hours = int.parse(match.group(1)!);
  final minutes = int.parse(match.group(2) ?? '0');
  if (hours > 24 || minutes > 59) return null;
  final total = hours * 60 + minutes;
  return total <= 24 * 60 ? total : null;
}

/// Adresse web publiée : uniquement http(s) avec un hôte.
String? _httpUrl(Object? raw) {
  final text = _text(raw);
  if (text == null) return null;
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  return uri.scheme == 'https' || uri.scheme == 'http' ? text : null;
}

/// Minuscules sans accents, pour comparer des valeurs publiées.
String _fold(String value) {
  const accents = {
    'à': 'a',
    'â': 'a',
    'ä': 'a',
    'ç': 'c',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'î': 'i',
    'ï': 'i',
    'ô': 'o',
    'ö': 'o',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
  };
  final lower = value.trim().toLowerCase();
  final buffer = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(accents[char] ?? char);
  }
  return buffer.toString();
}

/// Code normalisé « BARRAGE_TOTAL » ; `null` si la valeur est vide.
String? _code(String? raw) {
  final text = _text(raw);
  if (text == null) return null;
  return _fold(text).toUpperCase().replaceAll(RegExp(r'[\s\-]+'), '_');
}

/// Texte brut nettoyé d'un code : « TRAVAUX_URGENCE » → « Travaux urgence ».
String? _humanize(String? raw) {
  final text = _text(raw)?.replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ');
  if (text == null || text.trim().isEmpty) return null;
  final lower = text.trim().toLowerCase();
  return lower[0].toUpperCase() + lower.substring(1);
}

/// Texte libre nettoyé : lignes vides et séparateurs de fin (« - », « _ »)
/// retirés, lignes restantes jointes par « · ».
String? _cleanText(Object? raw) {
  final text = _text(raw);
  if (text == null) return null;
  final lines = [
    for (final line in text.split(RegExp(r'[\r\n]+')))
      line
          .replaceAll(RegExp(r'[\s\-_]+$'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim(),
  ].where((line) => line.isNotEmpty);
  return lines.isEmpty ? null : lines.join(' · ');
}

String _lowerFirst(String value) =>
    value.isEmpty ? value : value[0].toLowerCase() + value.substring(1);

/// Apostrophes typographiques ramenées à l'apostrophe droite.
String _plainApostrophes(String value) => value.replaceAll('’', "'");

// ── Heure de Paris ─────────────────────────────────────────────────────────

timezone.TZDateTime _toParis(DateTime instant) {
  final paris = atParis(instant);
  return paris is timezone.TZDateTime
      ? paris
      : timezone.TZDateTime.from(paris, timezone.getLocation('Europe/Paris'));
}

/// Heure civile de Paris [dayOffset] jours après [now], à [minutes] minutes
/// après minuit (règles d'heure d'été appliquées).
DateTime _parisTime(timezone.TZDateTime now, int dayOffset, int minutes) {
  return timezone.TZDateTime(
    now.location,
    now.year,
    now.month,
    now.day + dayOffset,
    minutes ~/ 60,
    minutes % 60,
  );
}

// Comparaisons d'instants indépendantes du type concret (DateTime natif ou
// TZDateTime).
bool _isBefore(DateTime a, DateTime b) =>
    a.microsecondsSinceEpoch < b.microsecondsSinceEpoch;

bool _isAfter(DateTime a, DateTime b) =>
    a.microsecondsSinceEpoch > b.microsecondsSinceEpoch;
