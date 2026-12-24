// Ce que la carte dessine autour d'une destination : trottoirs colorés selon
// leur règle, places suivies par capteur, numéros du tour, parkings et bornes.
//
// Fonctions pures : la fiche et la carte lisent les mêmes objets
// (StreetOption, GarageSummary), elles ne peuvent donc pas se contredire.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../l10n/l10n.dart';
import '../controllers/street_options.dart';
import '../design_system/design_system.dart';
import '../models/city_insights.dart';
import '../models/parking_spot.dart';
import '../models/street_segment.dart';
import '../navigation/route_options.dart';
import '../services/curb_spot_rules.dart';
import '../services/garage_summary.dart';
import '../widgets/park_curb_spots.dart';
import '../widgets/park_place_rows.dart';
import '../widgets/park_route_tag.dart';

// ── Itinéraires ────────────────────────────────────────────────────────────

/// Autres itinéraires de [choices], sous celui qu'on suit.
List<Polyline<RouteOption>> routeOptionLines(RouteChoices choices) => [
  for (final option in choices.options)
    Polyline(
      points: option.route.points,
      hitValue: option,
      strokeWidth: 7,
      color: ParkRadarNav.otherRoute,
      borderStrokeWidth: 2,
      borderColor: ParkRadarNav.otherRouteCasing,
    ),
];

/// Leur étiquette, là où chacun passe seul.
List<Marker> routeOptionTags(
  RouteChoices choices, {
  required void Function(RouteOption option) onTap,
}) => [
  for (final option in choices.options)
    Marker(
      point: option.landmark,
      width: ParkRouteTag.size.width,
      height: ParkRouteTag.size.height,
      child: ParkRouteTag(option: option, onTap: () => onTap(option)),
    ),
];

// ── Rues ───────────────────────────────────────────────────────────────────

/// Couleur d'une rue, la même pour son numéro sur la carte et dans la liste :
/// celle de sa règle, comme pour les trottoirs, sauf si un capteur y voit une
/// place libre.
Color streetColor(StreetOption street, ParkRadarColors colors) {
  if ((street.vacantPlaces ?? 0) > 0) return colors.availabilityHigh;
  return switch (street.status) {
    final status? => curbSpotColor(CurbSpotKind.unknown, status.access, colors),
    // Règle inconnue : aucune des couleurs qui en annoncent une.
    null => colors.neutral.foreground,
  };
}

/// Trottoirs dessinés, et les règles qu'on y lit : la légende n'explique que
/// ce qui est à l'écran.
typedef CurbLines = ({
  List<Polyline<ParkingSpot>> lines,
  Set<CurbSpotAccess> accesses,
});

/// Épaisseur d'un trottoir selon le zoom.
double _curbWidth(double zoom) => switch (zoom) {
  >= 18 => 8,
  >= 17 => 6,
  >= 16 => 4,
  >= 15 => 3,
  _ => 2,
};

/// En deçà de ce zoom, les trottoirs interdits ne feraient que rougir la
/// carte.
const double _forbiddenMinZoom = 16.5;

