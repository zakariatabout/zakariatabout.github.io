import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'ima_adpcm.dart';
import 'voice_player.dart';

VoicePlayer createVoicePlayer() => BrowserVoicePlayer();

/// Son joué par la page, toujours par le même lecteur : c'est lui que le
/// premier appui débloque.
class BrowserVoicePlayer implements VoicePlayer {
  final _audio = web.HTMLAudioElement();
  String? _url;
  Completer<bool>? _sound;
  bool _isUnlocked = false;

  @override
  bool get isSupported => true;

  @override
  void prepare() {
    if (_isUnlocked) return;
    _isUnlocked = true;
    // Un dixième de seconde de silence suffit.
    unawaited(play(wavOf([Int16List(2400)], sampleRate: 24000)));
  }

  @override
  Future<bool> play(Uint8List wav, {double rate = 1}) {
    _finish(true);
    final sound = _sound = Completer<bool>();
    try {
      final url = _url = web.URL.createObjectURL(
        web.Blob([wav.toJS].toJS, web.BlobPropertyBag(type: 'audio/wav')),
      );
      _audio
        ..onended = ((web.Event _) => _finish(true)).toJS
        ..onerror = ((JSAny? _) => _finish(false)).toJS
        ..src = url
        ..playbackRate = rate;
      unawaited(
        _audio.play().toDart.then<void>(
          (_) {},
          onError: (Object _) {
            if (identical(sound, _sound)) _finish(false);
          },
        ),
      );
    } catch (_) {
      _finish(false);
    }
    return sound.future;
  }

  @override
  Future<void> stop() async => _finish(true);

  void _finish(bool wasPlayed) {
    final sound = _sound;
    if (sound == null) return;
    _sound = null;
    _audio.pause();
    if (_url case final url?) web.URL.revokeObjectURL(url);
    _url = null;
    sound.complete(wasPlayed);
  }
}
