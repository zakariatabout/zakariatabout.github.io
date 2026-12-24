import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/widgets/park_about_sheet.dart';

const _sheet = Key('about-sheet');

Future<void> _pumpSheet(
  WidgetTester tester, {
  // Très haut par défaut : la police de test (Ahem) est bien plus large que
  // la police réelle, et la liste ne construit que ce qui est visible.
  Size size = const Size(390, 12000),
  double textScale = 1,
  ThemeData? theme,
  ValueChanged<String>? onOpenLink,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? ParkRadarTheme.light,
      home: Builder(
        builder: (context) {
          final mediaQuery = MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale));
          return MediaQuery(
            data: mediaQuery,
            // Comme dans un showModalBottomSheet : la feuille est posée en
            // bas, sur une surface Material.
            child: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: ParkAboutSheet(version: '1.3.0', onOpenLink: onOpenLink),
              ),
            ),
          );
        },
      ),
    ),
  );
  await tester.pump();
}

ScrollPosition _position(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(
        of: find.byKey(_sheet),
        matching: find.byType(Scrollable),
      ),
    )
    .position;

/// Fait défiler la feuille jusqu'en bas en vérifiant, à chaque pas, qu'aucune
/// erreur de mise en page (débordement) n'a été signalée.
Future<void> _scrollToEndWithoutError(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  for (var step = 0; step < 200; step++) {
    final position = _position(tester);
    if (position.pixels >= position.maxScrollExtent) return;
    await tester.drag(find.byKey(_sheet), const Offset(0, -200));
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'pas $step');
  }
  fail('La feuille ne se termine pas');
}

