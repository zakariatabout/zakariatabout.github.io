import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/models/saved_place.dart';
import 'package:parking_app/widgets/park_saved_places.dart';

const _homeKey = Key('saved-place-home');
const _workKey = Key('saved-place-work');
const _clearKey = Key('saved-places-clear-recents');

final _morning = DateTime(2026, 11, 13, 8, 30);

/// Emplacements distincts, espacés d'environ 110 m.
LatLng _spot(int index) => LatLng(48.80 + index * 0.001, 2.30);

SavedPlace _address(String displayName, int index) =>
    SavedPlace.fromAddress(displayName: displayName, position: _spot(index));

final _home = _address('12 Rue Oberkampf 75011 Paris', 1);
final _work = _address('10 rue de Rivoli, 75004 Paris', 2);
final _eiffel = _address('Tour Eiffel, 75007 Paris', 3);
final _mamie = _address(
  '5 Rue des Martyrs 75009 Paris',
  4,
).copyWith(label: 'Chez Mamie');
final _bastille = _address('3 Place de la Bastille 75004 Paris', 5);
final _louvre = _address('Musée du Louvre', 6);

/// Domicile et Travail définis, 2 favoris (Chez Mamie en tête), 2 récents
/// (Louvre en tête).
SavedPlaces _fullPlaces() => SavedPlaces.empty
    .withHome(_home)
    .withWork(_work)
    .addFavorite(_eiffel)
    .addFavorite(_mamie)
    .recordRecent(_bastille, at: _morning)
    .recordRecent(_louvre, at: _morning.add(const Duration(hours: 1)));

class _Taps {
  final selected = <SavedPlace>[];
  final left = <SavedPlace>[];
  final defined = <SavedPlaceKind>[];
  final removed = <SavedPlace>[];
  int cleared = 0;
}

