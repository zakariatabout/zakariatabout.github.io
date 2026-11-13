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

Widget _host(Widget child, {double textScale = 1}) => MaterialApp(
  theme: ParkRadarTheme.light,
  builder: (context, app) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: app!,
  ),
  home: Scaffold(body: child),
);

/// Parking Bastille (Indigo), grille publiée par la Ville le 13/11/2026.
final _bastille = ParkingGarage(
  id: '75112-P-029',
  name: 'BASTILLE',
  address: '29 boulevard de la bastille, 75012, Paris',
  position: const LatLng(48.8580, 2.3540),
  isPublic: true,
  totalSpaces: 442,
  pmrSpaces: 5,
  motorbikeSpaces: 27,
  bikeSpaces: 80,
  heightLimitCm: 190,
  price15min: 1.2,
  price30min: 2.4,
  price1h: 4.8,
  price2h: 9.6,
  price24h: 43.2,
  hoursLabel: '24h / 24',
  operatorName: 'INDIGO',
  phone: '0143467415',
  url: 'https://fr.parkindigo.com/parking/paris-75012/bastille-75121100',
  notes: const [
    'tarif petit rouleur -40 % : contacter le parc',
    'tarif PMR = 2,40 euros',
  ],
  carRates: const [
    GarageRate(Duration(minutes: 15), 1.2),
    GarageRate(Duration(minutes: 30), 2.4),
    GarageRate(Duration(hours: 1), 4.8),
    GarageRate(Duration(minutes: 90), 7.2),
    GarageRate(Duration(hours: 2), 9.6),
    GarageRate(Duration(hours: 3), 14.4),
    GarageRate(Duration(hours: 4), 19.2),
    GarageRate(Duration(hours: 7), 33.6),
    GarageRate(Duration(hours: 24), 43.2),
  ],
  motorbikeRates: const [
    GarageRate(Duration(minutes: 15), 0.45),
    GarageRate(Duration(minutes: 30), 0.85),
    GarageRate(Duration(hours: 1), 1.65),
    GarageRate(Duration(hours: 24), 14.85),
  ],
  motorbikePassHourly: 0.8,
  monthlyResident: 175,
  monthlyNonResident: 219,
  ratesDate: DateTime.utc(2026, 2),
);

/// Parc Hector Malot (Saemes) : réservé aux abonnés.
const _hectorMalot = ParkingGarage(
  id: '75112-P-115',
  name: 'HECTOR MALOT',
  address: '61 quater avenue daumesnil, 75012, Paris',
  position: LatLng(48.8570, 2.3525),
  isSubscribersOnly: true,
  totalSpaces: 438,
  pmrSpaces: 6,
  heightLimitCm: 200,
  hoursLabel: 'POUR ABONNES',
  operatorName: 'SAEMES',
  url: 'https://www.saemes.fr/fr/parking/parking-hector-malot',
  monthlyResident: 110,
  monthlyNonResident: 159,
);

/// Parking privé relevé dans OpenStreetMap : aucun tarif publié.
const _qPark = ParkingGarage(
  id: 'osm:node/3992830925',
  name: 'Q-Park Bastille Saint Antoine',
  position: LatLng(48.8590, 2.3522),
  isPublic: true,
  operatorName: 'Q-Park',
  url: 'https://www.q-park.fr/fr-fr/villes/paris/bastille-saint-antoine/',
  source: GarageSource.openStreetMap,
);

