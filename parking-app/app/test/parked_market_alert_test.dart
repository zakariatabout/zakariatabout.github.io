import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/services/parking_reminder_service.dart';
import 'package:parking_app/services/parking_timer_store.dart';
import 'package:parking_app/widgets/park_parked_card.dart';

/// Carré d'environ 110 m de côté autour de (48.8550, 2.3700).
const _square = [
  [2.36925, 48.85450],
  [2.37075, 48.85450],
  [2.37075, 48.85550],
  [2.36925, 48.85550],
  [2.36925, 48.85450],
];

Map<String, dynamic> _record({Object? shape}) => {
  'id_marche': 14,
  'nom_court': 'BASTILLE',
  'nom_long': 'MARCHÉ BASTILLE',
  'jours_tenue': 'jeudi, dimanche',
  'lundi': 0,
  'mardi': 0,
  'mercredi': 0,
  'jeudi': 1,
  'vendredi': 0,
  'samedi': 0,
  'dimanche': 1,
  'h_deb_sem_1': '07:00',
  'h_fin_sem_1': '13:30',
  'h_deb_dim': '07:00',
  'h_fin_dim': '14:30',
  'geo_point_2d': {'lon': 2.3700, 'lat': 48.8550},
  'geo_shape': shape,
};

final _polygonShape = {
  'type': 'Feature',
  'geometry': {
    'type': 'Polygon',
    'coordinates': [_square],
  },
  'properties': <String, dynamic>{},
};

StreetMarket _market({Object? shape}) =>
    StreetMarket.fromRecord(_record(shape: shape ?? _polygonShape))!;

/// Mercredi 11 novembre 2026, 15 h à Paris (14 h UTC) : le marché du jeudi
/// est le lendemain matin.
final _wednesday = DateTime.utc(2026, 11, 11, 14);

Widget _host(Widget child) => MaterialApp(
  theme: ParkRadarTheme.light,
  // La fiche défile d'elle-même, son bouton reste en bas.
  home: Scaffold(body: child),
);

