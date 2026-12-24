import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/navigation/maneuver.dart';
import 'package:parking_app/services/live_status.dart';
import 'package:parking_app/services/parked_curb.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('parkradar/live');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });

  const turn = TripStatus(
    headline: 'Rue du Louvre',
    maneuver: ManeuverKind.left,
    distance: '350\u00A0m',
    eta: '18\u00A0h\u00A042',
    remaining: '8\u00A0min · 2,3\u00A0km',
  );

  group('le trajet', () {
    test('part tel quel, sans ce qu’on ne sait pas', () {
      NativeLiveStatus().showTrip(turn);

      expect(calls.single.method, 'trip');
      expect(calls.single.arguments, {
        'headline': 'Rue du Louvre',
        'maneuver': 'left',
        'drivesOnLeft': false,
        'distance': '350\u00A0m',
        'eta': '18\u00A0h\u00A042',
        'remaining': '8\u00A0min · 2,3\u00A0km',
        'isDone': false,
        'isLast': false,
      });
    });

    test('ne redessine l’écran que s’il a changé', () {
      final live = NativeLiveStatus();
      for (var i = 0; i < 3; i++) {
        live.showTrip(turn);
      }
      expect(calls, hasLength(1));

      live.showTrip(null);
      live.showTrip(null);
      live.showTrip(turn);

      expect(calls.map((call) => call.arguments == null), [false, true, false]);
    });

    test('un système sans écran verrouillé animé ne gêne rien', () async {
      messenger.setMockMethodCallHandler(channel, null);
      NativeLiveStatus().showTrip(turn);

      messenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'refusé'),
      );
      NativeLiveStatus().showTicket(null);
      await pumpEventQueue();
    });

    // Un nom qu'elle ne connaît pas dessinerait une flèche tout droit.
    test('l’extension iOS connaît chaque manœuvre', () {
      final arrows = File(
        'ios/ParkRadarLive/ManeuverArrow.swift',
      ).readAsStringSync();
      final mirrored = arrows.substring(
        arrows.indexOf('isMirrored'),
        arrows.indexOf('var body'),
      );
      for (final kind in ManeuverKind.values) {
        if (kind == ManeuverKind.depart || kind == ManeuverKind.straight) {
          continue;
        }
        expect(arrows, contains('"${kind.name}"'), reason: kind.name);
        if (kind.isLeftward) {
          expect(mirrored, contains('"${kind.name}"'), reason: kind.name);
        }
      }
    });
  });

  group('la fin du ticket', () {
    final end = DateTime(2026, 12, 22, 14, 30);

    test('son heure ne se coupe pas en deux lignes', () {
      final ticket = TicketStatus.of(end, note: 'Niveau -2');

      expect(ticket.title, 'Jusqu’à 14\u00a0h\u00a030');
      expect(ticket.over, 'Ticket terminé');
      expect(ticket.note, 'Niveau -2');
    });

    test('dit ce que la rue devient, à l’heure de la rue', () {
      StreetChange change({required bool isBan}) => StreetChange(
        at: end,
        localTime: DateTime(2026, 12, 22, 8),
        isBan: isBan,
      );

      final paid = TicketStatus.of(end, change: change(isBan: false));
      expect(paid.title, 'Payant dès 8\u00a0h');
      expect(paid.over, 'Payant depuis 8\u00a0h');
      expect(
        TicketStatus.of(end, change: change(isBan: true)).title,
        'Interdit dès 8\u00a0h',
      );
    });

    test('part tel quel, puis s’en va', () {
      final live = NativeLiveStatus();
      live.showTicket(TicketStatus.of(end, note: 'Niveau -2'));
      live.showTicket(null);

      expect(calls.map((call) => call.method), ['ticket', 'ticket']);
      expect(calls.first.arguments, {
        'endsAt': end.millisecondsSinceEpoch,
        'title': TicketStatus.of(end).title,
        'over': 'Ticket terminé',
        'note': 'Niveau -2',
      });
      expect(calls.last.arguments, isNull);
    });
  });

  test('Android montre déjà le trajet : on demande qu’il le puisse', () async {
    final live = AndroidLiveStatus()
      ..showTrip(null)
      ..showTicket(TicketStatus.of(DateTime(2026, 12, 22, 14, 30)));
    expect(calls, isEmpty);
    live
      ..showTrip(turn)
      ..showTrip(null)
      ..showTrip(turn);
    expect(calls.single.method, 'allow');
    expect(
      File(
        'android/app/src/main/kotlin/fr/zakariatabout/parking_app/'
        'MainActivity.kt',
      ).readAsStringSync(),
      allOf(contains('"parkradar/live"'), contains('"allow" ->')),
    );
    expect(
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
      contains('android.permission.POST_NOTIFICATIONS'),
    );

    messenger.setMockMethodCallHandler(channel, null);
    AndroidLiveStatus().showTrip(turn);
    await pumpEventQueue();
  });

  test(
    'Android : le GPS n’est relancé que si l’accord vient d’être donné',
    () async {
      var restarts = 0;
      for (final (answer, expected) in [(false, 0), (null, 0), (true, 1)]) {
        messenger.setMockMethodCallHandler(channel, (_) async => answer);
        AndroidLiveStatus(onAllowed: () => restarts++)
          ..showTrip(turn)
          ..showTrip(turn);
        await pumpEventQueue();
        expect(restarts, expected, reason: '$answer');
      }
    },
  );

  test('à chaque téléphone son écran', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(LiveStatus.device(), isA<NativeLiveStatus>());

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(LiveStatus.device(), isA<AndroidLiveStatus>());
  });
}
