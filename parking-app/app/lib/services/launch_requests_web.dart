import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'launch_requests.dart';

LaunchRequests createLaunchRequests() => const WebLaunchRequests();

/// Raccourcis de l'app installée depuis le navigateur (`shortcuts` de
/// `web/manifest.json`) : ils ouvrent l'app avec `?demande=…`.
class WebLaunchRequests implements LaunchRequests {
  const WebLaunchRequests();

  @override
  Stream<LaunchRequest> get asked {
    final request = LaunchRequest.named(Uri.base.queryParameters['demande']);
    if (request == null) return const Stream.empty();
    // Recharger la page ne redemande pas.
    web.window.history.replaceState(
      null.jsify(),
      '',
      '${Uri.base.path}${web.window.location.hash}',
    );
    return Stream.value(request);
  }

  /// Un navigateur les veut connus d'avance.
  @override
  Future<void> offer(List<LaunchRequest> shortcuts) async {}
}