Future<_Taps> _pumpPanel(
  WidgetTester tester,
  SavedPlaces places, {
  Size size = const Size(360, 800),
  double textScale = 1,
  ThemeData? theme,
  int maxRows = 4,
  bool removable = true,
  bool clearable = true,
  bool canLeave = true,
  EdgeInsets padding = const EdgeInsets.all(ParkRadarSpacing.md),
}) async {
  final taps = _Taps();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? ParkRadarTheme.light,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          // Comme dans l'app : contenu d'une feuille basse défilante.
          child: Scaffold(
            body: SingleChildScrollView(
              padding: padding,
              child: ParkSavedPlacesPanel(
                places: places,
                onSelect: taps.selected.add,
                onGo: canLeave ? taps.left.add : null,
                onDefine: taps.defined.add,
                onRemove: removable ? taps.removed.add : null,
                onClearRecents: clearable ? () => taps.cleared++ : null,
                maxRows: maxRows,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return taps;
}

Finder _rows() => find.byWidgetPredicate((widget) {
  final key = widget.key;
  return key is ValueKey<String> && key.value.startsWith('saved-place-row-');
});

void main() {
  testWidgets('rien d’enregistré : seulement deux pastilles « Définir »', (
    tester,
  ) async {
    final taps = await _pumpPanel(tester, SavedPlaces.empty);

    expect(find.text('Domicile'), findsOneWidget);
    expect(find.text('Travail'), findsOneWidget);
    expect(find.text('Définir'), findsNWidgets(2));
    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    expect(find.byIcon(Icons.work_outline_rounded), findsOneWidget);
    expect(_rows(), findsNothing);
    expect(find.byKey(_clearKey), findsNothing);
    // Pas de phrase d'état vide : les deux pastilles suffisent.
    expect(find.byType(Text), findsNWidgets(4));

    await tester.tap(find.byKey(_homeKey));
    await tester.tap(find.byKey(_workKey));
    // L'appui long sur une pastille vide mène lui aussi au choix du lieu.
    await tester.longPress(find.byKey(_homeKey));
    await tester.pumpAndSettle();

    expect(taps.defined, [
      SavedPlaceKind.home,
      SavedPlaceKind.work,
      SavedPlaceKind.home,
    ]);
    expect(taps.selected, isEmpty);
  });

  testWidgets('pastilles définies : adresse courte, y aller, changer', (
    tester,
  ) async {
    final places = SavedPlaces.empty.withHome(_home);
    final taps = await _pumpPanel(tester, places);

    expect(find.text('12 Rue Oberkampf'), findsOneWidget);
    expect(find.byIcon(Icons.home_rounded), findsOneWidget);
    // Le travail, lui, reste à définir.
    expect(find.text('Définir'), findsOneWidget);
    expect(find.byIcon(Icons.work_outline_rounded), findsOneWidget);

    await tester.tap(find.byKey(_homeKey));
    await tester.pumpAndSettle();
    expect(taps.selected, [places.home]);
    expect(taps.defined, isEmpty);

    await tester.longPress(find.byKey(_homeKey));
    await tester.pumpAndSettle();
    expect(taps.defined, [SavedPlaceKind.home]);
    expect(taps.selected, hasLength(1));

    await tester.tap(find.byKey(_workKey));
    await tester.pumpAndSettle();
    expect(taps.defined, [SavedPlaceKind.home, SavedPlaceKind.work]);
  });

  testWidgets('deux pastilles vides laissent passer les lieux récents', (
    tester,
  ) async {
    double top(Finder finder) => tester.getTopLeft(finder).dy;

    final full = _fullPlaces();
    final unset = SavedPlaces(favorites: full.favorites, recents: full.recents);
    await _pumpPanel(tester, unset, canLeave: true);
    expect(top(_rows().first), lessThan(top(find.byKey(_homeKey))));
    expect(top(_rows().last), lessThan(top(find.byKey(_homeKey))));

    // Un domicile défini reprend la première place.
    await _pumpPanel(tester, unset.withHome(_home), canLeave: true);
    expect(top(find.byKey(_homeKey)), lessThan(top(_rows().first)));
  });

  testWidgets('liste : favoris d’abord, puis récents, sur deux lignes', (
    tester,
  ) async {
    final taps = await _pumpPanel(tester, _fullPlaces());

    expect(_rows(), findsNWidgets(4));
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(2));
    expect(find.byIcon(Icons.history_rounded), findsNWidgets(2));
    // Libellé + adresse secondaire, sans répéter le libellé.
    expect(find.text('Chez Mamie'), findsOneWidget);
    expect(find.text('5 Rue des Martyrs 75009 Paris'), findsOneWidget);
    expect(find.text('Tour Eiffel'), findsOneWidget);
    expect(find.text('75007 Paris'), findsOneWidget);
    expect(find.text('3 Place de la Bastille'), findsOneWidget);
    expect(find.text('75004 Paris'), findsOneWidget);
    expect(find.text('Musée du Louvre'), findsOneWidget);

    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(top('Domicile'), lessThan(top('Chez Mamie')));
    expect(top('Chez Mamie'), lessThan(top('Tour Eiffel')));
    expect(top('Tour Eiffel'), lessThan(top('Musée du Louvre')));
    expect(top('Musée du Louvre'), lessThan(top('3 Place de la Bastille')));
    expect(top('3 Place de la Bastille'), lessThan(top('Effacer les récents')));

    await tester.tap(find.text('Chez Mamie'));
    await tester.tap(find.text('Musée du Louvre'));
    await tester.pumpAndSettle();

    expect(taps.selected.map((place) => place.label), [
      'Chez Mamie',
      'Musée du Louvre',
    ]);
    expect(taps.selected.first.kind, SavedPlaceKind.favorite);
    expect(taps.selected.last.kind, SavedPlaceKind.recent);
    expect(taps.removed, isEmpty);
  });

  testWidgets('la flèche fait partir tout de suite', (tester) async {
    final taps = await _pumpPanel(tester, _fullPlaces());

    await tester.tap(find.byTooltip('Partir vers le domicile'));
    await tester.tap(find.byTooltip('Partir vers le travail'));
    await tester.tap(find.byTooltip('Partir vers Chez Mamie'));
    await tester.tap(find.byTooltip('Partir vers Musée du Louvre'));
    await tester.pumpAndSettle();

    expect(taps.left.map((place) => place.label), [
      'Domicile',
      'Travail',
      'Chez Mamie',
      'Musée du Louvre',
    ]);
    expect(taps.selected, isEmpty);

    // Un raccourci à définir n'a nulle part où mener.
    await _pumpPanel(tester, SavedPlaces.empty);
    expect(find.byIcon(Icons.navigation), findsNothing);
    await _pumpPanel(tester, _fullPlaces(), canLeave: false);
    expect(find.byIcon(Icons.navigation), findsNothing);
  });

  testWidgets('glisser une ligne vers la gauche la retire', (tester) async {
    final taps = await _pumpPanel(tester, _fullPlaces());

    await tester.drag(find.text('Chez Mamie'), const Offset(-330, 0));
    await tester.pumpAndSettle();
    expect(taps.removed.map((place) => place.label), ['Chez Mamie']);

    await tester.drag(find.text('Musée du Louvre'), const Offset(330, 0));
    await tester.pumpAndSettle();
    expect(taps.removed, hasLength(1), reason: 'vers la droite, rien');
    expect(taps.selected, isEmpty);
  });

  testWidgets('sans onRemove ni onClearRecents : ni geste ni lien', (
    tester,
  ) async {
    await _pumpPanel(tester, _fullPlaces(), removable: false, clearable: false);

    expect(_rows(), findsNWidgets(4));
    expect(find.byType(Dismissible), findsNothing);
    expect(find.byKey(_clearKey), findsNothing);
    expect(find.text('Effacer les récents'), findsNothing);
  });

  testWidgets('« Effacer les récents » seulement s’il y a des récents', (
    tester,
  ) async {
    final taps = await _pumpPanel(tester, _fullPlaces());

    await tester.tap(find.text('Effacer les récents'));
    await tester.pumpAndSettle();
    expect(taps.cleared, 1);

    await _pumpPanel(tester, _fullPlaces().clearRecents());
    expect(_rows(), findsNWidgets(2));
    expect(find.text('Effacer les récents'), findsNothing);
  });

  testWidgets('maxRows borne la liste, favoris servis les premiers', (
    tester,
  ) async {
    var places = _fullPlaces();
    for (var index = 10; index < 13; index++) {
      places = places.addFavorite(_address('$index Rue du Test', index));
    }
    expect(places.favorites, hasLength(5));

    await _pumpPanel(tester, places, maxRows: 3);
    expect(_rows(), findsNWidgets(3));
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(3));
    expect(find.byIcon(Icons.history_rounded), findsNothing);
    // Aucun récent visible : rien à effacer d'ici.
    expect(find.text('Effacer les récents'), findsNothing);

    await _pumpPanel(tester, places, maxRows: 6);
    expect(_rows(), findsNWidgets(6));
    expect(find.byIcon(Icons.star_rounded), findsNWidgets(5));
    expect(find.byIcon(Icons.history_rounded), findsOneWidget);
    expect(find.text('Musée du Louvre'), findsOneWidget);
    expect(find.text('3 Place de la Bastille'), findsNothing);
    expect(find.text('Effacer les récents'), findsOneWidget);

    await _pumpPanel(tester, places, maxRows: 0);
    expect(_rows(), findsNothing);
    expect(find.text('Domicile'), findsOneWidget);

    // Par défaut : quatre lignes.
    await _pumpPanel(tester, places);
    expect(_rows(), findsNWidgets(4));
  });

  testWidgets('deux lieux au même endroit ne cassent pas la liste', (
    tester,
  ) async {
    // Construit à la main, sans passer par les opérations qui dédoublonnent.
    final twice = SavedPlaces(
      favorites: [_eiffel.copyWith(kind: SavedPlaceKind.favorite)],
      recents: [_bastille, _bastille, _eiffel],
    );

    final taps = await _pumpPanel(tester, twice);

    expect(tester.takeException(), isNull);
    expect(_rows(), findsNWidgets(4));
    await tester.tap(find.byKey(const ValueKey('saved-place-row-2')));
    await tester.pumpAndSettle();
    expect(taps.selected.single, _bastille);
  });

  testWidgets('libellés d’accessibilité utiles et cibles d’au moins 48 pt', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final taps = await _pumpPanel(
      tester,
      _fullPlaces().withWork(null),
      size: const Size(360, 900),
    );

    expect(
      find.bySemanticsLabel('Domicile, 12 Rue Oberkampf, y aller'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Définir le lieu de travail'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Favori, Chez Mamie, 5 Rue des Martyrs 75009 Paris, y aller',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('Favori, Tour Eiffel, 75007 Paris, y aller'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('Destination récente, Musée du Louvre, y aller'),
      findsOneWidget,
    );
    expect(find.byTooltip('Partir vers Tour Eiffel'), findsOneWidget);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    const minimum = ParkRadarSizes.minimumTouchTarget;
    expect(
      tester.getSize(find.byKey(_homeKey)).height,
      greaterThanOrEqualTo(minimum),
    );
    for (final row in _rows().evaluate()) {
      expect(row.size!.height, greaterThanOrEqualTo(minimum));
    }
    final leave = tester.getSize(find.byTooltip('Partir vers Tour Eiffel'));
    expect(leave.width, greaterThanOrEqualTo(minimum));
    expect(leave.height, greaterThanOrEqualTo(minimum));
    expect(
      tester.getSize(find.byKey(_clearKey)).height,
      greaterThanOrEqualTo(minimum),
    );

    // Un lecteur d'écran déclenche les mêmes gestes que le doigt.
    tester.semantics.tap(
      find.semantics.byLabel('Domicile, 12 Rue Oberkampf, y aller'),
    );
    tester.semantics.longPress(
      find.semantics.byLabel('Domicile, 12 Rue Oberkampf, y aller'),
    );
    tester.semantics.tap(find.semantics.byLabel('Définir le lieu de travail'));
    tester.semantics.tap(
      find.semantics.byLabel('Favori, Tour Eiffel, 75007 Paris, y aller'),
    );
    tester.semantics.customAction(
      find.semantics.byLabel('Destination récente, Musée du Louvre, y aller'),
      const CustomSemanticsAction(label: 'Retirer des récents'),
    );
    await tester.pumpAndSettle();
    expect(taps.removed.map((place) => place.label), ['Musée du Louvre']);

    expect(taps.selected.map((place) => place.label), [
      'Domicile',
      'Tour Eiffel',
    ]);
    expect(taps.defined, [SavedPlaceKind.home, SavedPlaceKind.work]);
    semantics.dispose();
  });

  testWidgets('pastilles côte à côte, puis empilées quand la place manque', (
    tester,
  ) async {
    await _pumpPanel(tester, _fullPlaces());
    var home = tester.getRect(find.byKey(_homeKey));
    var work = tester.getRect(find.byKey(_workKey));
    expect(home.top, work.top);
    expect(home.right, lessThan(work.left));
    expect(home.width, work.width);
    expect(home.height, work.height);

    await _pumpPanel(
      tester,
      _fullPlaces(),
      size: const Size(320, 568),
      textScale: 1.6,
    );
    home = tester.getRect(find.byKey(_homeKey));
    work = tester.getRect(find.byKey(_workKey));
    expect(home.left, work.left);
    expect(home.bottom, lessThan(work.top));
    expect(home.width, 320 - 2 * ParkRadarSpacing.md);
  });

  testWidgets('aucun débordement à 320 px de large', (tester) async {
    final places = SavedPlaces.empty
        .withHome(
          _address(
            '128 bis Boulevard de la Villette et du Faubourg Saint-Martin '
            '75019 Paris',
            1,
          ),
        )
        .withWork(_work)
        .addFavorite(
          _address(
            'Conservatoire national supérieur de musique et de danse de '
            'Paris, 209 Avenue Jean Jaurès, 75019 Paris',
            8,
          ),
        )
        .addFavorite(_mamie)
        .recordRecent(_bastille, at: _morning)
        .recordRecent(
          _address('Rue', 7).copyWith(
            label: 'Unlibellésansaucuneespacequinepeutpasêtrecoupéproprement',
          ),
          at: _morning,
        );

    for (final textScale in [1.0, 1.6, 2.0]) {
      await _pumpPanel(
        tester,
        places,
        size: const Size(320, 568),
        textScale: textScale,
      );
      expect(tester.takeException(), isNull, reason: 'texte ×$textScale');
      expect(_rows(), findsNWidgets(4), reason: 'texte ×$textScale');
    }

    // La feuille de l'app a des marges de 16 px : le panneau n'a alors que
    // 288 px, et il tient aussi dans une feuille encore plus étroite.
    await _pumpPanel(
      tester,
      places,
      size: const Size(320, 568),
      textScale: 1.6,
      padding: const EdgeInsets.symmetric(horizontal: ParkRadarSpacing.xl),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(ParkSavedPlacesPanel)).width, 256);
  });

  testWidgets('texte agrandi ×1,6 à 320 px : toujours utilisable', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final taps = await _pumpPanel(
      tester,
      _fullPlaces(),
      size: const Size(320, 568),
      textScale: 1.6,
    );

    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    await tester.tap(find.byKey(_workKey));
    await tester.ensureVisible(find.byKey(_clearKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_clearKey));
    await tester.pumpAndSettle();

    expect(taps.selected.single.label, 'Travail');
    expect(taps.cleared, 1);
    semantics.dispose();
  });

  testWidgets('thème sombre : même contenu, sans exception, lisible', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final taps = await _pumpPanel(
      tester,
      _fullPlaces().withWork(null),
      theme: ParkRadarTheme.dark,
    );

    expect(tester.takeException(), isNull);
    expect(find.text('12 Rue Oberkampf'), findsOneWidget);
    expect(find.text('Définir'), findsOneWidget);
    expect(_rows(), findsNWidgets(4));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    // Les teintes viennent des jetons sombres, pas de couleurs figées.
    const dark = ParkRadarColors.dark;
    Material chip(Key key) => tester.widget<Material>(
      find
          .descendant(of: find.byKey(key), matching: find.byType(Material))
          .first,
    );
    expect(chip(_homeKey).color, dark.info.background);
    expect(chip(_workKey).color, dark.neutral.background);

    await tester.tap(find.byKey(_homeKey));
    await tester.pumpAndSettle();
    expect(taps.selected.single.label, 'Domicile');
    semantics.dispose();
  });
}