void main() {
  group('contenu', () {
    testWidgets('affiche les quatre sections et la version', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpSheet(tester);

      // 1. L'app : nom, version, promesse honnête.
      expect(find.text('ParkRadar'), findsOneWidget);
      expect(find.text('Version 1.3.0'), findsOneWidget);
      expect(find.text(ParkAboutSheet.summary), findsOneWidget);
      expect(find.textContaining('pas des garanties'), findsOneWidget);
      expect(
        find.textContaining('La signalisation sur place prévaut'),
        findsOneWidget,
      );

      // 2. Vos données : quelques puces factuelles.
      expect(find.text('Vos données'), findsOneWidget);
      expect(ParkAboutSheet.dataFacts.length, inInclusiveRange(4, 9));
      for (final fact in ParkAboutSheet.dataFacts) {
        expect(find.text(fact), findsOneWidget);
      }
      expect(find.textContaining('Pas de compte'), findsOneWidget);
      expect(find.textContaining('pas de publicité'), findsOneWidget);

      // 3. Sources et licences : une ligne par source.
      expect(find.text('Sources et licences'), findsOneWidget);
      for (final source in ParkAboutSheet.sources) {
        expect(find.text(source.name), findsOneWidget);
        expect(find.text(source.notice), findsOneWidget);
        expect(find.text(source.displayUrl), findsOneWidget);
      }
      expect(find.textContaining('© OpenMapTiles'), findsOneWidget);
      // Mention au format demandé par Paris Data : jeux, producteur, date
      // (lecture en direct), licence.
      expect(
        find.textContaining(
          'Ville de Paris, données lues en direct, sous licence ODbL.',
        ),
        findsOneWidget,
      );
      // La zone à trafic limité de Paris.
      expect(
        find.textContaining('sous Licence Ouverte (Etalab)'),
        findsOneWidget,
      );

      // 4. Limites connues.
      expect(find.text('Limites connues'), findsOneWidget);
      for (final limit in ParkAboutSheet.limits) {
        expect(find.text(limit), findsOneWidget);
      }
      expect(
        find.textContaining('pas encore été vérifié par des relevés'),
        findsOneWidget,
      );
      expect(find.textContaining('Pas de trafic en direct'), findsOneWidget);
      expect(find.textContaining('Tarifs et horaires indicatifs'), findsOne);

      // Les titres sont annoncés comme des titres aux lecteurs d'écran.
      for (final title in const [
        'ParkRadar',
        'Vos données',
        'Sources et licences',
        'Limites connues',
      ]) {
        expect(
          tester.getSemantics(find.text(title)),
          matchesSemantics(label: title, isHeader: true),
        );
      }
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });

    testWidgets('le partage communautaire est décrit au conditionnel', (
      tester,
    ) async {
      await _pumpSheet(tester);

      // Le texte doit rester vrai si le service communautaire n'est pas
      // déployé : le partage n'est annoncé que « si ce service répond ».
      final community = ParkAboutSheet.dataFacts.singleWhere(
        (fact) => fact.startsWith('Communauté'),
      );
      expect(community, contains('pas le point exact'));
      expect(community, contains('facultatif'));
      expect(community, contains('n’est proposé que si ce service répond'));
      expect(community, contains('jamais votre position exacte'));
      expect(find.text(community), findsOneWidget);
    });

    testWidgets('les précisions envoyées et l’effacement sont annoncés', (
      tester,
    ) async {
      await _pumpSheet(tester);

      // Ces formulations suivent le code : itinéraire à 5 décimales,
      // destination à 4 décimales, bouton « Effacer mes données locales »,
      // position de la voiture transmise seulement par « Retrouver ma voiture ».
      expect(find.textContaining('arrondies au mètre'), findsOneWidget);
      expect(
        find.textContaining('arrondies à une dizaine de mètres'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Vous pouvez tout effacer dans Réglages'),
        findsOneWidget,
      );
      expect(find.textContaining('Retrouver ma voiture'), findsOneWidget);
      // Les photos de rue : ce qu'Apple reçoit, et ce qu'il ne reçoit pas.
      final photos = ParkAboutSheet.dataFacts.singleWhere(
        (fact) => fact.contains('Apple'),
      );
      expect(photos, startsWith('Sur iPhone'));
      expect(photos, contains('Votre position n’y est pas jointe'));
      expect(find.textContaining('pas les places libres'), findsOneWidget);
      // Le partage ne part que d'un geste, sans la position du moment.
      expect(
        find.textContaining('ni votre position du moment, ni votre nom'),
        findsOneWidget,
      );
    });

    test('les sources pointent vers des adresses https distinctes', () {
      final all = [
        ...ParkAboutSheet.sources,
        ...ParkAboutSheet.streetSources,
        ...ParkAboutSheet.liveSources,
      ];
      final urls = all.map((source) => source.url).toList();
      expect(urls.toSet().length, urls.length);
      for (final source in all) {
        final uri = Uri.parse(source.url);
        expect(uri.scheme, 'https', reason: source.name);
        expect(uri.host, isNotEmpty, reason: source.name);
        expect(source.displayUrl, isNot(contains('://')));
        expect(source.displayUrl, isNot(startsWith('www.')));
        expect(source.displayUrl, isNot(endsWith('/')));
      }
      expect(urls, contains('https://www.openstreetmap.org/copyright'));
      expect(urls, contains('https://openmaptiles.org/'));
      expect(urls, contains('https://www.openstreetmap.org/fixthemap'));
    });
  });

  testWidgets('les villes se déplient, chacune avec sa licence', (
    tester,
  ) async {
    final opened = <String>[];
    await _pumpSheet(tester, onOpenLink: opened.add);

    for (final (group, sources, city, mention) in [
      (
        const Key('about-streets'),
        ParkAboutSheet.streetSources,
        'New York',
        'NYC DOT',
      ),
      (
        const Key('about-live'),
        ParkAboutSheet.liveSources,
        'Singapore',
        'Singapore Open Data Licence version 1.0',
      ),
    ]) {
      expect(find.text(city), findsNothing);
      await tester.ensureVisible(find.byKey(group));
      await tester.tap(find.byKey(group));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.text('${sources.length} sources'), findsOneWidget);
      for (final source in sources) {
        final tile = find.descendant(
          of: find.byKey(group),
          matching: find.byKey(ValueKey('about-source-${source.url}')),
        );
        expect(tile, findsOneWidget, reason: source.name);
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        expect(opened.last, source.url);
      }
      expect(
        find.descendant(
          of: find.byKey(group),
          matching: find.textContaining(mention),
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byKey(group));
      await tester.tap(
        find.descendant(
          of: find.byKey(group),
          matching: find.text('${sources.length} sources'),
        ),
      );
      await tester.pumpAndSettle();
    }
  });

  group('liens', () {
    testWidgets('un appui ouvre l’adresse de la source via onOpenLink', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final opened = <String>[];
      await _pumpSheet(tester, onOpenLink: opened.add);

      await tester.tap(find.text('OpenStreetMap'));
      await tester.pump();
      expect(opened, ['https://www.openstreetmap.org/copyright']);

      // Chaque ligne ouvre exactement son adresse.
      opened.clear();
      for (final source in ParkAboutSheet.sources) {
        await tester.tap(find.byKey(ValueKey('about-source-${source.url}')));
        await tester.pump();
      }
      expect(opened, [for (final source in ParkAboutSheet.sources) source.url]);

      // Chaque ligne est annoncée comme un lien activable, libellé compris.
      final first = ParkAboutSheet.sources.first;
      expect(
        tester.getSemantics(find.byKey(ValueKey('about-source-${first.url}'))),
        matchesSemantics(
          label: '${first.name}. ${first.notice}',
          hint: 'Ouvre ${first.displayUrl}',
          isLink: true,
          hasTapAction: true,
        ),
      );

      // Cibles tactiles d'au moins 48 pt, toutes étiquetées.
      for (final source in ParkAboutSheet.sources) {
        final size = tester.getSize(
          find.byKey(ValueKey('about-source-${source.url}')),
        );
        expect(
          size.height,
          greaterThanOrEqualTo(ParkRadarSizes.minimumTouchTarget),
          reason: source.name,
        );
      }
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });

    testWidgets('sans onOpenLink, les liens sont de simples textes', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pumpSheet(tester);

      final first = ParkAboutSheet.sources.first;
      expect(
        find.descendant(
          of: find.byKey(ValueKey('about-source-${first.url}')),
          matching: find.byType(InkWell),
        ),
        findsNothing,
      );
      expect(find.byIcon(Icons.open_in_new), findsNothing);
      // L'adresse reste lisible pour être recopiée.
      expect(find.text('openstreetmap.org/copyright'), findsOneWidget);

      final node = tester.getSemantics(
        find.byKey(ValueKey('about-source-${first.url}')),
      );
      expect(
        node,
        matchesSemantics(
          label: '${first.name}\n${first.notice}\n${first.displayUrl}',
        ),
      );
      semantics.dispose();
    });
  });

  group('mise en page', () {
    testWidgets('aucun débordement à 320 px en texte ×1,6', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpSheet(
        tester,
        size: const Size(320, 568),
        textScale: 1.6,
        onOpenLink: (_) {},
      );

      // La feuille ne dépasse pas 78 % de l'écran et défile.
      expect(
        tester.getSize(find.byKey(_sheet)).height,
        lessThanOrEqualTo(568 * 0.78 + 0.01),
      );
      expect(_position(tester).maxScrollExtent, greaterThan(0));
      expect(tester.getSize(find.byKey(_sheet)).width, 320);

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await _scrollToEndWithoutError(tester);
      expect(find.text(ParkAboutSheet.independenceNote), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });

    testWidgets('aucun débordement à 320 px sans lien, texte ×1,6', (
      tester,
    ) async {
      await _pumpSheet(tester, size: const Size(320, 568), textScale: 1.6);
      await _scrollToEndWithoutError(tester);
      expect(find.text(ParkAboutSheet.independenceNote), findsOneWidget);
    });

    testWidgets('thème sombre : couleurs du thème et contraste', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final opened = <String>[];
      await _pumpSheet(
        tester,
        theme: ParkRadarTheme.dark,
        onOpenLink: opened.add,
      );

      expect(find.text('ParkRadar'), findsOneWidget);
      expect(find.text('Vos données'), findsOneWidget);
      expect(find.text('Sources et licences'), findsOneWidget);
      expect(find.text('Limites connues'), findsOneWidget);

      // L'encadré reprend le ton « info » du thème actif, pas une couleur
      // figée.
      final box = tester.widget<DecoratedBox>(
        find.byKey(const Key('about-disclaimer')),
      );
      final decoration = box.decoration as BoxDecoration;
      expect(decoration.color, ParkRadarColors.dark.info.background);
      expect(decoration.color, isNot(ParkRadarColors.light.info.background));
      final disclaimer = tester.widget<Text>(
        find.text(ParkAboutSheet.disclaimer),
      );
      expect(disclaimer.style?.color, ParkRadarColors.dark.info.foreground);

      // Le lien prend la couleur primaire du thème sombre.
      final link = tester.widget<Text>(
        find.text('openstreetmap.org/copyright'),
      );
      expect(link.style?.color, ParkRadarTheme.dark.colorScheme.primary);

      await tester.tap(find.text('OpenMapTiles'));
      expect(opened, ['https://openmaptiles.org/']);

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  });
}
