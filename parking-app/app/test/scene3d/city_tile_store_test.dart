import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/scene3d/city_tile.dart';
import 'package:parking_app/scene3d/city_tile_store.dart';
import 'package:parking_app/scene3d/local_frame.dart';
import 'package:parking_app/services/network_client.dart';

import '../support/city.dart';

const _bastille = LatLng(48.8531, 2.3692);

void main() {
  final frame = LocalFrame(_bastille);

  test('charge la ville autour du lieu, une fois', () async {
    final server = FakeCityServer();
    final store = server.store();
    addTearDown(store.dispose);
    var changes = 0;
    store.addListener(() => changes++);

    store.request(frame, [(place: _bastille, radius: 50)]);
    expect(store.has(_bastille), isFalse);
    await pumpEventQueue();

    expect(store.has(_bastille), isTrue);
    expect(store.isComplete, isTrue);
    expect(changes, store.tiles.length);
    final asked = server.tileRequests.toList();
    expect(asked.first.path, '/14/8299/5636.pbf');
    // Le gabarit n'est demandé qu'une fois.
    expect(server.requests.length, asked.length + 1);

    store.request(frame, [(place: _bastille, radius: 50)]);
    await pumpEventQueue();
    expect(server.tileRequests, hasLength(asked.length));
  });

  test('pose chaque tuile à sa place dans la scène', () async {
    final server = FakeCityServer();
    final store = server.store();
    addTearDown(store.dispose);
    store.request(frame, [(place: _bastille, radius: 1)]);
    await pumpEventQueue();

    final (west, north) = frame.tileCorner(14, 8299, 5636);
    final ground = store.tiles.single.grounds.last.bounds;
    // Le bassin de la ville factice : 900 à 1 100 m du bord d'une tuile de
    // 1 600 m, à l'échelle de celle-ci.
    final scale = frame.tileMeters(14) / 1600;
    expect(ground.x, closeTo(west + 1000 * scale, 1));
    expect(ground.y, closeTo(north - 1580 * scale, 1));
  });

  test('hors ligne, réessaie plus tard, même si la vue ne bouge plus', () {
    fakeAsync((async) {
      final server = FakeCityServer()..status = 503;
      final store = server.store();
      void ask() => store.request(frame, [(place: _bastille, radius: 1)]);

      ask();
      async.flushMicrotasks();
      expect(store.has(_bastille), isFalse);
      expect(server.tileRequests, hasLength(1));

      server.status = 200;
      ask();
      async.flushMicrotasks();
      expect(server.tileRequests, hasLength(1), reason: 'pas tout de suite');

      async.elapse(const Duration(seconds: 15));
      expect(store.has(_bastille), isTrue);
      expect(async.pendingTimers, isEmpty);
      store.dispose();
    });
  });

  test('serveur en panne : une seule demande à la fois', () {
    fakeAsync((async) {
      final server = FakeCityServer()..status = 503;
      final store = server.store()
        ..request(frame, [(place: _bastille, radius: 1500)]);
      async.flushMicrotasks();
      final wanted = server.tileRequests.toSet();
      expect(wanted.length, greaterThan(3));

      for (var tries = 1; tries <= 3; tries++) {
        async.elapse(const Duration(seconds: 15));
        expect(server.tileRequests, hasLength(wanted.length + tries));
      }
      // Jamais deux fois la même : l'une d'elles peut être seule en cause.
      expect(server.tileRequests.skip(wanted.length).toSet(), hasLength(3));

      server.status = 200;
      async.elapse(const Duration(seconds: 15));
      expect(store.tiles, hasLength(wanted.length));
      expect(async.pendingTimers, isEmpty);
      store.dispose();
    });
  });

  test('au repos, plus rien ne part', () {
    fakeAsync((async) {
      final server = FakeCityServer()..status = 503;
      final store = server.store()
        ..request(frame, [(place: _bastille, radius: 1)]);
      async.flushMicrotasks();

      store.rest();
      async.elapse(const Duration(minutes: 1));
      expect(server.tileRequests, hasLength(1));
      store.dispose();
    });
  });

  test('ne redemande pas une tuile qui ne sert plus', () {
    fakeAsync((async) {
      final server = FakeCityServer()..status = 503;
      final store = server.store();
      store.request(frame, [(place: _bastille, radius: 1)]);
      async.flushMicrotasks();

      server.status = 200;
      final elsewhere = frame.toLatLng(9000, 0);
      store.request(frame, [(place: elsewhere, radius: 1)]);
      async.elapse(const Duration(minutes: 1));
      expect(store.has(elsewhere), isTrue);
      expect(store.has(_bastille), isFalse);
      expect(server.tileRequests, hasLength(2));
      store.dispose();
    });
  });

  test('redemande l’adresse des tuiles si elle a manqué', () {
    fakeAsync((async) {
      var isDown = true;
      final server = FakeCityServer();
      final store = CityTileStore(
        client: NetworkClient(
          client: MockClient((request) async {
            if (isDown) return http.Response('', 503);
            final reply = await server.client.get(request.url);
            return reply;
          }),
          maxGetRetries: 0,
        ),
        builder: buildCityTile,
      );

      store.request(frame, [(place: _bastille, radius: 1)]);
      async.flushMicrotasks();
      expect(store.has(_bastille), isFalse);

      isDown = false;
      async.elapse(const Duration(seconds: 15));
      expect(store.has(_bastille), isTrue);
      store.dispose();
    });
  });

  test('pas de tuile : c’est la mer, pas une panne', () async {
    final server = FakeCityServer()..status = 404;
    final store = server.store();
    addTearDown(store.dispose);
    store.request(frame, [(place: _bastille, radius: 1)]);
    await pumpEventQueue();

    expect(store.has(_bastille), isTrue);
    expect(store.tiles.single.blocks, isEmpty);
  });

  test('retrouve le nom lisible d’une rue', () async {
    final store = FakeCityServer().store();
    addTearDown(store.dispose);
    expect(store.readableNameOf('神宮通り'), isNull);
    store.request(frame, [(place: _bastille, radius: 1)]);
    await pumpEventQueue();

    expect(store.readableNameOf('神宮通り'), 'Jingu-dori');
    expect(store.readableNameOf('Rue 4'), isNull);
  });

  test('oublie le plus ancien quand la mémoire est pleine', () async {
    final server = FakeCityServer(
      (TileDraft()..building((700, 700), 200, 200)).encode(),
    );
    final store = server.store();
    addTearDown(store.dispose);
    for (var step = 0; step < 24; step++) {
      final place = frame.toLatLng(step * 1700.0, 0);
      store.request(frame, [(place: place, radius: 1)]);
      await pumpEventQueue();
      expect(store.has(place), isTrue);
    }

    expect(store.tiles, hasLength(18));
    expect(store.has(_bastille), isFalse);
  });

  test('ailleurs dans le monde, on repart de zéro', () async {
    final store = FakeCityServer().store();
    addTearDown(store.dispose);
    store.request(frame, [(place: _bastille, radius: 1)]);
    await pumpEventQueue();
    expect(store.tiles, hasLength(1));

    const shibuya = LatLng(35.6595, 139.7005);
    store.request(LocalFrame(shibuya), [(place: shibuya, radius: 1)]);
    expect(store.tiles, isEmpty);
    expect(store.has(shibuya), isFalse);
    await pumpEventQueue();
    expect(store.has(shibuya), isTrue);
  });
}
