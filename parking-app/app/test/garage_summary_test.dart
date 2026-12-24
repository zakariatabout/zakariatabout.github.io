import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/l10n/l10n.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/services/garage_summary.dart';

const _destination = LatLng(48.8566, 2.3522);

/// Mardi 22 décembre 2026, 15 h UTC.
final _now = DateTime.utc(2026, 12, 22, 15);

/// Parking à [meters] mètres environ au nord de la destination.
ParkingGarage _garage({
  String name = 'Parking Test',
  double meters = 100,
  bool isPublic = true,
  bool isFree = false,
  bool isSubscribersOnly = false,
  bool isCustomersOnly = false,
  double? price1h,
  bool? hasFee,
  String? charge,
  String? hours,
  LiveOccupancy? live,
  GarageKind? kind,
  int? totalSpaces,
  int? bikeSpaces,
}) => ParkingGarage(
  id: name,
  name: name,
  position: LatLng(_destination.latitude + meters / 111195, 2.3522),
  isPublic: isPublic,
  isFree: isFree,
  isSubscribersOnly: isSubscribersOnly,
  isCustomersOnly: isCustomersOnly,
  price1h: price1h,
  hasFee: hasFee,
  chargeLabel: charge,
  hoursLabel: hours,
  live: live,
  kind: kind,
  totalSpaces: totalSpaces,
  bikeSpaces: bikeSpaces,
);

LiveOccupancy _live({
  int? free,
  bool isFull = false,
  bool isClosed = false,
  Duration age = const Duration(minutes: 2),
}) => LiveOccupancy(
  asOf: _now.subtract(age),
  provider: 'Nantes Métropole',
  freeSpaces: free,
  isFull: isFull,
  isClosed: isClosed,
);

GarageSummary _summary(
  ParkingGarage garage, {
  DateTime? wall,
  bool isLater = false,
}) => GarageSummary.of(
  garage,
  destination: _destination,
  now: _now,
  wall: wall,
  isLater: isLater,
);

