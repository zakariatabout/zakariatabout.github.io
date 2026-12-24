import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/street_options.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/map/place_layers.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/street_segment.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';
import 'package:parking_app/services/garage_summary.dart';
import 'package:parking_app/widgets/park_curb_spots.dart';

import 'support/osm.dart';
import 'support/world.dart';

const _colors = ParkRadarColors.light;

/// Un mètre vers le nord, puis vers l'est, à la latitude de Berlin.
LatLng _offset(double north, double east) =>
    LatLng(berlin.latitude + north / 111195, berlin.longitude + east / 67700);

StreetSegment _segment(double north, double from, double to, {int id = 1}) =>
    StreetSegment(
      id: id,
      name: 'Rue $id',
      highwayType: 'residential',
      points: [_offset(north, from), _offset(north, to)],
    );

/// Trottoir de 60 m, à [north] mètres au nord.
ParkingSpot _curb(
  double north, {
  Map<String, String> tags = const {},
  ParkingRegime regime = ParkingRegime.autre,
  int? capacity = 10,
  double east = 0,
}) => ParkingSpot(
  origin: StreetRulesOrigin.openStreetMap,
  regime: regime,
  points: [_offset(north, east - 30), _offset(north, east + 30)],
  capacity: capacity,
  timeZoneId: 'Europe/Berlin',
  rules: CurbRules.fromTags((attribute) => tags[attribute]),
);

StreetOption _street({int? step, CurbSpotAccess? access, int? vacant}) =>
    StreetOption(
      name: 'Rue',
      step: step,
      distanceMeters: 100,
      places: 5,
      vacantPlaces: vacant,
      status: access == null
          ? null
          : CurbSpotStatus(access: access, headline: ''),
    );

double _pixels(LatLng a, LatLng b, double zoom) =>
    (const Epsg3857().latLngToOffset(a, zoom) -
            const Epsg3857().latLngToOffset(b, zoom))
        .distance;

ParkingGarage _garage(
  double north, {
  String name = 'Parking',
  double? price1h,
  bool? hasFee,
  String? charge,
  LiveOccupancy? live,
}) => ParkingGarage(
  id: '$name$north',
  name: name,
  position: _offset(north, 0),
  isPublic: true,
  price1h: price1h,
  hasFee: hasFee,
  chargeLabel: charge,
  live: live,
);

GarageSummary _summary(ParkingGarage garage) =>
    GarageSummary.of(garage, destination: berlin, now: now);

