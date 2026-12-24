import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/city_insights.dart';
import 'live/live_feed.dart';
import 'live/live_feeds.dart';
import 'network_client.dart';
import 'ttl_cache.dart';

export 'live/live_feed.dart' show LiveParkings;

/// Places libres publiées en direct par les villes et les exploitants.
///
/// Chaque source date ses relevés : un relevé trop vieux est écarté, la fiche
/// reste, sans places libres. Hors des zones couvertes, aucune requête n'est
/// émise.
class LiveParkingService {
  LiveParkingService({
    http.Client? client,
    Duration timeout = const Duration(seconds: 10),
    Duration cacheTtl = const Duration(seconds: 60),
    DateTime Function()? clock,
  }) : this._(
         NetworkClient(client: client, timeout: timeout, maxGetRetries: 1),
         cacheTtl,
         clock ?? DateTime.now,
       );

  LiveParkingService._(this._network, Duration cacheTtl, this._clock)
    : _reader = LiveReader(_network, clock: _clock),
      _cache = TtlCache(ttl: cacheTtl, clock: _clock);

  final NetworkClient _network;
  final DateTime Function() _clock;
  final LiveReader _reader;
  final TtlCache<String, LiveParkings> _cache;

  static LiveFeed? _feedAt(LatLng center) =>
      liveFeeds.where((feed) => feed.area.contains(center)).firstOrNull;

  /// Vrai si une source en direct existe autour de [center].
  static bool covers(LatLng center) => _feedAt(center) != null;

  /// Parkings en direct autour de [center]. Lève une [NetworkException] si la
  /// source de la zone ne répond pas correctement.
  Future<LiveParkings> fetch(LatLng center) async {
    final feed = _feedAt(center);
    if (feed == null) return LiveParkings.none;
    final key =
        '${center.latitude.toStringAsFixed(3)},'
        '${center.longitude.toStringAsFixed(3)}';
    if (_cache.get(key) case final cached?) return cached;
    // Centre arrondi à ~11 m, comme pour toutes les sources.
    final point = LatLng(
      double.parse(center.latitude.toStringAsFixed(4)),
      double.parse(center.longitude.toStringAsFixed(4)),
    );
    final result = await feed.fetch(_reader, point);
    final now = _clock();
    final garages = <ParkingGarage>[];
    for (final garage in result.garages) {
      // Certaines sources rendent toute la ville.
      if (garage.distanceTo(center) > _farthestMeters) continue;
      final live = garage.live;
      final current = live != null && !live.isCurrentAt(now)
          ? _withoutLive(garage)
          : garage;
      final twin = feed.mayRepeat
          ? garages.indexWhere(
              (kept) => kept.isSameFacilityAs(current, maxDistanceMeters: 30),
            )
          : -1;
      if (twin < 0) {
        garages.add(current);
      } else if (garages[twin].live == null && current.live != null) {
        garages[twin] = current.completedBy(garages[twin]);
      } else {
        garages[twin] = garages[twin].completedBy(current);
      }
    }
    final parkings = LiveParkings(
      garages: List.unmodifiable(garages),
      attributions: garages.isEmpty ? const [] : result.attributions,
    );
    _cache.set(key, parkings);
    return parkings;
  }

  /// Une demande par rectangle déborde aux coins.
  static const double _farthestMeters = LiveReader.radiusMeters * 1.5;

  static ParkingGarage _withoutLive(ParkingGarage garage) => ParkingGarage(
    id: garage.id,
    name: garage.name,
    position: garage.position,
    address: garage.address,
    isPublic: garage.isPublic,
    isFree: garage.isFree,
    isSubscribersOnly: garage.isSubscribersOnly,
    totalSpaces: garage.totalSpaces,
    pmrSpaces: garage.pmrSpaces,
    evSpaces: garage.evSpaces,
    heightLimitCm: garage.heightLimitCm,
    carRates: garage.carRates,
    hoursLabel: garage.hoursLabel,
    operatorName: garage.operatorName,
    phone: garage.phone,
    url: garage.url,
    isParkAndRide: garage.isParkAndRide,
    source: garage.source,
    kind: garage.kind,
    hasFee: garage.hasFee,
    chargeLabel: garage.chargeLabel,
  );

  void close() => _network.close();

  void dispose() => close();
}
