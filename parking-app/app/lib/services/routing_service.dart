import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../l10n/l10n.dart';
import '../config.dart';
import '../models/course.dart';
import '../models/driving_times.dart';
import '../models/route_via.dart';
import '../navigation/driving_side.dart';
import '../navigation/maneuver.dart';
import '../navigation/road_sign.dart';
import '../navigation/turn_lane.dart';
import 'courtyards.dart';
import 'network_client.dart';
import 'readable_name.dart';
import 'ttl_cache.dart';

class RouteStep {
  RouteStep({
    String? instruction,
    String? brief,
    required this.maneuver,
    required this.location,
    required this.durationSeconds,
    required this.distanceMeters,
    this.streetName,
    this.isRoadNumber = false,
    this.roundaboutExit,
    this.roundaboutExitAngle,
    this.drivesOnLeft = false,
    this.lanes = const [],
    this.sign,
  }) : _instruction = instruction,
       _brief = brief ?? instruction;

  /// Phrases imposées ; null quand la manœuvre les donne, dans la langue en
  /// cours.
  final String? _instruction;
  final String? _brief;

  /// Formulation courte, affichée par le HUD et prononcée par la voix.
  String get instruction =>
      _instruction ??
      maneuverInstruction(
        _type,
        _modifier,
        switch (streetName) {
          final road? when isRoadNumber => grammar.road(road),
          final name => name,
        },
        exit: roundaboutExit,
        exitNumber: sign?.exit,
        toward: sign?.towards.firstOrNull,
      );

  /// La même sans le nom de la voie ni la direction, pour s'enchaîner à une
  /// phrase déjà longue.
  String get brief =>
      _brief ??
      maneuverWords(
        _type,
        _modifier,
        exit: roundaboutExit,
        exitNumber: sign?.exit,
      );

  String get _type => maneuver.split(':').first;
  String? get _modifier => maneuver.split(':').elementAtOrNull(1);

  /// Type OSRM normalisé, par exemple `turn:right` ou `arrive`.
  final String maneuver;
  final LatLng location;
  final double durationSeconds;
  final double distanceMeters;
  final String? streetName;

  /// Vrai si [streetName] est un numéro de route (« D 940 »), faute de nom.
  final bool isRoadNumber;

  /// Rang de la sortie à prendre dans un rond-point, quand OSRM le fournit.
  final int? roundaboutExit;

  /// Direction dans laquelle on quitte un rond-point, en degrés par rapport à
  /// « tout droit » (négatif = gauche).
  final double? roundaboutExitAngle;

  /// Vrai dans un pays où l'on roule à gauche.
  final bool drivesOnLeft;

  /// Voies du carrefour, de gauche à droite ; vide quand elles n'aident pas.
  final List<TurnLane> lanes;

  /// Panneau de la sortie ou de la bretelle, quand il est connu.
  final RoadSign? sign;

  /// Classification utilisée par la flèche du HUD.
  ManeuverKind get kind => maneuverKindOf(maneuver);

  /// Vrai pour une bretelle d'accès ou de sortie.
  bool get isRamp =>
      maneuver.startsWith('on ramp') || maneuver.startsWith('off ramp');

  /// Vrai pour la seconde moitié d'un rond-point : l'entrée a déjà dit quelle
  /// sortie prendre.
  bool get leavesRoundabout => maneuver.startsWith('exit ');

  /// La même étape, dans une rue qu'on appelle [street].
  RouteStep named(String street) => _with(
    instruction: streetName == null
        ? null
        : _instruction?.replaceFirst(streetName!, street),
    streetName: street,
    isRoadNumber: false,
  );

  /// La même étape, commencée à [position], [meters] plus tôt.
  RouteStep startingAt(LatLng position, double meters, double seconds) => _with(
    location: position,
    durationSeconds: durationSeconds + seconds,
    distanceMeters: distanceMeters + meters,
  );

  /// La même étape, prolongée de [next].
  RouteStep _followedBy(RouteStep next) => _with(
    durationSeconds: durationSeconds + next.durationSeconds,
    distanceMeters: distanceMeters + next.distanceMeters,
  );

