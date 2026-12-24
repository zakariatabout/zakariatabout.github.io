import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

/// Endroit par où faire passer un itinéraire, et dans quel sens.
@immutable
class RouteVia {
  const RouteVia(this.position, this.headingDegrees);

  final LatLng position;
  final double headingDegrees;
}
