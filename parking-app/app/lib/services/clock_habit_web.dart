import 'dart:js_interop';

/// « h12 » ou « h11 » là où l'on compte deux fois douze heures.
bool? get browserCountsTwentyFourHours {
  try {
    final cycle = _DateTimeFormat(
      // Une liste vide dit « celle du navigateur » ; `null` est refusé.
      <JSString>[].toJS,
      _Options(hour: 'numeric'),
    ).resolvedOptions().hourCycle;
    return cycle?.startsWith('h2');
  } catch (_) {
    // Navigateur sans Intl : Flutter décidera.
    return null;
  }
}

@JS('Intl.DateTimeFormat')
extension type _DateTimeFormat._(JSObject _) implements JSObject {
  external _DateTimeFormat(JSArray<JSString> locales, _Options options);
  external _Resolved resolvedOptions();
}

extension type _Options._(JSObject _) implements JSObject {
  external factory _Options({String hour});
}

extension type _Resolved._(JSObject _) implements JSObject {
  external String? get hourCycle;
}
