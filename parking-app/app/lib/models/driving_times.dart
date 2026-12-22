import 'package:latlong2/latlong.dart';

/// Temps de conduite entre les points d'un quartier, sens uniques compris.
class DrivingTimes {
  /// `seconds[i][j]` va du point `i` au point `j` ; infini si aucune route ne
  /// les relie.
  DrivingTimes(Iterable<LatLng> points, this._seconds)
    : _rank = {for (final (index, point) in points.indexed) point: index};

  final Map<LatLng, int> _rank;
  final List<List<double>> _seconds;

  bool covers(Iterable<LatLng> points) => points.every(_rank.containsKey);

  double seconds(LatLng from, LatLng to) => _seconds[_rank[from]!][_rank[to]!];
}
