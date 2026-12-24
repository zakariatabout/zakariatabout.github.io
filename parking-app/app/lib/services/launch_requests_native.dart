import 'dart:async';

import 'package:flutter/services.dart';

import 'launch_requests.dart';

LaunchRequests createLaunchRequests() => const NativeLaunchRequests();

/// Demandes reçues par iOS (`ios/Runner/LaunchRequests.swift`) ou par Android
/// (`MainActivity.kt`).
class NativeLaunchRequests implements LaunchRequests {
  const NativeLaunchRequests();

  static const _channel = MethodChannel('parkradar/launch');

  @override
  Stream<LaunchRequest> get asked {
    late final StreamController<LaunchRequest> requests;
    void add(Object? name) {
      final request = LaunchRequest.named(name);
      if (request != null && !requests.isClosed) requests.add(request);
    }

    requests = StreamController(
      onListen: () async {
        _channel.setMethodCallHandler((call) async {
          if (call.method == 'ask') add(call.arguments);
        });
        try {
          add(await _channel.invokeMethod<String>('take'));
        } on MissingPluginException {
          // Système sans raccourcis.
        } on PlatformException {
          // L'app s'ouvre comme d'habitude.
        }
      },
      onCancel: () => _channel.setMethodCallHandler(null),
    );
    return requests.stream;
  }

  @override
  Future<void> offer(List<LaunchRequest> shortcuts) async {
    try {
      await _channel.invokeMethod<void>('offer', [
        for (final shortcut in shortcuts)
          {
            'id': shortcut.name,
            'title': shortcut.title,
            'icon': shortcut.symbol,
          },
      ]);
    } on MissingPluginException {
      // Système sans raccourcis.
    } on PlatformException {
      // Rien à proposer : l'app marche sans.
    }
  }
}