/// Trottoirs de [spots], colorés selon ce qu'on peut y faire à [at].
CurbLines curbLines(
  Iterable<ParkingSpot> spots, {
  required DateTime at,
  required ParkRadarColors colors,
  required double zoom,
  TariffVehicle vehicle = TariffVehicle.car,
  bool hasDisabledPermit = false,
}) {
  final accesses = <CurbSpotAccess>{};
  // Les trottoirs où l'on ne peut pas se garer passent dessous.
  final closed = <Polyline<ParkingSpot>>[];
  final open = <Polyline<ParkingSpot>>[];
  final width = _curbWidth(zoom);
  for (final spot in spots) {
    if (spot.points.length < 2) continue;
    final access = curbSpotStatus(
      spot,
      at,
      vehicle: vehicle,
      hasDisabledPermit: hasDisabledPermit,
    ).access;
    if (access == CurbSpotAccess.forbidden && zoom < _forbiddenMinZoom) {
      continue;
    }
    final isOpen = access.isOpen || access == CurbSpotAccess.conditional;
    // Paris publie un point par rangée : d'autant plus gros qu'elle compte de
    // places. Celles où l'on ne peut pas se garer sèmeraient la confusion.
    final isPoint = spot.position != null;
    if (isPoint && !isOpen) continue;
    final openWidth = isPoint
        ? width * (1.4 + math.min(spot.capacity ?? 1, 20) / 20)
        : width;
    accesses.add(access);
    final color = curbSpotColor(CurbSpotKind.unknown, access, colors);
    (isOpen ? open : closed).add(
      Polyline(
        points: spot.points,
        hitValue: spot,
        color: isOpen ? color : color.withValues(alpha: 0.55),
        strokeWidth: isOpen ? openWidth : width * 0.45,
        borderStrokeWidth: isOpen ? 1.5 : 0,
        borderColor: colors.mapCasing,
        // Prix inconnu : des tirets, pour ne pas dépendre de la couleur.
        pattern: access == CurbSpotAccess.allowed && !isPoint
            ? StrokePattern.dashed(segments: [width * 2.2, width * 1.5])
            : const StrokePattern.solid(),
      ),
    );
  }
  return (lines: [...closed, ...open], accesses: accesses);
}

/// Bande qui relie les rues du tour conseillé, sous les trottoirs.
List<Polyline> tourBands(
  Iterable<({StreetSegment street, Color color})> streets, {
  required double zoom,
}) => [
  for (final (:street, :color) in streets)
    Polyline(
      points: street.points,
      strokeWidth: _curbWidth(zoom) * 2 + 12,
      color: color.withValues(alpha: 0.22),
    ),
];

/// À partir de ce zoom, chaque place suivie se distingue de sa voisine.
const double _spacesMinZoom = 16;

/// Places repérées une par une : vertes si leur capteur les dit libres,
/// grises s'il les dit prises, bleues sans capteur.
List<CircleMarker> spaceDots(
  Iterable<ParkingSpot> spots, {
  required DateTime now,
  required ParkRadarColors colors,
  required double zoom,
}) {
  if (zoom < _spacesMinZoom) return const [];
  final radius = zoom >= 18
      ? 7.0
      : zoom >= 17
      ? 5.0
      : 3.5;
  return [
    for (final spot in spots)
      if (spot.spaces.isNotEmpty)
        for (final space in spot.spaces)
          CircleMarker(
            point: space.position,
            radius: space.isVacant == true ? radius + 1 : radius,
            // Un relevé trop ancien ne décrit plus la place.
            color: switch (curbOccupancy(spot, now) == null
                ? null
                : space.isVacant) {
              true => colors.availabilityHigh,
              false => colors.neutral.foreground.withValues(alpha: 0.7),
              null => colors.brand,
            },
            borderColor: colors.mapCasing,
            borderStrokeWidth: 1.5,
          ),
  ];
}

/// Où poser le numéro de chaque rue du tour : en son milieu, ou plus loin dans
/// la rue si un autre numéro, ou le repère de [destination], s'y trouve déjà.
List<LatLng> stepPoints(
  List<StreetSegment> steps, {
  required double zoom,
  LatLng? destination,
}) {
  const crs = Epsg3857();
  // Une pastille, son liseré et un peu d'air.
  const clearance = 36.0;
  final pin = destination == null
      ? null
      : crs.latLngToOffset(destination, zoom);
  final taken = <Offset>[
    // Le repère : sa tête, puis sa pointe.
    if (pin != null) ...[
      pin - const Offset(0, destinationPinHeight - 20),
      pin - const Offset(0, 6),
    ],
  ];
  final points = <LatLng>[];
  for (final step in steps) {
    var best = (point: step.midpoint, offset: Offset.zero, gap: -1.0);
    for (final fraction in const [0.5, 0.3, 0.7, 0.12, 0.88]) {
      final point = step.pointAt(fraction);
      final offset = crs.latLngToOffset(point, zoom);
      final gap = taken.fold(
        double.infinity,
        (gap, other) => math.min(gap, (other - offset).distance),
      );
      if (gap > best.gap) best = (point: point, offset: offset, gap: gap);
      if (gap >= clearance) break;
    }
    taken.add(best.offset);
    points.add(best.point);
  }
  return points;
}

