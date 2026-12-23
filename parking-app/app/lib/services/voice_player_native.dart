import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'voice_player.dart';

VoicePlayer createVoicePlayer() => NativeVoicePlayer();

/// Son joué par iOS (`ios/Runner/AppDelegate.swift`). Android n'a pas encore
/// le sien : la voix du téléphone y reste la seule.
class NativeVoicePlayer implements VoicePlayer {
  static const _channel = MethodChannel('parkradar/voice');

  @override
  bool get isSupported => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void prepare() {}

  @override
  Future<bool> play(Uint8List wav, {double rate = 1}) async {
    try {
      return await _channel.invokeMethod<bool>('play', {
            'wav': wav,
            'rate': rate,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> stop() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {
      // Rien à couper.
    }
  }
}
