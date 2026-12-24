import 'package:latlong2/latlong.dart';

import '../services/curb_rules.dart';
import 'street_segment.dart';
import 'street_source.dart';

/// D'où viennent les règles de stationnement en voirie d'un lieu.
enum StreetRulesOrigin {
  /// Inventaire officiel de la Ville de Paris, place par place.
  parisData,

  /// Inventaire officiel d'une autre ville : voir [ParkingSpot.source].
  city,

  /// Étiquettes de stationnement posées par les contributeurs
  /// d'OpenStreetMap : partout dans le monde, très inégalement remplies.
  openStreetMap,
}

/// Régime d'une place de stationnement (règle d'usage).
enum ParkingRegime {
  payant,
  gratuit,
  resident,
  moto,
  velo,
  livraison,
  handicap,
  taxi,
  autocar,
  interdit,
  autre,
}

/// Provenance de la capacité d'un emplacement.
enum ParkingCapacitySource {
  /// Nombre de places relevé ou déclaré par la source (`plarel` à Paris,
  /// `capacity` dans OpenStreetMap, un parcmètre par place à Los Angeles).
  actual,

  /// Capacité calculée : `placal` à Paris, longueur de bordure ailleurs.
  calculated,
}

/// Une place repérée individuellement, avec son état s'il est mesuré.
class CurbSpace {
  const CurbSpace({
    required this.id,
    required this.position,
    this.isVacant,
    this.changedAt,
  });

  final String id;
  final LatLng position;

  /// État relevé par capteur ; null si la place n'en a pas.
  final bool? isVacant;

  /// Dernier changement d'état signalé par le capteur.
  final DateTime? changedAt;
}

/// Portion de rue, d'un carrefour au suivant, que l'on parcourt en voiture
/// pour atteindre une rangée. Les deux trottoirs partagent la même.
class CurbBlock {
  const CurbBlock({
    required this.id,
    required this.points,
    this.isOneWay = false,
  });

  final String id;
  final List<LatLng> points;
  final bool isOneWay;
}

/// Emplacement de stationnement en voirie : une rangée de places qui
/// partagent la même règle.
class ParkingSpot {
  ParkingSpot({
    required this.regime,
    required this.points,
    this.rawLabel,
    this.streetName,
    this.capacity,
    this.capacitySource,
    this.sourceId,
    this.sourceUpdatedAt,
    this.sourceUpdatedField,
    this.position,
    this.primaryRegime,
    this.detailedRegime,
    this.layout,
    this.houseNumber,
    this.arrondissement,
    this.residentialZone,
    this.surveyedAt,
    this.origin = StreetRulesOrigin.parisData,
    this.source,
    this.rules,
    this.timeZoneId,
    this.sideLabel,
    this.spaces = const [],
    this.occupancyAsOf,
    this.block,
  });

  final ParkingRegime regime;
  final List<LatLng> points;

  /// Point publié de l'emplacement (la Ville publie un point par
  /// emplacement, pas son tracé). Null si la géométrie est d'un autre type.
  final LatLng? position;

  /// `regpri` et `regpar` bruts : « PAYANT MIXTE » / « Mixte Marché ».
  final String? primaryRegime;
  final String? detailedRegime;

  /// `typsta` : « Longitudinal », « Epi », « Bataille ».
  final String? layout;

  /// Numéro de voie le plus proche (`numvoie` + complément), ou null.
  final String? houseNumber;

  /// Arrondissement (1 à 20), ou null.
  final int? arrondissement;

  /// Zone résidentielle (`zoneres`, ex. « 11H »), ou null.
  final String? residentialZone;

  /// Date du relevé sur le terrain (`datereleve`), ou null.
  final DateTime? surveyedAt;

  /// Source des règles de l'emplacement.
  final StreetRulesOrigin origin;

  /// La ville qui les publie, si [origin] vaut [StreetRulesOrigin.city].
  final StreetSource? source;

  /// Règles propres à l'emplacement. Null à Paris, où elles découlent du
  /// régime publié par la Ville.
  final CurbRules? rules;

  /// Fuseau du lieu, pour juger les règles horaires ; null s'il est inconnu.
  final String? timeZoneId;

  /// « Côté sud » : de quel côté de la rue se trouve l'emplacement.
  final String? sideLabel;

  /// Places repérées une à une, quand la source les publie.
  final List<CurbSpace> spaces;

  /// Date des données d'occupation de [spaces] ; null sans capteur.
  final DateTime? occupancyAsOf;

  /// Portion de rue qui dessert l'emplacement, si elle est connue.
  final CurbBlock? block;

  /// Clé de la portion de rue, commune aux deux trottoirs ; null si rien ne
  /// l'identifie.
  String? get stretchKey => block?.id ?? sourceId;

  /// Places que les capteurs disent libres, et places équipées.
  int get vacantSpaces =>
      spaces.where((space) => space.isVacant ?? false).length;
  int get monitoredSpaces =>
      spaces.where((space) => space.isVacant != null).length;

  /// Où poser l'emplacement sur la carte, et où guider : le point publié,
  /// sinon le milieu du tracé.
  late final LatLng anchor =
      position ??
      StreetSegment(id: 0, name: '', highwayType: '', points: points).midpoint;

  /// Libellé brut renvoyé par l'open data (pour affichage / debug).
  final String? rawLabel;

  /// Libellé de voie et capacité déclarée par le référentiel, lorsqu'ils sont
  /// disponibles. Ils alimentent les unités de décision conservatrices.
  final String? streetName;
  final int? capacity;
  final ParkingCapacitySource? capacitySource;
  final String? sourceId;

  /// Dernière date métier publiée par la source pour cet enregistrement.
  /// Elle reste nullable : la date d'un appel HTTP ne prouve pas l'âge du
  /// contenu retourné.
  final DateTime? sourceUpdatedAt;

  /// Champ de la source ayant fourni [sourceUpdatedAt], pour audit.
  final String? sourceUpdatedField;
}