  RouteStep _with({
    String? instruction,
    LatLng? location,
    double? durationSeconds,
    double? distanceMeters,
    String? streetName,
    bool? isRoadNumber,
  }) => RouteStep(
    instruction: instruction ?? _instruction,
    brief: _brief,
    maneuver: maneuver,
    location: location ?? this.location,
    durationSeconds: durationSeconds ?? this.durationSeconds,
    distanceMeters: distanceMeters ?? this.distanceMeters,
    streetName: streetName ?? this.streetName,
    isRoadNumber: isRoadNumber ?? this.isRoadNumber,
    roundaboutExit: roundaboutExit,
    roundaboutExitAngle: roundaboutExitAngle,
    drivesOnLeft: drivesOnLeft,
    lanes: lanes,
    sign: sign,
  );
}

class DrivingRoute {
  DrivingRoute({
    required this.points,
    required this.durationSeconds,
    required this.distanceMeters,
    this.steps = const [],
  });

  final List<LatLng> points;
  final double durationSeconds;
  final double distanceMeters;
  final List<RouteStep> steps;

  /// Le même trajet pris depuis [position], un peu avant son début, par une
  /// voiture qui roule à [speedMetersPerSecond].
  DrivingRoute _from(LatLng position, double speedMetersPerSecond) {
    final gap = const Distance(roundResult: false)(position, points.first);
    final seconds = gap / speedMetersPerSecond;
    return DrivingRoute(
      points: [position, ...points],
      durationSeconds: durationSeconds + seconds,
      distanceMeters: distanceMeters + gap,
      steps: [
        for (final (index, step) in steps.indexed)
          index == 0 ? step.startingAt(position, gap, seconds) : step,
      ],
    );
  }
}

/// Itinéraires et temps de conduite, via le serveur public OSRM.
class RoutingService {
  RoutingService({http.Client? client, String? endpoint, Duration? timeout})
    : _endpoint = parseHttpEndpoint(
        endpoint ?? AppConfig.osrmDrivingBaseUrl,
        configName: 'OSRM_DRIVING_BASE_URL',
      ),
      _network = NetworkClient(
        client: client,
        timeout: timeout ?? AppConfig.networkTimeout,
      );

  final Uri _endpoint;
  final NetworkClient _network;

  /// Les rues ne bougent pas : revenir à la même heure d'arrivée, ou au même
  /// véhicule, ne redemande rien.
  final TtlCache<String, DrivingTimes> _times = TtlCache(
    ttl: const Duration(hours: 1),
  );

  /// Itinéraire de la première à la dernière position, en passant par les
  /// autres sans s'y arrêter. API historique tolérante : `null` si le
  /// fournisseur est indisponible.
  ///
  /// [course] : cap et allure de la voiture si elle roule déjà. L'itinéraire
  /// la prolonge, au lieu de commencer par un demi-tour, ou par un virage
  /// qu'elle aura dépassé.
  ///
  /// [through] : endroits par où passer d'abord, chacun dans son sens.
  Future<DrivingRoute?> route(
    List<LatLng> waypoints, {
    Course? course,
    List<RouteVia> through = const [],
  }) async {
    try {
      return await routeOrThrow(waypoints, course: course, through: through);
    } on NetworkHttpException catch (error) {
      // Aucune rue proche ne va dans ce sens (parking, cour) : peu importe.
      if (course == null || error.statusCode != 400) return null;
      return route(waypoints, through: through);
    } on NetworkException {
      return null;
    }
  }

  /// De quoi recevoir l'itinéraire, l'entendre et réagir.
  static const _headStart = Duration(seconds: 3);

