import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/trip_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final start = DateTime.utc(2026, 12, 24, 10);
  final trip = OngoingTrip(
    target: const LatLng(48.8606, 2.3376),
    name: 'Musée du Louvre, Paris',
    isTour: true,
    startedAt: start,
  );

  setUp(() => SharedPreferences.setMockInitialValues({}));

  SharedPreferencesTripStore after(Duration time) =>
      SharedPreferencesTripStore(clock: () => start.add(time));

  test('le trajet interrompu se retrouve tel quel', () async {
    await after(Duration.zero).save(trip);
    final found = (await after(const Duration(minutes: 40)).load())!;
    expect(found.target, trip.target);
    expect(found.name, trip.name);
    expect(found.isTour, isTrue);
    expect(found.startedAt, start);
  });

  test('deux heures plus tard, il n’en reste rien', () async {
    await after(Duration.zero).save(trip);
    expect(await after(const Duration(hours: 2, minutes: 1)).load(), isNull);
    expect(await after(const Duration(minutes: 1)).load(), isNull);
  });

  test('fini, il s’efface', () async {
    final store = after(Duration.zero);
    await store.save(trip);
    await store.clear();
    expect(await store.load(), isNull);
  });

  test('une donnée abîmée ne gêne pas l’ouverture', () async {
    for (final raw in [
      '{',
      '[]',
      '{"latitude":200,"longitude":2,"name":"X","isTour":true,'
          '"startedAt":"2026-12-24T10:00:00Z"}',
      '{"latitude":48,"longitude":2,"name":"X","isTour":true,'
          '"startedAt":"hier"}',
    ]) {
      SharedPreferences.setMockInitialValues({'ongoing_trip_v1': raw});
      expect(await after(Duration.zero).load(), isNull, reason: raw);
    }
  });
}
