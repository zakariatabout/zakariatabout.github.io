import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'config.dart';
import 'design_system/design_system.dart';
import 'map/vector_base_map.dart';
import 'models/shared_place.dart';
import 'screens/map_screen.dart';
import 'services/calibration_store.dart';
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
  final calibrator = await CalibrationStore().load();
  runApp(
    ParkingApp(
      calibrator: calibrator,
      sharedPlaces: SharedLinks.watch().received,
    ),
  );
}

class ParkingApp extends StatelessWidget {
  const ParkingApp({
    super.key,
    this.calibrator = const IdentityProbabilityCalibrator(),
    this.sharedPlaces,
  });

  final ProbabilityCalibrator calibrator;

  /// Lieux reçus d'un proche dans un lien.
  final Stream<SharedPlace>? sharedPlaces;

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
      supportedLocales: const [Locale('fr')],
      theme: ParkRadarTheme.light,
      darkTheme: ParkRadarTheme.dark,
      themeMode: ThemeMode.system,
      themeAnimationDuration: ParkRadarMotion.standard,
      themeAnimationCurve: ParkRadarMotion.enter,
      // Sur ordinateur aussi, les listes se tirent à la souris.
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        dragDevices: PointerDeviceKind.values.toSet(),
      ),
      home: MapScreen(calibrator: calibrator, sharedPlaces: sharedPlaces),
    );
  }
}
