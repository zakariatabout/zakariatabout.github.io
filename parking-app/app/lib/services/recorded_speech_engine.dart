import 'dart:async';

import 'package:flutter/services.dart';

import 'recorded_voice.dart';
import 'speech_engine.dart';
import 'voice_player.dart';

/// Ajoute aux voix de l'appareil celle que l'app apporte, enregistrée.
///
/// Une annonce est dite entière par l'une ou par l'autre : ce que les
/// enregistrements ne couvrent pas revient à la voix du téléphone.
class RecordedSpeechEngine implements SpeechEngine {
  RecordedSpeechEngine(this._device, this._player, {AssetBundle? bundle})
    : _bundle = bundle ?? rootBundle;

  final SpeechEngine _device;
  final VoicePlayer _player;
  final AssetBundle _bundle;

  bool _isRecorded = false;
  SpeechPace _pace = SpeechPace.normal;

  /// Dernière phrase demandée : les précédentes n'ont plus à parler.
  int _phrases = 0;

  Future<RecordedVoice?>? _voice;
  Future<RecordedVoice?> _load() => _voice ??= _loadOnce();

  Future<RecordedVoice?> _loadOnce() async {
    if (!await RecordedVoice.isIn(_bundle)) return null;
    try {
      return await RecordedVoice.load(_bundle);
    } catch (_) {
      // On réessaiera à la prochaine phrase.
      _voice = null;
      return null;
    }
  }

  @override
  void prepare() {
    _device.prepare();
    if (!_isRecorded) return;
    _player.prepare();
    unawaited(_load());
  }

  @override
  Future<List<SpeechVoice>> voices() async => [
    if (_player.isSupported && await RecordedVoice.isIn(_bundle))
      SpeechVoice.recorded,
    ...await _device.voices(),
  ];

  @override
  void configure({String? voiceId, SpeechPace pace = SpeechPace.normal}) {
    _isRecorded = _player.isSupported && voiceId == SpeechVoice.recorded.id;
    _pace = pace;
    _device.configure(voiceId: _isRecorded ? null : voiceId, pace: pace);
  }

  @override
  Future<void> speak(String text) async {
    final phrase = ++_phrases;
    bool isReplaced() => phrase != _phrases;
    if (_isRecorded) {
      final codes = RecordedVoice.codesFor(text);
      final voice = codes == null ? null : await _load();
      if (isReplaced()) return;
      if (codes != null && voice != null) {
        await _device.stop();
        if (isReplaced() || codes.isEmpty) return;
        final sound = voice.assemble(codes);
        if (await _player.play(sound, rate: _pace.browser)) return;
      } else {
        await _player.stop();
      }
      if (isReplaced()) return;
    }
    return _device.speak(text);
  }

  @override
  Future<void> stop() async {
    _phrases++;
    await (_player.stop(), _device.stop()).wait;
  }

  @override
  Future<void> dispose() async {
    _phrases++;
    await _player.stop();
    await _device.dispose();
  }
}
