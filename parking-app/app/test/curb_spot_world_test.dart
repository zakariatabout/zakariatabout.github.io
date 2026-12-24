import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/street_source.dart';
import 'package:parking_app/services/charge_label.dart';
import 'package:parking_app/services/cities/los_angeles.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/curb_spot_rules.dart';
import 'package:parking_app/widgets/park_curb_spots.dart';

/// Mardi 22 décembre 2026, 13 h 40 à Berlin (12 h 40 UTC).
final _tuesday = DateTime.utc(2026, 12, 22, 12, 40);

ParkingSpot _spot(
  Map<String, String> tags, {
  ParkingRegime regime = ParkingRegime.autre,
  String? zone = 'Europe/Berlin',
  int? capacity = 12,
  List<CurbSpace> spaces = const [],
  DateTime? occupancyAsOf,
  StreetSource? source,
}) => ParkingSpot(
  origin: source == null
      ? StreetRulesOrigin.openStreetMap
      : StreetRulesOrigin.city,
  source: source,
  regime: regime,
  points: const [LatLng(52.501, 13.42), LatLng(52.502, 13.42)],
  streetName: 'Naunynstraße',
  sideLabel: 'Côté sud',
  capacity: capacity,
  capacitySource: ParkingCapacitySource.calculated,
  layout: 'Longitudinal',
  timeZoneId: zone,
  rules: CurbRules.fromTags((attribute) => tags[attribute]),
  spaces: spaces,
  occupancyAsOf: occupancyAsOf,
);

CurbSpotStatus _status(
  Map<String, String> tags, {
  ParkingRegime regime = ParkingRegime.autre,
  String? zone = 'Europe/Berlin',
  TariffVehicle vehicle = TariffVehicle.car,
  bool permit = false,
  DateTime? now,
  DateTime? readAt,
}) => curbSpotStatus(
  _spot(tags, regime: regime, zone: zone),
  now ?? _tuesday,
  readAt: readAt,
  vehicle: vehicle,
  hasDisabledPermit: permit,
);

