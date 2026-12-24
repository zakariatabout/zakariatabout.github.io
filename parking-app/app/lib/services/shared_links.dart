import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/shared_place.dart';

/// Lieux reçus dans un lien : celui qui a ouvert l'app, puis ceux qu'on ouvre
/// dans le même onglet.
class SharedLinks with WidgetsBindingObserver {
  /// À créer avant `runApp` : averti le premier, il prend le lien avant que
  /// Flutter n'y cherche le nom d'une page.
  SharedLinks.watch() {
    final app = WidgetsBinding.instance..addObserver(this);
    _take(app.platformDispatcher.defaultRouteName);
  }

  final _received = StreamController<SharedPlace>();

  Stream<SharedPlace> get received => _received.stream;

  bool _take(String address) {
    final place = SharedPlace.read(address);
    if (place != null) _received.add(place);
    return place != null;
  }

  @override
  Future<bool> didPushRouteInformation(
    RouteInformation routeInformation,
  ) async => _take(routeInformation.uri.toString());
}
