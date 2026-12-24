import 'dart:typed_data';

import 'voice_player_native.dart'
    if (dart.library.js_interop) 'voice_player_web.dart'
    as device;

/// Joue une phrase enregistrée, au-dessus de la musique.
abstract class VoicePlayer {
  factory VoicePlayer.device() => device.createVoicePlayer();

  /// Faux là où l'app ne sait pas encore jouer un enregistrement.
  bool get isSupported;

  /// À appeler pendant un appui : un navigateur n'ouvre le son qu'alors.
  void prepare();

  /// Coupe le son en cours, puis joue le fichier [wav] à la vitesse [rate].
  /// Se termine quand il se tait ; faux s'il n'a pas pu être joué.
  Future<bool> play(Uint8List wav, {double rate = 1});

  Future<void> stop();
}