  /// Variante diagnostique : les erreurs réseau/décodage restent typées.
  Future<DrivingRoute?> routeOrThrow(
    List<LatLng> waypoints, {
    Course? course,
    List<RouteVia> through = const [],
  }) async {
    if (waypoints.length < 2) return null;
    final origin = waypoints.first;
    final rest = [
      for (final via in through) via.position,
      ...waypoints.skip(1),
    ];
    final start = course?.ahead(origin, _headStart, next: rest.first) ?? origin;
    // Rien de particulier n'est demandé aux points suivants.
    final others = ';' * (waypoints.length - 1);
    String towards(double degrees, int tolerance) =>
        '${degrees.round() % 360},$tolerance';
    final uri = _requestUri(_endpoint, [start, ...rest]).replace(
      queryParameters: {
        if (course != null || through.isNotEmpty) ...{
          'bearings':
              [
                course == null ? '' : towards(course.headingDegrees, 60),
                for (final via in through) towards(via.headingDegrees, 45),
              ].join(';') +
              others,
          'radiuses':
              [
                course == null ? '' : '35',
                for (final _ in through) '35',
              ].join(';') +
              others,
        },
        'overview': 'full',
        'geometries': 'geojson',
        // On parcourt toute la rue : pas de demi-tour à mi-chemin, et celui
        // d'une impasse devient une étape au lieu d'être passé sous silence.
        'continue_straight': 'true',
        // Sans quoi chaque rue du tour serait une arrivée, annoncée comme
        // telle.
        'waypoints': '0;${rest.length}',
        'steps': 'true',
      },
    );
    final resp = await _network.get(uri, headers: kIdentity);
    _network.requireSuccess(resp, uri, acceptedStatusCodes: const {200});
    final data = _network.decodeObject(resp, uri);
    final routes = (data['routes'] as List?) ?? const [];
    if (routes.isEmpty) return null;
    try {
      final route = (routes.first as Map).cast<String, dynamic>();
      final geometry = ((route['geometry'] as Map)['coordinates'] as List)
          .cast<List>();
      if (geometry.length < 2) {
        throw const FormatException(
          'La géométrie OSRM doit contenir au moins deux points',
        );
      }
      // Un trajet en ville ne change pas de côté de la route.
      final drivesOnLeft = drivesOnLeftAt(waypoints.first);
      final steps = <RouteStep>[];
      for (final rawLeg in (route['legs'] as List?) ?? const []) {
        if (rawLeg is! Map) continue;
        final rawSteps = [
          for (final rawStep in (rawLeg['steps'] as List?) ?? const [])
            if (rawStep is Map) rawStep.cast<String, dynamic>(),
        ];
        for (final (index, rawStep) in rawSteps.indexed) {
          final step = _parseStep(
            rawStep,
            next: rawSteps.elementAtOrNull(index + 1),
            drivesOnLeft: drivesOnLeft,
          );
          if (steps.isNotEmpty && _asksNothing(rawStep)) {
            steps.last = steps.last._followedBy(step);
          } else {
            steps.add(step);
          }
        }
      }
      final points = [
        for (final c in geometry)
          LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
      ];
      if (points.any(
        (point) =>
            !point.latitude.isFinite ||
            !point.longitude.isFinite ||
            point.latitude < -90 ||
            point.latitude > 90 ||
            point.longitude < -180 ||
            point.longitude > 180,
      )) {
        throw const FormatException('Coordonnées OSRM invalides');
      }
      final duration = (route['duration'] as num).toDouble();
      final distance = (route['distance'] as num).toDouble();
      if (!duration.isFinite ||
          duration < 0 ||
          !distance.isFinite ||
          distance <= 0) {
        throw const FormatException('Métriques OSRM invalides');
      }
      final found = turnInTheStreet(
        DrivingRoute(
          points: points,
          durationSeconds: duration,
          distanceMeters: distance,
          steps: steps,
        ),
      );
      return course == null
          ? found
          : found._from(origin, course.speedMetersPerSecond);
    } catch (error) {
      throw NetworkPayloadException(
        'Itinéraire OSRM invalide',
        uri: uri,
        cause: error,
      );
    }
  }

  /// Temps de conduite entre tous les [points], dans chaque sens ; `null` si
  /// le fournisseur ne les donne pas.
  Future<DrivingTimes?> drivingTimes(List<LatLng> points) async {
    // Service « table », voisin du service « route » sur un serveur OSRM.
    const service = '/route/';
    if (points.length < 2 || !_endpoint.path.contains(service)) return null;
    final uri = _requestUri(
      _endpoint.replace(path: _endpoint.path.replaceFirst(service, '/table/')),
      points,
    ).replace(queryParameters: const {'skip_waypoints': 'true'});
    if (_times.get('$uri') case final known?) return known;
    try {
      final resp = await _network.get(uri, headers: kIdentity);
      _network.requireSuccess(resp, uri, acceptedStatusCodes: const {200});
      final rows = _network.decodeObject(resp, uri)['durations'];
      if (rows is! List || rows.length != points.length) return null;
      final seconds = [
        for (final row in rows)
          if (row is List && row.length == points.length)
            [
              for (final value in row)
                value is num && value >= 0 ? value.toDouble() : double.infinity,
            ],
      ];
      if (seconds.length != points.length) return null;
      final times = DrivingTimes(points, seconds);
      _times.set('$uri', times);
      return times;
    } on NetworkException {
      return null;
    }
  }

