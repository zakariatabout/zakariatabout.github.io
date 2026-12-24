import 'package:latlong2/latlong.dart';

/// Tracé compressé au format « polyline », à six décimales : vingt fois moins
/// à envoyer que la liste des points. Ceux-ci sont d'abord arrondis au mètre,
/// comme pour l'itinéraire.
String encodePolyline(List<LatLng> points) {
  final buffer = StringBuffer();
  void write(int delta) {
    var rest = delta < 0 ? ~(delta << 1) : delta << 1;
    while (rest >= 0x20) {
      buffer.writeCharCode((0x20 | (rest & 0x1f)) + 63);
      rest >>= 5;
    }
    buffer.writeCharCode(rest + 63);
  }

  int micro(double degrees) => (degrees * 1e5).round() * 10;
  var latitude = 0;
  var longitude = 0;
  for (final point in points) {
    final nextLatitude = micro(point.latitude);
    final nextLongitude = micro(point.longitude);
    write(nextLatitude - latitude);
    write(nextLongitude - longitude);
    latitude = nextLatitude;
    longitude = nextLongitude;
  }
  return buffer.toString();
}

/// Points d'un tracé compressé ; vide s'il est abîmé.
List<LatLng> decodePolyline(String text) {
  final points = <LatLng>[];
  var index = 0;
  var latitude = 0;
  var longitude = 0;
  int? read() {
    var value = 0;
    // Six morceaux de cinq bits suffisent à tout le globe.
    for (var shift = 0; shift < 35; shift += 5) {
      if (index >= text.length) return null;
      final bits = text.codeUnitAt(index++) - 63;
      if (bits < 0 || bits > 0x3f) return null;
      // Multiplier plutôt que décaler : un navigateur compte sur 32 bits.
      value += (bits & 0x1f) * (1 << shift);
      if (bits < 0x20) return value.isOdd ? -(value ~/ 2) - 1 : value ~/ 2;
    }
    return null;
  }

  while (index < text.length) {
    final (dLatitude, dLongitude) = (read(), read());
    if (dLatitude == null || dLongitude == null) return const [];
    latitude += dLatitude;
    longitude += dLongitude;
    if (latitude.abs() > 90000000 || longitude.abs() > 180000000) {
      return const [];
    }
    points.add(LatLng(latitude / 1e6, longitude / 1e6));
  }
  return points;
}
