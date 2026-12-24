import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/cities/city_feed.dart';
import 'package:parking_app/services/cities/geo_box.dart';
import 'package:parking_app/services/network_client.dart';

import '../support/cities.dart';

const _window = GeoBox(south: 45, west: 5, north: 45.01, east: 5.02);

({CityReader reader, List<Uri> asked}) _reader(
  http.Response Function(Uri uri) answer,
) {
  final asked = <Uri>[];
  final network = NetworkClient(
    client: MockClient((request) async {
      asked.add(request.url);
      return answer(request.url);
    }),
  );
  addTearDown(network.close);
  return (reader: CityReader(network), asked: asked);
}

Map<String, Object?> _feature(int id) => {
  'type': 'Feature',
  'properties': {'id': id},
  'geometry': {
    'type': 'LineString',
    'coordinates': [
      [5.001, 45.001],
      [5.002, 45.001],
    ],
  },
};

void main() {
  test('ArcGIS : toutes les pages, dans le cadre demandé', () async {
    final (:reader, :asked) = _reader((uri) {
      final offset = int.parse(uri.queryParameters['resultOffset'] ?? '0');
      return json({
        'type': 'FeatureCollection',
        'features': [
          for (var i = offset; i < offset + 2 && i < 5; i++) _feature(i),
        ],
        if (offset < 4) 'properties': {'exceededTransferLimit': true},
      });
    });
    final found = await reader.arcgis(
      'https://city.test/arcgis/rest/services/Curb/FeatureServer/1',
      _window,
      fields: const ['id', 'rule'],
      where: "status='active'",
    );
    expect(
      [for (final feature in found) feature.fields['id']],
      [0, 1, 2, 3, 4],
    );
    expect(found.first.lines.single, const [
      LatLng(45.001, 5.001),
      LatLng(45.001, 5.002),
    ]);
    expect(asked, hasLength(3));
    expect(asked.first.path, endsWith('/FeatureServer/1/query'));
    expect(asked.first.queryParameters, {
      'f': 'geojson',
      'where': "status='active'",
      'geometry': '5.00000,45.00000,5.02000,45.01000',
      'geometryType': 'esriGeometryEnvelope',
      'spatialRel': 'esriSpatialRelIntersects',
      'inSR': '4326',
      'outSR': '4326',
      'outFields': 'id,rule',
      'geometryPrecision': '6',
    });
  });

  test('ArcGIS dit « 200 » en refusant : c’est une panne', () async {
    final (:reader, asked: _) = _reader(
      (_) => json({
        'error': {'code': 400, 'message': 'Invalid field'},
      }),
    );
    await expectLater(
      reader.arcgis('https://city.test/0', _window, fields: const ['id']),
      throwsA(isA<NetworkPayloadException>()),
    );
  });

  test('Opendatasoft : l’export, pas les cent premières lignes', () async {
    final (:reader, :asked) = _reader(
      (_) => json([
        {'id': 1},
      ]),
    );
    final rows = await reader.opendatasoft(
      'data.city.test',
      'curbs',
      where: 'in_bbox(geo_shape, 45, 5, 45.01, 5.02)',
      select: 'id',
    );
    expect(rows.single['id'], 1);
    expect(
      asked.single.path,
      '/api/explore/v2.1/catalog/datasets/curbs/exports/json',
    );
  });

  test('CKAN : les lignes d’une requête SQL', () async {
    final (:reader, :asked) = _reader(
      (_) => json({
        'success': true,
        'result': {
          'records': [
            {'id': 1},
          ],
        },
      }),
    );
    final rows = await reader.ckan(
      'https://data.city.test/data/api/3/action',
      'SELECT 1',
    );
    expect(rows.single['id'], 1);
    expect(
      asked.single.toString(),
      startsWith(
        'https://data.city.test/data/api/3/action/datastore_search_sql?sql=',
      ),
    );
  });

  test('chaque géométrie donne ses tracés ; une géométrie fausse, aucun', () {
    expect(
      linesOf({
        'type': 'Point',
        'coordinates': [5, 45],
      }),
      [
        const [LatLng(45, 5)],
      ],
    );
    expect(
      linesOf({
        'type': 'MultiPolygon',
        'coordinates': [
          [
            [
              [5, 45],
              [5.1, 45],
              [5, 45],
            ],
          ],
        ],
      }).single,
      hasLength(3),
    );
    for (final broken in [
      null,
      'LINESTRING(5 45, 6 45)',
      {'type': 'LineString', 'coordinates': <Object>[]},
      {
        'type': 'LineString',
        'coordinates': [
          [986000, 200000],
        ],
      },
    ]) {
      expect(linesOf(broken), isEmpty, reason: '$broken');
    }
  });
}