void main() {
  group('statut hors de Paris', () {
    test('rien d’écrit sur le prix : autorisé, jamais « gratuit »', () {
      final status = _status(const {});
      expect(status.access, CurbSpotAccess.allowed);
      expect(status.headline, 'Autorisé · prix non précisé');
      expect(status.detail, isNull);
    });

    test('gratuit et payant, avec le tarif de la source', () {
      expect(
        _status(const {'fee': 'no'}, regime: ParkingRegime.gratuit).headline,
        'Gratuit',
      );
      final paid = _status(const {
        'fee': 'yes',
        'charge': '3 EUR/hour',
        'maxstay': '2 hours',
      }, regime: ParkingRegime.payant);
      expect(paid.access, CurbSpotAccess.paid);
      expect(paid.headline, 'Payant · 3\u00A0€/h');
      expect(paid.detail, '2\u00A0h au plus.');
    });

    test('règle horaire : l’heure est celle du lieu', () {
      // Payant de 9 h à 22 h : il est 13 h 40 à Berlin, 7 h 40 à New York.
      const tags = {
        'fee': 'no',
        'fee:conditional': 'yes @ (Mo-Sa 09:00-22:00)',
      };
      final berlin = _status(tags);
      expect(berlin.access, CurbSpotAccess.paid);
      expect(berlin.headline, 'Payant jusqu’à 22\u00A0h');
      expect(berlin.detail, 'Ensuite, gratuit.');
      final newYork = _status(tags, zone: 'America/New_York');
      expect(newYork.access, CurbSpotAccess.free);
      expect(newYork.headline, 'Gratuit jusqu’à 9\u00A0h');
      expect(newYork.detail, 'Ensuite, payant.');
    });

    test('arrivée prévue : « demain » se compte du jour où on lit', () {
      const tags = {
        'fee': 'no',
        'fee:conditional': 'yes @ (Mo-Sa 09:00-22:00)',
      };
      final tomorrowNight = _tuesday.add(const Duration(hours: 10, days: 1));
      expect(
        _status(tags, now: tomorrowNight).headline,
        'Gratuit jusqu’à demain 9\u00A0h',
      );
      expect(
        _status(tags, now: tomorrowNight, readAt: _tuesday).headline,
        'Gratuit jusqu’à jeudi 9\u00A0h',
      );
    });

    group('une ville qui publie heure par heure', () {
      ParkingSpot city(List<CurbTerm> terms, {bool isPriceOnly = false}) =>
          ParkingSpot(
            origin: StreetRulesOrigin.city,
            regime: ParkingRegime.gratuit,
            points: const [LatLng(37.7757, -122.4377)],
            timeZoneId: 'America/Los_Angeles',
            rules: CurbRules.of(terms, isPriceOnly: isPriceOnly),
          );

      /// Mardi 22 décembre 2026, [hour] heures à San Francisco.
      (String, String?) at(ParkingSpot spot, int hour) {
        final status = curbSpotStatus(
          spot,
          DateTime.utc(2026, 12, 22, hour + 8),
        );
        return (status.headline, status.detail);
      }

      const cleaning = CurbTerm.forbidden(isCleaning: true);

      test('la durée permise passe avant l’heure du changement', () {
        final spot = city([
          const CurbTerm.free(stay: '2 hour'),
          cleaning.during('We 08:00-10:00'),
        ]);
        expect(at(spot, 10), (
          'Gratuit · 2\u00A0h au plus',
          'Interdit dès demain 8\u00A0h\u00A0: nettoyage de la rue.',
        ));
        // À 7 h mercredi, on ne peut plus rester 2 heures.
        expect(at(spot, 24 + 7), (
          'Gratuit jusqu’à 8\u00A0h',
          'Ensuite, nettoyage de la rue\u00A0: stationnement interdit.',
        ));
        expect(at(spot, 24 + 9), (
          'Interdit jusqu’à 10\u00A0h · nettoyage de la rue',
          'Ensuite, gratuit.',
        ));
      });

      test('une limite qui commence pendant le séjour se dit', () {
        final spot = city([
          const CurbTerm.free(stay: '72 hour'),
          const CurbTerm.free(stay: '2 hour').during('Mo-Fr 09:00-18:00'),
        ]);
        expect(at(spot, 7), ('Gratuit · 2\u00A0h au plus dès 9\u00A0h', null));
        expect(at(spot, 10), ('Gratuit · 2\u00A0h au plus', null));
      });

      test('le prix de l’heure, puis le suivant', () {
        final spot = city([
          const CurbTerm.free(),
          const CurbTerm.paid(
            price: r'$2.50 /h',
            stay: '4 hour',
          ).during('Mo-Fr 09:00-15:00'),
          const CurbTerm.paid(
            price: r'$4.75 /h',
            stay: '4 hour',
          ).during('Mo-Fr 15:00-18:00'),
        ]);
        expect(at(spot, 10), (
          'Payant jusqu’à 18\u00A0h · 2,50\u00A0\$/h',
          'Ensuite, gratuit. 4,75\u00A0\$/h dès 15\u00A0h. 4\u00A0h au plus.',
        ));
        // Quatre heures mèneraient au-delà : la gratuité arrive avant.
        expect(at(spot, 16), (
          'Payant jusqu’à 18\u00A0h · 4,75\u00A0\$/h',
          'Ensuite, gratuit.',
        ));
      });

      test('une ville qui ne publie que le payant n’autorise rien', () {
        final spot = city([
          const CurbTerm.free(),
          const CurbTerm.paid().during('Mo-Fr 09:00-18:00'),
        ], isPriceOnly: true);
        expect(at(spot, 7), (
          'Gratuit jusqu’à 9\u00A0h, sauf panneau contraire',
          'Ensuite, payant.',
        ));
        expect(at(city(const [CurbTerm.free()], isPriceOnly: true), 7), (
          'Gratuit, sauf panneau contraire',
          null,
        ));
        // « Gratuit jusqu'à lundi » tromperait là où l'on ne reste que 3 h.
        expect(
          at(
            city(const [CurbTerm.free(stay: '3 hours')], isPriceOnly: true),
            7,
          ),
          ('Gratuit · 3\u00A0h au plus, sauf panneau contraire', null),
        );
      });
    });

    test('la carte et la fiche disent la même chose', () {
      for (final regime in ParkingRegime.values) {
        for (final permission in const [
          CurbTerm.free(),
          CurbTerm.paid(),
          CurbTerm.allowed(),
          CurbTerm.forbidden(),
          CurbTerm.reserved('loading_only'),
          CurbTerm.reserved('charging_only'),
          CurbTerm.reserved('residents'),
        ]) {
          final spot = ParkingSpot(
            origin: StreetRulesOrigin.city,
            regime: regime,
            points: const [LatLng(37.7757, -122.4377)],
            timeZoneId: 'America/Los_Angeles',
            rules: CurbRules.of([permission]),
          );
          for (final vehicle in TariffVehicle.values) {
            for (final hasPermit in [true, false]) {
              expect(
                curbSpotAccess(
                  spot,
                  _tuesday,
                  vehicle: vehicle,
                  hasDisabledPermit: hasPermit,
                ),
                curbSpotStatus(
                  spot,
                  _tuesday,
                  vehicle: vehicle,
                  hasDisabledPermit: hasPermit,
                ).access,
                reason: '$regime $permission $vehicle $hasPermit',
              );
            }
          }
        }
      }
    });

    test('heure inconnue : la règle de base, sans l’affirmer pour '
        'maintenant', () {
      final status = _status(const {
        'fee': 'no',
        'fee:conditional': 'yes @ (Mo-Sa 09:00-22:00)',
      }, zone: null);
      expect(status.headline, 'Gratuit, sauf horaires affichés');
      expect(
        status.detail,
        'Heure locale inconnue\u00A0: les horaires sont à lire sur place.',
      );
    });

    test('interdit maintenant, permis plus tard', () {
      final status = _status(const {
        'restriction:conditional': 'no_parking @ (Mo-Fr 07:00-18:00)',
      });
      expect(status.access, CurbSpotAccess.forbidden);
      expect(status.headline, 'Stationnement interdit jusqu’à 18\u00A0h');
      expect(status.detail, 'Ensuite, autorisé.');
    });

    test('réservé aux résidents, livraison, recharge', () {
      final residents = _status(const {
        'access': 'private',
        'private': 'residents',
      }, regime: ParkingRegime.resident);
      expect(residents.access, CurbSpotAccess.reserved);
      expect(residents.headline, 'Réservé\u00A0: résidents');
      final loading = _status(const {
        'restriction:conditional': 'loading_only @ (Mo-Fr 07:00-18:00)',
      });
      expect(loading.access, CurbSpotAccess.reserved);
      expect(loading.headline, 'Livraisons jusqu’à 18\u00A0h');
      final charging = _spot(const {'restriction': 'charging_only'});
      expect(curbSpotKind(charging), CurbSpotKind.charging);
      expect(
        curbSpotStatus(charging, _tuesday).access,
        CurbSpotAccess.conditional,
      );
    });

    test('condition illisible : dite, jamais passée sous silence', () {
      final status = _status(const {
        'fee': 'yes',
        'fee:conditional': 'no @ (stay < 30 minutes)',
      }, regime: ParkingRegime.payant);
      expect(status.access, CurbSpotAccess.paid);
      expect(status.headline, 'Payant');
      expect(status.detail, 'Une condition est à lire sur place.');
    });

    test('place PMR : la règle locale reste à vérifier avec une carte', () {
      expect(
        _status(const {}, regime: ParkingRegime.handicap).access,
        CurbSpotAccess.reserved,
      );
      final permit = _status(
        const {},
        regime: ParkingRegime.handicap,
        permit: true,
      );
      expect(permit.access, CurbSpotAccess.conditional);
      expect(permit.detail, contains('Vérifiez sur place'));
      // Une carte française ne rend pas la voirie gratuite partout.
      final paid = _status(
        const {'fee': 'yes'},
        regime: ParkingRegime.payant,
        permit: true,
      );
      expect(paid.access, CurbSpotAccess.paid);
      expect(paid.detail, contains('la gratuité dépend de la ville'));
    });

    test('deux-roues : la règle des voitures est présentée comme telle', () {
      final car = _status(const {
        'fee': 'no',
      }, vehicle: TariffVehicle.motorbike);
      expect(car.detail, contains('Règle écrite pour les voitures'));
      expect(
        _status(const {}, regime: ParkingRegime.moto).access,
        CurbSpotAccess.reserved,
      );
      expect(
        _status(
          const {},
          regime: ParkingRegime.moto,
          vehicle: TariffVehicle.motorbike,
        ).access,
        CurbSpotAccess.allowed,
      );
    });
  });

  group('filtres hors de Paris', () {
    final spots = [
      _spot(const {'fee': 'no'}, regime: ParkingRegime.gratuit),
      _spot(const {'fee': 'yes'}, regime: ParkingRegime.payant),
      _spot(const {}),
      _spot(const {
        'restriction': 'no_parking',
      }, regime: ParkingRegime.interdit),
      _spot(const {
        'restriction:conditional': 'no_parking @ (Mo-Fr 07:00-18:00)',
      }),
    ];

    test('la liste se limite à ce que la source décrit', () {
      expect(curbSpotFiltersFor(TariffVehicle.car, spots: spots), [
        CurbSpotFilter.all,
        CurbSpotFilter.free,
        CurbSpotFilter.paid,
        CurbSpotFilter.allowed,
      ]);
      expect(curbSpotFiltersFor(TariffVehicle.car, spots: [spots[2]]), [
        CurbSpotFilter.all,
        CurbSpotFilter.allowed,
      ]);
    });

    test('« Toutes » écarte l’interdit permanent, garde l’interdit '
        'temporaire', () {
      bool shown(ParkingSpot spot) =>
          curbSpotMatches(spot, CurbSpotFilter.all, _tuesday);
      expect(spots.map(shown), [true, true, true, false, true]);
      expect(
        curbSpotMatches(spots.last, CurbSpotFilter.allowed, _tuesday),
        isFalse,
      );
    });

    test('« Libres » ne compte que ce qu’un capteur voit', () {
      final live = _spot(
        const {'fee': 'yes'},
        regime: ParkingRegime.payant,
        source: LosAngeles().source,
        occupancyAsOf: _tuesday,
        spaces: const [
          CurbSpace(id: 'a', position: LatLng(34, -118), isVacant: true),
          CurbSpace(id: 'b', position: LatLng(34, -118), isVacant: false),
          CurbSpace(id: 'c', position: LatLng(34, -118)),
        ],
      );
      expect(curbSpotFiltersFor(TariffVehicle.car, spots: [live]), [
        CurbSpotFilter.all,
        CurbSpotFilter.vacant,
        CurbSpotFilter.free,
        CurbSpotFilter.paid,
      ]);
      expect(curbSpotMatches(live, CurbSpotFilter.vacant, _tuesday), isTrue);
      expect(
        curbSpotMatches(spots[1], CurbSpotFilter.vacant, _tuesday),
        isFalse,
      );
      expect(curbOccupancy(live, _tuesday), (vacant: 1, monitored: 2));
      // Un relevé de plus d'un quart d'heure ne dit plus rien.
      expect(
        curbOccupancy(live, _tuesday.add(const Duration(minutes: 16))),
        isNull,
      );
    });
  });

  test('tarif de la source : unités traduites, montants intacts', () {
    expect(chargeLabel('3 EUR/hour'), '3\u00A0€/h');
    expect(chargeLabel('2.50 EUR per hour'), '2,50\u00A0€/h');
    expect(chargeLabel('1.20 EUR/30 minutes'), '1,20\u00A0€ les 30\u00A0min');
    expect(
      chargeLabel('4 EUR/hour; 20 EUR/day'),
      '4\u00A0€/h · 20\u00A0€/jour',
    );
    expect(chargeLabel(r'$1.00 - $6.00 /h'), '1\u00A0\$ à 6\u00A0\$/h');
    expect(chargeLabel(r'$1.50 - $7.00 /h'), '1,50\u00A0\$ à 7\u00A0\$/h');
    expect(chargeLabel('£4.90/hour'), '4,90\u00A0£/h');
    expect(
      chargeLabel('7 GBP/hour; 42 GBP/day'),
      '7\u00A0£/h · 42\u00A0£/jour',
    );
    expect(chargeLabel('GBP 2.50 - 4.00/hour'), '2,50\u00A0£ à 4/h');
    expect(chargeLabel('1.200 KRW/hour'), '1.200\u00A0₩/h');
    expect(chargeLabel('300 JPY/20 min'), '300\u00A0¥ les 20\u00A0min');
    // « $ » ne dirait pas lequel.
    expect(chargeLabel('6 AUD/hour'), '6\u00A0AUD/h');
    expect(chargeLabel(r'HK$25/hour'), '25\u00A0HK\$/h');
    expect(chargeLabel(r'US$4/hour'), '4\u00A0\$/h');
    expect(chargeLabel('Tarif au kiosque'), 'Tarif au kiosque');
  });

  group('fiche hors de Paris', () {
    Future<void> pump(
      WidgetTester tester,
      ParkingSpot spot, {
      double textScale = 1,
    }) async {
      const size = Size(390, 844);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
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
                now: _tuesday,
                onGo: () {},
                onPay: () {},
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('côté de la rue, places estimées, source à vérifier', (
      tester,
    ) async {
      await pump(
        tester,
        _spot(const {
          'fee:conditional':
              'yes @ (Mo-Sa 09:00-22:00); no @ (stay < 5\u00A0min)',
          'zone': '29',
        }),
      );
      expect(find.text('Naunynstraße · côté sud'), findsOneWidget);
      expect(find.text('Environ 12 places · en créneau'), findsOneWidget);
      expect(find.text('Zone de stationnement 29.'), findsOneWidget);
      expect(
        find.textContaining('Règle d’origine\u00A0: yes @ (Mo-Sa 09:00-22:00)'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Contributeurs d’OpenStreetMap · à vérifier sur les panneaux',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Paris'), findsNothing);
      expect(find.textContaining('€'), findsNothing);
      expect(find.text('Y aller'), findsOneWidget);
      // Le paiement en ligne de l'app est celui de Paris.
      expect(find.text('Payer'), findsNothing);
    });

    testWidgets('place interdite : pas de « Y aller »', (tester) async {
      await pump(
        tester,
        _spot(const {
          'restriction:conditional': 'no_parking @ (Mo-Fr 07:00-18:00)',
        }),
      );
      expect(
        find.text('Stationnement interdit jusqu’à 18\u00A0h'),
        findsOneWidget,
      );
      expect(find.text('Y aller'), findsNothing);
    });

    testWidgets('capteurs : places libres et âge du relevé', (tester) async {
      await pump(
        tester,
        _spot(
          const {'fee': 'yes', 'charge': r'$2.00 /h', 'maxstay': '2HR'},
          regime: ParkingRegime.payant,
          source: LosAngeles().source,
          zone: 'America/Los_Angeles',
          capacity: 3,
          occupancyAsOf: _tuesday.subtract(const Duration(minutes: 2)),
          spaces: const [
            CurbSpace(id: 'a', position: LatLng(34, -118), isVacant: true),
            CurbSpace(id: 'b', position: LatLng(34, -118), isVacant: false),
            CurbSpace(id: 'c', position: LatLng(34, -118)),
          ],
        ),
        textScale: 1.6,
      );
      expect(
        find.text(
          '1 place libre sur 2 équipées d’un capteur · il y a 2\u00A0min',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('Payant · 2\u00A0\$/h'), findsOneWidget);
      expect(find.text('2\u00A0h au plus.'), findsOneWidget);
      expect(
        find.text(
          'Non publié par LADOT, à lire sur les panneaux\u00A0: les heures '
          'payantes et les jours de nettoyage.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'LADOT · la signalisation sur place prévaut',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('pastille : en toutes lettres hors zone euro, libres si '
        'capteur', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ParkRadarTheme.light,
          home: const Scaffold(
            body: Column(
              children: [
                ParkSpotBadge(
                  kind: CurbSpotKind.paid,
                  access: CurbSpotAccess.paid,
                  places: 8,
                  inEuros: false,
                ),
                ParkSpotBadge(
                  kind: CurbSpotKind.allowed,
                  access: CurbSpotAccess.allowed,
                  places: 5,
                  inEuros: false,
                ),
                ParkSpotBadge(
                  kind: CurbSpotKind.paid,
                  access: CurbSpotAccess.paid,
                  places: 6,
                  vacantPlaces: 2,
                  inEuros: false,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Payant'), findsOneWidget);
      expect(find.text('×8'), findsOneWidget);
      expect(find.text('P'), findsOneWidget);
      expect(find.text('2 libres'), findsOneWidget);
      expect(find.text('×6'), findsNothing);
      expect(find.text('€'), findsNothing);
    });
  });
}
