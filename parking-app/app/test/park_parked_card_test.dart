import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/curb_rules.dart';
import 'package:parking_app/services/parked_curb.dart';
import 'package:parking_app/services/parking_timer_store.dart';
import 'package:parking_app/widgets/park_parked_card.dart';
import 'package:parking_app/widgets/park_settings_sheet.dart';
import 'package:parking_app/widgets/park_sheet_parts.dart';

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
  // La fiche défile d'elle-même, son bouton reste en bas.
  home: Scaffold(body: child),
);

void main() {
  // Vendredi 13 novembre 2026, 15 h 05 : plage payante.
  final friday = DateTime(2026, 11, 13, 15, 5);

  test('formatStay', () {
    expect(formatStay(const Duration(minutes: 30)), '30\u00A0min');
    expect(formatStay(const Duration(hours: 1)), '1\u00A0h');
    expect(formatStay(const Duration(minutes: 90)), '1\u00A0h\u00A030');
  });

  testWidgets('fiche complète : durée, distance, tarif, actions', (
    tester,
  ) async {
    final taps = <String>[];
    await tester.pumpWidget(
      _host(
        ParkParkedCard(
          parkedAt: friday.subtract(const Duration(minutes: 72)),
          timer: ParkingTimer.empty,
          tariff: _zone1,
          distanceLabel: 'à 350\u00A0m au nord-est',
          clock: () => friday,
          onRelease: () => taps.add('release'),
          onWalkToCar: () => taps.add('walk'),
          onSetTimer: () => taps.add('timer'),
          onEditNote: () => taps.add('note'),
          onPay: () => taps.add('pay'),
        ),
      ),
    );

    expect(find.text('Stationnement enregistré'), findsOneWidget);
    expect(
      find.text(
        'Garé il y a 1\u00A0h\u00A012 · voiture à 350\u00A0m au nord-est',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Payant jusqu’à 20\u00A0h · 6\u00A0€/h (zone\u00A01)'),
      findsOneWidget,
    );

    await tester.tap(find.text('Fin du ticket'));
    await tester.tap(find.text('Ajouter un repère'));
    await tester.tap(find.text('Retrouver ma voiture'));
    await tester.tap(find.text('Payer'));
    await tester.tap(find.text('Je libère ma place'));
    expect(taps, ['timer', 'note', 'walk', 'pay', 'release']);
  });

  testWidgets('une seule grande action, celle du moment', (tester) async {
    Future<String> mainAction({
      required int minutesAgo,
      DateTime? now,
      bool isParis = true,
      bool isBeside = false,
      bool hasDestination = true,
      ParkingTimer timer = ParkingTimer.empty,
      bool hasDisabledPermit = false,
    }) async {
      final at = now ?? friday;
      await tester.pumpWidget(
        _host(
          ParkParkedCard(
            parkedAt: at.subtract(Duration(minutes: minutesAgo)),
            timer: timer,
            isParis: isParis,
            hasDisabledPermit: hasDisabledPermit,
            clock: () => at,
            onRelease: () {},
            onWalkToCar: isBeside ? null : () {},
            onSetTimer: () {},
            onEditNote: () {},
            onPay: isParis ? () {} : null,
            destinationLabel: hasDestination
                ? 'Destination à 350\u00A0m'
                : null,
            onWalkToDestination: hasDestination ? () {} : null,
          ),
        ),
      );
      final main = find.byType(ParkMainAction);
      expect(main, findsOneWidget);
      final label = tester.widget<ParkMainAction>(main).action.label;
      // Jamais deux fois la même.
      expect(find.text(label), findsOneWidget);
      return label;
    }

    // On vient de se garer : payer s'il le faut, puis finir à pied.
    expect(await mainAction(minutesAgo: 1), 'Payer');
    final ticket = ParkingTimer(endsAt: friday.add(const Duration(hours: 1)));
    expect(
      await mainAction(minutesAgo: 1, timer: ticket),
      'Destination à 350\u00A0m',
    );
    expect(
      await mainAction(minutesAgo: 1, hasDisabledPermit: true),
      'Destination à 350\u00A0m',
    );
    expect(
      await mainAction(minutesAgo: 1, now: DateTime(2026, 11, 15, 11)),
      'Destination à 350\u00A0m',
      reason: 'le dimanche, rien à payer',
    );
    expect(
      await mainAction(minutesAgo: 1, isParis: false),
      'Destination à 350\u00A0m',
    );
    // On revient : retrouver la voiture, puis repartir.
    expect(await mainAction(minutesAgo: 90), 'Retrouver ma voiture');
    expect(
      await mainAction(minutesAgo: 90, isBeside: true),
      'Je libère ma place',
    );
    // Garé à l'instant devant sa destination : rien ne presse.
    expect(
      await mainAction(
        minutesAgo: 1,
        isParis: false,
        isBeside: true,
        hasDestination: false,
      ),
      'Je libère ma place',
    );
    expect(
      tester.widget<ParkMainAction>(find.byType(ParkMainAction)).isQuiet,
      isTrue,
    );
  });

  testWidgets('petit écran, texte agrandi : les cases tiennent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 1400),
          textScaler: TextScaler.linear(1.8),
        ),
        child: _host(
          ParkParkedCard(
            parkedAt: friday,
            timer: ParkingTimer.empty,
            clock: () => friday,
            onRelease: () {},
            onWalkToCar: () {},
            onSetTimer: () {},
            onEditNote: () {},
            onPay: () {},
            destinationLabel: 'Destination à 350\u00A0m',
            onWalkToDestination: () {},
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Ajouter un repère'), findsOneWidget);
  });

  testWidgets('hors de Paris : le panneau, jamais les heures de Paris', (
    tester,
  ) async {
    Future<void> show({bool hasDisabledPermit = false}) => tester.pumpWidget(
      _host(
        ParkParkedCard(
          parkedAt: friday,
          timer: ParkingTimer.empty,
          isParis: false,
          // Une grille restée en mémoire ne s'applique pas ici.
          tariff: _zone1,
          hasDisabledPermit: hasDisabledPermit,
          clock: () => friday,
          onRelease: () {},
          onSetTimer: () {},
        ),
      ),
    );

    await show();
    expect(
      find.text(
        'Lisez le panneau\u00A0: heures payantes et durée maximale y sont '
        'affichées',
      ),
      findsOneWidget,
    );
    expect(find.textContaining(RegExp(r'20\s?h')), findsNothing);
    expect(find.textContaining('€'), findsNothing);
    expect(find.textContaining(RegExp(r'zone\s?1')), findsNothing);

    // La gratuité de la carte de stationnement est une règle française.
    await show(hasDisabledPermit: true);
    expect(find.textContaining('changent d’un pays à l’autre'), findsOneWidget);
    expect(find.textContaining('ratuit'), findsNothing);
  });

  testWidgets('hors plage payante : gratuit, sans tarif horaire', (
    tester,
  ) async {
    final sunday = DateTime(2026, 11, 15, 11);
    await tester.pumpWidget(
      _host(
        ParkParkedCard(
          parkedAt: sunday.subtract(const Duration(days: 2)),
          timer: ParkingTimer.empty,
          tariff: _zone1,
          clock: () => sunday,
          onRelease: () {},
        ),
      ),
    );
    expect(find.text('Gratuit jusqu’à demain 9\u00A0h'), findsOneWidget);
    expect(find.text('Garé il y a 2 jours'), findsOneWidget);
    expect(find.textContaining('€/h'), findsNothing);
  });

  testWidgets('garé gratuitement : un geste pour être prévenu avant', (
    tester,
  ) async {
    // Vendredi 13 novembre 2026, 22 h à Paris.
    final evening = DateTime.utc(2026, 11, 13, 21);
    final paidFrom = DateTime.utc(2026, 11, 14, 8);
    final asked = <DateTime>[];
    Future<void> show({
      ParkingTimer timer = ParkingTimer.empty,
      DateTime? now,
      bool reminderSupported = true,
      bool isParis = true,
    }) => tester.pumpWidget(
      _host(
        ParkParkedCard(
          parkedAt: evening,
          timer: timer,
          isParis: isParis,
          clock: () => now ?? evening,
          reminderSupported: reminderSupported,
          onRelease: () {},
          onSetTimer: () {},
          onStreetAlert: asked.add,
          onEditNote: () {},
          onPay: () {},
        ),
      ),
    );

    await show();
    expect(find.text('Gratuit jusqu’à demain 9\u00A0h'), findsOneWidget);
    // Ni ticket à prendre, ni rien à payer.
    expect(find.text('Fin du ticket'), findsNothing);
    expect(find.text('Payer'), findsNothing);
    await tester.tap(find.text('Me prévenir'));
    expect(asked, [paidFrom]);

    final alert = ParkingTimer(endsAt: paidFrom);
    await show(timer: alert);
    expect(find.text('Me prévenir'), findsNothing);
    expect(find.text('Rappel demain 8\u00A0h\u00A050'), findsOneWidget);
    await show(timer: alert, reminderSupported: false);
    expect(find.text('Payant dès demain 9\u00A0h'), findsOneWidget);
    expect(find.text('dans 11\u00A0h'), findsOneWidget);
    await show(timer: alert, now: DateTime.utc(2026, 11, 14, 7, 55));
    expect(find.text('Payant dès 9\u00A0h'), findsOneWidget);
    expect(find.text('dans 5\u00A0min'), findsOneWidget);
    await show(timer: alert, now: DateTime.utc(2026, 11, 14, 8, 20));
    expect(find.text('Payant depuis 9\u00A0h'), findsOneWidget);
    expect(find.text('Payer'), findsOneWidget);

    // Ailleurs, les heures du panneau ne sont pas connues.
    await show(isParis: false);
    expect(find.text('Me prévenir'), findsNothing);
    expect(find.text('Fin du ticket'), findsOneWidget);
  });

  testWidgets('hors de Paris, la règle de la rue quand la carte la connaît', (
    tester,
  ) async {
    // Vendredi 13 novembre 2026, 15 h 05 à Berlin.
    final afternoon = DateTime.utc(2026, 11, 13, 14, 5);
    final asked = <DateTime>[];
    final curb = ParkedCurb(
      ParkingSpot(
        regime: ParkingRegime.payant,
        origin: StreetRulesOrigin.openStreetMap,
        points: const [],
        timeZoneId: 'Europe/Berlin',
        rules: CurbRules.fromTags(
          (attribute) => const {
            'fee': 'yes',
            'maxstay': '2 hours',
            'restriction:conditional': 'no_stopping @ (Mo-Fr 16:00-18:00)',
          }[attribute],
        ),
      ),
    );
    Future<void> show({DateTime? endsAt, DateTime? now}) => tester.pumpWidget(
      _host(
        ParkParkedCard(
          parkedAt: afternoon,
          timer: ParkingTimer(curb: curb, endsAt: endsAt),
          isParis: false,
          clock: () => now ?? afternoon,
          reminderSupported: true,
          onRelease: () {},
          onSetTimer: () {},
          onStreetAlert: asked.add,
        ),
      ),
    );

    await show();
    // Deux heures mèneraient au-delà : l'interdiction arrive avant.
    expect(
      find.text('Payant jusqu’à 16\u00A0h. Ensuite, stationnement interdit.'),
      findsOneWidget,
    );
    expect(find.textContaining('le panneau fait foi'), findsOneWidget);
    // Payer reste à faire : l'heure du ticket se note aussi.
    expect(find.text('Fin du ticket'), findsOneWidget);
    await tester.tap(find.text('Me prévenir'));
    final ban = DateTime.utc(2026, 11, 13, 15);
    expect(asked, [ban]);

    await show(endsAt: ban);
    expect(find.text('Rappel à 15\u00A0h\u00A030'), findsOneWidget);
    await show(endsAt: ban, now: DateTime.utc(2026, 11, 13, 14, 45));
    expect(find.text('Interdit dès 16\u00A0h'), findsOneWidget);
    expect(find.text('dans 15\u00A0min'), findsOneWidget);
    await show(endsAt: ban, now: DateTime.utc(2026, 11, 13, 15, 10));
    expect(find.text('Interdit depuis 16\u00A0h'), findsOneWidget);
    expect(
      find.textContaining('Stationnement interdit jusqu’à 18\u00A0h'),
      findsOneWidget,
    );
  });

  testWidgets('le deux-roues voit son propre tarif', (tester) async {
    await tester.pumpWidget(
      _host(
        ParkParkedCard(
          parkedAt: friday,
          timer: ParkingTimer.empty,
          tariff: _zone1,
          vehicle: TariffVehicle.motorbike,
          clock: () => friday,
          onRelease: () {},
        ),
      ),
    );
    expect(find.textContaining('3\u00A0€/h'), findsOneWidget);
    expect(find.text('Garé à l’instant'), findsOneWidget);
  });

  testWidgets('carte mobilité inclusion : gratuité et Ticket HANDI', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        ParkParkedCard(
          parkedAt: friday,
          timer: ParkingTimer.empty,
          tariff: _zone1,
          hasDisabledPermit: true,
          clock: () => friday,
          onRelease: () {},
        ),
      ),
    );
    expect(
      find.text('Gratuit avec votre carte · Ticket HANDI sur place payante'),
      findsOneWidget,
    );
    expect(find.textContaining('€/h'), findsNothing);
  });

  testWidgets('compte à rebours, repère et alerte de dépassement', (
    tester,
  ) async {
    Future<void> pump(ParkingTimer timer, {bool supported = true}) =>
        tester.pumpWidget(
          _host(
            ParkParkedCard(
              parkedAt: friday.subtract(const Duration(hours: 1)),
              timer: timer,
              clock: () => friday,
              reminderSupported: supported,
              onRelease: () {},
              onSetTimer: () {},
              onEditNote: () {},
            ),
          ),
        );

    await pump(
      ParkingTimer(
        endsAt: friday.add(const Duration(minutes: 48)),
        note: 'Niveau -2, place 214',
      ),
    );
    expect(find.text('Ticket jusqu’à 15\u00A0h\u00A053'), findsOneWidget);
    expect(find.text('encore 48\u00A0min'), findsOneWidget);
    expect(find.text('Niveau -2, place 214'), findsOneWidget);
    expect(find.text('Modifier'), findsOneWidget);
    expect(find.byTooltip('Modifier le repère'), findsOneWidget);
    expect(find.textContaining('que lorsque l’app est'), findsNothing);

    await pump(
      ParkingTimer(endsAt: friday.subtract(const Duration(minutes: 7))),
    );
    expect(find.text('Ticket dépassé de 7\u00A0min'), findsOneWidget);

    // Plateforme sans notification : l'écran le dit.
    await pump(
      ParkingTimer(endsAt: friday.add(const Duration(hours: 2))),
      supported: false,
    );
    expect(find.textContaining('que lorsque l’app est'), findsOneWidget);
  });

  testWidgets('la fiche se rafraîchit seule et libère sa minuterie', (
    tester,
  ) async {
    var now = friday;
    await tester.pumpWidget(
      _host(
        ParkParkedCard(
          parkedAt: friday.subtract(const Duration(minutes: 5)),
          timer: ParkingTimer.empty,
          clock: () => now,
          onRelease: () {},
        ),
      ),
    );
    expect(find.text('Garé il y a 5\u00A0min'), findsOneWidget);

    now = friday.add(const Duration(minutes: 3));
    await tester.pump(const Duration(seconds: 21));
    expect(find.text('Garé il y a 8\u00A0min'), findsOneWidget);

    // Démontée : aucune minuterie ne doit survivre.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('feuille « Fin du ticket » : durées, coûts, choix', (
    tester,
  ) async {
    // Écran haut : la liste (paresseuse) construit alors toutes ses lignes.
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    ParkTimerChoice? choice;
    await tester.pumpWidget(
      MaterialApp(
        theme: ParkRadarTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  choice = await showModalBottomSheet<ParkTimerChoice>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => ParkTimerSheet(
                      now: friday,
                      hasTimer: true,
                      reminderSupported: true,
                      tariff: _zone1,
                    ),
                  );
                },
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();

    expect(find.text('Fin du ticket'), findsOneWidget);
    expect(find.textContaining('10 minutes avant la fin'), findsOneWidget);
    expect(find.text('2\u00A0h'), findsOneWidget);
    expect(find.text('jusqu’à 17\u00A0h\u00A005'), findsOneWidget);
    // Toute heure entamée compte : 1 h 30 et 2 h coûtent le même prix.
    expect(find.text('12\u00A0€'), findsNWidgets(2));
    expect(find.text('6\u00A0€'), findsNWidgets(2)); // 30 min et 1 h
    expect(find.text('Supprimer le rappel'), findsOneWidget);

    await tester.tap(find.text('1\u00A0h\u00A030'));
    await tester.pumpAndSettle();
    expect(choice?.duration, const Duration(minutes: 90));
    expect(choice?.isRemoval, isFalse);

    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Supprimer le rappel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer le rappel'));
    await tester.pumpAndSettle();
    expect(choice?.isRemoval, isTrue);
  });

  testWidgets('réglages : chaque changement est remonté tout de suite', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final changes = <AppSettings>[];
    var about = 0;
    var rules = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ParkRadarTheme.light,
        home: Scaffold(
          body: ParkSettingsSheet(
            settings: const AppSettings(),
            version: '1.3.0',
            onChanged: changes.add,
            onAbout: () => about++,
            onOpenTariffRules: () => rules++,
          ),
        ),
      ),
    );

    expect(find.text('Réglages'), findsOneWidget);
    expect(find.textContaining('ParkRadar 1.3.0'), findsOneWidget);
    expect(find.textContaining('dépend du poids'), findsNothing);

    await tester.tap(find.text('Véhicule lourd'));
    await tester.pump();
    expect(changes.last.vehicle, VehicleProfile.heavy);
    expect(find.textContaining('dépend du poids'), findsOneWidget);
    await tester.tap(find.byTooltip('Tarifs officiels'));
    expect(rules, 1);

    await tester.tap(find.text('Carte mobilité inclusion'));
    await tester.pump();
    expect(changes.last.hasPmrPermit, isTrue);

    await tester.tap(find.text('Guidage vocal'));
    await tester.pump();
    expect(changes.last.voiceMuted, isTrue);

    expect(changes.last.prefersFlatMap, isFalse, reason: 'en relief d’office');
    await tester.tap(find.text('Ville en 3D'));
    await tester.pump();
    expect(changes.last.prefersFlatMap, isTrue);

    await tester.tap(find.text('À propos, sources et vos données'));
    expect(about, 1);

    // Deux-roues : la carte PMR ne s'applique pas, l'interrupteur se grise.
    await tester.tap(find.text('Moto, scooter'));
    await tester.pump();
    expect(changes.last.vehicle, VehicleProfile.motorbike);
    final pmr = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, 'Carte mobilité inclusion'),
    );
    expect(pmr.onChanged, isNull);
  });
}
