import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/l10n/l10n.dart';

/// Chaque test part du français, des mètres et de vingt-quatre heures, quoi
/// qu'ait réglé le précédent.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  tearDown(() {
    useLanguage(AppLanguage.french);
    distanceUnits = DistanceUnits.metric;
    usesTwelveHours = false;
  });
  await testMain();
}
