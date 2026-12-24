import 'package:latlong2/latlong.dart';
import 'package:parking_app/services/parking_session_store.dart';

/// La voiture notée, gardée le temps d'un test.
class InMemoryParkingSessionStore implements ParkingSessionStore {
  InMemoryParkingSessionStore([this.session]);

  ParkedSession? session;

  @override
  Future<void> clear() async => session = null;
  @override
  Future<ParkedSession?> load() async => session;
  @override
  Future<void> save(
    LatLng position,
    DateTime parkedAt, {
    bool sharedWithCommunity = false,
  }) async => session = ParkedSession(position: position, parkedAt: parkedAt);
}
