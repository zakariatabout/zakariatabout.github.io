import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import 'network_client.dart';
import 'polyline_codec.dart';

/// Un chemin possible pour une voiture, sans le détail des manœuvres.
@immutable
class RoadPath {
  const RoadPath(this.points, {this.hasToll = false});

  final List<LatLng> points;
  final bool hasToll;
}

/// Demande les chemins possibles d'un point à un autre au moteur Valhalla :
/// le serveur qui calcule l'itinéraire n'en propose presque jamais qu'un.
class RouteOptionsService {
  RouteOptionsService({
    http.Client? client,
    String? endpoint,
    Duration? timeout,
  }) : _endpoint = parseHttpEndpoint(
         endpoint ?? AppConfig.routeOptionsUrl,
         configName: 'ROUTE_OPTIONS_URL',
       ),
       _network = NetworkClient(
         client: client,
         timeout: timeout ?? AppConfig.networkTimeout,
       );

  final Uri _endpoint;
  final NetworkClient _network;

  /// Le meilleur chemin d'abord, puis deux autres au plus ; vide si le service
  /// ne répond pas.
  ///
  /// [headingDegrees] : cap de la voiture si elle roule déjà.
  Future<List<RoadPath>> between(
    LatLng from,
    LatLng to, {
    double? headingDegrees,
    bool avoidsTolls = false,
  }) async {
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
          'locations': [
            {
              ..._rounded(from),
              if (headingDegrees != null)
                'heading': headingDegrees.round() % 360,
            },
            _rounded(to),
          ],
          'costing': 'auto',
          if (avoidsTolls)
            'costing_options': {
              'auto': {'use_tolls': 0},
            }
          else
            'alternates': 2,
          'directions_type': 'none',
        }),
      );
      _network.requireSuccess(response, _endpoint);
      final body = _network.decodeObject(response, _endpoint);
      final others = body['alternates'];
      return [
        ?_read(body['trip']),
        if (others is List)
          for (final other in others)
            if (other is Map) ?_read(other['trip']),
      ];
    } on NetworkException {
      return const [];
    }
  }

  /// Au mètre près, comme pour l'itinéraire.
  static Map<String, double> _rounded(LatLng point) => {
    'lat': double.parse(point.latitude.toStringAsFixed(5)),
    'lon': double.parse(point.longitude.toStringAsFixed(5)),
  };

  static RoadPath? _read(Object? trip) {
    if (trip case {
      'legs': [{'shape': final String shape}],
      'summary': final Map<dynamic, dynamic> summary,
    }) {
      final points = decodePolyline(shape);
      if (points.length < 2) return null;
      return RoadPath(points, hasToll: summary['has_toll'] == true);
    }
    return null;
  }

  void close() => _network.close();
}
