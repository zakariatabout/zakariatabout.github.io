import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/l10n/l10n.dart';
import 'package:parking_app/main.dart';
import 'package:parking_app/screens/map_screen.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<BuildContext> open(
    WidgetTester tester,
    List<Locale> phone, {
    AppSettings settings = const AppSettings(),
  }) async {
    tester.platformDispatcher.localesTestValue = phone;
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await SharedPreferencesAppSettingsStore().save(settings);
    await tester.pumpWidget(ParkingApp(settings: settings));
    // Rien n'attend un chargement : l'écran est là dès la première image.
    return tester.element(find.byType(MapScreen));
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  /// Les menus et les libellés fournis par le système parlent la même langue.
  testWidgets('tout le système parle français', (tester) async {
    final context = await open(tester, const [Locale('fr', 'FR')]);

    expect(Localizations.localeOf(context), const Locale('fr'));
    final material = MaterialLocalizations.of(context);
    expect(material.pasteButtonLabel, 'Coller');
    expect(material.selectAllButtonLabel, 'Tout sélectionner');
    expect(CupertinoLocalizations.of(context).cutButtonLabel, 'Couper');
    expect(WidgetsLocalizations.of(context).copyButtonLabel, 'Copier');
    await close(tester);
  });

  testWidgets('la langue, les distances et l’horloge suivent le téléphone', (
    tester,
  ) async {
    final context = await open(tester, const [
      Locale('ja', 'JP'),
      Locale('de', 'CH'),
    ]);
    expect(appLanguage, AppLanguage.german);
    expect(appRegion, 'CH');
    expect(distanceUnits, DistanceUnits.metric);
    expect(usesTwelveHours, isTrue);
    expect(MaterialLocalizations.of(context).pasteButtonLabel, 'Einsetzen');

    tester.platformDispatcher.alwaysUse24HourFormatTestValue = true;
    addTearDown(tester.platformDispatcher.clearAlwaysUse24HourTestValue);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(usesTwelveHours, isFalse);

    tester.platformDispatcher.localesTestValue = const [Locale('en', 'GB')];
    await tester.pump();
    await tester.pump();
    expect(appLanguage, AppLanguage.english);
    expect(distanceUnits, DistanceUnits.yards);
    expect(MaterialLocalizations.of(context).pasteButtonLabel, 'Paste');
    await close(tester);
  });

  testWidgets('une langue que l’app ne parle pas donne l’anglais', (
    tester,
  ) async {
    await open(tester, const [Locale('ja', 'JP')]);
    expect(appLanguage, AppLanguage.english);
    expect(appRegion, 'US');
    expect(distanceUnits, DistanceUnits.metric);
    await close(tester);
  });

  testWidgets('la langue choisie passe avant celle du téléphone', (
    tester,
  ) async {
    await open(
      tester,
      const [Locale('en', 'US')],
      settings: const AppSettings(
        language: AppLanguage.spanish,
        units: DistanceUnits.metric,
      ),
    );
    expect(appLanguage, AppLanguage.spanish);
    expect(distanceUnits, DistanceUnits.metric);
    await close(tester);
  });
}
