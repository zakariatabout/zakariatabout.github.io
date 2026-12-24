import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/l10n/l10n.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/geocoding_result.dart';
import 'package:parking_app/models/saved_place.dart';
import 'package:parking_app/services/featured_cities.dart';
import 'package:parking_app/services/garage_summary.dart';
import 'package:parking_app/widgets/park_arrival_sheet.dart';
import 'package:parking_app/widgets/park_garage_sheet.dart';
import 'package:parking_app/widgets/park_station_sheet.dart';
import 'package:parking_app/widgets/park_welcome_panel.dart';

const _destination = LatLng(48.8566, 2.3522);
final _now = DateTime.utc(2026, 12, 22, 15);

/// Affiche [child] comme une fiche du bas, à la taille voulue.
Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Size size = const Size(390, 844),
  double textScale = 1,
  bool dark = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? ParkRadarTheme.dark : ParkRadarTheme.light,
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: app!,
      ),
      home: Scaffold(
        body: Align(alignment: Alignment.bottomCenter, child: child),
      ),
    ),
  );
}

const _saemes = ParkingGarage(
  id: 'p1',
  name: 'Parking Hôtel de Ville',
  position: LatLng(48.8575, 2.3522),
  address: '3 rue de la Tacherie, 75004 Paris',
  operatorName: 'INDIGO',
  isPublic: true,
  totalSpaces: 385,
  pmrSpaces: 8,
  evSpaces: 12,
  motorbikeSpaces: 30,
  heightLimitCm: 190,
  hoursLabel: '24h / 24',
  kind: GarageKind.underground,
  url: 'https://www.example.test/parking',
  carRates: [
    GarageRate(Duration(minutes: 15), 1.2),
    GarageRate(Duration(minutes: 30), 2.4),
    GarageRate(Duration(hours: 1), 4.8),
    GarageRate(Duration(hours: 2), 9.6),
    GarageRate(Duration(hours: 24), 42),
  ],
  motorbikeRates: [
    GarageRate(Duration(hours: 1), 1.5),
    GarageRate(Duration(hours: 24), 12),
  ],
  notes: ['tarif PMR : première heure gratuite'],
);

ParkGarageSheet _sheet(
  ParkingGarage garage, {
  TariffVehicle vehicle = TariffVehicle.car,
  bool hasDisabledPermit = false,
  VoidCallback? onGo,
  ValueChanged<String>? onOpenLink,
}) => ParkGarageSheet(
  summary: GarageSummary.of(
    garage,
    destination: _destination,
    now: _now,
    wall: DateTime(2026, 12, 22, 16),
    moto: vehicle == TariffVehicle.motorbike,
  ),
  now: _now,
  vehicle: vehicle,
  hasDisabledPermit: hasDisabledPermit,
  onGo: onGo ?? () {},
  onDemo: () {},
  onOpenLink: onOpenLink ?? (_) {},
);