/// Numéro d'une rue du tour.
Marker streetMarker(
  StreetOption street, {
  required LatLng point,
  required ParkRadarColors colors,
  VoidCallback? onTap,
}) {
  final step = street.step!;
  // La première rue est la prochaine action : légèrement grossie.
  final size = step == 1 ? 34.0 : 28.0;
  return Marker(
    point: point,
    width: 44,
    height: 44,
    child: Semantics(
      button: onTap != null,
      label: tr('Étape {step}, {street}', {
        'step': step,
        'street': shownName(street.name),
      }),
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.mapCasing,
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x59000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.all(2.5),
                child: ParkStepBadge(
                  step: step,
                  color: streetColor(street, colors),
                  size: size - 5,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

// ── Emplacements, un par un ────────────────────────────────────────────────

/// En deçà de ce zoom, les pastilles deviennent de simples points : à
/// l'échelle d'un quartier, elles cacheraient la carte.
const double spotBadgeMinZoom = 16;

/// Pastilles des emplacements [spots] à l'[arrival] prévue, sinon [now], sans
/// chevauchement : les plus proches de [around] passent devant. Une pastille qui n'a pas la
/// place de s'étaler se réduit à un point, ou s'efface si son trottoir est
/// déjà dessiné : le toucher ouvre la même fiche.
List<Marker> spotMarkers(
  Iterable<ParkingSpot> spots, {
  required LatLng around,
  required DateTime now,
  DateTime? arrival,
  required double zoom,
  required ValueChanged<ParkingSpot> onTap,
  TariffVehicle vehicle = TariffVehicle.car,
  bool hasDisabledPermit = false,
  Iterable<StreetParkingTariff> tariffs = const [],
}) {
  const crs = Epsg3857();
  final center = crs.latLngToOffset(around, zoom);
  final placed =
      [
        for (final spot in spots)
          (spot: spot, offset: crs.latLngToOffset(spot.anchor, zoom)),
      ]..sort(
        (a, b) => (a.offset - center).distanceSquared.compareTo(
          (b.offset - center).distanceSquared,
        ),
      );
  final taken = <Rect>[];
  final markers = <Marker>[];
  for (final (:spot, :offset) in placed) {
    final kind = curbSpotKind(spot);
    final status = curbSpotStatus(
      spot,
      arrival ?? now,
      readAt: now,
      vehicle: vehicle,
      hasDisabledPermit: hasDisabledPermit,
      tariffs: tariffs,
    );
    final vacant = arrival == null ? curbOccupancy(spot, now)?.vacant : null;
    ParkSpotBadge badge({bool compact = false}) => ParkSpotBadge(
      kind: kind,
      access: status.access,
      places: spot.capacity,
      vacantPlaces: vacant,
      inEuros: spot.origin == StreetRulesOrigin.parisData,
      compact: compact,
    );
    final full = badge();
    final rect = Rect.fromCenter(
      center: offset,
      width: full.estimatedWidth + 4,
      height: ParkSpotBadge.height + 4,
    );
    final isCompact = zoom < spotBadgeMinZoom || taken.any(rect.overlaps);
    // Paris publie un point par emplacement : lui seul le montre.
    if (isCompact &&
        spot.origin != StreetRulesOrigin.parisData &&
        spot.points.length > 1) {
      continue;
    }
    if (!isCompact) taken.add(rect);
    final places = spot.capacity;
    markers.add(
      Marker(
        point: spot.anchor,
        width: isCompact ? 28 : 110,
        height: isCompact ? 28 : 36,
        child: Center(
          child: Semantics(
            button: true,
            label: [
              if (places != null)
                trCount(places, '{count} place', '{count} places'),
              if (vacant != null)
                trCount(vacant, '{count} libre', '{count} libres'),
              kind.label,
              status.headline,
            ].join(', '),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onTap(spot),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: ExcludeSemantics(
                  child: isCompact ? badge(compact: true) : full,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
  // La plus proche se dessine en dernier, donc au-dessus.
  return markers.reversed.toList();
}

// ── Parkings et bornes ─────────────────────────────────────────────────────

/// Un parking ou une borne à poser sur la carte.
class MapPlace {
  const MapPlace({
    required this.position,
    required this.icon,
    required this.accent,
    required this.semanticLabel,
    required this.onTap,
    this.label,
    this.isBest = false,
    this.isUsable = true,
  });

  /// Étiquette d'un parking : ses places libres si elles sont publiées, sinon
  /// son prix.
  factory MapPlace.garage(
    GarageSummary summary, {
    required VoidCallback onTap,
    bool isBest = false,
  }) {
    final garage = summary.garage;
    return MapPlace(
      position: garage.position,
      icon: Icons.local_parking,
      accent: summary.isUsable ? _garageBlue : _unusableGrey,
      isBest: isBest,
      isUsable: summary.isUsable,
      label: switch (summary.state) {
        GarageState.full => tr('Complet'),
        GarageState.closed || GarageState.restricted => null,
        GarageState.usable => switch (summary.freeSpaces) {
          final free? => trCount(free, '{count} libre', '{count} libres'),
          null => switch (summary.price) {
            // Vrai de presque tous : répété partout, il chargerait la carte
            // sans aider à choisir.
            final price? when price == tr('Payant') && !isBest => null,
            // Un tarif de contributeur peut être une longue phrase.
            final price? when price.length <= 14 => price,
            _ => null,
          },
        },
      },
      semanticLabel: [
        spokenGarageName(garage),
        ?garage.operatorLabel,
        ?summary.availability,
        ?summary.price,
        walkLabel(summary.distanceMeters),
      ].join(', '),
      onTap: onTap,
    );
  }

  /// Étiquette d'une borne : ses points libres s'ils sont publiés.
  factory MapPlace.station(
    ChargingStation station, {
    required VoidCallback onTap,
    bool isBest = false,
  }) {
    final isUsable = !station.hasLiveStatus || station.hasAvailablePoint;
    final free = station.availablePoints;
    return MapPlace(
      position: station.position,
      icon: Icons.bolt,
      accent: isUsable ? _chargingGreen : _unusableGrey,
      isBest: isBest,
      isUsable: isUsable,
      label: station.hasLiveStatus && free > 0
          ? trCount(free, '{count} libre', '{count} libres')
          : null,
      semanticLabel: [
        tr('Borne de recharge {address}', {'address': station.address}),
        if (station.hasLiveStatus)
          trCount(
            free,
            '{count} libre sur {total}',
            '{count} libres sur {total}',
            {'total': station.totalPoints},
          ),
      ].join(', '),
      onTap: onTap,
    );
  }

  final LatLng position;
  final IconData icon;
  final Color accent;

  /// « 132 libres », « 4,40 €/h » ; null pour le symbole seul.
  final String? label;

  /// Celui que l'app conseille : plus grand, en couleur pleine.
  final bool isBest;
  final bool isUsable;
  final String semanticLabel;
  final VoidCallback onTap;

  /// Ce que couvre son repère, étiquette comprise, posé en [center].
  Rect labelRect(Offset center) => Rect.fromCenter(
    center: center,
    width: 40 + (label?.length ?? 0) * 7.5,
    height: 32,
  );

  static const _garageBlue = Color(0xFF1D4ED8);
  static const _chargingGreen = Color(0xFF15803D);
  static const _unusableGrey = Color(0xFF64748B);
}

/// En deçà de ce zoom, les lieux ne sont plus que des symboles.
const double _labelsMinZoom = 13.5;

/// Hauteur du repère de destination, de sa pointe à sa tête.
const double destinationPinHeight = 52;

/// Ce que couvre le repère de destination dont la pointe est en [tip].
Rect destinationPinRect(Offset tip) => Rect.fromLTRB(
  tip.dx - 20,
  tip.dy - destinationPinHeight,
  tip.dx + 20,
  tip.dy,
);

/// Repères de [places], donnés du plus utile au moins utile. Une étiquette
/// qui en recouvrirait une plus utile, ou le repère de [destination], se
/// réduit à son symbole : rien ne disparaît, et la carte reste lisible.
List<Marker> placeMarkers(
  List<MapPlace> places, {
  required double zoom,
  required ParkRadarColors colors,
  LatLng? destination,
}) {
  const crs = Epsg3857();
  final taken = <Rect>[
    if (destination != null)
      destinationPinRect(crs.latLngToOffset(destination, zoom)),
  ];
  final markers = <Marker>[];
  for (final place in places) {
    final center = crs.latLngToOffset(place.position, zoom);
    var isLabelled = false;
    if (place.label != null && zoom >= _labelsMinZoom) {
      final wide = place.labelRect(center);
      isLabelled = place.isBest || !taken.any(wide.overlaps);
      if (isLabelled) taken.add(wide);
    }
    if (!isLabelled) {
      taken.add(Rect.fromCenter(center: center, width: 28, height: 28));
    }
    markers.add(
      Marker(
        point: place.position,
        width: isLabelled ? 170 : 44,
        height: 44,
        child: Semantics(
          button: true,
          label: place.semanticLabel,
          child: ExcludeSemantics(
            child: Center(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: place.onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 44),
                  child: SizedBox(
                    height: 44,
                    child: Center(
                      widthFactor: 1,
                      child: MapPlacePill(
                        place: place,
                        isLabelled: isLabelled,
                        colors: colors,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
  // Le plus utile se dessine en dernier, donc au-dessus.
  return markers.reversed.toList();
}

/// Étiquette d'un parking ou d'une borne.
class MapPlacePill extends StatelessWidget {
  const MapPlacePill({
    super.key,
    required this.place,
    required this.isLabelled,
    required this.colors,
  });

  final MapPlace place;
  final bool isLabelled;
  final ParkRadarColors colors;

  @override
  Widget build(BuildContext context) {
    final height = place.isBest ? 34.0 : 28.0;
    final isFilled = place.isBest;
    final surface = isFilled ? place.accent : colors.mapControlSurface;
    final symbol = Container(
      width: height - 8,
      height: height - 8,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isFilled ? Colors.white : place.accent,
        borderRadius: BorderRadius.all(Radius.circular(height * 0.24)),
      ),
      child: Icon(
        place.icon,
        size: height * 0.55,
        color: isFilled ? place.accent : Colors.white,
      ),
    );
    return Opacity(
      opacity: place.isUsable ? 1 : 0.85,
      child: Container(
        height: height,
        padding: EdgeInsets.only(left: 4, right: isLabelled ? 9 : 4),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.all(Radius.circular(height * 0.36)),
          border: Border.all(
            color: isFilled ? Colors.white : const Color(0x1F000000),
            width: isFilled ? 2 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: isFilled
                  ? const Color(0x66000000)
                  : const Color(0x40000000),
              blurRadius: isFilled ? 8 : 5,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            symbol,
            if (isLabelled) ...[
              const SizedBox(width: 6),
              Text(
                place.label!,
                // La liste porte le texte agrandi ; sur la carte, il
                // déborderait de son repère.
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: place.isBest ? 14 : 12.5,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.1,
                  color: isFilled ? Colors.white : colors.mapControlForeground,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
