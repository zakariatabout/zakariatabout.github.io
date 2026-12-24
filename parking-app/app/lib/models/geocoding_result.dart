import 'package:latlong2/latlong.dart';

/// Nature d'un résultat de recherche, pour choisir son icône.
enum GeocodingKind {
  city,
  address,
  street,
  station,
  airport,
  parking,
  place,

  /// Point désigné sur la carte : son nom est celui de la rue la plus proche,
  /// connu une fois le quartier chargé.
  mapPoint,

  /// La voiture d'un proche, reçue dans un lien.
  car,
}

/// Un lieu trouvé par la recherche, ou choisi sur la carte.
class GeocodingResult {
  GeocodingResult({
    required this.displayName,
    required this.location,
    this.kind = GeocodingKind.place,
  });

  /// Titre, puis précisions, séparés par des virgules : « 10 Rue de Rivoli,
  /// 75004 Paris », « Times Square, Manhattan, New York, États-Unis ».
  final String displayName;
  final LatLng location;
  final GeocodingKind kind;

  /// Titre seul, avant la première virgule.
  String get title => displayName.split(',').first.trim();

  /// Met en forme un lieu étranger ou français à partir de ses éléments.
  /// `null` si rien ne permet de le nommer.
  ///
  /// Le numéro suit l'usage du pays (« 350 5th Avenue », « Oranienstraße
  /// 40 »). Le pays n'est écrit que hors de France, où l'on lit plutôt le
  /// code postal.
  static String? compose({
    String? name,
    String? houseNumber,
    String? street,
    String? postcode,
    String? district,
    String? city,
    String? country,
    String? countryCode,
  }) {
    final code = countryCode?.toUpperCase();
    final inFrance = code == 'FR';
    final number = _part(houseNumber?.split(RegExp('[,;]')).first);
    final road = _part(street);
    final address = road == null
        ? null
        : number == null
        ? road
        : _numberFirstCountries.contains(code)
        ? '$number $road'
        : '$road $number';
    final label = _part(name);
    final town = _part(city);
    final title = label ?? address ?? town;
    if (title == null) return null;
    final area = _part(district);
    final lines = <String>[
      title,
      if (label != null && address != null && address != label) address,
      if (inFrance)
        if ([_part(postcode), town].nonNulls.join(' ') case final place
            when place.isNotEmpty)
          place
        else if (area != null && area != town)
          area,
      if (!inFrance) ...[?area, ?town, ?_part(country)],
    ];
    final seen = <String>{};
    return lines.where((line) => seen.add(line.toLowerCase())).join(', ');
  }

  /// Les virgules séparent les parties : aucune n'en garde une à elle.
  static String? _part(String? value) {
    final text = value
        ?.replaceAll(RegExp(r'\s*,\s*'), ' – ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text == null || text.isEmpty ? null : text;
  }

  /// Pays où le numéro précède la rue.
  static const _numberFirstCountries = {
    'FR', 'MC', 'LU', 'GB', 'IE', 'US', 'CA', 'AU', 'NZ', 'IN', 'PK', //
    'LK', 'BD', 'ZA', 'NG', 'GH', 'KE', 'UG', 'TZ', 'MA', 'DZ', 'TN', //
    'EG', 'SN', 'CI', 'CM', 'ML', 'BF', 'CD', 'CG', 'GA', 'MG', 'IL', //
    'SG', 'MY', 'PH', 'TH', 'VN', 'HK', 'TW', 'JM', 'TT', 'BB', 'MT', //
  };

  @override
  String toString() => 'GeocodingResult($displayName)';
}
