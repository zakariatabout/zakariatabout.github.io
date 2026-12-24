import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import 'network_client.dart';
import 'polyline_codec.dart';

/// Ce qu'un piéton doit faire à un endroit de son chemin.
enum WalkingMove { left, right, back, stairs, lift }

/// Un changement de direction, à [along] mètres du départ.
@immutable
class WalkingTurn {
  const WalkingTurn({required this.along, required this.move, this.street});

  final double along;
  final WalkingMove move;

  /// Rue que l'on prend, si elle a un nom.
  final String? street;
}

/// Chemin à pied, le long des rues, des passages et des escaliers.
@immutable
class WalkingRoute {
  const WalkingRoute({
    required this.points,
    required this.meters,
    required this.seconds,
    this.turns = const [],
  });

  final List<LatLng> points;
  final double meters;
  final double seconds;
  final List<WalkingTurn> turns;
}

/// Demande un chemin à pied au moteur Valhalla, qui le lit dans OpenStreetMap.
class WalkingRouteService {
  WalkingRouteService({
    http.Client? client,
    String? endpoint,
    Duration? timeout,
  }) : _endpoint = parseHttpEndpoint(
         endpoint ?? AppConfig.walkingRouteUrl,
         configName: 'WALKING_ROUTE_URL',
       ),
       _network = NetworkClient(
         client: client,
         timeout: timeout ?? AppConfig.networkTimeout,
       );

  final Uri _endpoint;
  final NetworkClient _network;

  /// `null` si le service ne répond pas, ou ne connaît aucun chemin.
  Future<WalkingRoute?> between(LatLng from, LatLng to) async {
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
          'locations': [_rounded(from), _rounded(to)],
          'costing': 'pedestrian',
          'units': 'kilometers',
          'directions_type': 'maneuvers',
        }),
      );
      _network.requireSuccess(response, _endpoint);
      return _read(_network.decodeObject(response, _endpoint));
    } on NetworkException {
      return null;
    }
  }

  /// Au mètre près, comme pour l'itinéraire.
  static Map<String, double> _rounded(LatLng point) => {
    'lat': double.parse(point.latitude.toStringAsFixed(5)),
    'lon': double.parse(point.longitude.toStringAsFixed(5)),
  };

  static WalkingRoute? _read(Map<String, dynamic> body) {
    if (body case {
      'trip': {
        'legs': [
          {
            'shape': final String shape,
            'summary': {'length': final num kilometers, 'time': final num time},
            'maneuvers': final List<dynamic> maneuvers,
          },
        ],
      },
    }) {
      final points = decodePolyline(shape);
      if (points.length < 2) return null;
      var along = 0.0;
      final turns = <WalkingTurn>[];
      for (final maneuver in maneuvers) {
        if (maneuver is! Map) continue;
        final move = _moveOf(maneuver['type']);
        if (move != null) {
          final names = maneuver['street_names'];
          turns.add(
            WalkingTurn(
              along: along,
              move: move,
              street: names is List && names.isNotEmpty && names.first is String
                  ? names.first as String
                  : null,
            ),
          );
        }
        final length = maneuver['length'];
        if (length is num && length > 0) along += length * 1000;
      }
      return WalkingRoute(
        points: points,
        meters: kilometers * 1000.0,
        seconds: time.toDouble(),
        turns: turns,
      );
    }
    return null;
  }

  /// Codes des manœuvres de Valhalla ; tout droit ne se dit pas.
  static WalkingMove? _moveOf(Object? type) => switch (type) {
    10 || 11 => WalkingMove.right,
    14 || 15 => WalkingMove.left,
    12 || 13 => WalkingMove.back,
    39 => WalkingMove.lift,
    40 || 41 => WalkingMove.stairs,
    _ => null,
  };

  void close() => _network.close();
}
