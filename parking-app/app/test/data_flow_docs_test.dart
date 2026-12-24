import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/cities/city_feeds.dart';
import 'package:parking_app/services/cities/city_rules_service.dart';
import 'package:parking_app/services/cities/geo_box.dart';
import 'package:parking_app/services/live/live_feeds.dart';
import 'package:parking_app/services/live_parking_service.dart';

LatLng _middleOf(GeoBox area) =>
    LatLng((area.south + area.north) / 2, (area.west + area.east) / 2);

/// Un serveur contacté sans être nommé rendrait la politique de
/// confidentialité fausse.
void main() {
  Future<Set<String>> hostsOf(
    Future<void> Function(http.Client client) fetch,
  ) async {
    final hosts = <String>{};
    await fetch(
      MockClient((request) async {
        hosts.add(request.url.host);
        return http.Response('', 404);
      }),
    );
    return hosts;
  }

  for (final name in const [
    'FLUX_DE_DONNEES.md',
    'CONFIDENTIALITE_BROUILLON.md',
  ]) {
    test('$name nomme chaque serveur de ville contacté', () async {
      final document = File('../docs/$name').readAsStringSync();
      for (final feed in cityFeeds()) {
        final hosts = await hostsOf((client) async {
          final service = CityRulesService(feeds: [feed], client: client);
          await service.fetch(_middleOf(feed.area));
          service.close();
        });
        expect(hosts, isNotEmpty, reason: feed.source.id);
        for (final host in hosts) {
          expect(document, contains(host), reason: feed.source.id);
        }
      }
      for (final feed in liveFeeds) {
        final hosts = await hostsOf((client) async {
          final service = LiveParkingService(client: client);
          await service
              .fetch(_middleOf(feed.area))
              .then((_) {}, onError: (_) {});
          service.close();
        });
        for (final host in hosts) {
          expect(document, contains(host), reason: feed.source.id);
        }
      }
    });
  }
}