  static Uri _requestUri(Uri endpoint, List<LatLng> points) {
    final base = endpoint.toString().replaceFirst(RegExp(r'/$'), '');
    final coordinates = points
        .map(
          (p) =>
              // 5 décimales ≈ 1 m : assez pour l'itinéraire, sans envoyer
              // la position au décimètre à un service tiers.
              '${p.longitude.toStringAsFixed(5)},'
              '${p.latitude.toStringAsFixed(5)}',
        )
        .join(';');
    return Uri.parse('$base/$coordinates');
  }

  /// La rue change de nom ou de régime sans que l'on puisse tourner : rien à
  /// faire au volant, même quand elle fait elle-même un coude (son `modifier`
  /// le décrit).
  static bool _asksNothing(Map<String, dynamic> rawStep) =>
      switch ((rawStep['maneuver'] as Map)['type']) {
        'new name' || 'notification' => true,
        _ => false,
      };

  RouteStep _parseStep(
    Map<String, dynamic> raw, {
    required Map<String, dynamic>? next,
    required bool drivesOnLeft,
  }) {
    final maneuver = (raw['maneuver'] as Map).cast<String, dynamic>();
    final type = (maneuver['type'] as String?) ?? 'turn';
    final modifier = maneuver['modifier'] as String?;
    final normalized = modifier == null ? type : '$type:$modifier';
    final location = maneuver['location'] as List;
    final writtenName = (raw['name'] as String?)?.trim();
    final rawName = latinPart(writtenName) ?? writtenName;
    final isUnnamed = rawName == null || rawName.isEmpty;
    final streetName = isUnnamed ? RoadSign.numberOf(raw['ref']) : rawName;
    final rawExit = maneuver['exit'];
    final exit = rawExit is num && rawExit >= 1 && rawExit <= 12
        ? rawExit.toInt()
        : null;
    final isRoundabout = type == 'roundabout' || type == 'rotary';
    return RouteStep(
      maneuver: normalized,
      location: LatLng(
        (location[1] as num).toDouble(),
        (location[0] as num).toDouble(),
      ),
      durationSeconds: (raw['duration'] as num).toDouble(),
      distanceMeters: (raw['distance'] as num).toDouble(),
      streetName: streetName,
      isRoadNumber: isUnnamed && streetName != null,
      roundaboutExit: isRoundabout ? exit : null,
      roundaboutExitAngle: isRoundabout ? _exitAngle(raw, next) : null,
      drivesOnLeft: drivesOnLeft,
      lanes: turnLanesOf(raw, maneuverKindOf(normalized)),
      sign: RoadSign.of(raw),
    );
  }

  /// Angle entre l'arrivée au rond-point et la sortie, d'après les caps réels
  /// des deux étapes ; `null` si le trajet se termine dans l'anneau.
  ///
  /// Le `modifier` d'OSRM ne convient pas : pour un rond-point, il décrit
  /// l'entrée dans l'anneau (« à droite » à l'Étoile, même pour aller tout
  /// droit).
  static double? _exitAngle(
    Map<String, dynamic> entry,
    Map<String, dynamic>? exit,
  ) {
    final maneuver = exit?['maneuver'];
    if (maneuver is! Map ||
        (maneuver['type'] != 'exit roundabout' &&
            maneuver['type'] != 'exit rotary')) {
      return null;
    }
    final before = (entry['maneuver'] as Map)['bearing_before'];
    final after = maneuver['bearing_after'];
    if (before is! num || after is! num) return null;
    return (after - before + 540) % 360 - 180;
  }

  void close() => _network.close();

  void dispose() => close();
}