void main() {
  group('emprise d’un marché', () {
    test('Polygon et MultiPolygon sont lus, le reste est ignoré', () {
      expect(_market().footprint, hasLength(1));
      expect(_market().footprint.single, hasLength(5));

      final multi = _market(
        shape: {
          'type': 'MultiPolygon',
          'coordinates': [
            [_square],
            [
              [
                [2.3720, 48.8560],
                [2.3730, 48.8560],
                [2.3730, 48.8570],
                [2.3720, 48.8560],
              ],
            ],
          ],
        },
      );
      expect(multi.footprint, hasLength(2));

      // Sans forme, forme linéaire ou forme illisible : pas d'emprise.
      expect(StreetMarket.fromRecord(_record())!.footprint, isEmpty);
      expect(
        _market(
          shape: {
            'type': 'LineString',
            'coordinates': [
              [2.37, 48.85],
              [2.38, 48.86],
            ],
          },
        ).footprint,
        isEmpty,
      );
      expect(_market(shape: 'n’importe quoi').footprint, isEmpty);
      expect(
        _market(
          shape: {
            'type': 'Polygon',
            'coordinates': [
              [
                [2.37, 48.85],
                ['x', 'y'],
              ],
            ],
          },
        ).footprint,
        isEmpty,
        reason: 'moins de trois points valides',
      );
    });

    test('distance : 0 dedans, distance au bord dehors', () {
      final market = _market();
      expect(market.distanceToFootprint(const LatLng(48.8550, 2.3700)), 0);
      // 0,0005° de latitude au nord du bord nord ≈ 55,7 m.
      expect(
        market.distanceToFootprint(const LatLng(48.8560, 2.3700)),
        closeTo(55.7, 1),
      );
      // 0,001° de longitude à l'est du bord est ≈ 73 m à cette latitude.
      expect(
        market.distanceToFootprint(const LatLng(48.8550, 2.37175)),
        closeTo(73.2, 1.5),
      );
      // En diagonale d'un coin : plus loin que chaque écart pris seul.
      expect(
        market.distanceToFootprint(const LatLng(48.8560, 2.37175)),
        closeTo(92, 2),
      );
    });

    test('sans emprise publiée, la distance retombe sur le point central', () {
      final market = StreetMarket.fromRecord(_record())!;
      const car = LatLng(48.8560, 2.3700);
      expect(market.distanceToFootprint(car), market.distanceTo(car));
      expect(market.distanceToFootprint(car), closeTo(111, 2));
    });

    test('forme stockée : jours et horaires survivent, pas le contour', () {
      final market = _market();
      final restored = StreetMarket.fromJson(market.toJson())!;
      expect(restored.id, '14');
      expect(restored.name, 'MARCHÉ BASTILLE');
      expect(restored.weekdays, {DateTime.thursday, DateTime.sunday});
      expect(restored.weekdayHours!.label, '07:00 – 13:30');
      expect(restored.sundayHours!.label, '07:00 – 14:30');
      expect(restored.saturdayHours, isNull);
      expect(restored.footprint, isEmpty);
      expect(
        restored.nextSession(_wednesday)!.start,
        market.nextSession(_wednesday)!.start,
      );

      for (final broken in <Object?>[
        null,
        'texte',
        <String, dynamic>{},
        {'id': '1', 'name': 'x'},
        {
          'id': '1',
          'name': 'x',
          'position': [200, 2.3],
        },
      ]) {
        expect(StreetMarket.fromJson(broken), isNull, reason: '$broken');
      }
      // Horaires illisibles : le marché reste, sans créneau.
      final noHours = StreetMarket.fromJson({
        'id': '1',
        'name': 'x',
        'position': [48.85, 2.37],
        'weekdays': [4, 9, 'jeudi'],
        'weekdayHours': [800, 700],
      })!;
      expect(noHours.weekdays, {4});
      expect(noHours.weekdayHours, isNull);
    });
  });

  group('ParkedMarket.near', () {
    test(
      'garde les marchés à moins de 100\u00A0m, du plus proche au plus loin',
      () {
        final near = _market();
        final far = StreetMarket.fromRecord({
          ..._record(),
          'id_marche': 99,
          'geo_point_2d': {'lon': 2.40, 'lat': 48.87},
        })!;
        const onIt = LatLng(48.8550, 2.3700);
        final found = ParkedMarket.near(onIt, [far, near]);
        expect(found.single.market.id, '14');
        expect(found.single.distanceMeters, 0);
        expect(found.single.isOnFootprint, isTrue);

        const besideIt = LatLng(48.8560, 2.3700);
        final beside = ParkedMarket.near(besideIt, [near]).single;
        expect(beside.distanceMeters, closeTo(55.7, 1));
        expect(beside.isOnFootprint, isFalse);

        expect(
          ParkedMarket.near(const LatLng(48.8600, 2.3700), [near]),
          isEmpty,
        );
        expect(ParkedMarket.near(onIt, [near, near, near, near]), hasLength(3));
      },
    );

    test('forme stockée tolérante', () {
      final entry = ParkedMarket(market: _market(), distanceMeters: 41.6);
      final restored = ParkedMarket.fromJson(entry.toJson())!;
      expect(restored.distanceMeters, 42);
      expect(restored.market.id, '14');
      expect(ParkedMarket.fromJson({'market': 'x', 'distance': 3}), isNull);
      expect(
        ParkedMarket.fromJson({'market': _market().toJson(), 'distance': -1}),
        isNull,
      );
      expect(ParkedMarket.fromJson(null), isNull);
    });
  });

  group('ParkingTimer et marchés', () {
    test('les marchés et le rappel survivent à l’enregistrement', () {
      final alert = DateTime.utc(2026, 11, 11, 18);
      final timer = ParkingTimer(
        markets: [ParkedMarket(market: _market(), distanceMeters: 12)],
      ).withMarketAlert(alert).withNote('Niveau -1');
      expect(timer.isEmpty, isFalse);

      final restored = ParkingTimer.fromJson(timer.toJson());
      expect(restored.markets.single.market.name, 'MARCHÉ BASTILLE');
      expect(restored.markets.single.distanceMeters, 12);
      expect(restored.marketAlertAt, alert);
      expect(restored.note, 'Niveau -1');

      // Les autres réglages ne perdent pas les marchés.
      final moved = restored
          .withEnd(DateTime.utc(2026, 11, 11, 16))
          .withTariff(null)
          .withNote(null);
      expect(moved.markets, hasLength(1));
      expect(moved.marketAlertAt, alert);
      expect(moved.withMarketAlert(null).marketAlertAt, isNull);
    });

    test('données malformées : jamais d’exception', () {
      final restored = ParkingTimer.fromJson({
        'markets': [
          'x',
          {'market': 3},
          ParkedMarket(market: _market(), distanceMeters: 5).toJson(),
        ],
        'marketAlertAt': 12,
      });
      expect(restored.markets, hasLength(1));
      expect(restored.marketAlertAt, isNull);
      expect(ParkingTimer.fromJson({'markets': 'x'}).markets, isEmpty);
      expect(const ParkingTimer().markets, isEmpty);
    });
  });

  group('parkedMarketNotice', () {
    final onIt = [ParkedMarket(market: _market(), distanceMeters: 0)];
    final beside = [ParkedMarket(market: _market(), distanceMeters: 56)];

    test('veille du marché : urgent, rappel encore possible à 19\u00A0h', () {
      final notice = parkedMarketNotice(onIt, _wednesday)!;
      expect(notice.marketName, 'Marché Bastille');
      expect(
        notice.title,
        'Marché Bastille\u00A0: demain 7\u00A0h – 13\u00A0h\u00A030',
      );
      expect(notice.detail, contains('sur l’emprise publiée'));
      expect(notice.detail, contains('fiez-vous aux panneaux'));
      expect(notice.urgent, isTrue);
      // Jeudi 12 novembre 7 h à Paris = 6 h UTC.
      expect(
        notice.sessionStart.isAtSameMomentAs(DateTime.utc(2026, 11, 12, 6)),
        isTrue,
      );
      // Mercredi 19 h à Paris = 18 h UTC.
      expect(
        notice.alertAt!.isAtSameMomentAs(DateTime.utc(2026, 11, 11, 18)),
        isTrue,
      );
    });

    test('à côté de l’emprise : distance arrondie à 10\u00A0m', () {
      final notice = parkedMarketNotice(beside, _wednesday)!;
      expect(notice.detail, contains('à environ 60\u00A0m de votre voiture'));
    });

    test('plusieurs jours avant : informatif, rappel la veille', () {
      // Lundi 9 novembre 2026, 10 h à Paris.
      final monday = DateTime.utc(2026, 11, 9, 9);
      final notice = parkedMarketNotice(onIt, monday)!;
      expect(
        notice.title,
        'Marché Bastille\u00A0: jeudi 7\u00A0h – 13\u00A0h\u00A030',
      );
      expect(notice.urgent, isFalse);
      expect(
        notice.alertAt!.isAtSameMomentAs(DateTime.utc(2026, 11, 11, 18)),
        isTrue,
      );
    });

    test('la veille après 19\u00A0h : plus de rappel à proposer', () {
      // Mercredi 21 h à Paris.
      final evening = DateTime.utc(2026, 11, 11, 20);
      final notice = parkedMarketNotice(onIt, evening)!;
      expect(notice.urgent, isTrue);
      expect(notice.alertAt, isNull);
    });

    test('marché en cours : urgent, sans rappel', () {
      // Jeudi 12 novembre, 9 h à Paris.
      final during = DateTime.utc(2026, 11, 12, 8);
      final notice = parkedMarketNotice(onIt, during)!;
      expect(
        notice.title,
        'Marché Bastille\u00A0: en cours jusqu’à 13\u00A0h\u00A030',
      );
      expect(notice.urgent, isTrue);
      expect(notice.alertAt, isNull);
    });

    test('le jour même avant l’ouverture', () {
      // Jeudi 12 novembre, 6 h à Paris.
      final dawn = DateTime.utc(2026, 11, 12, 5);
      final notice = parkedMarketNotice(onIt, dawn)!;
      expect(
        notice.title,
        'Marché Bastille\u00A0: aujourd’hui 7\u00A0h – 13\u00A0h\u00A030',
      );
      expect(notice.alertAt, isNull);
    });

    test('le marché le plus tôt l’emporte, puis le plus proche', () {
      final saturdayMarket = StreetMarket.fromRecord({
        ..._record(shape: _polygonShape),
        'id_marche': 20,
        'nom_long': 'MARCHÉ POPINCOURT',
        'jeudi': 0,
        'dimanche': 0,
        'samedi': 1,
        'h_deb_sam': '07:00',
        'h_fin_sam': '14:30',
      })!;
      final notice = parkedMarketNotice([
        ParkedMarket(market: saturdayMarket, distanceMeters: 0),
        ParkedMarket(market: _market(), distanceMeters: 80),
      ], _wednesday)!;
      expect(notice.marketName, 'Marché Bastille');

      final twin = parkedMarketNotice([
        ParkedMarket(market: _market(), distanceMeters: 80),
        ParkedMarket(market: _market(), distanceMeters: 10),
      ], _wednesday)!;
      expect(twin.detail, contains('sur l’emprise publiée'));
    });

    test('aucun marché, ou marché sans horaires : rien à signaler', () {
      expect(parkedMarketNotice(const [], _wednesday), isNull);
      final silent = StreetMarket.fromJson({
        'id': '1',
        'name': 'x',
        'position': [48.85, 2.37],
        'weekdays': [4],
      })!;
      expect(
        parkedMarketNotice([
          ParkedMarket(market: silent, distanceMeters: 0),
        ], _wednesday),
        isNull,
      );
    });
  });

  group('fiche voiture garée', () {
    ParkParkedCard card({
      required ParkingTimer timer,
      bool reminderSupported = true,
      ValueChanged<ParkedMarketNotice>? onMarketAlert,
      DateTime? now,
    }) => ParkParkedCard(
      parkedAt: (now ?? _wednesday).subtract(const Duration(minutes: 5)),
      timer: timer,
      onRelease: () {},
      reminderSupported: reminderSupported,
      onMarketAlert: onMarketAlert,
      clock: () => now ?? _wednesday,
    );

    final withMarket = ParkingTimer(
      markets: [ParkedMarket(market: _market(), distanceMeters: 0)],
    );

    testWidgets('l’avertissement et le bouton « Me prévenir la veille »', (
      tester,
    ) async {
      final asked = <ParkedMarketNotice>[];
      await tester.pumpWidget(
        _host(card(timer: withMarket, onMarketAlert: asked.add)),
      );
      expect(
        find.text('Marché Bastille\u00A0: demain 7\u00A0h – 13\u00A0h\u00A030'),
        findsOneWidget,
      );
      expect(find.textContaining('fiez-vous aux panneaux'), findsOneWidget);
      // Jamais d'affirmation d'interdiction : seuls les panneaux font foi.
      expect(find.textContaining('est interdit'), findsNothing);

      await tester.tap(find.text('Me prévenir la veille'));
      expect(asked.single.marketName, 'Marché Bastille');
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('rappel déjà demandé : la fiche le dit, sans bouton', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          card(
            timer: withMarket.withMarketAlert(DateTime.utc(2026, 11, 11, 18)),
            onMarketAlert: (_) {},
          ),
        ),
      );
      expect(
        find.text('Rappel prévu aujourd’hui à 19\u00A0h.'),
        findsOneWidget,
      );
      expect(find.text('Me prévenir la veille'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('sans notification possible, pas de bouton', (tester) async {
      await tester.pumpWidget(
        _host(
          card(
            timer: withMarket,
            reminderSupported: false,
            onMarketAlert: (_) {},
          ),
        ),
      );
      expect(find.textContaining('Marché Bastille'), findsOneWidget);
      expect(find.text('Me prévenir la veille'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('sans marché proche, la fiche ne dit rien', (tester) async {
      await tester.pumpWidget(_host(card(timer: ParkingTimer.empty)));
      expect(find.textContaining('Marché'), findsNothing);
      expect(find.byIcon(Icons.storefront), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('rappel « marché » natif', () {
    const channel = MethodChannel(NativeParkingReminderScheduler.channelName);
    final calls = <MethodCall>[];
    final now = DateTime.utc(2026, 11, 11, 14);

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return call.method == 'schedule' ? true : null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('remplace son seul identifiant, sans toucher au ticket', () async {
      final scheduler = NativeParkingReminderScheduler(
        clock: () => now,
        supported: true,
      );
      final at = DateTime.utc(2026, 11, 11, 18);
      final granted = await scheduler.scheduleMarketAlert(
        at: at,
        title: 'Marché demain près de votre voiture',
        body: 'Marché Bastille dès 7\u00A0h.',
      );
      expect(granted, isTrue);
      final arguments = calls.single.arguments as Map;
      expect(arguments['replace'], [NativeParkingReminderScheduler.marketId]);
      final item = (arguments['items'] as List).single as Map;
      expect(item['id'], 'parkradar.market.eve');
      expect(item['at'], at.millisecondsSinceEpoch);
      expect(item['title'], 'Marché demain près de votre voiture');

      // Le ticket, lui, ne remplace que ses deux rappels.
      calls.clear();
      await scheduler.schedule(endsAt: now.add(const Duration(hours: 1)));
      expect((calls.single.arguments as Map)['replace'], [
        'parkradar.reminder.soon',
        'parkradar.reminder.end',
      ]);
    });

    test('annulations séparées', () async {
      final scheduler = NativeParkingReminderScheduler(
        clock: () => now,
        supported: true,
      );
      await scheduler.cancel();
      await scheduler.cancelMarketAlert();
      expect(calls.map((call) => call.method), ['cancel', 'cancel']);
      expect((calls[0].arguments as Map)['ids'], [
        'parkradar.reminder.soon',
        'parkradar.reminder.end',
      ]);
      expect((calls[1].arguments as Map)['ids'], ['parkradar.market.eve']);
    });

    test(
      'heure passée ou plateforme sans notification : faux, sans appel',
      () async {
        final scheduler = NativeParkingReminderScheduler(
          clock: () => now,
          supported: true,
        );
        expect(
          await scheduler.scheduleMarketAlert(at: now, title: 't', body: 'b'),
          isFalse,
        );
        final unsupported = NativeParkingReminderScheduler(
          clock: () => now,
          supported: false,
        );
        expect(
          await unsupported.scheduleMarketAlert(
            at: now.add(const Duration(hours: 2)),
            title: 't',
            body: 'b',
          ),
          isFalse,
        );
        await unsupported.cancelMarketAlert();
        expect(calls, isEmpty);
        const noop = NoopParkingReminderScheduler();
        expect(
          await noop.scheduleMarketAlert(
            at: now.add(const Duration(hours: 2)),
            title: 't',
            body: 'b',
          ),
          isFalse,
        );
        await noop.cancelMarketAlert();
      },
    );
  });
}
