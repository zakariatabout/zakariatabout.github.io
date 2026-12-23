import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/osm_region.dart';
import 'package:parking_app/services/world_city_zones.dart';

void main() {
  test('chaque grande ville a sa région', () {
    const cities = [
      (LatLng(33.5903, -7.5912), OsmRegion.africa), // Casablanca
      (LatLng(28.1235, -15.4363), OsmRegion.africa), // Las Palmas
      (LatLng(52.4870, 13.4250), OsmRegion.europe), // Berlin
      (LatLng(41.0082, 28.9784), OsmRegion.europe), // Istanbul
      (LatLng(35.1856, 33.3823), OsmRegion.europe), // Nicosie
      (LatLng(35.6595, 139.7005), OsmRegion.asia), // Tokyo
      (LatLng(25.2048, 55.2708), OsmRegion.asia), // Dubaï
      (LatLng(-33.8688, 151.2093), OsmRegion.oceania), // Sydney
      (LatLng(-36.8485, 174.7633), OsmRegion.oceania), // Auckland
      (LatLng(21.3069, -157.8583), OsmRegion.northAmerica), // Honolulu
      (LatLng(40.7484, -73.9857), OsmRegion.northAmerica), // New York
      (LatLng(19.4326, -99.1332), OsmRegion.northAmerica), // Mexico
      (LatLng(8.9824, -79.5199), OsmRegion.centralAmerica), // Panama
      (LatLng(18.4861, -69.9312), OsmRegion.centralAmerica), // Saint-Domingue
      (LatLng(4.7110, -74.0721), OsmRegion.southAmerica), // Bogota
      (LatLng(-23.5614, -46.6559), OsmRegion.southAmerica), // São Paulo
      (LatLng(-34.6037, -58.3816), OsmRegion.southAmerica), // Buenos Aires
    ];
    for (final (city, region) in cities) {
      expect(OsmRegion.of(city), region, reason: '$city');
    }
  });

  test('aucun fuseau de l’app n’est oublié', () {
    expect([
      for (final zone in worldCityZones.keys)
        if (OsmRegion.ofZone(zone) == null) zone,
    ], isEmpty);
  });

  test('en plein océan, ou sans fuseau : aucune région', () {
    expect(OsmRegion.of(const LatLng(-45, -130)), isNull);
    expect(OsmRegion.ofZone(null), isNull);
    expect(OsmRegion.ofZone('UTC'), isNull);
    expect(OsmRegion.ofZone('Atlantic/Stanley'), isNull);
  });
}
