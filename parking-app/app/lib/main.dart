import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'config.dart';
import 'design_system/design_system.dart';
import 'l10n/l10n.dart';
import 'map/vector_base_map.dart';
import 'models/shared_place.dart';
import 'screens/map_screen.dart';
import 'services/app_settings_store.dart';
import 'services/calibration_store.dart';
import 'services/clock_habit.dart';
import 'services/flutter_test_environment.dart';
import 'services/probability_calibrator.dart';
import 'services/shared_links.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Styles vectoriels : préchargement lancé immédiatement, JAMAIS attendu.
  // Le premier build part sur le repli raster si le parse (quelques ms) n'est
  // pas fini ; MapScreen bascule ensuite via son propre ensureLoaded().
  if (AppConfig.useVectorRenderer && !isFlutterTestEnvironment) {
    unawaited(ensureVectorStylesLoaded());
  }
  // Calibration supervisée : chargée si des paramètres ont été appris,
  // sinon calibrateur identité (comportement honnêtement non calibré).
  final (calibrator, settings) = await (
    CalibrationStore().load(),
    // La langue choisie se lit dès le premier écran.
    SharedPreferencesAppSettingsStore().load(),
  ).wait;
  runApp(
    ParkingApp(
      calibrator: calibrator,
      settings: settings,
      sharedPlaces: SharedLinks.watch().received,
    ),
  );
}

class ParkingApp extends StatefulWidget {
  const ParkingApp({
    super.key,
    this.calibrator = const IdentityProbabilityCalibrator(),
    this.settings = const AppSettings(),
    this.sharedPlaces,
  });

  final ProbabilityCalibrator calibrator;

  /// Réglages au lancement.
  final AppSettings settings;

  /// Lieux reçus d'un proche dans un lien.
  final Stream<SharedPlace>? sharedPlaces;

  @override
  State<ParkingApp> createState() => _ParkingAppState();
}

class _ParkingAppState extends State<ParkingApp> with WidgetsBindingObserver {
  late AppSettings _settings = widget.settings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Le téléphone peut dire comment il compte les heures après coup.
    MediaQuery.alwaysUse24HourFormatOf(context);
    _followHabits();
  }

  @override
  void didChangeLocales(List<Locale>? locales) => _followHabits();

  /// Retour des réglages du téléphone, où l'horloge a pu changer.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _followHabits();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onSettings(AppSettings settings) {
    _settings = settings;
    _followHabits();
  }

  /// Langue, distances et horloge du téléphone, sauf choix contraire.
  void _followHabits() {
    final phone = WidgetsBinding.instance.platformDispatcher;
    final hasChanged = useHabitsOf(
      phone.locales,
      isTwentyFourHours:
          browserCountsTwentyFourHours ?? phone.alwaysUse24HourFormat,
      language: _settings.language,
      units: _settings.units,
    );
    if (hasChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _redrawAll());
      WidgetsBinding.instance.scheduleFrame();
    }
  }

  /// Une phrase déjà à l'écran ne sait pas que la langue a changé : tout se
  /// redessine, sans rien perdre de ce qui est ouvert.
  void _redrawAll() {
    if (!mounted) return;
    void redraw(Element element) {
      element
        ..markNeedsBuild()
        ..visitChildren(redraw);
    }

    redraw(context as Element);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    return MaterialApp(
      title: 'ParkRadar',
      // Teinte la barre du navigateur : celle de la carte, pas le bleu.
      color: (isDark ? ParkRadarTheme.dark : ParkRadarTheme.light)
          .scaffoldBackgroundColor,
      debugShowCheckedModeBanner: false,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      locale: Locale(appLanguage.code),
      supportedLocales: [
        for (final language in AppLanguage.values) Locale(language.code),
      ],
      theme: ParkRadarTheme.light,
      darkTheme: ParkRadarTheme.dark,
      themeMode: ThemeMode.system,
      themeAnimationDuration: ParkRadarMotion.standard,
      themeAnimationCurve: ParkRadarMotion.enter,
      // Sur ordinateur aussi, les listes se tirent à la souris.
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        dragDevices: PointerDeviceKind.values.toSet(),
      ),
      home: MapScreen(
        calibrator: widget.calibrator,
        sharedPlaces: widget.sharedPlaces,
        onSettings: _onSettings,
      ),
    );
  }
}
