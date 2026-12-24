import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../navigation/road_rules.dart';
import 'network_client.dart';
import 'routing_service.dart';

/// Vitesse permise et tunnels le long d'un itinéraire, lus dans OpenStreetMap
/// par le moteur Valhalla : on lui donne le tracé, il retrouve les rues.
class RoadRulesService {
  RoadRulesService({http.Client? client, String? endpoint, Duration? timeout})
    : _endpoint = parseHttpEndpoint(
        endpoint ?? AppConfig.roadRulesUrl,
        configName: 'ROAD_RULES_URL',
      ),
      _network = NetworkClient(
        client: client,
        timeout: timeout ?? AppConfig.networkTimeout,
      );

  final Uri _endpoint;
  final NetworkClient _network;

  static const _distance = Distance(roundResult: false);

  /// Le serveur refuse les tracés de plus de 200 km.
  static const longestReach = 150000.0;

  /// Écart toléré entre notre tracé et les rues retrouvées : au-delà, les
  /// panneaux ne tomberaient plus au bon endroit.
  static const _closeness = 0.03;

  /// Règles de [route] à partir de [from] mètres de son départ, sur
  /// [longestReach] au plus ; `null` si le service ne répond pas, ou à côté.
  Future<RoadRules?> along(DrivingRoute route, {double from = 0}) async {
    final part = _cut(route.points, from);
    if (part.points.length < 2 || part.length <= 0) return null;
    try {
      final response = await _network.post(
        _endpoint,
        headers: const {
          ...kIdentity,
          'Content-Type': 'application/json',
          // Demandé par l'exploitant aux applications publiées.
          'X-Client-Id': kClientId,
        },
        body: jsonEncode({
          'encoded_polyline': encodePolyline(part.points),
          'costing': 'auto',
          'shape_match': 'walk_or_snap',
          'filters': {
            'attributes': ['edge.length', 'edge.speed_limit', 'edge.tunnel'],
            'action': 'include',
          },
        }),
      );
      _network.requireSuccess(response, _endpoint);
      final edges = _network.decodeObject(response, _endpoint)['edges'];
      return edges is List ? _read(edges, part.start, part.length) : null;
    } on NetworkException {
      return null;
    }
  }

  static RoadRules? _read(List<dynamic> edges, double start, double length) {
    final found = <RoadStretch>[];
    var reached = 0.0;
    for (final edge in edges) {
      if (edge is! Map) return null;
      final kilometers = edge['length'];
      if (kilometers is! num || !kilometers.isFinite || kilometers < 0) {
        return null;
      }
      reached += kilometers * 1000;
      // « unlimited » sur certaines autoroutes allemandes : rien à afficher.
      final limit = edge['speed_limit'];
      final stretch = RoadStretch(
        end: reached,
        speedLimit: limit is num && limit > 0 && limit < 200
            ? limit.round()
            : null,
        isTunnel: edge['tunnel'] == true,
      );
      final last = found.lastOrNull;
      if (last != null &&
          last.speedLimit == stretch.speedLimit &&
          last.isTunnel == stretch.isTunnel) {
        found.last = stretch;
      } else {
        found.add(stretch);
      }
    }
    if (found.isEmpty || (reached - length).abs() > length * _closeness + 30) {
      return null;
    }
    // Les longueurs sont arrondies au mètre : sur des centaines de rues,
    // l'écart se verrait.
    final scale = length / reached;
    return RoadRules([
      for (final stretch in found)
        RoadStretch(
          end: start + stretch.end * scale,
          speedLimit: stretch.speedLimit,
          isTunnel: stretch.isTunnel,
        ),
    ]);
  }

  /// Le tracé entre [from] et [longestReach] plus loin, où il commence
  /// vraiment et sa longueur.
  static ({List<LatLng> points, double start, double length}) _cut(
    List<LatLng> points,
    double from,
  ) {
    final kept = <LatLng>[];
    var along = 0.0;
    var start = 0.0;
    for (var index = 0; index < points.length; index++) {
      if (index > 0) along += _distance(points[index - 1], points[index]);
      if (along > from + longestReach && kept.length > 1) break;
      // À un mètre près : [from] est lui-même une somme de longueurs.
      if (along <= from + 1) {
        kept.clear();
        start = along;
      }
      kept.add(points[index]);
    }
    var length = 0.0;
    for (var index = 1; index < kept.length; index++) {
      length += _distance(kept[index - 1], kept[index]);
    }
    return (points: kept, start: start, length: length);
  }

  void close() => _network.close();
}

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
