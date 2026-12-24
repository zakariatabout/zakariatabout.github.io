import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/l10n/l10n.dart';
import 'package:parking_app/config.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/parking_eligibility_service.dart';
import 'package:parking_app/services/parked_curb.dart';
import 'package:parking_app/services/parking_reminder_service.dart';
import 'package:parking_app/services/parking_timer_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ParkingTimer', () {
    test('aller-retour JSON et temps restant', () {
      final end = DateTime.utc(2026, 11, 13, 16, 40);
      final timer = const ParkingTimer().withEnd(end).withNote('  Niveau -2  ');

      final restored = ParkingTimer.fromJson(timer.toJson());
      expect(restored.endsAt, end);
      expect(restored.note, 'Niveau -2');
      expect(
        restored.remainingAt(DateTime.utc(2026, 11, 13, 16)),
        const Duration(minutes: 40),
      );
      expect(
        restored.remainingAt(DateTime.utc(2026, 11, 13, 17))!.isNegative,
        isTrue,
      );
    });

    test('la grille tarifaire de la place voyage avec le minuteur', () {
      const tariff = StreetParkingTariff(
        zone: '1',
        hourlyCarWeekday: [6, 6, 12, 15, 18, 18],
        hourlyCarSaturday: [6, 6, 12, 15, 18, 18],
        hourlyMotorbikeWeekday: [3, 3, 6, 7.5, 9, 9],
        hourlyMotorbikeSaturday: [3, 3, 6, 7.5, 9, 9],
        hourlyHeavyVehicle: [18, 18, 36, 45, 54, 54],
      );
      final timer = const ParkingTimer().withTariff(tariff);
      expect(timer.isEmpty, isFalse);

      final restored = ParkingTimer.fromJson(timer.toJson());
      expect(restored.tariff?.zone, '1');
      expect(restored.tariff?.hourlyCarWeekday, [6, 6, 12, 15, 18, 18]);
      expect(restored.tariff?.hourlyMotorbikeWeekday[3], 7.5);
      expect(
        restored.tariff?.costFor(const Duration(hours: 2)),
        12,
        reason: 'la grille relue sert aux mêmes calculs',
      );
      // Régler puis retirer un rappel ne perd pas la grille.
      final withEnd = restored.withEnd(DateTime.utc(2026)).withNote('x');
      expect(withEnd.withEnd(null).tariff?.zone, '1');
      // Une grille malformée est ignorée, pas fatale.
      expect(
        ParkingTimer.fromJson({
          'tariff': {'zone': 3},
        }).tariff,
        isNull,
      );
      expect(
        ParkingTimer.fromJson({
          'tariff': {
            'zone': '2',
            'car': ['x', 4, -1, 8],
          },
        }).tariff?.hourlyCarWeekday,
        [4, 8],
      );
    });

    test('le parking où l’on est garé, et son prix, se retiennent', () {
      const timer = ParkingTimer(
        garage: ParkedGarage(name: 'Indigo Bastille', price: '4,80\u00A0€/h'),
      );
      expect(timer.isEmpty, isFalse);
      final restored = ParkingTimer.fromJson(timer.toJson());
      expect(restored.garage?.name, 'Indigo Bastille');
      expect(restored.withNote('Niveau -2').garage?.price, '4,80\u00A0€/h');
      expect(
        ParkingTimer.fromJson({
          'garage': {'name': 12},
        }).garage,
        isNull,
      );
      expect(
        ParkedGarage.fromJson({'name': 'Rivoli', 'price': 4})?.price,
        isNull,
      );
    });

    test('un repère vide et une donnée malformée redonnent le vide', () {
      expect(const ParkingTimer().withNote('   ').isEmpty, isTrue);
      expect(ParkingTimer.fromJson('n’importe quoi').isEmpty, isTrue);
      expect(ParkingTimer.fromJson({'endsAt': 'pas une date'}).isEmpty, isTrue);
      expect(ParkingTimer.fromJson({'note': 42}).isEmpty, isTrue);
    });

    test('un repère trop long est tronqué à la relecture', () {
      final restored = ParkingTimer.fromJson({'note': 'x' * 500});
      expect(restored.note, hasLength(ParkingTimer.maxNoteLength));
    });
  });

  group('SharedPreferencesParkingTimerStore', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('sauvegarde, recharge puis efface', () async {
      final store = SharedPreferencesParkingTimerStore();
      final end = DateTime.utc(2026, 11, 13, 18);
      await store.save(ParkingTimer(endsAt: end, note: 'Place 214'));

      final restored = await store.load();
      expect(restored.endsAt, end);
      expect(restored.note, 'Place 214');

      await store.clear();
      expect((await store.load()).isEmpty, isTrue);
    });

    test('enregistrer un minuteur vide supprime la clé', () async {
      final store = SharedPreferencesParkingTimerStore();
      await store.save(ParkingTimer(endsAt: DateTime.utc(2026)));
      await store.save(ParkingTimer.empty);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.containsKey('parking_timer_v1'), isFalse);
    });

    test('une préférence corrompue est supprimée sans erreur', () async {
      SharedPreferences.setMockInitialValues({'parking_timer_v1': '{cassé'});
      final store = SharedPreferencesParkingTimerStore();
      expect((await store.load()).isEmpty, isTrue);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.containsKey('parking_timer_v1'), isFalse);
    });
  });

  group('NativeParkingReminderScheduler', () {
    const channel = MethodChannel(NativeParkingReminderScheduler.channelName);
    final calls = <MethodCall>[];
    Object? scheduleAnswer = true;

    setUp(() {
      calls.clear();
      scheduleAnswer = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'schedule') return scheduleAnswer;
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final now = DateTime.utc(2026, 11, 13, 15);

    test('programme un rappel anticipé puis un rappel de fin', () async {
      final scheduler = NativeParkingReminderScheduler(
        clock: () => now,
        supported: true,
      );
      final end = now.add(const Duration(hours: 1));

      final granted = await scheduler.schedule(
        endsAt: end,
        placeNote: 'Niveau -2',
      );

      expect(granted, isTrue);
      final items = ((calls.single.arguments as Map)['items'] as List)
          .cast<Map>();
      expect(items, hasLength(2));
      expect(items[0]['id'], 'parkradar.reminder.soon');
      expect(
        items[0]['at'],
        end.subtract(const Duration(minutes: 10)).millisecondsSinceEpoch,
      );
      expect(items[0]['title'], contains('10\u00A0min'));
      expect(items[1]['id'], 'parkradar.reminder.end');
      expect(items[1]['at'], end.millisecondsSinceEpoch);
      expect(items[1]['body'], contains('Niveau -2'));
    });

    test('la rue qui redevient payante s’annonce comme telle', () async {
      final scheduler = NativeParkingReminderScheduler(
        clock: () => now,
        supported: true,
      );
      await scheduler.schedule(
        endsAt: now.add(const Duration(hours: 17)),
        change: StreetChange(at: now, localTime: now),
        placeNote: 'Devant le 12',
      );
      final items = ((calls.single.arguments as Map)['items'] as List)
          .cast<Map>();
      expect(items[0]['title'], 'Stationnement payant dans 10\u00A0min');
      expect(items[1]['title'], 'Stationnement payant');
      for (final item in items) {
        expect(item['body'], isNot(contains('de votre ticket')));
        expect(item['body'], contains('Devant le 12'));
      }
    });

    test('une rue qui devient interdite se dit plus tôt', () async {
      final scheduler = NativeParkingReminderScheduler(
        clock: () => now,
        supported: true,
      );
      final ban = now.add(const Duration(hours: 3));
      await scheduler.schedule(
        endsAt: ban,
        change: StreetChange(at: ban, localTime: ban, isBan: true),
      );
      final items = ((calls.single.arguments as Map)['items'] as List)
          .cast<Map>();
      expect(items[0]['title'], 'Déplacez la voiture dans les 30\u00A0min');
      expect(
        items[0]['at'],
        ban.subtract(const Duration(minutes: 30)).millisecondsSinceEpoch,
      );
      expect(items[1]['title'], 'Stationnement interdit');
    });

    test('un ticket très court ne garde que le rappel de fin', () async {
      final scheduler = NativeParkingReminderScheduler(
        clock: () => now,
        supported: true,
      );
      await scheduler.schedule(endsAt: now.add(const Duration(minutes: 5)));

      final items = ((calls.single.arguments as Map)['items'] as List)
          .cast<Map>();
      expect(items.single['id'], 'parkradar.reminder.end');
    });

    test('une fin déjà passée ne programme rien', () async {
      final scheduler = NativeParkingReminderScheduler(
        clock: () => now,
        supported: true,
      );
      expect(
        await scheduler.schedule(
          endsAt: now.subtract(const Duration(minutes: 1)),
        ),
        isFalse,
      );
      expect(calls, isEmpty);
    });

    test('refus des notifications : faux, sans exception', () async {
      scheduleAnswer = false;
      final scheduler = NativeParkingReminderScheduler(
        clock: () => now,
        supported: true,
      );
      expect(
        await scheduler.schedule(endsAt: now.add(const Duration(hours: 1))),
        isFalse,
      );
    });

    test('plateforme sans notification : aucun appel natif', () async {
      final scheduler = NativeParkingReminderScheduler(
        clock: () => now,
        supported: false,
      );
      expect(scheduler.isSupported, isFalse);
      expect(
        await scheduler.schedule(endsAt: now.add(const Duration(hours: 1))),
        isFalse,
      );
      await scheduler.cancel();
      expect(calls, isEmpty);
    });

    test('annuler passe par le canal natif', () async {
      final scheduler = NativeParkingReminderScheduler(supported: true);
      await scheduler.cancel();
      expect(calls.single.method, 'cancel');
    });

    test('canal natif absent : faux, sans exception', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      final scheduler = NativeParkingReminderScheduler(
        clock: () => now,
        supported: true,
      );
      expect(
        await scheduler.schedule(endsAt: now.add(const Duration(hours: 1))),
        isFalse,
      );
      await scheduler.cancel();
    });

    test('le planificateur neutre ne promet rien', () async {
      const scheduler = NoopParkingReminderScheduler();
      expect(scheduler.isSupported, isFalse);
      expect(
        await scheduler.schedule(endsAt: now.add(const Duration(hours: 1))),
        isFalse,
      );
      await scheduler.cancel();
    });
  });

  group('AppSettings', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('le véhicule détermine le tarif et les emplacements', () {
      expect(VehicleProfile.car.tariffVehicle, TariffVehicle.car);
      expect(VehicleProfile.motorbike.tariffVehicle, TariffVehicle.motorbike);
      expect(VehicleProfile.heavy.tariffVehicle, TariffVehicle.heavy);
      // Un véhicule lourd se gare sur les emplacements voiture.
      expect(VehicleProfile.heavy.vehicleKind, VehicleKind.car);
      expect(VehicleProfile.motorbike.vehicleKind, VehicleKind.motorcycle);

      const settings = AppSettings(
        vehicle: VehicleProfile.motorbike,
        hasPmrPermit: true,
      );
      expect(settings.parkingProfile.vehicleKind, VehicleKind.motorcycle);
      expect(settings.parkingProfile.hasPmrPermit, isTrue);
    });

    test('aller-retour JSON, valeurs inconnues ramenées au défaut', () {
      const settings = AppSettings(
        vehicle: VehicleProfile.heavy,
        hasPmrPermit: true,
        voiceMuted: true,
        language: AppLanguage.portuguese,
        units: DistanceUnits.yards,
      );
      expect(AppSettings.fromJson(settings.toJson()), settings);
      expect(
        AppSettings.fromJson({
          'vehicle': 'fusée',
          'voiceMuted': 'oui',
          'language': 'tlh',
          'units': 12,
        }),
        const AppSettings(),
      );
      expect(AppSettings.fromJson(null), const AppSettings());
    });

    test('le stockage local recharge les réglages', () async {
      final store = SharedPreferencesAppSettingsStore();
      expect(await store.load(), const AppSettings());

      const chosen = AppSettings(vehicle: VehicleProfile.motorbike);
      await store.save(chosen);
      expect(await store.load(), chosen);
    });

    test('une préférence corrompue redonne le défaut', () async {
      SharedPreferences.setMockInitialValues({'app_settings_v1': '{cassé'});
      expect(
        await SharedPreferencesAppSettingsStore().load(),
        const AppSettings(),
      );
    });
  });

  test('la version affichée est celle de pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final declared = RegExp(
      r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1);
    expect(AppConfig.appVersion, declared);
  });
}