void main() {
  test('point à une fraction d’une rue, coudes compris', () {
    final street = StreetSegment(
      id: 1,
      name: 'Rue coudée',
      highwayType: 'residential',
      points: [_offset(0, 0), _offset(0, 100), _offset(100, 100)],
    );
    const distance = Distance();
    double toStart(double fraction) =>
        distance(street.pointAt(fraction), _offset(0, 0));
    expect(toStart(0), lessThan(1));
    expect(toStart(0.25), closeTo(50, 1));
    expect(
      distance(street.pointAt(0.75), _offset(50, 100)),
      lessThan(1.5),
      reason: 'après le coude',
    );
    expect(distance(street.pointAt(1), _offset(100, 100)), lessThan(1));
    expect(street.midpoint, street.pointAt(0.5));
  });

  group('numéros du tour', () {
    test('au milieu de leur rue quand rien ne gêne', () {
      final streets = [_segment(0, 0, 200), _segment(300, 0, 200, id: 2)];
      final points = stepPoints(streets, zoom: 17);
      expect(points, [streets[0].midpoint, streets[1].midpoint]);
    });

    test('décalés dans leur rue plutôt que superposés', () {
      // Deux portions côte à côte : leurs milieux sont à 6 m.
      final streets = [_segment(0, 0, 200), _segment(6, 0, 200, id: 2)];
      for (final zoom in [15.0, 16.0, 17.0]) {
        final points = stepPoints(streets, zoom: zoom);
        expect(points.first, streets.first.midpoint);
        expect(
          streets[1].distanceTo(points[1]),
          lessThan(1),
          reason: 'toujours sur sa rue',
        );
        expect(
          _pixels(points[0], points[1], zoom),
          greaterThan(20),
          reason: 'lisibles au zoom $zoom',
        );
      }
    });

    test('à côté du repère de destination, jamais dessus', () {
      // La destination est au milieu de sa rue.
      final street = _segment(0, 0, 300);
      final destination = street.midpoint;
      for (final zoom in [15.0, 16.0, 17.0]) {
        final point = stepPoints(
          [street],
          zoom: zoom,
          destination: destination,
        ).single;
        expect(street.distanceTo(point), lessThan(1));
        expect(
          _pixels(point, destination, zoom),
          greaterThan(zoom == 15 ? 20 : 30),
          reason: 'au zoom $zoom',
        );
      }
    });

    test('la couleur du numéro est celle de la règle', () {
      expect(
        streetColor(_street(step: 1, access: CurbSpotAccess.free), _colors),
        curbSpotColor(CurbSpotKind.unknown, CurbSpotAccess.free, _colors),
      );
      expect(
        streetColor(_street(step: 1, access: CurbSpotAccess.paid), _colors),
        curbSpotColor(CurbSpotKind.unknown, CurbSpotAccess.paid, _colors),
      );
      // Un capteur y voit une place : vert, quel que soit le prix.
      expect(
        streetColor(
          _street(step: 1, access: CurbSpotAccess.paid, vacant: 2),
          _colors,
        ),
        _colors.availabilityHigh,
      );
      // Rien de su sur la rue : ni vert ni bleu de règle.
      for (final street in [_street(step: 1), _street()]) {
        expect(streetColor(street, _colors), _colors.neutral.foreground);
      }
    });
  });

  group('trottoirs', () {
    CurbLines lines(List<ParkingSpot> spots, {double zoom = 17}) =>
        curbLines(spots, at: now, colors: _colors, zoom: zoom);

    test('une couleur par règle, l’interdit dessous', () {
      final drawn = lines([
        _curb(0, tags: const {'fee': 'no'}, regime: ParkingRegime.gratuit),
        _curb(10, tags: const {'restriction': 'no_parking'}),
        _curb(20, tags: const {'fee': 'yes'}, regime: ParkingRegime.payant),
      ]);
      expect(drawn.lines, hasLength(3));
      expect(drawn.accesses, {
        CurbSpotAccess.free,
        CurbSpotAccess.forbidden,
        CurbSpotAccess.paid,
      });
      expect(drawn.lines.first.strokeWidth, lessThan(3), reason: 'interdit');
      expect(
        drawn.lines[1].color,
        curbSpotColor(CurbSpotKind.unknown, CurbSpotAccess.free, _colors),
      );
    });

    test('prix inconnu : des tirets, pas seulement une couleur', () {
      final unknown = lines([_curb(0)]).lines.single;
      final free = lines([
        _curb(0, tags: const {'fee': 'no'}, regime: ParkingRegime.gratuit),
      ]).lines.single;
      expect(unknown.pattern, isNot(const StrokePattern.solid()));
      expect(free.pattern, const StrokePattern.solid());
    });

    test('de loin, les trottoirs interdits ne sont pas dessinés', () {
      final spots = [
        _curb(0, tags: const {'restriction': 'no_parking'}),
      ];
      expect(lines(spots, zoom: 15).lines, isEmpty);
      expect(lines(spots, zoom: 15).accesses, isEmpty);
      expect(lines(spots, zoom: 17).lines, hasLength(1));
    });

    test('Paris : un point par rangée, seulement où l’on peut se garer', () {
      ParkingSpot row(ParkingRegime regime) => ParkingSpot(
        regime: regime,
        points: const [LatLng(48.8566, 2.3522), LatLng(48.8566, 2.35221)],
        position: const LatLng(48.8566, 2.3522),
        capacity: 6,
      );
      expect(lines([row(ParkingRegime.gratuit)]).lines, hasLength(1));
      expect(lines([row(ParkingRegime.velo)]).lines, isEmpty);
    });
  });

  test('places suivies une par une, vertes seulement si libres', () {
    final spot = meters(1, states: const [true, false, null]);
    List<CircleMarker> dots({double zoom = 17, DateTime? at}) =>
        spaceDots([spot], now: at ?? now, colors: _colors, zoom: zoom);
    final [vacant, taken, unknown] = dots();
    expect(vacant.color, _colors.availabilityHigh);
    expect(vacant.radius, greaterThan(taken.radius));
    expect(taken.color, isNot(_colors.availabilityHigh));
    expect(unknown.color, _colors.brand);
    // De loin, elles se confondraient.
    expect(dots(zoom: 15), isEmpty);
    // Une heure plus tard, le relevé ne décrit plus la place.
    expect(
      dots(at: now.add(const Duration(hours: 1))).map((dot) => dot.color),
      everyElement(_colors.brand),
    );
  });

  testWidgets('pastilles : sans chevauchement, la plus proche entière', (
    tester,
  ) async {
    ParkingSpot paris(double north, {int capacity = 12}) => ParkingSpot(
      regime: ParkingRegime.payant,
      primaryRegime: 'PAYANT MIXTE',
      detailedRegime: 'Mixte',
      points: [_offset(north, 0), _offset(north, 0.1)],
      position: _offset(north, 0),
      capacity: capacity,
    );
    List<Marker> markers(List<ParkingSpot> spots, {double zoom = 18}) =>
        spotMarkers(spots, around: berlin, now: now, zoom: zoom, onTap: (_) {});
    bool isFull(Marker marker) => marker.width > 28;

    // À 4 m l'une de l'autre, une seule a la place de s'étaler.
    final close = markers([paris(4), paris(0), paris(200)]);
    expect(close, hasLength(3), reason: 'aucune ne disparaît');
    expect(close.where(isFull), hasLength(2));
    // La plus proche se dessine en dernier, au-dessus, et reste entière.
    expect(close.last.point, _offset(0, 0));
    expect(isFull(close.last), isTrue);

    // De loin, toutes deviennent des points.
    expect(markers([paris(0), paris(200)], zoom: 15.5).where(isFull), isEmpty);

    // Ailleurs, le trottoir est déjà dessiné : son point serait en trop.
    final world = spotMarkers(
      [_curb(0), _curb(3)],
      around: berlin,
      now: now,
      zoom: 18,
      onTap: (_) {},
    );
    expect(world, hasLength(1));

    // La pastille se lit aussi au lecteur d'écran.
    await tester.pumpWidget(
      MaterialApp(
        theme: ParkRadarTheme.light,
        home: Center(child: close.last.child),
      ),
    );
    expect(
      find.bySemanticsLabel(RegExp(r'^12 places, .*Payant')),
      findsOneWidget,
    );
    expect(find.byType(ParkSpotBadge), findsOneWidget);
  });

  group('parkings et bornes', () {
    MapPlace place(ParkingGarage garage, {bool isBest = false}) =>
        MapPlace.garage(_summary(garage), onTap: () {}, isBest: isBest);

    test('étiquette : les places libres, sinon le prix', () {
      LiveOccupancy live({int? free, bool isFull = false}) => LiveOccupancy(
        asOf: now,
        provider: 'Ville',
        freeSpaces: free,
        isFull: isFull,
      );
      expect(place(_garage(0, live: live(free: 132))).label, '132 libres');
      expect(place(_garage(0, live: live(free: 1))).label, '1 libre');
      final full = place(_garage(0, live: live(isFull: true)));
      expect(full.label, 'Complet');
      expect(full.isUsable, isFalse);
      expect(place(_garage(0, price1h: 4.4)).label, '4,40\u00A0€/h');
      // « Payant » partout n'aide pas à choisir.
      expect(place(_garage(0, hasFee: true)).label, isNull);
      expect(place(_garage(0, hasFee: true), isBest: true).label, 'Payant');
      // Une phrase entière ne tient pas sur une carte.
      expect(
        place(_garage(0, charge: '¥330 per 30 minutes, max ¥1320')).label,
        isNull,
      );
    });

    test('bornes : les points libres, ou rien', () {
      ChargingStation station({required bool live, int available = 0}) =>
          ChargingStation(
            address: 'Oranienstraße 25',
            position: berlin,
            totalPoints: 4,
            availablePoints: available,
            occupiedPoints: 4 - available,
            unavailablePoints: 0,
            hasLiveStatus: live,
          );
      MapPlace of(ChargingStation station) =>
          MapPlace.station(station, onTap: () {});
      expect(of(station(live: true, available: 2)).label, '2 libres');
      expect(of(station(live: true)).label, isNull);
      expect(of(station(live: true)).isUsable, isFalse);
      expect(of(station(live: false)).isUsable, isTrue);
      expect(
        of(station(live: true, available: 1)).semanticLabel,
        'Borne de recharge Oranienstraße 25, 1 libre sur 4',
      );
    });

    testWidgets('une étiquette n’en cache jamais une plus utile', (
      tester,
    ) async {
      final places = [
        place(_garage(0, name: 'Meilleur', price1h: 3), isBest: true),
        place(_garage(8, name: 'Voisin', price1h: 5)),
        place(_garage(400, name: 'Loin', price1h: 2)),
      ];
      final markers = placeMarkers(places, zoom: 16, colors: _colors);
      expect(markers, hasLength(3), reason: 'aucun ne disparaît');
      await tester.pumpWidget(
        MaterialApp(
          theme: ParkRadarTheme.light,
          home: Column(children: [for (final marker in markers) marker.child]),
        ),
      );
      expect(find.text('3\u00A0€/h'), findsOneWidget);
      expect(find.text('2\u00A0€/h'), findsOneWidget);
      expect(
        find.text('5\u00A0€/h'),
        findsNothing,
        reason: 'réduit à son « P »',
      );
      expect(
        find.bySemanticsLabel(RegExp('^Parking Voisin, .*5\u00A0€/h')),
        findsOneWidget,
      );
      // Le meilleur se dessine en dernier, donc au-dessus.
      expect(markers.last.point, places.first.position);

      // Le repère de destination compte aussi : seul le meilleur parle.
      final aroundPin = placeMarkers(
        places,
        zoom: 16,
        colors: _colors,
        destination: _offset(395, 0),
      );
      expect(aroundPin.map((marker) => marker.width), [44, 44, 170]);

      // De très loin, seulement des symboles.
      final far = placeMarkers(places, zoom: 12, colors: _colors);
      expect(far.map((marker) => marker.width), everyElement(44));
    });
  });
}
