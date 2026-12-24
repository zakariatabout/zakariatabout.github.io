import 'package:latlong2/latlong.dart';

import '../config.dart';

/// Un lieu qu'on envoie à un proche dans un lien, ou qu'on en reçoit.
class SharedPlace {
  const SharedPlace(this.position, {this.name, this.isCar = false});

  /// Lieu qu'annonce la fin d'un lien (« voiture=48.85606,2.36012 ») ; `null`
  /// si elle n'en annonce pas.
  static SharedPlace? read(String fragment) {
    final String text;
    try {
      // Certaines messageries récrivent la virgule et le « = ».
      text = Uri.decodeComponent(fragment);
    } on ArgumentError {
      return null;
    } on FormatException {
      return null;
    }
    final match = _pattern.firstMatch(text);
    if (match == null) return null;
    final latitude = double.parse(match[3]!);
    final longitude = double.parse(match[4]!);
    if (latitude.abs() > 90 || longitude.abs() > 180) return null;
    final name = _tidy(match[2] ?? '');
    return SharedPlace(
      LatLng(latitude, longitude),
      name: name.isEmpty ? null : name,
      isCar: match[1] != null,
    );
  }

  static const _car = 'voiture';
  static const _place = 'lieu';
  static final _pattern = RegExp(
    '^/?(?:($_car)=|$_place=(?:(.*),)?)'
    r'(-?\d{1,3}(?:\.\d+)?),(-?\d{1,3}(?:\.\d+)?)$',
    dotAll: true,
  );

  /// Une virgule séparerait un titre de son adresse, et un nom reçu n'a pas à
  /// remplir l'écran.
  static String _tidy(String name) {
    final words = name.replaceAll(RegExp(r'[,\s\p{C}]+', unicode: true), ' ');
    final letters = words.trim().runes;
    return String.fromCharCodes(letters.take(80)).trim();
  }

  final LatLng position;
  final String? name;

  /// Une voiture garée : on vient la rejoindre à pied.
  final bool isCar;

  /// Le lien : l'app dans un navigateur, ouverte sur ce lieu.
  ///
  /// Le lieu suit le « # ». Un navigateur garde pour lui ce qui vient après :
  /// le serveur du site ne l'apprend pas.
  String get link {
    final name = _tidy(this.name ?? '');
    return '$kWebAppUrl#${isCar ? _car : _place}='
        '${name.isEmpty ? '' : '${_escape(name)},'}'
        // Au mètre : l'entrée d'un parking ou une voiture dans une file.
        '${position.latitude.toStringAsFixed(5)},'
        '${position.longitude.toStringAsFixed(5)}';
  }

  /// Une messagerie coupe un lien à la première parenthèse ou apostrophe.
  static String _escape(String name) =>
      Uri.encodeComponent(name).replaceAllMapped(
        RegExp(r"[!'()*~]"),
        (match) =>
            '%${match[0]!.codeUnitAt(0).toRadixString(16).toUpperCase()}',
      );
}
