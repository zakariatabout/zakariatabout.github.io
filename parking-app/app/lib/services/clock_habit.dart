/// Horloge du navigateur ; `null` hors d'un navigateur, où Flutter la connaît.
library;

export 'clock_habit_native.dart'
    if (dart.library.js_interop) 'clock_habit_web.dart';
