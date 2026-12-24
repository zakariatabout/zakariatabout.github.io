import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/controllers/destination_view.dart';
import 'package:parking_app/controllers/parking_map_controller.dart';
import 'package:parking_app/controllers/stay_options.dart';
import 'package:parking_app/l10n/l10n.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/charge_label.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/stay_price.dart';
import 'package:parking_app/widgets/park_stay_sheet.dart';

import 'support/osm.dart';
import 'support/world.dart';

/// Un jour de juillet 2026, à l'heure du lieu ; le 13 est un lundi.
DateTime _july(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 7, day, hour, minute);

Duration _hours(int hours) => Duration(hours: hours);

/// Zone 1 de Paris : 6 € l'heure, puis de plus en plus cher.
const _tariff = StreetParkingTariff(
  zone: '1',
  hourlyCarWeekday: [6, 6, 12, 12, 18, 21],
  hourlyCarSaturday: [5, 5, 5, 5, 5, 5],
  hourlyMotorbikeWeekday: [3, 3, 6, 6, 9, 10.5],
);

ParkingSpot _paris(String regpri, String regpar) => ParkingSpot(
  regime: ParkingRegime.payant,
  points: const [LatLng(48.853, 2.369)],
  primaryRegime: regpri,
  detailedRegime: regpar,
  arrondissement: 11,
);

final _parisPaid = _paris('PAYANT MIXTE', 'Mixte');

/// « 18 € », « gratuit », « 6 h au plus », ou null.
String? _said(StreetStay? stay) => switch (stay) {
  null => null,
  StreetStay(:final price?) => price.label.replaceAll('\u00A0', ' '),
  StreetStay(:final longest) => '${longest!.inMinutes} min au plus',
};

ParkingSpot _curb(
  List<CurbTerm> terms, {
  CurbTerm otherwise = const CurbTerm.free(),
  bool isPriceOnly = false,
  List<String> rawRules = const [],
  ParkingRegime regime = ParkingRegime.payant,
}) => ParkingSpot(
  origin: StreetRulesOrigin.city,
  regime: regime,
  points: const [LatLng(37.77, -122.42)],
  rules: CurbRules.of(
    terms,
    otherwise: otherwise,
    isPriceOnly: isPriceOnly,
    rawRules: rawRules,
  ),
);

ParkingGarage _garage(
  String name, {
  LatLng around = berlin,
  double meters = 200,
  List<GarageRate> rates = const [],
  String? charge,
  String? hours,
  bool isPublic = true,
}) => ParkingGarage(
  id: name,
  name: name,
  position: LatLng(around.latitude + meters / 111195, around.longitude),
  isPublic: isPublic,
  carRates: rates,
  chargeLabel: charge,
  hoursLabel: hours,
  source: GarageSource.openStreetMap,
);