/// Parking sur réservation, `access=customers` dans OpenStreetMap.
const _zenpark = ParkingGarage(
  id: 'osm:node/2923543701',
  name: 'Parking Zenpark Bastille',
  address: '33 Rue de la Roquette, 75011 Paris',
  position: LatLng(48.8567, 2.3523),
  isCustomersOnly: true,
  url: 'https://zenpark.com/parkings/paris-bastille',
  source: GarageSource.openStreetMap,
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

    Future<void> pumpChips(
      WidgetTester tester,
      List<ParkingGarage> garages, {
      TariffVehicle vehicle = TariffVehicle.car,
    }) => tester.pumpWidget(
      _host(
        ParkInsightChips(
          insights: CityInsights(garages: garages),
          loading: false,
          destination: _destination,
          nowParis: DateTime(2026, 11, 13, 15),
          vehicle: vehicle,
          onOpen: (_) {},
        ),
      ),
    );

    testWidgets('parking couvert : distance et prix publié pour une heure', (
      tester,
    ) async {
      final opened = <InsightSection>[];
      await tester.pumpWidget(
        _host(
          ParkInsightChips(
            insights: CityInsights(garages: [_bastille]),
            loading: false,
            destination: _destination,
            nowParis: DateTime(2026, 11, 13, 15),
            onOpen: opened.add,
          ),
        ),
      );

      expect(find.text('Parking couvert à 200 m · 4,80 €/h'), findsOneWidget);

      await tester.tap(find.text('Parking couvert à 200 m · 4,80 €/h'));
      expect(opened, [InsightSection.garages]);
    });

    testWidgets('parking couvert : le deux-roues voit le prix moto, ou rien', (
      tester,
    ) async {
      await pumpChips(tester, [_bastille], vehicle: TariffVehicle.motorbike);
      expect(find.text('Parking couvert à 200 m · 1,65 €/h'), findsOneWidget);

      // Sans grille moto publiée, pas de prix : jamais celui des voitures.
      await pumpChips(tester, const [
        ParkingGarage(
          id: 'g',
          name: 'BAUDOYER',
          position: _destination,
          isPublic: true,
          price1h: 5.2,
        ),
      ], vehicle: TariffVehicle.motorbike);
      expect(find.text('Parking couvert à 0 m'), findsOneWidget);
      expect(find.textContaining('€/h'), findsNothing);
    });

    testWidgets('parking couvert : jamais un parc réservé aux abonnés ou aux '
        'clients, même plus proche', (tester) async {
      // Hector Malot (abonnés) est à 50 m, Zenpark (clients) à 10 m, le
      // Q-Park ouvert à tous à 270 m.
      await pumpChips(tester, const [_hectorMalot, _zenpark, _qPark]);

      // Parking OpenStreetMap : aucun tarif publié, donc aucun prix.
      expect(find.text('Parking couvert à 270 m'), findsOneWidget);

      // Rien que des parcs réservés : aucune pastille.
      await pumpChips(tester, const [_hectorMalot, _zenpark]);
      expect(find.textContaining('Parking couvert'), findsNothing);
    });

    testWidgets('parking couvert : à peu de distance près, celui dont le '
        'tarif est publié', (tester) async {
      const unpricedNearby = ParkingGarage(
        id: 'osm:node/1',
        name: 'Parking privé',
        position: LatLng(48.8567, 2.3523),
        isPublic: true,
        source: GarageSource.openStreetMap,
      );
      // Parking sans tarif à 10 m, Bastille (4,80 €/h) à 200 m : 190 m de
      // plus, mais on sait ce que ça coûte.
      await pumpChips(tester, [unpricedNearby, _bastille]);
      expect(find.text('Parking couvert à 200 m · 4,80 €/h'), findsOneWidget);
      expect(
        announcedGarage(
          CityInsights(garages: [unpricedNearby, _bastille]),
          _destination,
        ),
        _bastille,
      );

      // Le parking au tarif publié est à plus de 300 m de détour : c'est le
      // plus proche qui est annoncé, sans prix inventé.
      const farPriced = ParkingGarage(
        id: 'far',
        name: 'LOIN',
        position: LatLng(48.8600, 2.3522),
        isPublic: true,
        price1h: 5,
      );
      await pumpChips(tester, const [unpricedNearby, farPriced]);
      expect(find.text('Parking couvert à 10 m'), findsOneWidget);
      expect(find.textContaining('€/h'), findsNothing);

      // Deux tarifs publiés : toujours le plus proche.
      await pumpChips(tester, [farPriced, _bastille]);
      expect(find.text('Parking couvert à 200 m · 4,80 €/h'), findsOneWidget);
      expect(announcedGarage(const CityInsights.empty(), _destination), isNull);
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
      ValueChanged<ParkingGarage>? onDemo,
      ValueChanged<String>? onOpenLink,
      TariffVehicle vehicle = TariffVehicle.car,
      bool hasDisabledPermit = false,
      Size size = const Size(390, 1400),
      double textScale = 1,
    }) {
      tester.view.physicalSize = size;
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
            vehicle: vehicle,
            hasDisabledPermit: hasDisabledPermit,
            onNavigateToGarage: onNavigate,
            onDemoToGarage: onDemo,
            onOpenLink: onOpenLink,
          ),
          textScale: textScale,
        ),
      );
    }

    /// Bloc d'un parking : de son nom jusqu'à son séparateur.
    Finder tileOf(String name) => find.ancestor(
      of: find.text(name),
      matching: find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_GarageTile',
      ),
    );

    Finder inTile(String name, Finder matching) =>
        find.descendant(of: tileOf(name), matching: matching);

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
      expect(find.text('1 h : 4,40 €'), findsOneWidget);
      expect(find.text('24 h : 36 €'), findsOneWidget);
      expect(find.textContaining('hauteur max 1,90\u00A0m'), findsOneWidget);
      expect(find.textContaining('6 places PMR'), findsOneWidget);
      expect(find.textContaining('n’est pas'), findsOneWidget);
      // Fiche de la Ville ouverte à tous : ni étiquette d'accès, ni mention
      // de source, ni bouton de site sans adresse publiée.
      expect(find.text('Accès réservé ou à vérifier'), findsNothing);
      expect(find.text('Abonnés uniquement'), findsNothing);
      expect(find.text('Source : OpenStreetMap'), findsNothing);
      expect(find.text('Site de l’exploitant'), findsNothing);

      await tester.tap(find.text('Y aller'));
      expect(chosen?.name, 'BASTILLE');
    });

    testWidgets('parkings : exploitant, paliers utiles, date de la grille et '
        'site de l’exploitant', (tester) async {
      final links = <String>[];
      await pumpSheet(
        tester,
        InsightSection.garages,
        CityInsights(garages: [_bastille]),
        onNavigate: (_) {},
        onOpenLink: links.add,
      );

      expect(find.text('Indigo · à 200 m'), findsOneWidget);
      expect(
        find.text('29 boulevard de la bastille, 75012, Paris'),
        findsOneWidget,
      );
      // Les cinq paliers utiles, tels que publiés ; pas les autres.
      for (final tier in [
        '30 min : 2,40 €',
        '1 h : 4,80 €',
        '2 h : 9,60 €',
        '4 h : 19,20 €',
        '24 h : 43,20 €',
      ]) {
        expect(find.text(tier), findsOneWidget, reason: tier);
      }
      expect(find.textContaining('15 min'), findsNothing);
      expect(find.textContaining('1 h 30'), findsNothing);
      expect(find.textContaining('7 h :'), findsNothing);
      // Profil voiture : ni tarif ni places moto.
      expect(find.textContaining('Moto'), findsNothing);
      expect(find.textContaining('Pass 2RM'), findsNothing);
      expect(find.textContaining('places moto'), findsNothing);
      expect(
        find.text(
          '442 places · 24h / 24 · hauteur max 1,90\u00A0m · 5 places PMR',
        ),
        findsOneWidget,
      );
      expect(find.text('Tarifs au 01/02/2026'), findsOneWidget);
      // Sans carte mobilité inclusion, les remarques ne sont pas affichées.
      expect(find.textContaining('tarif PMR'), findsNothing);
      expect(find.textContaining('petit rouleur'), findsNothing);

      await tester.tap(find.text('Site de l’exploitant'));
      expect(links, [
        'https://fr.parkindigo.com/parking/paris-75012/bastille-75121100',
      ]);
    });

    testWidgets('parkings : places de recharge et une seule place PMR', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        InsightSection.garages,
        const CityInsights(
          garages: [
            ParkingGarage(
              id: 'g',
              name: 'PYRAMIDES',
              position: _destination,
              isPublic: true,
              pmrSpaces: 1,
              evSpaces: 12,
              price1h: 5,
            ),
          ],
        ),
      );

      expect(
        find.text('1 place PMR · 12 places avec recharge'),
        findsOneWidget,
      );
      // Sans date de grille publiée, aucune date affichée.
      expect(find.textContaining('Tarifs au'), findsNothing);
    });

    testWidgets('parkings : le deux-roues voit la grille moto et le Pass 2RM', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        InsightSection.garages,
        CityInsights(garages: [_bastille]),
        vehicle: TariffVehicle.motorbike,
      );

      expect(find.text('Moto :'), findsOneWidget);
      expect(find.text('30 min : 0,85 €'), findsOneWidget);
      expect(find.text('1 h : 1,65 €'), findsOneWidget);
      expect(find.text('24 h : 14,85 €'), findsOneWidget);
      expect(find.text('Avec le Pass 2RM : 0,80 € l’heure'), findsOneWidget);
      expect(find.textContaining('27 places moto'), findsOneWidget);
      // La grille voiture ne concerne pas un deux-roues.
      expect(find.text('1 h : 4,80 €'), findsNothing);
      expect(find.text('Voiture :'), findsNothing);
      expect(find.text('Tarifs au 01/02/2026'), findsOneWidget);
    });

    testWidgets('parkings : sans grille moto, c’est dit, la grille voiture '
        'reste en repère', (tester) async {
      await pumpSheet(
        tester,
        InsightSection.garages,
        CityInsights(
          garages: [
            ParkingGarage(
              id: 'g',
              name: 'BAUDOYER',
              position: _destination,
              isPublic: true,
              operatorName: 'REALPARK S.A.',
              price1h: 5.2,
              price24h: 46.8,
              ratesDate: DateTime.utc(2026, 4),
            ),
            _qPark,
          ],
        ),
        vehicle: TariffVehicle.motorbike,
      );

      expect(find.text('Realpark · à 0 m'), findsOneWidget);
      expect(find.text('Tarif moto non publié'), findsOneWidget);
      expect(find.text('Voiture :'), findsOneWidget);
      expect(find.text('1 h : 5,20 €'), findsOneWidget);
      // Aucun tarif moto montré : la date de la grille ne l'est pas non plus.
      expect(find.textContaining('Tarifs au'), findsNothing);
      // Parking sans aucune grille : « non publié », sans préciser « moto ».
      expect(
        inTile('Q-Park Bastille Saint Antoine', find.text('Tarif non publié')),
        findsOneWidget,
      );
    });

    testWidgets('parkings : palier gratuit et grille sans palier usuel', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        InsightSection.garages,
        const CityInsights(
          garages: [
            ParkingGarage(
              id: 'a',
              name: 'A',
              position: _destination,
              isPublic: true,
              carRates: [
                GarageRate(Duration(minutes: 30), 0),
                GarageRate(Duration(hours: 1), 3),
              ],
            ),
            ParkingGarage(
              id: 'b',
              name: 'B',
              position: LatLng(48.8570, 2.3522),
              isPublic: true,
              carRates: [
                GarageRate(Duration(minutes: 90), 7.2),
                GarageRate(Duration(hours: 3), 14.4),
              ],
            ),
            ParkingGarage(
              id: 'c',
              name: 'C',
              position: LatLng(48.8575, 2.3522),
              isPublic: true,
              isFree: true,
            ),
          ],
        ),
      );

      expect(find.text('30 min : gratuit'), findsOneWidget);
      // Aucun des cinq paliers usuels : toute la grille publiée est montrée.
      expect(find.text('1 h 30 : 7,20 €'), findsOneWidget);
      expect(find.text('3 h : 14,40 €'), findsOneWidget);
      expect(inTile('C', find.text('Gratuit')), findsOneWidget);
    });

    testWidgets('parkings : « Abonnés uniquement » est dit clairement et '
        'n’est jamais proposé', (tester) async {
      final chosen = <String>[];
      final links = <String>[];
      await pumpSheet(
        tester,
        InsightSection.garages,
        CityInsights(garages: [_hectorMalot, _bastille]),
        onNavigate: (garage) => chosen.add(garage.name),
        onDemo: (garage) => chosen.add('démo ${garage.name}'),
        onOpenLink: links.add,
      );

      // Le parc ouvert à tous passe en premier, bien qu'il soit plus loin ;
      // le parc réservé est rangé à part.
      const header = 'Accès réservé ou à vérifier';
      expect(
        tester.getTopLeft(find.text('BASTILLE')).dy,
        lessThan(tester.getTopLeft(find.text(header)).dy),
      );
      expect(
        tester.getTopLeft(find.text(header)).dy,
        lessThan(tester.getTopLeft(find.text('HECTOR MALOT')).dy),
      );
      expect(
        inTile('HECTOR MALOT', find.text('Abonnés uniquement')),
        findsOneWidget,
      );
      expect(
        inTile(
          'HECTOR MALOT',
          find.text('Pas d’accès pour le public de passage.'),
        ),
        findsOneWidget,
      );
      expect(find.text('Abonnement mensuel :'), findsOneWidget);
      expect(find.text('résident : 110 €'), findsOneWidget);
      expect(find.text('non-résident : 159 €'), findsOneWidget);
      expect(find.text('Saemes · à 50 m'), findsOneWidget);
      // « POUR ABONNES » répéterait l'étiquette.
      expect(find.textContaining('POUR ABONNES'), findsNothing);
      expect(
        inTile('HECTOR MALOT', find.textContaining('438 places')),
        findsOneWidget,
      );
      // Ni « Y aller » ni « Démo » vers un parc réservé aux abonnés…
      expect(inTile('HECTOR MALOT', find.text('Y aller')), findsNothing);
      expect(inTile('HECTOR MALOT', find.text('Démo')), findsNothing);
      expect(inTile('BASTILLE', find.text('Y aller')), findsOneWidget);
      expect(inTile('BASTILLE', find.text('Démo')), findsOneWidget);
      expect(inTile('BASTILLE', find.text('Abonnés uniquement')), findsNothing);
      // … mais son site reste consultable.
      await tester.tap(
        inTile('HECTOR MALOT', find.text('Site de l’exploitant')),
      );
      expect(links.single, contains('saemes.fr'));

      await tester.tap(find.text('Y aller'));
      await tester.tap(find.text('Démo'));
      expect(chosen, ['BASTILLE', 'démo BASTILLE']);
    });

    testWidgets('parkings : abonnement résident seul, et Pass 2RM pour un '
        'deux-roues', (tester) async {
      await pumpSheet(
        tester,
        InsightSection.garages,
        const CityInsights(
          garages: [
            ParkingGarage(
              id: 'f',
              name: 'FREMICOURT',
              position: _destination,
              isSubscribersOnly: true,
              monthlyResident: 205.6,
              motorbikePassHourly: 0.8,
            ),
            ParkingGarage(
              id: 'n',
              name: 'NON RESIDENT SEUL',
              position: LatLng(48.8568, 2.3522),
              isSubscribersOnly: true,
              monthlyNonResident: 364,
            ),
            ParkingGarage(
              id: 's',
              name: 'SANS ABONNEMENT PUBLIE',
              position: LatLng(48.8570, 2.3522),
              isSubscribersOnly: true,
            ),
          ],
        ),
        vehicle: TariffVehicle.motorbike,
      );

      expect(
        inTile('FREMICOURT', find.text('résident : 205,60 €')),
        findsOneWidget,
      );
      expect(
        inTile('FREMICOURT', find.textContaining('non-résident')),
        findsNothing,
      );
      expect(
        inTile('NON RESIDENT SEUL', find.text('non-résident : 364 €')),
        findsOneWidget,
      );
      expect(find.text('Avec le Pass 2RM : 0,80 € l’heure'), findsOneWidget);
      // Sans abonnement publié : aucun montant.
      expect(find.text('Abonnement mensuel :'), findsNWidgets(2));
      expect(
        inTile('SANS ABONNEMENT PUBLIE', find.textContaining('Abonnement')),
        findsNothing,
      );
      expect(
        find.text('Pas d’accès pour le public de passage.'),
        findsNWidgets(3),
      );
      // Aucun parc ouvert à tous : la feuille le dit.
      expect(
        find.textContaining('Aucun parking couvert ouvert'),
        findsOneWidget,
      );
    });

    testWidgets('parkings : OpenStreetMap — « Tarif non publié », source et '
        '« Réservé aux clients »', (tester) async {
      final chosen = <String>[];
      final links = <String>[];
      await pumpSheet(
        tester,
        InsightSection.garages,
        const CityInsights(
          garages: [
            _qPark,
            _zenpark,
            ParkingGarage(
              id: 'osm:relation/7510227',
              name: 'parking Baudoyer',
              position: LatLng(48.8600, 2.3522),
              operatorName: 'Realpark',
              source: GarageSource.openStreetMap,
              notes: ['Tarif indiqué par OpenStreetMap : 3 EUR/hour'],
            ),
          ],
        ),
        onNavigate: (garage) => chosen.add(garage.name),
        onOpenLink: links.add,
      );

      const qPark = 'Q-Park Bastille Saint Antoine';
      expect(inTile(qPark, find.text('Q-Park · à 270 m')), findsOneWidget);
      expect(inTile(qPark, find.text('Tarif non publié')), findsOneWidget);
      expect(
        inTile(qPark, find.text('Source : OpenStreetMap')),
        findsOneWidget,
      );
      // Aucun prix nulle part : rien n'est inventé.
      expect(find.textContaining('€'), findsNothing);
      expect(find.textContaining('Tarifs au'), findsNothing);
      expect(find.text('Tarif non publié'), findsNWidgets(3));
      expect(find.text('Source : OpenStreetMap'), findsNWidgets(3));

      const zenpark = 'Parking Zenpark Bastille';
      expect(inTile(zenpark, find.text('Réservé aux clients')), findsOneWidget);
      expect(inTile(zenpark, find.text('à 10 m')), findsOneWidget);
      expect(
        inTile(zenpark, find.text('33 Rue de la Roquette, 75011 Paris')),
        findsOneWidget,
      );
      // Un client peut s'y rendre : le guidage reste proposé.
      await tester.tap(inTile(zenpark, find.text('Y aller')));
      expect(chosen, [zenpark]);
      await tester.tap(inTile(zenpark, find.text('Site de l’exploitant')));
      expect(links, ['https://zenpark.com/parkings/paris-bastille']);

      // Accès non précisé par OpenStreetMap : dit tel quel ; le tarif saisi
      // par un contributeur est montré en clair, attribué à sa source.
      expect(
        inTile('parking Baudoyer', find.text('Accès non précisé')),
        findsOneWidget,
      );
      expect(
        inTile(
          'parking Baudoyer',
          find.text('Tarif indiqué par OpenStreetMap : 3 EUR/hour'),
        ),
        findsOneWidget,
      );
      expect(inTile(qPark, find.text('Accès non précisé')), findsNothing);
      expect(inTile(qPark, find.text('Réservé aux clients')), findsNothing);
    });

    testWidgets('parkings : avec la carte mobilité inclusion, le tarif PMR '
        'publié est montré', (tester) async {
      await pumpSheet(
        tester,
        InsightSection.garages,
        CityInsights(garages: [_bastille]),
        hasDisabledPermit: true,
      );

      expect(find.text('Tarif PMR = 2,40 euros'), findsOneWidget);
      expect(find.textContaining('petit rouleur'), findsNothing);
    });

    testWidgets('parkings : une vélostation n’est pas un parking', (
      tester,
    ) async {
      await pumpSheet(
        tester,
        InsightSection.garages,
        CityInsights(
          garages: [
            _bastille,
            const ParkingGarage(
              id: '75112-P-164',
              name: 'VELOSTATION VAN GOGH',
              position: _destination,
              isSubscribersOnly: true,
              totalSpaces: 0,
              motorbikeSpaces: 0,
              bikeSpaces: 200,
            ),
          ],
        ),
      );

      expect(find.text('BASTILLE'), findsOneWidget);
      expect(find.text('VELOSTATION VAN GOGH'), findsNothing);
      expect(find.text('Accès réservé ou à vérifier'), findsNothing);
    });

    testWidgets('parkings : une source en panne est signalée', (tester) async {
      await pumpSheet(
        tester,
        InsightSection.garages,
        CityInsights(
          garages: [_bastille],
          unavailableSources: const {CityDataSource.osmGarages},
        ),
      );
      expect(
        find.textContaining('parkings privés d’OpenStreetMap n’ont pas pu'),
        findsOneWidget,
      );
      expect(find.textContaining('Ville de Paris n’ont pas pu'), findsNothing);

      await pumpSheet(
        tester,
        InsightSection.garages,
        const CityInsights(
          garages: [_qPark],
          unavailableSources: {CityDataSource.garages},
        ),
      );
      expect(
        find.textContaining('parkings de la Ville de Paris n’ont pas pu'),
        findsOneWidget,
      );
      expect(
        find.textContaining('parkings privés d’OpenStreetMap n’ont'),
        findsNothing,
      );

      // Les deux sources en panne : une seule phrase, sans contradiction.
      await pumpSheet(
        tester,
        InsightSection.garages,
        const CityInsights(
          unavailableSources: {
            CityDataSource.garages,
            CityDataSource.osmGarages,
          },
        ),
      );
      expect(
        find.textContaining('Ni les parkings de la Ville de Paris ni ceux'),
        findsOneWidget,
      );
      expect(find.textContaining('sont listés'), findsNothing);
      expect(
        find.textContaining('Aucun parking couvert ouvert'),
        findsOneWidget,
      );

      // Tout a répondu : aucune mention de panne.
      await pumpSheet(
        tester,
        InsightSection.garages,
        const CityInsights(garages: [_qPark]),
      );
      expect(find.textContaining('pu être chargés'), findsNothing);
    });

    for (final vehicle in [TariffVehicle.car, TariffVehicle.motorbike]) {
      testWidgets('parkings : aucun débordement à 320 px en texte ×1,6 '
          '(${vehicle.name})', (tester) async {
        // Fenêtre très haute : toutes les fiches sont mises en page.
        await pumpSheet(
          tester,
          InsightSection.garages,
          CityInsights(
            garages: [
              _bastille,
              _hectorMalot,
              _qPark,
              _zenpark,
              ParkingGarage(
                id: 'long',
                name: 'BIBLIOTHEQUE F. MITTERRAND (RIVE GAUCHE)',
                address: '10 avenue de la porte de saint cloud, 75016, Paris',
                position: const LatLng(48.8600, 2.3522),
                isPublic: true,
                totalSpaces: 1409,
                pmrSpaces: 28,
                evSpaces: 120,
                motorbikeSpaces: 110,
                heightLimitCm: 230,
                hoursLabel: 'Mo-Fr 07:00-20:00; Sa 08:00-13:00; PH off',
                operatorName: 'Sorbonne Université Stationnement',
                url: 'https://www.interparking-france.com/fr-FR/find-parking/',
                price30min: 12.75,
                price1h: 25.5,
                price2h: 51,
                price24h: 148.95,
                carRates: const [
                  GarageRate(Duration(minutes: 30), 12.75),
                  GarageRate(Duration(hours: 1), 25.5),
                  GarageRate(Duration(hours: 2), 51),
                  GarageRate(Duration(hours: 4), 102),
                  GarageRate(Duration(hours: 24), 148.95),
                ],
                motorbikeRates: const [
                  GarageRate(Duration(minutes: 30), 10.85),
                  GarageRate(Duration(hours: 1), 21.65),
                  GarageRate(Duration(hours: 24), 114.85),
                ],
                motorbikePassHourly: 10.8,
                notes: const ['tarif PMR = 12,75 euros'],
                ratesDate: DateTime.utc(2026, 2),
              ),
            ],
            unavailableSources: const {
              CityDataSource.garages,
              CityDataSource.osmGarages,
            },
          ),
          vehicle: vehicle,
          hasDisabledPermit: true,
          onNavigate: (_) {},
          onDemo: (_) {},
          onOpenLink: (_) {},
          size: const Size(320, 9000),
          textScale: 1.6,
        );

        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(find.byKey(const Key('insight-sheet-garages'))).width,
          320,
        );
        // Tout est bien construit, jusqu'à la dernière fiche et aux notes.
        expect(find.text('Parking Zenpark Bastille'), findsOneWidget);
        expect(find.text('HECTOR MALOT'), findsOneWidget);
        expect(find.text('Site de l’exploitant'), findsNWidgets(5));
        expect(find.text('Y aller'), findsNWidgets(4));
        expect(find.textContaining('places libres n’est pas'), findsOneWidget);
        // Aucun texte ni bouton ne sort de la feuille.
        for (final element in find.byType(Text).evaluate()) {
          final box = element.renderObject! as RenderBox;
          final left = box.localToGlobal(Offset.zero).dx;
          expect(left, greaterThanOrEqualTo(0));
          expect(left + box.size.width, lessThanOrEqualTo(320));
        }
      });
    }

    testWidgets('pastilles : aucun débordement à 320 px en texte ×1,6', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        _host(
          ParkInsightChips(
            insights: CityInsights(tariff: _zone1, garages: [_bastille]),
            loading: false,
            destination: _destination,
            nowParis: DateTime(2026, 11, 13, 15),
            onOpen: (_) {},
          ),
          textScale: 1.6,
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Parking couvert à 200 m · 4,80 €/h'), findsOneWidget);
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
