import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/services/curb_spot_rules.dart';
import 'package:parking_app/widgets/park_curb_spots.dart';

ParkingSpot _spot(
  String? primary,
  String? detail, {
  ParkingRegime regime = ParkingRegime.autre,
  int? capacity = 4,
  int? arrondissement = 11,
  String? layout = 'Longitudinal',
  String? houseNumber = '2',
  String? street = 'RUE AMELOT',
  String? residentialZone,
}) => ParkingSpot(
  regime: regime,
  points: const [LatLng(48.8553, 2.3694), LatLng(48.85532, 2.3694)],
  position: const LatLng(48.8553, 2.3694),
  primaryRegime: primary,
  detailedRegime: detail,
  capacity: capacity,
  arrondissement: arrondissement,
  layout: layout,
  houseNumber: houseNumber,
  streetName: street,
  residentialZone: residentialZone,
  surveyedAt: DateTime.utc(2022, 8, 31),
);

/// Novembre : Paris = UTC + 1.
final _fridayAfternoon = DateTime.utc(2026, 11, 13, 14); // vendredi 15 h
final _fridayNight = DateTime.utc(2026, 11, 13, 20); // vendredi 21 h
final _saturdayMorning = DateTime.utc(2026, 11, 14, 9); // samedi 10 h
final _sundayNoon = DateTime.utc(2026, 11, 15, 11); // dimanche 12 h
final _holiday = DateTime.utc(2026, 11, 11, 9); // mercredi 11 novembre 10 h
final _mondayDawn = DateTime.utc(2026, 11, 16, 5, 30); // lundi 6 h 30
final _mondayEarly = DateTime.utc(2026, 11, 16, 7); // lundi 8 h

const _zone1 = StreetParkingTariff(
  zone: '1',
  hourlyCarWeekday: [6, 6, 12, 12, 12, 12],
  hourlyCarSaturday: [6, 6, 12, 12, 12, 12],
  hourlyMotorbikeWeekday: [3, 3, 6, 6, 6, 6],
  hourlyMotorbikeSaturday: [3, 3, 6, 6, 6, 6],
  hourlyHeavyVehicle: [18, 18, 36, 36, 36, 36],
);

Widget _host(Widget child) => MaterialApp(
  theme: ParkRadarTheme.light,
  home: Scaffold(body: Center(child: child)),
);

