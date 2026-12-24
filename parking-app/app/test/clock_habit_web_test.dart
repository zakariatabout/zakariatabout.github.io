@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/services/clock_habit.dart';

// `flutter test --platform chrome test/clock_habit_web_test.dart`
void main() {
  test('le navigateur dit comment il compte les heures', () {
    // Sans réponse, tout visiteur du site lirait « 9:00 PM ».
    expect(browserCountsTwentyFourHours, isNotNull);
  });
}