void main() {
  group('fiche d’un parking', () {
    testWidgets('prix par durée, accès, hauteur, places', (tester) async {
      var went = 0;
      String? opened;
      await _pump(
        tester,
        _sheet(_saemes, onGo: () => went++, onOpenLink: (url) => opened = url),
      );
      expect(find.text('Parking Hôtel de Ville'), findsOneWidget);
      expect(find.textContaining('Indigo'), findsOneWidget);
      expect(
        find.textContaining('100\u00A0m · 2\u00A0min à pied'),
        findsOneWidget,
      );
      expect(find.text('3 rue de la Tacherie, 75004 Paris'), findsOneWidget);
      // Les paliers qui servent à décider ; le quart d'heure n'en est pas.
      for (final tier in [
        '30\u00A0min\n2,40\u00A0€',
        '1\u00A0h\n4,80\u00A0€',
        '2\u00A0h\n9,60\u00A0€',
        '24\u00A0h\n42\u00A0€',
      ]) {
        expect(find.text(tier), findsOneWidget, reason: tier);
      }
      expect(find.textContaining('15\u00A0min'), findsNothing);
      expect(find.text('24\u00A0h/24'), findsOneWidget);
      expect(find.text('Hauteur maximale 1,90\u00A0m'), findsOneWidget);
      expect(
        find.text('385 places · 8 places PMR · 12 places avec recharge'),
        findsOneWidget,
      );
      expect(find.text('Parking souterrain'), findsOneWidget);
      expect(find.text('Places libres non publiées'), findsOneWidget);
      expect(find.text('Source\u00A0: Ville de Paris'), findsOneWidget);
      // Ni moto ni carte mobilité inclusion : rien de ce qui ne le concerne.
      expect(find.textContaining('moto'), findsNothing);
      expect(find.textContaining('première heure gratuite'), findsNothing);

      await tester.ensureVisible(find.text('Y aller'));
      await tester.tap(find.text('Y aller'));
      await tester.ensureVisible(find.text('Site de l’exploitant'));
      await tester.tap(find.text('Site de l’exploitant'));
      expect(went, 1);
      expect(opened, 'https://www.example.test/parking');
    });

    testWidgets('à moto : la grille moto, et ses places', (tester) async {
      await _pump(tester, _sheet(_saemes, vehicle: TariffVehicle.motorbike));
      expect(find.text('Tarif moto'), findsOneWidget);
      expect(find.text('1\u00A0h\n1,50\u00A0€'), findsOneWidget);
      expect(find.text('1\u00A0h\n4,80\u00A0€'), findsNothing);
      expect(find.textContaining('30 places moto'), findsOneWidget);
    });

    testWidgets('carte mobilité inclusion : ses conditions', (tester) async {
      await _pump(tester, _sheet(_saemes, hasDisabledPermit: true));
      expect(find.text('Tarif PMR : première heure gratuite'), findsOneWidget);
    });

    testWidgets('direct : l’état, l’âge du relevé et qui le publie', (
      tester,
    ) async {
      ParkingGarage nantes(LiveOccupancy live) => ParkingGarage(
        id: 'n',
        name: 'Parking Commerce',
        position: _destination,
        isPublic: true,
        live: live,
        source: GarageSource.liveFeed,
      );
      final asOf = _now.subtract(const Duration(minutes: 3));
      await _pump(
        tester,
        _sheet(
          nantes(
            LiveOccupancy(
              asOf: asOf,
              provider: 'Nantes Métropole',
              freeSpaces: 154,
            ),
          ),
        ),
      );
      expect(find.text('154 places libres'), findsOneWidget);
      expect(
        find.text('Relevé il y a 3\u00A0min · Nantes Métropole'),
        findsOneWidget,
      );
      expect(find.text('Places libres non publiées'), findsNothing);
      expect(find.text('Source\u00A0: Nantes Métropole'), findsOneWidget);
      expect(find.text('Tarif non publié'), findsOneWidget);

      await _pump(
        tester,
        _sheet(
          nantes(
            LiveOccupancy(
              asOf: asOf,
              provider: 'Nantes Métropole',
              isFull: true,
            ),
          ),
        ),
      );
      expect(find.text('Complet'), findsOneWidget);
      expect(find.textContaining('Une place peut se libérer'), findsOneWidget);
    });

    testWidgets('ailleurs : le tarif de la source, dit comme tel', (
      tester,
    ) async {
      await _pump(
        tester,
        _sheet(
          const ParkingGarage(
            id: 'b',
            name: 'Parkhaus Mitte',
            position: _destination,
            chargeLabel: '3 EUR/hour',
            hasFee: true,
            source: GarageSource.openStreetMap,
            localName: '渋谷フラッグ駐車場',
          ),
        ),
      );
      expect(find.text('3\u00A0€/h'), findsOneWidget);
      expect(
        find.text('Indiqué par un contributeur, à vérifier sur place.'),
        findsOneWidget,
      );
      // L'enseigne à chercher des yeux, dans son écriture.
      expect(find.text('Enseigne\u00A0: 渋谷フラッグ駐車場'), findsOneWidget);
      expect(find.text('Accès non précisé'), findsOneWidget);
      expect(find.text('Source\u00A0: OpenStreetMap'), findsOneWidget);
    });

    testWidgets('abonnés seulement : jamais une destination', (tester) async {
      await _pump(
        tester,
        _sheet(
          const ParkingGarage(
            id: 'a',
            name: 'Parking Réservé',
            position: _destination,
            isSubscribersOnly: true,
            monthlyResident: 95,
            monthlyNonResident: 180,
          ),
        ),
      );
      expect(find.text('Abonnés uniquement'), findsOneWidget);
      expect(find.text('Résident\n95\u00A0€'), findsOneWidget);
      expect(find.text('Non-résident\n180\u00A0€'), findsOneWidget);
      expect(find.text('Y aller'), findsNothing);
      expect(find.text('Démo'), findsNothing);
    });

    for (final dark in [false, true]) {
      testWidgets('petit écran et texte agrandi, ${dark ? 'nuit' : 'jour'} : '
          'rien ne déborde', (tester) async {
        for (final vehicle in TariffVehicle.values) {
          await _pump(
            tester,
            _sheet(_saemes, vehicle: vehicle, hasDisabledPermit: true),
            size: const Size(320, 568),
            textScale: 1.6,
            dark: dark,
          );
          expect(tester.takeException(), isNull, reason: vehicle.name);
          await tester.ensureVisible(find.text('Y aller'));
          await tester.pump();
          expect(find.text('Y aller').hitTestable(), findsOneWidget);
        }
      });
    }
  });

  group('fiche d’une borne', () {
    ParkStationSheet sheet(ChargingStation station, {VoidCallback? onGo}) =>
        ParkStationSheet(
          station: station,
          distanceMeters: 210,
          now: _now,
          sourceLabel: 'Ville de Paris (Belib’)',
          onGo: onGo ?? () {},
        );

    ChargingStation live({DateTime? updated, int available = 2}) =>
        ChargingStation(
          address: '8 boulevard Richard Lenoir',
          position: _destination,
          totalPoints: 6,
          availablePoints: available,
          occupiedPoints: 3,
          unavailablePoints: 1,
          lastUpdated: updated,
          connectors: const ['Type 2', 'CCS'],
        );

    testWidgets('état en direct, sans promettre la borne', (tester) async {
      var went = 0;
      await _pump(
        tester,
        sheet(
          live(updated: _now.subtract(const Duration(minutes: 4))),
          onGo: () => went++,
        ),
      );
      expect(find.text('8 boulevard Richard Lenoir'), findsOneWidget);
      expect(find.text('2 libres sur 6 · 1 hors service'), findsOneWidget);
      expect(find.textContaining('Type 2, CCS'), findsOneWidget);
      expect(
        find.textContaining(
          'Relevé il y a 4\u00A0min\u00A0: une borne libre peut être',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Ville de Paris (Belib’)'), findsOneWidget);
      await tester.tap(find.text('Y aller'));
      expect(went, 1);
    });

    testWidgets('un état inchangé depuis des jours n’affiche pas son âge', (
      tester,
    ) async {
      await _pump(
        tester,
        sheet(live(updated: _now.subtract(const Duration(days: 3)))),
      );
      expect(find.textContaining('il y a'), findsNothing);
      expect(find.textContaining('État publié en direct'), findsOneWidget);
    });

    testWidgets('sans état : on le dit', (tester) async {
      await _pump(
        tester,
        sheet(
          const ChargingStation(
            address: 'Oranienstraße 25',
            operatorName: 'Ubitricity',
            position: _destination,
            totalPoints: 1,
            availablePoints: 0,
            occupiedPoints: 0,
            unavailablePoints: 0,
            hasLiveStatus: false,
            maxPowerKw: 3.7,
          ),
        ),
      );
      expect(
        find.text('Ubitricity · 1 point de charge · 3,7 kW'),
        findsOneWidget,
      );
      expect(
        find.textContaining('ne dit pas si les bornes sont libres'),
        findsOneWidget,
      );
    });

    testWidgets('petit écran et texte très agrandi : rien ne déborde', (
      tester,
    ) async {
      await _pump(
        tester,
        sheet(live()),
        size: const Size(320, 568),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('heure d’arrivée', () {
    testWidgets('à l’heure du lieu, aujourd’hui puis demain', (tester) async {
      final chosen = <int?>[];
      await _pump(
        tester,
        ParkArrivalSheet(
          localNow: DateTime(2026, 12, 22, 21, 5),
          onSelected: chosen.add,
        ),
      );
      expect(
        find.textContaining('il est 21\u00A0h\u00A005 là-bas'),
        findsOneWidget,
      );
      expect(find.text('Aujourd’hui'), findsOneWidget);
      // Aujourd'hui : 22 h et 23 h ; demain : de 0 h à 21 h.
      expect(find.byType(ChoiceChip), findsNWidgets(1 + 2 + 22));
      final today = tester.getTopLeft(find.byKey(const Key('arrival-22'))).dy;
      final tomorrow = tester.getTopLeft(find.text('Demain')).dy;
      expect(today, lessThan(tomorrow));
      expect(
        tester.getTopLeft(find.byKey(const Key('arrival-9'))).dy,
        greaterThan(tomorrow),
      );

      await tester.tap(find.byKey(const Key('arrival-9')));
      await tester.tap(find.byKey(const Key('arrival-now')));
      expect(chosen, [9, null]);
    });

    testWidgets('à 23\u00A0h passées, plus rien aujourd’hui', (tester) async {
      await _pump(
        tester,
        ParkArrivalSheet(
          localNow: DateTime(2026, 12, 22, 23, 40),
          selectedHour: 7,
          onSelected: (_) {},
        ),
      );
      expect(find.text('Aujourd’hui'), findsNothing);
      expect(find.byType(ChoiceChip), findsNWidgets(1 + 24));
      bool selected(String key) =>
          tester.widget<ChoiceChip>(find.byKey(Key(key))).selected;
      expect(selected('arrival-7'), isTrue);
      expect(selected('arrival-now'), isFalse);
    });

    testWidgets('petit écran et texte agrandi : rien ne déborde', (
      tester,
    ) async {
      await _pump(
        tester,
        ParkArrivalSheet(
          localNow: DateTime(2026, 12, 22, 8, 5),
          onSelected: (_) {},
        ),
        size: const Size(320, 568),
        textScale: 1.6,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('accueil', () {
    Widget welcome(
      SavedPlaces places, {
      VoidCallback? onAroundMe,
      VoidCallback? onParkHere,
      ValueChanged<GeocodingResult>? onSelectCity,
    }) => SizedBox(
      height: 520,
      child: ParkWelcomePanel(
        places: places,
        onAroundMe: onAroundMe ?? () {},
        onParkHere: onParkHere ?? () {},
        onSelect: (_) {},
        onGo: (_) {},
        onDefine: (_) {},
        onRemove: (_) {},
        onClearRecents: () {},
        onSelectCity: onSelectCity ?? (_) {},
      ),
    );

    testWidgets('les deux grands boutons tiennent dans chaque langue', (
      tester,
    ) async {
      final arrangements = <bool>{};
      for (final language in AppLanguage.values) {
        useLanguage(language);
        for (final width in [320.0, 390.0, 480.0, 560.0, 700.0]) {
          await _pump(
            tester,
            KeyedSubtree(
              key: ValueKey((language, width)),
              child: welcome(const SavedPlaces()),
            ),
            size: Size(width, 900),
          );
          final labels = [
            for (final text in ['Autour de moi', 'Je suis garé'])
              tester.renderObject<RenderParagraph>(find.text(tr(text))),
          ];
          final isRow =
              labels.first.localToGlobal(Offset.zero).dy ==
              labels.last.localToGlobal(Offset.zero).dy;
          arrangements.add(isRow);
          // L'un sous l'autre, un libellé long passe à la ligne.
          if (!isRow) continue;
          for (final label in labels) {
            expect(
              label.size.width + 0.5,
              greaterThan(label.getMaxIntrinsicWidth(double.infinity)),
              reason: '${label.text.toPlainText()} à $width points',
            );
          }
        }
      }
      expect(arrangements, {true, false});
    });

    testWidgets('première ouverture : une ville à essayer', (tester) async {
      var around = 0;
      var parked = 0;
      GeocodingResult? city;
      await _pump(
        tester,
        welcome(
          const SavedPlaces(),
          onAroundMe: () => around++,
          onParkHere: () => parked++,
          onSelectCity: (place) => city = place,
        ),
      );
      expect(find.text('Où voulez-vous vous garer\u00A0?'), findsOneWidget);
      expect(
        find.textContaining('dans n’importe quelle ville'),
        findsOneWidget,
      );
      await tester.tap(find.text('Autour de moi'));
      expect(around, 1);
      await tester.tap(find.text('Je suis garé'));
      expect(parked, 1);
      await tester.ensureVisible(find.text('Berlin'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Berlin'));
      expect(city!.displayName, 'Oranienstraße, Berlin');
    });

    testWidgets('avec des lieux récents, les raccourcis suffisent', (
      tester,
    ) async {
      final places = const SavedPlaces().recordRecent(
        SavedPlace.fromAddress(
          displayName: 'Rue de Test, Paris',
          position: _destination,
        ),
        at: _now,
      );
      await _pump(tester, welcome(places));
      expect(find.byKey(const Key('city-rail')), findsNothing);
      expect(find.textContaining('dans n’importe quelle ville'), findsNothing);
    });

    test('chaque ville proposée est un lieu précis, une seule fois', () {
      expect({
        for (final city in featuredCities) city.name,
      }, hasLength(featuredCities.length));
      for (final city in featuredCities) {
        expect(city.destination.displayName, endsWith(', ${city.name}'));
        expect(city.strength.label, isNotEmpty);
      }
    });
  });
}
