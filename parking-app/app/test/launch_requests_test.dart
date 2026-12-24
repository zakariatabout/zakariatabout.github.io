import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/services/launch_requests.dart';
import 'package:parking_app/services/launch_requests_native.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('parkradar/launch');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> ask(Object? name) => messenger.handlePlatformMessage(
    channel.name,
    channel.codec.encodeMethodCall(MethodCall('ask', name)),
    null,
  );

  test('la demande qui a ouvert l’app, puis les suivantes', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'take' ? 'car' : null,
    );
    final heard = <LaunchRequest>[];
    final listening = const NativeLaunchRequests().asked.listen(heard.add);
    await pumpEventQueue();
    expect(heard, [LaunchRequest.car]);
    await ask('home');
    await ask('autre chose');
    await ask(null);
    await pumpEventQueue();
    expect(heard, [LaunchRequest.car, LaunchRequest.home]);
    await listening.cancel();
    await ask('work');
    expect(heard, hasLength(2));
  });

  test('ouverte comme d’habitude, l’app n’entend rien', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    final heard = <LaunchRequest>[];
    const NativeLaunchRequests().asked.listen(heard.add);
    await pumpEventQueue();
    expect(heard, isEmpty);
  });

  test('un système sans raccourcis ne gêne personne', () async {
    const requests = NativeLaunchRequests();
    final heard = <LaunchRequest>[];
    requests.asked.listen(heard.add);
    await requests.offer([LaunchRequest.park]);
    await pumpEventQueue();
    expect(heard, isEmpty);
  });

  test('les raccourcis de l’icône portent un nom et un dessin', () async {
    Object? offered;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'offer') offered = call.arguments;
      return null;
    });
    await const NativeLaunchRequests().offer([
      LaunchRequest.car,
      LaunchRequest.home,
    ]);
    expect(offered, [
      {'id': 'car', 'title': 'Retrouver ma voiture', 'icon': 'figure.walk'},
      {'id': 'home', 'title': 'Domicile', 'icon': 'house'},
    ]);
  });
}
