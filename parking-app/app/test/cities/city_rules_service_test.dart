import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/street_source.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/cities/city_feeds.dart';
import 'package:parking_app/services/cities/city_rules_service.dart';
import 'package:parking_app/services/cities/geo_box.dart';
import 'package:parking_app/services/curb_rules.dart';

import '../support/cities.dart';

const _here = LatLng(45, 5);

class _Feed extends CityFeed {
  const _Feed();

  @override
  StreetSource get source => testCity;

  @override
  GeoBox get area => const GeoBox(south: 44, west: 4, north: 46, east: 6);

  @override
  Duration get shelfLife => const Duration(hours: 1);

  @override
  Future<List<CityCurb>> curbsIn(GeoBox window, CityReader reader) async => [
    for (final row in await reader.socrata('city.test', 'curbs'))
      CityCurb.of(
        const [CurbTerm.free()],
        id: '${row['id']}',
        points: const [_here],
      ),
  ];
}

({CityRulesService service, List<Uri> requests}) _fake(
  FutureOr<http.Response> Function() answer, {
  DateTime Function()? clock,
}) {
  final requests = <Uri>[];
  final service = CityRulesService(
    feeds: const [_Feed()],
    clock: clock,
    client: MockClient((request) async {
      requests.add(request.url);
      return answer();
    }),
  );
  addTearDown(service.close);
  return (service: service, requests: requests);
}

http.Response _one() => json([
  {'id': 1},
]);

void main() {
  test('hors de ses villes, rien n’est demandé', () async {
    final (:service, :requests) = _fake(_one);
    const elsewhere = LatLng(30, 5);
    expect(service.covers(elsewhere), isFalse);
    expect(await service.fetch(elsewhere), isEmpty);
    expect(requests, isEmpty);
    expect(service.covers(_here), isTrue);
    expect(await service.fetch(_here), hasLength(1));
    expect(requests, hasLength(1));
  });

  test(
    'une réponse sert jusqu’à sa péremption, dans le même quartier',
    () async {
      var now = DateTime(2026, 12, 24, 12);
      final (:service, :requests) = _fake(_one, clock: () => now);
      await service.fetch(_here);
      await service.fetch(const LatLng(45.0002, 5.0002));
      now = now.add(const Duration(minutes: 59));
      await service.fetch(_here);
      expect(requests, hasLength(1));
      now = now.add(const Duration(minutes: 2));
      await service.fetch(_here);
      expect(requests, hasLength(2));
    },
  );

  test('deux demandes à la fois n’en font qu’une', () async {
    final (:service, :requests) = _fake(_one);
    final answers = await Future.wait([
      service.fetch(_here),
      service.fetch(_here),
    ]);
    expect(answers.map((answer) => answer.single.curbs.length), [1, 1]);
    expect(requests, hasLength(1));
  });

  test('une ville lente n’attend pas ; sa réponse sert ensuite', () {
    fakeAsync((async) {
      final slow = Completer<http.Response>();
      final (:service, :requests) = _fake(() => slow.future);
      List<PublishedCurbs>? first;
      service.fetch(_here).then((answer) => first = answer).ignore();
      async.elapse(service.patience - const Duration(milliseconds: 1));
      expect(first, isNull);
      async.elapse(const Duration(milliseconds: 1));
      expect(first, isEmpty);

      slow.complete(_one());
      async.flushMicrotasks();
      List<PublishedCurbs>? second;
      service.fetch(_here).then((answer) => second = answer).ignore();
      async.flushMicrotasks();
      expect(second, hasLength(1));
      expect(requests, hasLength(1));
    });
  });

  test(
    'une panne ou une réponse illisible : rien, puis on redemande',
    () async {
      for (final broken in [
        http.Response('non', 404),
        json('{'),
        json({'error': true}),
      ]) {
        var isBroken = true;
        final (:service, :requests) = _fake(() => isBroken ? broken : _one());
        expect(await service.fetch(_here), isEmpty);
        isBroken = false;
        expect(await service.fetch(_here), hasLength(1));
        expect(requests, hasLength(2));
      }
    },
  );

  test('chaque ville branchée dit d’où elle vient', () {
    final feeds = cityFeeds();
    expect(
      {for (final feed in feeds) feed.source.id},
      hasLength(feeds.length),
      reason: 'un identifiant par ville',
    );
    for (final feed in feeds) {
      final StreetSource(:city, :publisher, :url, :license) = feed.source;
      for (final text in [city, publisher, license]) {
        expect(text.trim(), isNotEmpty, reason: feed.source.id);
      }
      expect(Uri.parse(url).isScheme('https'), isTrue, reason: url);
      final GeoBox(:south, :north, :west, :east) = feed.area;
      expect(north, greaterThan(south), reason: city);
      expect(east, greaterThan(west), reason: city);
    }
  });

  test('le cadre demandé est un carré, centré à cent mètres près', () {
    final box = GeoBox.around(const LatLng(37.77641, -122.43463), 400);
    const distance = Distance(roundResult: false);
    final corner = LatLng(box.south, box.west);
    expect(distance(corner, LatLng(box.north, box.west)), closeTo(800, 5));
    expect(distance(corner, LatLng(box.south, box.east)), closeTo(800, 5));
    expect(box.bounds, '-122.43955,37.77240,-122.43045,37.77960');
    expect(
      box.wkt,
      'POLYGON((-122.43955 37.77240, -122.43045 37.77240, '
      '-122.43045 37.77960, -122.43955 37.77960, -122.43955 37.77240))',
    );
    expect(
      GeoBox.around(const LatLng(37.77639, -122.43461), 400).bounds,
      box.bounds,
    );
  });
}
