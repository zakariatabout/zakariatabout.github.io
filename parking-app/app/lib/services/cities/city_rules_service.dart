import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../models/street_source.dart';
import '../network_client.dart';
import '../ttl_cache.dart';
import 'city_feed.dart';
import 'city_feeds.dart';
import 'geo_box.dart';

/// Trottoirs publiés par une ville dans un cadre.
typedef PublishedCurbs = ({
  StreetSource source,
  GeoBox window,
  List<CityCurb> curbs,
});

/// Interroge les villes qui publient les règles de leurs trottoirs.
///
/// Une ville en panne, lente ou muette ne retire rien : les relevés des
/// contributeurs restent.
class CityRulesService {
  CityRulesService({
    http.Client? client,
    List<CityFeed>? feeds,
    this.patience = const Duration(seconds: 9),
    this._clock,
  }) : feeds = feeds ?? cityFeeds(clock: _clock),
       _network = NetworkClient(
         client: client,
         timeout: const Duration(seconds: 20),
         maxGetRetries: 1,
       );

  final List<CityFeed> feeds;

  /// Attente au bout de laquelle on se passe d'une ville. Sa réponse, si elle
  /// arrive ensuite, sert à la demande suivante.
  final Duration patience;

  final NetworkClient _network;
  final DateTime Function()? _clock;
  final Map<StreetSource, TtlCache<String, List<CityCurb>>> _known = {};
  final Map<String, Future<List<CityCurb>>> _pending = {};

  Iterable<CityFeed> _covering(LatLng place) =>
      feeds.where((feed) => feed.area.contains(place));

  /// Vrai si une ville publie peut-être les trottoirs de [place].
  bool covers(LatLng place) => _covering(place).isNotEmpty;

  /// Ce que les villes publient autour de [center]. Jamais d'exception : une
  /// ville qui ne répond pas manque à la liste.
  Future<List<PublishedCurbs>> fetch(LatLng center) async {
    final answers = await Future.wait([
      for (final feed in _covering(center))
        _ask(
          feed,
          GeoBox.around(center, feed.reach),
        ).timeout(patience).catchError((Object _) => null, test: _isSilence),
    ]);
    return [
      for (final answer in answers)
        if (answer != null && answer.curbs.isNotEmpty) answer,
    ];
  }

  static bool _isSilence(Object error) =>
      error is NetworkException || error is TimeoutException;

  Future<PublishedCurbs?> _ask(CityFeed feed, GeoBox window) async =>
      (source: feed.source, window: window, curbs: await _curbs(feed, window));

  Future<List<CityCurb>> _curbs(CityFeed feed, GeoBox window) {
    final key = '${feed.source.id} ${window.bounds}';
    final known = _known[feed.source] ??= TtlCache(
      ttl: feed.shelfLife,
      maxEntries: 8,
      clock: _clock,
    );
    if (known.get(key) case final curbs?) return Future.value(curbs);
    if (_pending[key] case final pending?) return pending;
    final answer = feed.curbsIn(window, CityReader(_network)).then((curbs) {
      known.set(key, curbs);
      return curbs;
    });
    _pending[key] = answer;
    answer.whenComplete(() => _pending.remove(key)).ignore();
    return answer;
  }

  void close() => _network.close();
}