void main() {
  test('montants à la française, sans décimales inutiles', () {
    expect(formatEuros(6), '6\u00A0€');
    expect(formatEuros(4.4), '4,40\u00A0€');
    expect(formatEuros(3.999), '4\u00A0€');
    expect(formatEuros(0.75), '0,75\u00A0€');
  });

  test('âge d’un relevé en direct', () {
    expect(
      liveAgeLabel(_now.subtract(const Duration(seconds: 40)), _now),
      'à l’instant',
    );
    // Horloge du téléphone un peu en retard sur la source.
    expect(
      liveAgeLabel(_now.add(const Duration(seconds: 90)), _now),
      'à l’instant',
    );
    expect(
      liveAgeLabel(_now.subtract(const Duration(minutes: 7)), _now),
      'il y a 7\u00A0min',
    );
  });

  group('peut-on y entrer ?', () {
    test('places libres publiées en direct', () {
      final summary = _summary(_garage(live: _live(free: 132)));
      expect(summary.state, GarageState.usable);
      expect(summary.availability, '132 places libres');
      expect(
        _summary(_garage(live: _live(free: 1))).availability,
        contains('1 place libre'),
      );
    });

    test('complet ou zéro place : complet', () {
      for (final live in [_live(isFull: true), _live(free: 0)]) {
        final summary = _summary(_garage(live: live));
        expect(summary.state, GarageState.full);
        expect(summary.isUsable, isFalse);
        expect(summary.availability, 'Complet');
      }
    });

    test('fermé d’après la source, ou d’après ses horaires', () {
      final live = _summary(_garage(live: _live(isClosed: true)));
      expect(live.state, GarageState.closed);
      expect(live.availability, 'Fermé');

      final garage = _garage(hours: 'Mo-Sa 07:00-20:00');
      final evening = _summary(garage, wall: DateTime(2026, 12, 22, 22));
      expect(evening.state, GarageState.closed);
      expect(evening.availability, 'Fermé à cette heure');
      final noon = _summary(garage, wall: DateTime(2026, 12, 22, 12));
      expect(noon.state, GarageState.usable);
      expect(noon.availability, isNull);
      // Heure du lieu inconnue : on ne prétend pas qu'il est fermé.
      expect(_summary(garage).state, GarageState.usable);
    });

    test('un parking qui publie des places est ouvert, malgré des horaires '
        'saisis à la main', () {
      final summary = _summary(
        _garage(hours: 'Mo-Sa 07:00-20:00', live: _live(free: 40)),
        wall: DateTime(2026, 12, 22, 22),
      );
      expect(summary.state, GarageState.usable);
      expect(summary.availability, '40 places libres');
    });

    test('un relevé trop vieux ne dit plus rien', () {
      final summary = _summary(
        _garage(live: _live(isFull: true, age: const Duration(minutes: 40))),
      );
      expect(summary.state, GarageState.usable);
      expect(summary.liveAsOf, isNull);
      expect(summary.availability, isNull);
    });

    test('arrivée plus tard : le direct est ignoré, pas les horaires', () {
      final garage = _garage(
        hours: 'Mo-Sa 07:00-20:00',
        live: _live(isFull: true),
      );
      final later = _summary(
        garage,
        wall: DateTime(2026, 12, 22, 18),
        isLater: true,
      );
      expect(later.state, GarageState.usable);
      expect(later.freeSpaces, isNull);
      final night = _summary(
        garage,
        wall: DateTime(2026, 12, 22, 23),
        isLater: true,
      );
      expect(night.state, GarageState.closed);
    });

    test('abonnés ou clients seulement, quoi que dise le direct', () {
      final subscribers = _summary(
        _garage(isSubscribersOnly: true, live: _live(free: 50)),
      );
      expect(subscribers.state, GarageState.restricted);
      expect(subscribers.availability, 'Abonnés uniquement');
      expect(
        _summary(_garage(isCustomersOnly: true)).availability,
        'Réservé aux clients',
      );
    });

    test('ouvert, sans nombre de places', () {
      expect(_summary(_garage(live: _live())).availability, 'Ouvert');
    });
  });

  test('prix : la grille, puis le tarif de la source, puis « payant »', () {
    expect(_summary(_garage(price1h: 4.4)).price, '4,40\u00A0€/h');
    expect(
      _summary(_garage(charge: '3 EUR/hour', hasFee: true)).price,
      '3\u00A0€/h',
    );
    expect(_summary(_garage(hasFee: true)).price, 'Payant');
    expect(_summary(_garage()).price, isNull);
    // La Ville le déclare gratuit ; un contributeur, lui, n'engage à rien.
    final city = _summary(_garage(isFree: true));
    expect(city.price, 'Gratuit');
    expect(city.isFree, isTrue);
    final contributor = _summary(_garage(hasFee: false));
    expect(contributor.price, 'Indiqué gratuit');
    expect(contributor.isFree, isFalse);
  });

  test('où sont les places', () {
    expect(
      _summary(_garage(kind: GarageKind.underground)).kindLabel,
      'souterrain',
    );
    expect(
      _summary(_garage(kind: GarageKind.multiStorey)).kindLabel,
      'à étages',
    );
    expect(_summary(_garage()).kindLabel, isNull);
  });

  test('liste : ouverts d’abord, du plus proche au plus éloigné', () {
    final insights = CityInsights(
      garages: [
        _garage(name: 'réservé', meters: 20, isSubscribersOnly: true),
        _garage(name: 'complet', meters: 40, live: _live(isFull: true)),
        _garage(name: 'loin', meters: 600),
        _garage(name: 'proche', meters: 200),
        // Accès non précisé : à peine plus près, il passe derrière…
        _garage(name: 'incertain', meters: 120, isPublic: false),
        // … beaucoup plus près, il reste devant.
        _garage(name: 'au pied', meters: 10, isPublic: false),
        // Une vélostation n'accueille pas de voiture.
        _garage(name: 'vélos', meters: 5, totalSpaces: 0, bikeSpaces: 80),
      ],
    );
    expect(
      [
        for (final summary in garageOptions(insights, _destination, now: _now))
          summary.garage.name,
      ],
      ['au pied', 'proche', 'incertain', 'loin', 'complet', 'réservé'],
    );
  });

  test('horaires lisibles, ceux de la Ville compris', () {
    String? label(String? hours) => garageHoursLabel(_garage(hours: hours));
    expect(label('24h / 24'), '24\u00A0h/24');
    expect(label('07h / 23h'), '7\u00A0h–23\u00A0h');
    expect(label('Mo-Sa 07:00-20:00'), 'lun.–sam. 7\u00A0h–20\u00A0h');
    // Incompris : recopié plutôt que deviné.
    expect(label('sur demande'), 'sur demande');
    expect(label('  '), isNull);
    expect(label(null), isNull);
  });

  test('« Aller à… » suit le nom du parking', () {
    String go(String name) => goToGarageLabel(_garage(name: name));
    expect(go('Star Ferry'), 'Aller à Star Ferry');
    expect(go('Parking Hector Malot'), 'Aller au parking Hector Malot');
    expect(go('Parking'), 'Aller au parking');
    expect(go('Parc relais Gare de Pantin'), startsWith('Aller au parc '));
    // « Parkhaus » n'est pas « parking ».
    expect(go('Parkhaus Mitte'), 'Aller à Parkhaus Mitte');
    expect(go('Parking · Cat Street'), 'Aller au parking, Cat Street');
  });

  test('sans nom publié, on va « au parking », et sa rue le situe', () {
    String go({String? operator, String? street, GarageKind? kind}) =>
        goToGarageLabel(
          ParkingGarage(
            id: 'x',
            name: null,
            description: GarageDescription(
              operator: operator,
              street: street,
              kind: kind,
            ),
            position: const LatLng(45.46, 9.18),
          ),
        );
    expect(go(kind: GarageKind.surface), 'Aller au parking');
    expect(go(street: 'Via Arena'), 'Aller au parking, Via Arena');
    expect(go(operator: 'Indigo'), 'Aller au parking Indigo');
    useLanguage(AppLanguage.italian);
    expect(go(kind: GarageKind.surface), 'Vai al parcheggio');
    expect(go(street: 'Via Arena'), 'Vai al parcheggio, Via Arena');
    useLanguage(AppLanguage.english);
    expect(
      go(street: 'East 11th Street'),
      'Go to the garage on East 11th Street',
    );
  });

  test(
    'sur un bouton, un nom interminable laisse la place à « conseillé »',
    () {
      String button(String name) => goToGarageButton(_garage(name: name));
      expect(button('Star Ferry'), 'Aller à Star Ferry');
      expect(button('Parking Hector Malot'), 'Aller au parking Hector Malot');
      expect(
        button('Multistorey car park Oxford Street West · Bryanston Street'),
        'Aller au parking conseillé',
      );
      // Un accès inconnu ne se conseille pas.
      expect(
        goToGarageButton(
          _garage(
            name: 'Parking · Rue Abou Al Mouataz Al Falaki',
            isPublic: false,
          ),
        ),
        'Aller au parking voisin',
      );
    },
  );

  test('nom dit seul : « parking » une seule fois', () {
    String spoken(String name) => spokenGarageName(_garage(name: name));
    expect(spoken('Star Ferry'), 'Parking Star Ferry');
    expect(spoken('Parking · Cat Street'), 'Parking · Cat Street');
    expect(spoken('Shibuya Flag Parking'), 'Shibuya Flag Parking');
    expect(spoken('Parkhaus Mitte'), 'Parkhaus Mitte');
    // Une enseigne n'est pas un nom commun.
    expect(spoken('Q-Park Marble Arch'), 'Parking Q-Park Marble Arch');
  });
}