void main() {
  group('curbSpotKind', () {
    test('lit les régimes réellement publiés par la Ville', () {
      const expected = <(String, String), CurbSpotKind>{
        ('PAYANT MIXTE', 'Mixte'): CurbSpotKind.paidMixed,
        ('PAYANT MIXTE', 'Mixte Marché'): CurbSpotKind.paidMixed,
        ('PAYANT ROTATIF', 'Rotatif'): CurbSpotKind.paidVisitors,
        ('PAYANT ROTATIF', 'Rotatif Marché'): CurbSpotKind.paidVisitors,
        ('GRATUIT', 'Gratuit'): CurbSpotKind.free,
        ('GRATUIT', 'Gratuit Bois'): CurbSpotKind.free,
        ('GIG/GIC', 'GIG/GIC Standard'): CurbSpotKind.disabled,
        ('GIG/GIC', 'GIG/GIC Elargie'): CurbSpotKind.disabled,
        ('LIVRAISON', 'ZL périodique'): CurbSpotKind.deliveryShared,
        ('LIVRAISON', 'ZL permanente'): CurbSpotKind.deliveryOnly,
        ('2 ROUES', 'Motos payant Mixte'): CurbSpotKind.motorbike,
        ('2 ROUES', 'Motos payant Rotatif'): CurbSpotKind.motorbike,
        ('2 ROUES', 'Mixte'): CurbSpotKind.motorbike,
        ('2 ROUES', 'Vélos'): CurbSpotKind.bicycle,
        ('2 ROUES', 'Vélo-cargo'): CurbSpotKind.bicycle,
        ('2 ROUES', 'Box à vélos'): CurbSpotKind.bicycle,
        ('LOCATION', 'Vélib\''): CurbSpotKind.bicycle,
        ('LOCATION', 'Véhicule partagé'): CurbSpotKind.carSharing,
        ('LOCATION', 'Mobilib utilitaire'): CurbSpotKind.carSharing,
        ('ELECTRIQUE', 'Bélib\''): CurbSpotKind.charging,
        ('AUTOCAR', 'Autocar (payant)'): CurbSpotKind.coach,
        ('AUTRE REGIME', 'Taxi gaine autorisée'): CurbSpotKind.taxi,
        ('AUTRE REGIME', 'Transport de fonds'): CurbSpotKind.reserved,
        ('AUTRE REGIME', 'SP - Police'): CurbSpotKind.reserved,
        ('AUTRE REGIME', 'Travaux'): CurbSpotKind.reserved,
        ('AUTRE REGIME', 'Marché'): CurbSpotKind.reserved,
        ('INCONNU', 'x'): CurbSpotKind.unknown,
      };
      expected.forEach((raw, kind) {
        expect(curbSpotKind(_spot(raw.$1, raw.$2)), kind, reason: '$raw');
      });
    });

    test('sans champs bruts, se rabat sur le régime déjà classé', () {
      const expected = {
        ParkingRegime.payant: CurbSpotKind.paidMixed,
        ParkingRegime.gratuit: CurbSpotKind.free,
        ParkingRegime.handicap: CurbSpotKind.disabled,
        ParkingRegime.livraison: CurbSpotKind.deliveryOnly,
        ParkingRegime.moto: CurbSpotKind.motorbike,
        ParkingRegime.velo: CurbSpotKind.bicycle,
        ParkingRegime.taxi: CurbSpotKind.taxi,
        ParkingRegime.autocar: CurbSpotKind.coach,
        ParkingRegime.resident: CurbSpotKind.reserved,
        ParkingRegime.interdit: CurbSpotKind.reserved,
        ParkingRegime.autre: CurbSpotKind.unknown,
      };
      expected.forEach((regime, kind) {
        expect(curbSpotKind(_spot(null, null, regime: regime)), kind);
      });
      for (final kind in CurbSpotKind.values) {
        expect(kind.label, isNotEmpty);
      }
    });

    test('marché, zone tarifaire, disposition', () {
      expect(curbSpotIsOnMarket(_spot('PAYANT MIXTE', 'Mixte Marché')), isTrue);
      expect(curbSpotIsOnMarket(_spot('PAYANT MIXTE', 'Mixte')), isFalse);
      expect(tariffZoneOfArrondissement(1), '1');
      expect(tariffZoneOfArrondissement(11), '1');
      expect(tariffZoneOfArrondissement(12), '2');
      expect(tariffZoneOfArrondissement(20), '2');
      expect(tariffZoneOfArrondissement(null), isNull);
      expect(tariffZoneOfArrondissement(0), isNull);
      expect(tariffZoneOfArrondissement(21), isNull);
      expect(curbSpotLayoutLabel(_spot('GRATUIT', 'Gratuit')), 'en créneau');
      expect(
        curbSpotLayoutLabel(_spot('GRATUIT', 'Gratuit', layout: 'Epi')),
        'en épi',
      );
      expect(
        curbSpotLayoutLabel(_spot('GRATUIT', 'Gratuit', layout: 'Bataille')),
        'en bataille',
      );
      expect(
        curbSpotLayoutLabel(_spot('GRATUIT', 'Gratuit', layout: null)),
        isNull,
      );
      expect(
        curbSpotPlaces([
          _spot('GRATUIT', 'Gratuit', capacity: 3),
          _spot('GRATUIT', 'Gratuit', capacity: null),
        ]),
        4,
      );
    });
  });

  group('curbSpotStatus', () {
    final mixed = _spot('PAYANT MIXTE', 'Mixte');

    test('payant en journée, avec le prix de la zone de la place', () {
      final status = curbSpotStatus(
        mixed,
        _fridayAfternoon,
        tariffs: const [_zone1],
      );
      expect(status.access, CurbSpotAccess.paid);
      expect(status.headline, 'Payant jusqu’à 20\u00A0h · 6\u00A0€/h');
      expect(
        status.detail,
        'Ensuite, gratuit. 6 heures au plus pour un visiteur.',
      );
      expect(status.hourlyRate, 6);

      // Sans grille, ou grille d'une autre zone : pas de prix inventé.
      expect(
        curbSpotStatus(mixed, _fridayAfternoon).headline,
        'Payant jusqu’à 20\u00A0h',
      );
      final other = _spot('PAYANT MIXTE', 'Mixte', arrondissement: 12);
      final elsewhere = curbSpotStatus(
        other,
        _fridayAfternoon,
        tariffs: const [_zone1],
      );
      expect(elsewhere.headline, 'Payant jusqu’à 20\u00A0h');
      expect(elsewhere.hourlyRate, isNull);

      // À la limite des deux zones, chaque place a le prix de la sienne.
      const zones = [
        _zone1,
        StreetParkingTariff(zone: '2', hourlyCarWeekday: [4, 4, 8]),
      ];
      expect(
        [
          for (final spot in [mixed, other])
            curbSpotStatus(spot, _fridayAfternoon, tariffs: zones).headline,
        ],
        [
          'Payant jusqu’à 20\u00A0h · 6\u00A0€/h',
          'Payant jusqu’à 20\u00A0h · 4\u00A0€/h',
        ],
      );
      expect(
        curbSpotStatus(
          _spot('PAYANT MIXTE', 'Mixte', arrondissement: null),
          _fridayAfternoon,
          tariffs: const [_zone1],
        ).headline,
        'Payant jusqu’à 20\u00A0h',
      );
    });

    test('tarif du véhicule : moto et véhicule lourd', () {
      expect(
        curbSpotStatus(
          mixed,
          _saturdayMorning,
          tariffs: const [_zone1],
          vehicle: TariffVehicle.heavy,
        ).headline,
        'Payant jusqu’à 20\u00A0h · 18\u00A0€/h',
      );
      final moto = _spot('2 ROUES', 'Motos payant Mixte');
      expect(
        curbSpotStatus(
          moto,
          _fridayAfternoon,
          tariffs: const [_zone1],
          vehicle: TariffVehicle.motorbike,
        ).headline,
        'Payant jusqu’à 20\u00A0h · 3\u00A0€/h',
      );
      // Une voiture n'a rien à faire sur un emplacement motos.
      final car = curbSpotStatus(
        moto,
        _fridayAfternoon,
        tariffs: const [_zone1],
      );
      expect(car.access, CurbSpotAccess.reserved);
      expect(car.headline, 'Réservé aux deux-roues motorisés');
    });

    test('gratuit le soir, le dimanche et les jours fériés', () {
      final night = curbSpotStatus(
        mixed,
        _fridayNight,
        tariffs: const [_zone1],
      );
      expect(night.access, CurbSpotAccess.free);
      expect(night.headline, 'Gratuit jusqu’à demain 9\u00A0h');
      expect(night.detail, 'Ensuite, payant\u00A0: 6\u00A0€/h.');

      final sunday = curbSpotStatus(mixed, _sundayNoon);
      expect(sunday.access, CurbSpotAccess.free);
      expect(sunday.headline, 'Gratuit jusqu’à demain 9\u00A0h');
      expect(sunday.detail, 'Ensuite, payant.');

      final holiday = curbSpotStatus(mixed, _holiday);
      expect(holiday.access, CurbSpotAccess.free);
      expect(holiday.headline, 'Gratuit jusqu’à demain 9\u00A0h');

      // Samedi soir : le prochain jour payant est lundi.
      final saturdayNight = curbSpotStatus(
        mixed,
        DateTime.utc(2026, 11, 14, 20),
      );
      expect(saturdayNight.headline, 'Gratuit jusqu’à lundi 9\u00A0h');
    });

    test('arrivée prévue : « demain » se compte du jour où on lit', () {
      // Vendredi 15 h, pour samedi soir : dimanche est gratuit, puis lundi.
      expect(
        curbSpotStatus(
          mixed,
          DateTime.utc(2026, 11, 14, 20),
          readAt: _fridayAfternoon,
        ).headline,
        'Gratuit jusqu’à lundi 9\u00A0h',
      );
      // Jeudi soir, pour vendredi soir : pas « demain 9 h », mais samedi.
      expect(
        curbSpotStatus(
          mixed,
          _fridayNight,
          readAt: DateTime.utc(2026, 11, 12, 20),
        ).headline,
        'Gratuit jusqu’à samedi 9\u00A0h',
      );
      // Pour vendredi après-midi : 20 h, mais demain.
      expect(
        curbSpotStatus(
          mixed,
          _fridayAfternoon,
          readAt: DateTime.utc(2026, 11, 12, 20),
        ).headline,
        'Payant jusqu’à demain 20\u00A0h',
      );
      expect(
        curbSpotStatus(
          _spot('LIVRAISON', 'ZL périodique'),
          _fridayNight,
          readAt: DateTime.utc(2026, 11, 12, 20),
        ).headline,
        'Ouverte à tous jusqu’à samedi 7\u00A0h',
      );
    });

    test('carte de stationnement : gratuit, GIG-GIC accessible', () {
      final paid = curbSpotStatus(
        mixed,
        _fridayAfternoon,
        hasDisabledPermit: true,
        tariffs: const [_zone1],
      );
      expect(paid.access, CurbSpotAccess.free);
      expect(paid.headline, 'Gratuit avec votre carte');
      expect(paid.detail, contains('Ticket HANDI'));

      final gig = _spot('GIG/GIC', 'GIG/GIC Standard');
      expect(
        curbSpotStatus(gig, _fridayAfternoon).access,
        CurbSpotAccess.reserved,
      );
      expect(
        curbSpotStatus(gig, _fridayAfternoon, hasDisabledPermit: true).access,
        CurbSpotAccess.free,
      );
    });

    test(
      'zone de livraison partagée : ouverte de 20\u00A0h à 7\u00A0h, dimanches et '
      'jours fériés',
      () {
        final shared = _spot('LIVRAISON', 'ZL périodique');
        final day = curbSpotStatus(shared, _fridayAfternoon);
        expect(day.access, CurbSpotAccess.reserved);
        expect(day.headline, 'Livraisons jusqu’à 20\u00A0h');
        expect(day.detail, contains('de 20\u00A0h à 7\u00A0h'));

        final night = curbSpotStatus(shared, _fridayNight);
        expect(night.access, CurbSpotAccess.free);
        expect(night.headline, 'Ouverte à tous jusqu’à demain 7\u00A0h');

        // Dimanche : ouverte toute la journée, jusqu'au lundi 7 h.
        final sunday = curbSpotStatus(shared, _sundayNoon);
        expect(sunday.access, CurbSpotAccess.free);
        expect(sunday.headline, 'Ouverte à tous jusqu’à demain 7\u00A0h');

        // Jour férié en semaine : ouverte jusqu'au lendemain 7 h.
        expect(
          curbSpotStatus(shared, _holiday).headline,
          'Ouverte à tous jusqu’à demain 7\u00A0h',
        );

        // Lundi 6 h 30 : encore ouverte, plus pour longtemps.
        expect(
          curbSpotStatus(shared, _mondayDawn).headline,
          'Ouverte à tous jusqu’à 7\u00A0h',
        );
        // Lundi 8 h : livraisons, alors que les places payantes sont encore
        // gratuites jusqu'à 9 h.
        expect(
          curbSpotStatus(shared, _mondayEarly).access,
          CurbSpotAccess.reserved,
        );
        expect(curbSpotStatus(mixed, _mondayEarly).access, CurbSpotAccess.free);

        expect(sharedDeliveryOpenAt(DateTime(2026, 11, 13, 19, 59)), isFalse);
        expect(sharedDeliveryOpenAt(DateTime(2026, 11, 13, 20)), isTrue);
        expect(sharedDeliveryOpenAt(DateTime(2026, 11, 14, 6, 59)), isTrue);
        expect(sharedDeliveryOpenAt(DateTime(2026, 11, 14, 7)), isFalse);
      },
    );

    test('emplacements réservés : jamais proposés comme solution', () {
      const reserved = <(String, String), String>{
        ('LIVRAISON', 'ZL permanente'): 'Livraisons uniquement, à toute heure',
        ('2 ROUES', 'Vélos'): 'Réservé aux vélos',
        ('LOCATION', 'Autopartage'): 'Réservé aux véhicules partagés',
        ('AUTOCAR', 'Autocar dépose'): 'Réservé aux autocars',
        ('AUTRE REGIME', 'Taxi gaine interdite'): 'Réservé aux taxis',
        ('AUTRE REGIME', 'SP - Pompiers'): 'Emplacement réservé',
        ('?', '?'): 'Régime à vérifier sur place',
      };
      reserved.forEach((raw, headline) {
        final status = curbSpotStatus(_spot(raw.$1, raw.$2), _sundayNoon);
        expect(status.access, CurbSpotAccess.reserved, reason: '$raw');
        expect(status.headline, headline);
      });
      final charging = curbSpotStatus(
        _spot('ELECTRIQUE', 'Bélib\''),
        _sundayNoon,
      );
      expect(charging.access, CurbSpotAccess.conditional);
      expect(
        curbSpotStatus(_spot('GRATUIT', 'Gratuit'), _fridayAfternoon).access,
        CurbSpotAccess.free,
      );
    });
  });

  group('filtres', () {
    final spots = [
      _spot('PAYANT MIXTE', 'Mixte', capacity: 10),
      _spot('PAYANT ROTATIF', 'Rotatif', capacity: 3),
      _spot('GRATUIT', 'Gratuit', capacity: 2),
      _spot('GIG/GIC', 'GIG/GIC Standard', capacity: 1),
      _spot('LIVRAISON', 'ZL périodique', capacity: 1),
      _spot('LIVRAISON', 'ZL permanente', capacity: 1),
      _spot('ELECTRIQUE', 'Bélib\'', capacity: 4),
      _spot('2 ROUES', 'Motos payant Mixte', capacity: 8),
      _spot('2 ROUES', 'Vélos', capacity: 12),
      _spot('AUTRE REGIME', 'SP - Police', capacity: 5),
    ];

    int places(
      CurbSpotFilter filter,
      DateTime now, {
      TariffVehicle vehicle = TariffVehicle.car,
      bool permit = false,
    }) => curbSpotPlaces(
      spots.where(
        (spot) => curbSpotMatches(
          spot,
          filter,
          now,
          vehicle: vehicle,
          hasDisabledPermit: permit,
        ),
      ),
    );

    test('« Toutes » ne montre que ce qui concerne le véhicule', () {
      // Mixte 10 + rotatif 3 + gratuit 2 + PMR 1 + livraison partagée 1
      // + recharge 4 : ni vélos, ni police, ni livraison permanente.
      expect(places(CurbSpotFilter.all, _fridayAfternoon), 21);
      expect(
        places(
          CurbSpotFilter.all,
          _fridayAfternoon,
          vehicle: TariffVehicle.motorbike,
        ),
        29,
      );
    });

    test('« Gratuites » suit l’heure : rares le jour, nombreuses la nuit', () {
      expect(places(CurbSpotFilter.free, _fridayAfternoon), 2);
      expect(places(CurbSpotFilter.paid, _fridayAfternoon), 13);
      // Le soir : les payantes deviennent gratuites, la livraison partagée
      // s'ouvre.
      expect(places(CurbSpotFilter.free, _fridayNight), 16);
      expect(places(CurbSpotFilter.paid, _fridayNight), 0);
      // Avec la carte de stationnement : gratuit partout, PMR compris.
      expect(places(CurbSpotFilter.free, _fridayAfternoon, permit: true), 16);
    });

    test('filtres par nature', () {
      expect(places(CurbSpotFilter.disabled, _fridayAfternoon), 1);
      expect(places(CurbSpotFilter.delivery, _fridayAfternoon), 2);
      expect(places(CurbSpotFilter.charging, _fridayAfternoon), 4);
      expect(places(CurbSpotFilter.motorbike, _fridayAfternoon), 8);
      expect(
        curbSpotFiltersFor(TariffVehicle.car),
        isNot(contains(CurbSpotFilter.motorbike)),
      );
      expect(
        curbSpotFiltersFor(TariffVehicle.motorbike),
        contains(CurbSpotFilter.motorbike),
      );
    });
  });

  group('pastille', () {
    testWidgets('symbole et nombre de places, jamais la couleur seule', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ParkSpotBadge(
                kind: CurbSpotKind.paidMixed,
                access: CurbSpotAccess.paid,
                places: 4,
              ),
              ParkSpotBadge(
                kind: CurbSpotKind.paidMixed,
                access: CurbSpotAccess.free,
                places: 1,
              ),
              ParkSpotBadge(
                kind: CurbSpotKind.disabled,
                access: CurbSpotAccess.reserved,
              ),
              ParkSpotBadge(
                kind: CurbSpotKind.deliveryShared,
                access: CurbSpotAccess.free,
                places: 2,
              ),
              ParkSpotBadge(
                kind: CurbSpotKind.charging,
                access: CurbSpotAccess.conditional,
              ),
              ParkSpotBadge(
                kind: CurbSpotKind.motorbike,
                access: CurbSpotAccess.paid,
              ),
              ParkSpotBadge(
                kind: CurbSpotKind.reserved,
                access: CurbSpotAccess.reserved,
              ),
            ],
          ),
        ),
      );
      expect(find.text('€'), findsOneWidget);
      expect(find.text('×4'), findsOneWidget);
      expect(find.text('0\u00A0€'), findsOneWidget);
      // Une seule place : pas de « ×1 ».
      expect(find.text('×1'), findsNothing);
      expect(find.text('×2'), findsOneWidget);
      expect(find.byIcon(Icons.accessible), findsOneWidget);
      expect(find.byIcon(Icons.local_shipping), findsOneWidget);
      expect(find.byIcon(Icons.ev_station), findsOneWidget);
      expect(find.byIcon(Icons.two_wheeler), findsOneWidget);
      expect(find.byIcon(Icons.block), findsOneWidget);
    });

    testWidgets('carte dézoomée : un point, sans texte', (tester) async {
      await tester.pumpWidget(
        _host(
          const ParkSpotBadge(
            kind: CurbSpotKind.paidMixed,
            access: CurbSpotAccess.paid,
            places: 4,
            compact: true,
          ),
        ),
      );
      expect(find.text('€'), findsNothing);
      expect(
        tester.getSize(find.byType(ParkSpotBadge)),
        const Size.square(ParkSpotBadge.compactSize),
      );
    });

    test('couleurs : gratuit, payant, livraison et réservé se distinguent', () {
      final colors = ParkRadarTheme.light.extension<ParkRadarColors>()!;
      final fills = {
        curbSpotColor(CurbSpotKind.free, CurbSpotAccess.free, colors),
        curbSpotColor(CurbSpotKind.paidMixed, CurbSpotAccess.paid, colors),
        curbSpotColor(
          CurbSpotKind.deliveryOnly,
          CurbSpotAccess.reserved,
          colors,
        ),
        curbSpotColor(CurbSpotKind.taxi, CurbSpotAccess.reserved, colors),
      };
      expect(fills, hasLength(4));
    });
  });

  group('barre de filtres', () {
    testWidgets('affiche le nombre de places et transmet le choix', (
      tester,
    ) async {
      final chosen = <CurbSpotFilter>[];
      await tester.pumpWidget(
        _host(
          ParkSpotFilterBar(
            filters: curbSpotFiltersFor(TariffVehicle.car),
            selected: CurbSpotFilter.all,
            places: const {
              CurbSpotFilter.all: 120,
              CurbSpotFilter.free: 4,
              CurbSpotFilter.paid: 96,
            },
            onSelected: chosen.add,
          ),
        ),
      );
      expect(find.text('Toutes · 120'), findsOneWidget);
      expect(find.text('Gratuites · 4'), findsOneWidget);
      // Filtre sans donnée : zéro, pas de case vide.
      expect(find.text('PMR · 0'), findsOneWidget);
      expect(find.text(ParkSpotFilterBar.legend), findsOneWidget);
      await tester.tap(find.text('Gratuites · 4'));
      expect(chosen, [CurbSpotFilter.free]);
    });
  });

  group('fiche d’un emplacement', () {
    Future<void> pump(
      WidgetTester tester,
      ParkingSpot spot,
      DateTime now, {
      bool permit = false,
      StreetParkingTariff? tariff = _zone1,
      VoidCallback? onGo,
      VoidCallback? onPay,
      int? streetPlaces,
      DateTime? arrival,
      Size size = const Size(390, 844),
      double textScale = 1,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: ParkRadarTheme.light,
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(textScale),
            ),
            child: Scaffold(
              body: ParkSpotSheet(
                spot: spot,
                now: now,
                streetPlaces: streetPlaces,
                arrival: arrival,
                hasDisabledPermit: permit,
                tariffs: [?tariff],
                onGo: onGo ?? () {},
                onPay: onPay ?? () {},
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('place payante : prix, adresse, relevé, actions', (
      tester,
    ) async {
      var go = 0;
      var pay = 0;
      await pump(
        tester,
        _spot('PAYANT MIXTE', 'Mixte', residentialZone: '11G'),
        _fridayAfternoon,
        onGo: () => go++,
        onPay: () => pay++,
      );
      expect(
        find.text('Payant jusqu’à 20\u00A0h · 6\u00A0€/h'),
        findsOneWidget,
      );
      expect(
        find.text('Visiteurs et résidents · 4 places · en créneau'),
        findsOneWidget,
      );
      expect(find.text('Au niveau du 2 rue Amelot'), findsOneWidget);
      expect(
        find.text('Tarif visiteur en journée · zone\u00A01'),
        findsOneWidget,
      );
      // Chaque durée est lue avec son prix.
      for (final price in const [
        '1\u00A0h\n6\u00A0€',
        '2\u00A0h\n12\u00A0€',
        '6\u00A0h\n60\u00A0€',
      ]) {
        expect(find.text(price), findsOneWidget);
      }
      expect(find.text('Zone résidentielle 11G.'), findsOneWidget);
      expect(find.textContaining('relevé du 31/08/2022'), findsOneWidget);
      expect(
        find.textContaining('la signalisation sur place prévaut'),
        findsOneWidget,
      );
      await tester.tap(find.text('Y aller'));
      await tester.tap(find.text('Payer'));
      expect([go, pay], [1, 1]);
    });

    testWidgets('ouverte depuis sa rue : cette rangée, puis toute la rue', (
      tester,
    ) async {
      await pump(
        tester,
        _spot('PAYANT MIXTE', 'Mixte'),
        _fridayAfternoon,
        streetPlaces: 32,
      );
      expect(
        find.text(
          'Visiteurs et résidents · 4 places ici, 32 dans la rue · en créneau',
        ),
        findsOneWidget,
      );
    });

    testWidgets('arrivée prévue : la règle de ce moment-là, sans paiement', (
      tester,
    ) async {
      await pump(
        tester,
        _spot('PAYANT MIXTE', 'Mixte'),
        _fridayAfternoon,
        arrival: _fridayNight,
      );
      expect(find.textContaining('À votre arrivée, '), findsOneWidget);
      expect(find.text('Gratuit jusqu’à demain 9\u00A0h'), findsOneWidget);
      expect(find.text('Payer'), findsNothing);
      expect(find.text('Y aller'), findsOneWidget);
    });

    testWidgets('gratuit le soir : pas de bouton « Payer », tarif de journée '
        'rappelé', (tester) async {
      await pump(
        tester,
        _spot('PAYANT ROTATIF', 'Rotatif Marché'),
        _fridayNight,
      );
      expect(find.text('Gratuit jusqu’à demain 9\u00A0h'), findsOneWidget);
      expect(find.text('Payer'), findsNothing);
      expect(find.text('Y aller'), findsOneWidget);
      expect(find.textContaining('Tarif visiteur en journée'), findsOneWidget);
      expect(
        find.text('Voie rotative\u00A0: pas de tarif résident.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('rattache cet emplacement à un marché'),
        findsOneWidget,
      );
    });

    testWidgets('autre zone tarifaire, numéro absent : rien d’inventé', (
      tester,
    ) async {
      await pump(
        tester,
        _spot('PAYANT MIXTE', 'Mixte', arrondissement: 12, houseNumber: null),
        _fridayAfternoon,
      );
      expect(find.text('Payant jusqu’à 20\u00A0h'), findsOneWidget);
      expect(find.textContaining('Tarif visiteur'), findsNothing);
      expect(find.text('Rue Amelot'), findsOneWidget);
    });

    testWidgets('emplacement réservé : ni guidage ni paiement', (tester) async {
      await pump(
        tester,
        _spot(
          'LIVRAISON',
          'ZL permanente',
          street: null,
          capacity: 1,
          layout: null,
        ),
        _fridayAfternoon,
      );
      expect(find.text('Livraisons uniquement, à toute heure'), findsOneWidget);
      expect(find.text('Livraison permanente · 1 place'), findsOneWidget);
      expect(find.text('Y aller'), findsNothing);
      expect(find.text('Payer'), findsNothing);
    });

    testWidgets('carte de stationnement : gratuit, sans grille visiteur', (
      tester,
    ) async {
      await pump(
        tester,
        _spot('PAYANT MIXTE', 'Mixte'),
        _fridayAfternoon,
        permit: true,
      );
      expect(find.text('Gratuit avec votre carte'), findsOneWidget);
      expect(find.textContaining('Tarif visiteur'), findsNothing);
      expect(find.text('Payer'), findsNothing);
    });

    testWidgets('petit écran, texte agrandi : aucun débordement', (
      tester,
    ) async {
      await pump(
        tester,
        _spot('PAYANT ROTATIF', 'Rotatif Marché', residentialZone: '11G'),
        _fridayAfternoon,
        size: const Size(320, 568),
        textScale: 1.6,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
