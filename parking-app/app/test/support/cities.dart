import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/osm_area.dart';
import 'package:parking_app/models/parking_spot.dart';
import 'package:parking_app/models/street_source.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/cities/city_rules_service.dart';
import 'package:parking_app/services/cities/city_streets.dart';
import 'package:parking_app/services/place_context.dart';

/// Une ville d'essai qui publie tous ses trottoirs.
const testCity = StreetSource(
  id: 'test',
  city: 'Test',
  publisher: 'Ville d’essai',
  url: 'https://example.test',
  license: 'CC0',
  isComplete: true,
);

http.Response json(Object? body) => http.Response.bytes(
  utf8.encode(body is String ? body : jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// [feed] seule, branchée sur [answer] au lieu d'internet.
({
  Future<List<ParkingSpot>> Function(LatLng center) fetchSpots,
  List<http.Request> requests,
})
cityAlone(
  CityFeed feed,
  FutureOr<http.Response> Function(http.Request request) answer, {
  OsmArea? area,
  DateTime Function()? clock,
}) {
  final requests = <http.Request>[];
  final service = CityRulesService(
    client: MockClient((request) async {
      requests.add(request);
      return answer(request);
    }),
    feeds: [feed],
    clock: clock,
  );
  addTearDown(service.close);
  return (
    fetchSpots: (center) async {
      final streets = CityStreets(
        area,
        timeZoneId: PlaceContext.of(center).timeZoneId,
      );
      return [
        for (final (:source, :curbs, window: _) in await service.fetch(center))
          ...streets.spotsOf(source, curbs),
      ];
    },
    requests: requests,
  );
}
