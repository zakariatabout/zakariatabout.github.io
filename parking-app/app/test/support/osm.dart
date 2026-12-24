import 'dart:convert';
import 'dart:io';

import 'package:latlong2/latlong.dart';
import 'package:parking_app/models/city_insights.dart';
import 'package:parking_app/models/osm_area.dart';
import 'package:parking_app/services/osm_area_service.dart';

/// Contenu décompressé d'une réponse enregistrée.
List<int> gunzip(String path) => gzip.decode(File(path).readAsBytesSync());

/// Vraie réponse de Postpass (Geofabrik) à la requête de l'app, enregistrée le
/// 22/12/2026 : Kreuzberg, Times Square, Shibuya.
OsmArea recordedArea(String city, LatLng center) => OsmArea(
  center: center,
  features: OsmAreaService.parsePostpass(
    jsonDecode(utf8.decode(gunzip('test/fixtures/osm/$city.json.gz')))
        as Map<String, dynamic>,
  ),
);

const berlin = LatLng(52.4870, 13.4250);
const newYork = LatLng(40.7580, -73.9855);
const tokyo = LatLng(35.6595, 139.7005);

/// Alamo Square, enregistré le 24/12/2026.
const sanFrancisco = LatLng(37.7764, -122.4346);

/// Réponse Postpass (GeoJSON) équivalente à des nœuds au format Overpass.
Map<String, Object?> postpassPayload(List<Object?> nodes) => {
  'type': 'FeatureCollection',
  'features': [
    for (final node in nodes)
      if (node is Map)
        {
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [node['lon'], node['lat']],
          },
          'properties': {
            'osm_type': 'N',
            'osm_id': node['id'],
            'tags': node['tags'],
          },
        },
  ],
};

/// Parking lu dans un élément au format Overpass, comme l'app le fait à Paris
/// (parkings couverts seulement).
ParkingGarage? garageFromOsm(Map<String, dynamic> element) {
  final features = OsmAreaService.parseOverpass({
    'elements': [element],
  });
  return features.isEmpty
      ? null
      : ParkingGarage.fromOsm(features.single, coveredOnly: true);
}
