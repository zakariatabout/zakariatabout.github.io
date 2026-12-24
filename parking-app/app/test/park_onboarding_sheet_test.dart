import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/widgets/park_onboarding_sheet.dart';

Widget _host(Widget child, {ThemeData? theme, double textScale = 1}) =>
    MaterialApp(
      theme: theme ?? ParkRadarTheme.light,
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(320, 900),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(body: child),
      ),
    );

void main() {
  testWidgets('trois lignes, dont l’honnêteté sur les places', (tester) async {
    var started = 0;
    var about = 0;
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _host(
        ParkOnboardingSheet(onStart: () => started++, onAbout: () => about++),
      ),
    );

    expect(find.text('Bienvenue dans ParkRadar'), findsOneWidget);
    expect(find.text('Dites où vous allez'), findsOneWidget);
    expect(find.text('Laissez-vous guider'), findsOneWidget);
    expect(find.text('Le panneau a le dernier mot'), findsOneWidget);
    // Aucune promesse : le seul emploi du mot « garantie » est sa négation.
    expect(
      find.text('Aucune place n’est réservée ni garantie.'),
      findsOneWidget,
    );
    expect(find.textContaining('garanti'), findsOneWidget);
    // Lu en cinq secondes : trente mots en tout, titres compris.
    final words = [
      for (final text in tester.widgetList<Text>(find.byType(Text)))
        ...text.data!.split(RegExp(r'[\s·]+')).where((word) => word.isNotEmpty),
    ];
    expect(words.length, lessThan(50));

    // La police de test est large : les boutons sont sous le pli de la
    // feuille défilante, on les amène à l'écran avant de les toucher.
    await tester.ensureVisible(find.text('Commencer'));
    await tester.pump();
    await tester.tap(find.text('Commencer'));
    await tester.ensureVisible(
      find.text('Sans compte ni publicité · Vos données'),
    );
    await tester.pump();
    await tester.tap(find.text('Sans compte ni publicité · Vos données'));
    expect([started, about], [1, 1]);
  });

  testWidgets('sans lien « À propos », seul « Commencer » est proposé', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_host(ParkOnboardingSheet(onStart: () {})));
    expect(find.text('Commencer'), findsOneWidget);
    expect(find.text('Sans compte ni publicité · Vos données'), findsNothing);
  });

  testWidgets('petit écran, texte agrandi, thème sombre : aucun débordement', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _host(
        ParkOnboardingSheet(onStart: () {}, onAbout: () {}),
        theme: ParkRadarTheme.dark,
        textScale: 1.6,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Bienvenue dans ParkRadar'), findsOneWidget);
  });

  test('le drapeau « bienvenue vue » survit à l’enregistrement', () {
    const seen = AppSettings(onboardingSeen: true);
    expect(AppSettings.fromJson(seen.toJson()).onboardingSeen, isTrue);
    // Réglages enregistrés par une version antérieure : bienvenue à montrer.
    expect(AppSettings.fromJson({'vehicle': 'car'}).onboardingSeen, isFalse);
    expect(
      const AppSettings().copyWith(voiceMuted: true).onboardingSeen,
      isFalse,
    );
    expect(seen.copyWith(voiceMuted: true).onboardingSeen, isTrue);
    expect(seen == const AppSettings(), isFalse);
  });
}
