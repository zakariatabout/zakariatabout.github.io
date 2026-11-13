import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/widgets/park_insights.dart';

const _destination = LatLng(48.8566, 2.3522);

const _zone1 = StreetParkingTariff(
  zone: '1',
  hourlyCarWeekday: [6, 6, 12, 15, 18, 18],
  hourlyCarSaturday: [6, 6, 12, 15, 18, 18],
  hourlyMotorbikeWeekday: [3, 3, 6, 7.5, 9, 9],
  hourlyMotorbikeSaturday: [3, 3, 6, 7.5, 9, 9],
  hourlyHeavyVehicle: [18, 18, 36, 45, 54, 54],
);

Widget _host(Widget child) => MaterialApp(
  theme: ParkRadarTheme.light,
  home: Scaffold(body: child),
);

void main() {
  group('mise en forme', () {
    test('montants à la française', () {
      expect(formatEuros(6), '6 €');
      expect(formatEuros(4.4), '4,40 €');
      expect(formatEuros(37.5), '37,50 €');
    });

    test('distances de marche', () {
      expect(formatWalkDistance(84), '80 m');
      expect(formatWalkDistance(1240), '1,2 km');
    });

    test('heures relatives', () {
      final now = DateTime(2026, 11, 13, 15, 5); // vendredi
      expect(formatRelativeHour(DateTime(2026, 11, 13, 20), now), '20 h');
      expect(
        formatRelativeHour(
          DateTime(2026, 11, 13, 20),
          now,
          sameDayPrefix: 'aujourd’hui ',
        ),
        'aujourd’hui 20 h',
      );
      expect(formatRelativeHour(DateTime(2026, 11, 14, 9), now), 'demain 9 h');
      expect(
        formatRelativeHour(DateTime(2026, 11, 16, 7, 30), now),
        'lundi 7 h 30',
      );
    });
  });

  group('coût estimé d’un séjour', () {
    test('séjour entièrement payant', () {
      final cost = estimateStreetCost(
        _zone1,
        DateTime(2026, 11, 13, 10),
        const Duration(hours: 2),
      );
      expect(cost, 12);
    });

    test('seules les heures payantes sont comptées', () {
      // Vendredi 19 h pour 3 h : une seule heure payante.
      expect(
        estimateStreetCost(
          _zone1,
          DateTime(2026, 11, 13, 19),
          const Duration(hours: 3),
        ),
        6,
      );
      // Dimanche : gratuit.
      expect(
        estimateStreetCost(
          _zone1,
          DateTime(2026, 11, 15, 11),
          const Duration(hours: 4),
        ),
        0,
      );
    });

    test('la grille ne couvre pas plus de 6 h payantes', () {
      expect(
        estimateStreetCost(
          _zone1,
          DateTime(2026, 11, 13, 9),
          const Duration(hours: 8),
        ),
        isNull,
      );
    });
  });

  group('pastilles de quartier', () {
    testWidgets('n’affiche que ce qui existe, avec les bons libellés', (
      tester,
    ) async {
      final opened = <InsightSection>[];
      await tester.pumpWidget(
        _host(
          ParkInsightChips(
            insights: CityInsights(
              tariff: _zone1,
              garages: const [
                ParkingGarage(
                  id: 'a',
                  name: 'A',
                  position: _destination,
                  isPublic: true,
                  isFree: false,
                  isParkAndRide: false,
                  notes: [],
                ),
                ParkingGarage(
                  id: 'b',
                  name: 'B (abonnés)',
                  position: _destination,
                  isPublic: false,
                  isFree: false,
                  isParkAndRide: false,
                  notes: [],
                ),
              ],
              chargingStations: const [
                ChargingStation(
                  address: '1 rue X',
                  position: _destination,
                  totalPoints: 4,
                  availablePoints: 3,
                  occupiedPoints: 1,
                  unavailablePoints: 0,
                ),
              ],
              restrictedZones: const [
                RestrictedZone(
                  kind: RestrictedZoneKind.limitedTraffic,
                  name: 'Zone à trafic limité',
                  summary: 'Arrêté 2024P16495',
                ),
              ],
            ),
            loading: false,
            destination: _destination,
            nowParis: DateTime(2026, 11, 13, 15), // vendredi, payant
            onOpen: opened.add,
          ),
        ),
      );

      expect(find.text('6 €/h · zone 1'), findsOneWidget);
      // Le parking réservé aux abonnés n'est pas proposé ; le plus proche
      // des parkings publics est annoncé avec sa distance.
      expect(find.text('Parking couvert à 0 m'), findsOneWidget);
      expect(find.text('3 bornes libres'), findsOneWidget);
      expect(find.text('Zone à trafic limité'), findsOneWidget);
      expect(find.textContaining('chantier'), findsNothing);
      expect(find.textContaining('Marché'), findsNothing);

      await tester.tap(find.text('6 €/h · zone 1'));
      await tester.tap(find.text('3 bornes libres'));
      expect(opened, [InsightSection.tariff, InsightSection.charging]);
    });

    testWidgets('annonce la gratuité et sa fin hors plage payante', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          ParkInsightChips(
            insights: const CityInsights(tariff: _zone1),
            loading: false,
            destination: _destination,
            nowParis: DateTime(2026, 11, 14, 21), // samedi soir
            onOpen: (_) {},
          ),
        ),
      );
      expect(find.text('Gratuit jusqu’à lundi 9 h'), findsOneWidget);
    });

    testWidgets('carte mobilité inclusion : gratuité annoncée, pas de prix', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          ParkInsightChips(
            insights: const CityInsights(tariff: _zone1),
            loading: false,
            destination: _destination,
            nowParis: DateTime(2026, 11, 13, 15), // plage payante
            hasDisabledPermit: true,
            onOpen: (_) {},
          ),
        ),
      );
      expect(find.text('Gratuit avec votre carte'), findsOneWidget);
      expect(find.textContaining('€/h'), findsNothing);
    });

    testWidgets('le deux-roues voit son tarif horaire', (tester) async {
      await tester.pumpWidget(
        _host(
          ParkInsightChips(
            insights: const CityInsights(tariff: _zone1),
            loading: false,
            destination: _destination,
            nowParis: DateTime(2026, 11, 13, 15),
            vehicle: TariffVehicle.motorbike,
            onOpen: (_) {},
          ),
        ),
      );
      expect(find.text('3 €/h · zone 1'), findsOneWidget);
    });

    testWidgets('rien à dire : rien d’affiché, sauf pendant le chargement', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          ParkInsightChips(
            insights: const CityInsights.empty(),
            loading: false,
            destination: _destination,
            nowParis: DateTime(2026, 11, 13, 15),
            onOpen: (_) {},
          ),
        ),
      );
      expect(find.byKey(const Key('insight-chips')), findsNothing);
      expect(find.text('Infos du quartier…'), findsNothing);

      await tester.pumpWidget(
        _host(
          ParkInsightChips(
            insights: null,
            loading: true,
            destination: _destination,
            nowParis: DateTime(2026, 11, 13, 15),
            onOpen: (_) {},
          ),
        ),
      );
      expect(find.text('Infos du quartier…'), findsOneWidget);
    });
  });

  group('feuilles de détail', () {
    Future<void> pumpSheet(
      WidgetTester tester,
      InsightSection section,
      CityInsights insights, {
      DateTime? now,
      ValueChanged<ParkingGarage>? onNavigate,
    }) {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      return tester.pumpWidget(
        _host(
          ParkInsightSheet(
            section: section,
            insights: insights,
            destination: _destination,
            nowParis: now ?? DateTime(2026, 11, 13, 10),
            onNavigateToGarage: onNavigate,
          ),
        ),
      );
    }

    testWidgets('tarifs : état, grille de coûts et règles', (tester) async {
      await pumpSheet(
        tester,
        InsightSection.tariff,
        const CityInsights(tariff: _zone1, residentialSector: '11C'),
      );

      expect(find.text('Stationnement en voirie · zone 1'), findsOneWidget);
      expect(find.text('Payant en ce moment, jusqu’à 20 h.'), findsOneWidget);
      expect(find.text('12 €'), findsOneWidget); // 2 h
      expect(find.text('75 €'), findsOneWidget); // 6 h
      expect(find.text('11C'), findsOneWidget);
      expect(find.textContaining('hors dimanches et jours'), findsOneWidget);
      // À 10 h, 6 h tiennent dans la plage payante : pas de note de gratuité.
      expect(find.textContaining('redevient gratuit'), findsNothing);
    });

    testWidgets('tarifs : en fin de journée, seules les heures payantes', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        InsightSection.tariff,
        const CityInsights(tariff: _zone1),
        now: DateTime(2026, 11, 13, 18),
      );
      // 18 h : 2 h payantes au plus, quelle que soit la durée demandée.
      expect(find.text('12 €'), findsNWidgets(4)); // 2 h, 3 h, 4 h, 6 h
      expect(find.textContaining('redevient gratuit à 20 h'), findsOneWidget);
    });

    testWidgets('tarifs : la carte mobilité inclusion rend la voirie '
        'gratuite', (tester) async {
      final links = <String>[];
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        _host(
          ParkInsightSheet(
            section: InsightSection.tariff,
            insights: const CityInsights(tariff: _zone1),
            destination: _destination,
            nowParis: DateTime(2026, 11, 13, 10),
            hasDisabledPermit: true,
            onOpenLink: links.add,
          ),
        ),
      );
      expect(find.textContaining('Ticket HANDI'), findsOneWidget);
      expect(
        find.text('Tarif visiteur sans carte, à titre indicatif'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Règles officielles'));
      expect(links.single, contains('paris.fr'));
      expect(links.single, contains('handicap'));
    });

    testWidgets('tarifs : la grille suit le véhicule choisi', (tester) async {
      await pumpSheet(
        tester,
        InsightSection.tariff,
        const CityInsights(tariff: _zone1),
      );
      expect(find.textContaining('(voiture, tarif visiteur)'), findsOneWidget);

      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        _host(
          ParkInsightSheet(
            section: InsightSection.tariff,
            insights: const CityInsights(tariff: _zone1),
            destination: _destination,
            nowParis: DateTime(2026, 11, 13, 10),
            vehicle: TariffVehicle.heavy,
          ),
        ),
      );
      expect(
        find.textContaining('(véhicule lourd, tarif visiteur)'),
        findsOneWidget,
      );
      expect(find.text('36 €'), findsOneWidget); // 2 h : 18 + 18
    });

    testWidgets('tarifs : gratuit un dimanche', (tester) async {
      await pumpSheet(
        tester,
        InsightSection.tariff,
        const CityInsights(tariff: _zone1),
        now: DateTime(2026, 11, 15, 11),
      );
      expect(
        find.text('Gratuit en ce moment. Payant à partir de demain 9 h.'),
        findsOneWidget,
      );
      expect(find.text('gratuit'), findsNWidgets(5));
    });

    testWidgets('parkings : faits utiles et bouton « Y aller »', (
      tester,
    ) async {
      ParkingGarage? chosen;
      await pumpSheet(
        tester,
        InsightSection.garages,
        const CityInsights(
          garages: [
            ParkingGarage(
              id: 'g',
              name: 'BASTILLE',
              address: '53 boulevard de la Bastille',
              position: LatLng(48.8580, 2.3540),
              isPublic: true,
              isFree: false,
              totalSpaces: 250,
              pmrSpaces: 6,
              heightLimitCm: 190,
              price1h: 4.4,
              price24h: 36,
              hoursLabel: '24h / 24',
              isParkAndRide: false,
              notes: [],
            ),
          ],
        ),
        onNavigate: (garage) => chosen = garage,
      );

      expect(find.text('BASTILLE'), findsOneWidget);
      expect(find.textContaining('250 places'), findsOneWidget);
      expect(find.textContaining('1 h : 4,40 €'), findsOneWidget);
      expect(find.textContaining('24 h : 36 €'), findsOneWidget);
      expect(find.textContaining('hauteur 1,90 m'), findsOneWidget);
      expect(find.textContaining('6 places PMR'), findsOneWidget);
      expect(find.textContaining('n’est pas'), findsOneWidget);

      await tester.tap(find.text('Y aller'));
      expect(chosen?.name, 'BASTILLE');
    });

    testWidgets('bornes, travaux, marchés et restrictions se lisent', (
      tester,
    ) async {
      const insights = CityInsights(
        chargingStations: [
          ChargingStation(
            address: '11 Rue de Medicis 75006 Paris',
            position: _destination,
            totalPoints: 4,
            availablePoints: 1,
            occupiedPoints: 2,
            unavailablePoints: 1,
          ),
        ],
        roadworks: [
          Roadwork(
            id: 'CP1',
            streets: 'rue du Mont Thabor',
            position: _destination,
            impactLabel: 'Rue barrée',
            isRoadClosed: true,
          ),
        ],
        restrictedZones: [
          RestrictedZone(
            kind: RestrictedZoneKind.parisRespire,
            name: 'Paris Respire Aligre',
            summary: 'de 10h à 14h · toute l’année',
          ),
        ],
      );

      await pumpSheet(tester, InsightSection.charging, insights);
      expect(find.textContaining('1 libre sur 4'), findsOneWidget);
      expect(find.textContaining('1 hors service'), findsOneWidget);

      await pumpSheet(tester, InsightSection.roadworks, insights);
      expect(find.text('rue du Mont Thabor'), findsOneWidget);
      expect(find.textContaining('Rue barrée'), findsOneWidget);
      expect(find.textContaining('ne les contourne pas'), findsOneWidget);

      await pumpSheet(tester, InsightSection.restrictions, insights);
      expect(find.text('Paris Respire Aligre'), findsOneWidget);
      expect(find.textContaining('de 10h à 14h'), findsOneWidget);

      await pumpSheet(tester, InsightSection.markets, insights);
      expect(find.text('Marchés découverts'), findsOneWidget);
      expect(find.textContaining('fiez-vous aux panneaux'), findsOneWidget);
    });
  });
}