void main() {
  test('un tarif ne se calcule que s’il est sans ambiguïté', () {
    ({double amount, String currency, int minutes})? rate(String raw) =>
        switch (timedRate(raw)) {
          final rate? => (
            amount: rate.amount,
            currency: rate.currency,
            minutes: rate.minutes,
          ),
          null => null,
        };
    expect(rate(r'$1.50 /h'), (amount: 1.5, currency: r'$', minutes: 60));
    expect(rate(r'US$2/hour'), (amount: 2.0, currency: r'$', minutes: 60));
    expect(rate('0.85 EUR/15 min'), (amount: 0.85, currency: '€', minutes: 15));
    expect(rate('1,20 € per 30 minutes'), (
      amount: 1.2,
      currency: '€',
      minutes: 30,
    ));
    expect(rate(r'HK$4 /15 min'), (amount: 4.0, currency: r'HK$', minutes: 15));
    expect(rate('60 CZK/hour')!.currency, 'CZK');
    for (final raw in [
      r'$1.50 - $2.50 /h',
      '2 EUR/hour;10 EUR/day',
      '10 EUR/day',
      '3 EUR',
      '3/hour',
      '0 EUR/hour',
      'EUR 3 EUR/hour',
      '€3 for the first hour',
      '2 EUR/hour; 10 EUR/day',
      '2 EUR/hour; max 1 day',
    ]) {
      expect(rate(raw), isNull, reason: raw);
    }
  });

  group('un tarif que la ville infléchit', () {
    double? cost(String raw, int minutes) => timedRate(raw)!.priceOf(minutes);

    test('plafonné : jamais plus que le plafond', () {
      const raw = r'$1.75 /h; max $13.75';
      expect(cost(raw, 120), 3.5);
      expect(cost(raw, 480), 13.75);
      expect(chargeLabel(raw), '1,75\u00A0\$/h');
      expect(chargeNote(raw), '13,75\u00A0\$ au plus');
    });

    test('par paliers : le prix publié, et rien entre deux', () {
      // Faubourgs de Toulouse : la troisième heure coûte deux fois plus.
      const raw =
          '€1.00 /h; 1 h €1.00; 2 h €2.00; 3 h €4.00; 4 h €6.00; max €30.00';
      expect(cost(raw, 30), 0.5);
      expect(cost(raw, 90), 1.5);
      expect(cost(raw, 120), 2);
      expect(cost(raw, 150), isNull);
      expect(cost(raw, 180), 4);
      expect(cost(raw, 240), 6);
      expect(cost(raw, 270), isNull, reason: 'jusqu’à 30 € : rien de sûr');
      expect(chargeLabel(raw), '1\u00A0€/h');
      expect(
        chargeNote(raw),
        '1\u00A0h\u00A0: 1\u00A0€, 2\u00A0h\u00A0: 2\u00A0€, '
        '3\u00A0h\u00A0: 4\u00A0€, 4\u00A0h\u00A0: 6\u00A0€, '
        '30\u00A0€ au plus',
      );
    });

    test(
      'des minutes gratuites : elles, ou les durées que la ville tarife',
      () {
        const shops = '€1.00 /h; 30 minutes free; 1 h €1.00; 2 h €2.00';
        expect(cost(shops, 30), 0);
        expect(cost(shops, 45), isNull);
        expect(cost(shops, 120), 2);
        const brisbane = r'A$4.50 /h; 15 minutes free; max A$18.25';
        expect(cost(brisbane, 15), 0);
        expect(cost(brisbane, 120), isNull);
        expect(
          chargeNote(brisbane),
          '15\u00A0min gratuites, 18,25\u00A0A\$ au plus',
        );
      },
    );

    test('la rue de Toulouse, une, deux et quatre heures', () {
      final suburb = _curb([
        const CurbTerm.free(),
        const CurbTerm.paid(
          price:
              '€1.00 /h; 1 h €1.00; 2 h €2.00; 3 h €4.00; 4 h €6.00; '
              'max €30.00',
          stay: '300 minutes',
        ).during('Mo-Sa 09:00-19:00'),
      ]);
      String? price(int hour, int stay) => streetStay(
        suburb,
        DateTime.utc(2026, 12, 22, hour),
        Duration(hours: stay),
      )?.price?.label;
      expect(price(10, 1), '1\u00A0€');
      expect(price(10, 2), '2\u00A0€');
      expect(price(10, 4), '6\u00A0€');
      // Payant de 16 h 30 à 19 h : deux heures et demie, entre deux paliers.
      expect(
        streetStay(
          suburb,
          DateTime.utc(2026, 12, 22, 16, 30),
          const Duration(hours: 4),
        ),
        isNull,
      );
      expect(price(18, 2), '1\u00A0€');
    });

    test('une même grille compte toutes ses heures ensemble', () {
      const price = '€1.00 /h; 1 h €1.00; 2 h €2.00; 3 h €4.00';
      final split = _curb([
        const CurbTerm.free(),
        const CurbTerm.paid(price: price, when: 'Mo-Sa 09:00-12:00'),
        const CurbTerm.paid(price: price, when: 'Mo-Sa 14:00-19:00'),
        const CurbTerm.reserved('loading_only', when: 'Mo-Sa 07:00-09:00'),
      ]);
      // Une heure avant midi, deux après quatorze heures : la troisième heure.
      expect(
        streetStay(
          split,
          _july(13, 11),
          const Duration(hours: 5),
        )!.price!.label,
        '4\u00A0€',
      );
    });

    test('un parking au prix plafonné', () {
      final garage = _garage('Capped', charge: '2 EUR/hour; max 12 EUR');
      expect(
        garageStay(garage, null, const Duration(hours: 8))!.label,
        '12\u00A0€',
      );
    });
  });

  group('Paris', () {
    String? paris(
      DateTime wall,
      int hours, {
      ParkingSpot? spot,
      TariffVehicle vehicle = TariffVehicle.car,
      bool hasDisabledPermit = false,
      Iterable<StreetParkingTariff> tariffs = const [_tariff],
    }) => _said(
      streetStay(
        spot ?? _parisPaid,
        wall,
        _hours(hours),
        tariffs: tariffs,
        vehicle: vehicle,
        hasDisabledPermit: hasDisabledPermit,
      ),
    );

    test('chaque heure entamée au prix de son rang', () {
      expect(paris(_july(13, 10), 1), '6 €');
      expect(paris(_july(13, 10), 2), '12 €');
      expect(paris(_july(13, 10), 4), '36 €');
      expect(paris(_july(13, 10), 2, vehicle: TariffVehicle.motorbike), '6 €');
      expect(paris(_july(18, 10), 2), '10 €', reason: 'le samedi');
    });

    test('la nuit, le dimanche et les jours fériés sont gratuits', () {
      expect(paris(_july(13, 19), 2), '6 €', reason: 'payant jusqu’à 20 h');
      expect(paris(_july(13, 20), 8), 'Gratuit');
      expect(paris(_july(13, 8), 2), '6 €', reason: 'payant dès 9 h');
      expect(paris(_july(12, 10), 4), 'Gratuit');
      expect(paris(_july(14, 10), 4), 'Gratuit');
    });

    test('six heures payantes au plus pour un visiteur', () {
      expect(paris(_july(13, 9), 8), '360 min au plus');
      // De 7 h 30 à 15 h : l'heure et demie gratuite s'ajoute.
      expect(paris(_july(13, 7, 30), 8), '450 min au plus');
      expect(paris(_july(13, 14), 8), '75 €', reason: '6 h payantes, pas 8');
    });

    test('ce qu’on ne sait pas n’entre pas dans la comparaison', () {
      expect(paris(_july(13, 10), 2, tariffs: const []), isNull);
      expect(
        paris(_july(13, 10), 2, spot: _paris('LIVRAISON', 'Livraison')),
        isNull,
      );
      expect(paris(_july(13, 10), 2, spot: _paris('GIG', 'GIG-GIC')), isNull);
      expect(paris(_july(13, 10), 2, hasDisabledPermit: true), 'Gratuit');
    });
  });

  group('ailleurs', () {
    final meter = _curb([
      const CurbTerm.paid(
        when: 'Mo-Sa 09:00-18:00',
        price: r'$3.50 /h',
        stay: '2 hours',
      ),
    ]);
    String? said(ParkingSpot spot, DateTime wall, int hours) =>
        _said(streetStay(spot, wall, _hours(hours)));

    test('le parcmètre se paie au temps passé, puis la rue est gratuite', () {
      expect(said(meter, _july(13, 10), 1), r'3,50 $');
      expect(said(meter, _july(13, 10), 2), r'7 $');
      expect(said(meter, _july(13, 17), 4), r'3,50 $');
      expect(said(meter, _july(13, 17, 30), 1), r'1,75 $');
      expect(said(meter, _july(12, 10), 8), 'Gratuit');
    });

    test('la durée limitée compte du moment où elle s’applique', () {
      expect(said(meter, _july(13, 10), 4), '120 min au plus');
      expect(said(meter, _july(13, 8), 4), '180 min au plus');
      expect(said(meter, _july(13, 7), 4), isNot(contains('au plus')));
    });

    test('une interdiction arrête le séjour', () {
      final rush = _curb([
        const CurbTerm.paid(when: 'Mo-Fr 09:00-16:00', price: r'$2.00 /h'),
        const CurbTerm.forbidden(when: 'Mo-Fr 16:00-18:00'),
      ]);
      expect(said(rush, _july(13, 13), 2), r'4 $');
      expect(said(rush, _july(13, 13), 4), '180 min au plus');
      expect(said(rush, _july(13, 15, 45), 1), isNull, reason: 'un quart d’h');
      expect(said(rush, _july(13, 16), 1), isNull);
    });

    test('rien n’est deviné', () {
      CurbTerm paid(String? price) => CurbTerm.paid(price: price);
      expect(said(_curb([paid(null)]), _july(13, 10), 1), isNull);
      expect(
        said(_curb([paid(r'$1.50 - $2.50 /h')]), _july(13, 10), 1),
        isNull,
      );
      expect(said(_curb([const CurbTerm.allowed()]), _july(13, 10), 1), isNull);
      // Deux monnaies sur un même trottoir : une erreur de la source.
      final mixed = _curb([
        const CurbTerm.paid(when: 'Mo-Fr 09:00-11:00', price: r'$2.00 /h'),
        const CurbTerm.paid(when: 'Mo-Fr 11:00-18:00', price: '2.00 EUR /h'),
      ]);
      expect(said(mixed, _july(13, 10), 1), r'2 $');
      expect(said(mixed, _july(13, 10), 2), isNull);
      expect(
        said(_curb(const [], regime: ParkingRegime.handicap), _july(13, 10), 1),
        isNull,
      );
    });

    test('une durée ou un tarif illisible : rien', () {
      String? price(CurbRules rules) => said(
        ParkingSpot(
          origin: StreetRulesOrigin.city,
          regime: ParkingRegime.payant,
          points: const [LatLng(37.77, -122.42)],
          rules: rules,
        ),
        _july(13, 10),
        1,
      );
      const fee = TimedValue(base: 'yes');
      expect(price(const CurbRules(fee: fee, charge: r'$2.00 /h')), r'2 $');
      for (final rules in [
        const CurbRules(
          fee: fee,
          charge: r'$2.00 /h',
          maxStay: TimedValue(base: 'see sign'),
        ),
        CurbRules(
          fee: fee,
          charge: r'$2.00 /h',
          maxStay: TimedValue.parse(null, '30 minutes @ (school days)'),
        ),
        CurbRules(
          fee: fee,
          charges: TimedValue.parse(r'$2.00 /h', r'$9.00 /h @ (event days)'),
        ),
      ]) {
        expect(price(rules), isNull, reason: '${rules.toJson()}');
      }
    });

    test('des parcmètres seuls ne promettent pas la gratuité', () {
      final metersOnly = _curb([
        const CurbTerm.paid(when: 'Mo-Sa 09:00-18:00', price: r'$3.00 /h'),
      ], isPriceOnly: true);
      expect(said(metersOnly, _july(13, 10), 1), r'3 $');
      expect(said(metersOnly, _july(13, 20), 1), isNull);
    });
  });

  group('au parking', () {
    String? cost(ParkingGarage garage, DateTime wall, int hours) => garageStay(
      garage,
      wall,
      _hours(hours),
    )?.label.replaceAll('\u00A0', ' ');

    test('le palier publié qui couvre le séjour', () {
      final garage = _garage(
        'Bastille',
        rates: const [
          GarageRate(Duration(hours: 1), 4),
          GarageRate(Duration(hours: 2), 8),
          GarageRate(Duration(hours: 24), 30),
        ],
      );
      expect(cost(garage, _july(13, 10), 2), '8 €');
      expect(cost(garage, _july(13, 10), 4), '30 €', reason: 'palier suivant');
    });

    test('un tarif à l’heure, toute heure entamée due', () {
      final garage = _garage('Hof', charge: '2.50 EUR/hour');
      expect(cost(garage, _july(13, 10), 4), '10 €');
      expect(
        garageStay(garage, _july(13, 10), const Duration(minutes: 90))!.amount,
        5,
      );
      expect(
        cost(_garage('Hof', charge: '15 EUR/day'), _july(13, 10), 1),
        null,
      );
      expect(cost(_garage('Hof'), _july(13, 10), 1), null);
    });

    test('fermé avant la fin, il garderait la voiture', () {
      final garage = _garage(
        'Markt',
        charge: '2 EUR/hour',
        hours: 'Mo-Sa 07:00-20:00',
      );
      expect(cost(garage, _july(13, 17), 2), '4 €');
      expect(cost(garage, _july(13, 17), 4), null);
      expect(cost(garage, _july(12, 10), 1), null);
    });
  });

  group('Berlin, vraies rues', () {
    Future<StayOptions?> options(
      List<ParkingGarage> garages, {
      Duration stay = StayOptions.usual,
    }) async {
      final map = recordedCity(
        recordedArea('berlin', berlin),
        insights: (_) async => CityInsights(garages: garages),
      );
      addTearDown(map.dispose);
      await map.selectDestination(at('Kreuzberg, Berlin', berlin));
      expect(map.state.phase, isNot(ParkingMapPhase.idle));
      return DestinationView.of(map.state, now: now, stay: stay).stay;
    }

    test('le moins cher d’abord, et à prix égal le plus proche', () async {
      final found = (await options([
        _garage('Loin', charge: '1 EUR/hour', meters: 600),
        _garage('Près', charge: '1 EUR/hour', meters: 300),
        _garage('Cher', charge: '9 EUR/hour', meters: 50),
        _garage('Trop loin', charge: '0.10 EUR/hour', meters: 900),
        _garage('Privé', charge: '0.10 EUR/hour', isPublic: false),
      ]))!;
      expect(found.garage!.summary.garage.name, 'Près');
      expect(found.garage!.price.amount, 2);
      final street = found.street!;
      expect(street.price.currency, anyOf('€', null));
      expect(
        found.isStreetCheaper,
        street.price.amount == 2 ? isNull : street.price.amount < 2,
      );
    });

    test('deux monnaies ne se comparent pas', () {
      const options = StayOptions(stay: StayOptions.usual, garage: null);
      expect(options.isStreetCheaper, isNull);
      expect(
        const StayPrice(3, '€').isComparableTo(const StayPrice(2, r'$')),
        isFalse,
      );
      expect(StayPrice.free.isComparableTo(const StayPrice(2, r'$')), isTrue);
    });
  });

  test('la réponse tient en une ligne, le moins cher d’abord', () async {
    final spot = _curb(const []);
    final summary = DestinationView.of(
      const ParkingMapState(),
      now: now,
    ).garages;
    expect(summary, isEmpty);
    String line(StayPrice? street, {Duration? limit}) => stayLine(
      StayOptions(
        stay: StayOptions.usual,
        street: street == null
            ? null
            : (spot: spot, distanceMeters: 80, price: street),
        streetLimit: limit,
      ),
    ).replaceAll('\u00A0', ' ');
    expect(line(const StayPrice(12, '€')), '2 h : rue 12 €');
    expect(line(StayPrice.free), '2 h : rue gratuite');
    expect(
      line(null, limit: const Duration(minutes: 90)),
      '2 h : rue 1 h 30 au plus',
    );
    expect(appLanguage, AppLanguage.french);
  });
}
