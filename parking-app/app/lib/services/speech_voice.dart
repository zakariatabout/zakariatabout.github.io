import 'package:flutter/foundation.dart';

import '../l10n/l10n.dart';

/// Naturel d'une voix, d'après l'appareil : du plus simple au meilleur.
enum VoiceQuality {
  /// Voix de synthèse d'autrefois, qu'on ne propose qu'à défaut d'autre.
  robotic,
  basic,
  natural,
  premium;

  String get label => switch (this) {
    robotic => tr('robotique'),
    basic => tr('voix de base'),
    natural => tr('naturelle'),
    premium => tr('très naturelle'),
  };
}

/// Débit des annonces.
enum SpeechPace {
  calm(native: 0.45, browser: 0.9),
  normal(native: 0.5, browser: 1),
  quick(native: 0.56, browser: 1.15);

  const SpeechPace({required this.native, required this.browser});

  String get label => switch (this) {
    calm => tr('Posé'),
    normal => tr('Normal'),
    quick => tr('Rapide'),
  };

  /// Le même débit pour iOS et Android (0,5 : la vitesse normale), et pour un
  /// navigateur ou un enregistrement (1 : la vitesse normale).
  final double native;
  final double browser;
}

/// Voix présente sur l'appareil.
@immutable
class SpeechVoice {
  const SpeechVoice({
    required this.id,
    required this.name,
    required this.locale,
    this.quality = VoiceQuality.basic,
    this.isOnline = false,
  });

  /// Voix livrée avec l'app : des phrases enregistrées, en français seulement,
  /// les mêmes sur tous les appareils.
  static const recorded = SpeechVoice(
    id: 'parkradar',
    name: 'Voix ParkRadar',
    locale: 'fr-FR',
    quality: VoiceQuality.premium,
  );

  /// Identité que lui donne l'appareil : celle qu'on retient.
  final String id;

  /// Prénom de la voix ; vide quand l'appareil n'en donne pas de lisible.
  final String name;

  /// « fr-FR », « fr-CA »…
  final String locale;
  final VoiceQuality quality;

  /// Calculée par un serveur : la phrase, donc la rue, sortirait de l'appareil,
  /// et la voix se tairait dans un tunnel.
  final bool isOnline;

  bool speaks(AppLanguage language) =>
      locale.split(_localeSeparator).first.toLowerCase() == language.code;

  /// Code du pays de l'accent, ou `null` s'il n'est pas précisé.
  String? get _region {
    final parts = locale.split(_localeSeparator);
    return parts.length < 2 ? null : parts.last.toUpperCase();
  }

  bool get isRecorded => id == recorded.id;

  /// « France · très naturelle »
  String get description => isRecorded
      ? tr('Voix de synthèse enregistrée, sans les noms de rue')
      : [?countryName(_region), quality.label].join(' · ');

  SpeechVoice named(String name) => SpeechVoice(
    id: id,
    name: name,
    locale: locale,
    quality: quality,
    isOnline: isOnline,
  );

  static final _localeSeparator = RegExp('[-_]');

  @override
  bool operator ==(Object other) => other is SpeechVoice && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Voix à proposer dans la langue de l'app, la plus naturelle d'abord. À
/// qualité égale, l'accent du pays de l'utilisateur passe devant.
///
/// Une voix en ligne n'est jamais proposée, et une voix robotique seulement
/// s'il n'y a rien d'autre.
List<SpeechVoice> usableVoices(Iterable<SpeechVoice> voices) {
  final usable = {
    for (final voice in voices)
      if (voice.speaks(appLanguage) && !voice.isOnline) voice,
  }.toList();
  final decent = usable
      .where((voice) => voice.quality != VoiceQuality.robotic)
      .toList();
  final ranked = decent.isEmpty ? usable : decent;
  ranked.sort((a, b) {
    final byQuality = b.quality.index - a.quality.index;
    if (byQuality != 0) return byQuality;
    final byAccent = _accentRank(a) - _accentRank(b);
    return byAccent != 0 ? byAccent : a.name.compareTo(b.name);
  });
  var unnamed = 0;
  return [
    for (final voice in ranked)
      voice.name.isEmpty
          ? voice.named(tr('Voix {number}', {'number': ++unnamed}))
          : voice,
  ];
}

int _accentRank(SpeechVoice voice) => switch (voice._region) {
  final region when region == appRegion => 0,
  final region when region == appLanguage.region => 1,
  _ => 2,
};

/// Voix « Eloquence », livrées avec les appareils Apple : très mécaniques.
const _roboticNames = {
  'eddy',
  'flo',
  'grandma',
  'grandpa',
  'grand-mère',
  'grand-père',
  'jacques',
  'reed',
  'rocko',
  'sandy',
  'shelley',
};

/// Prénom d'une voix, sans la qualité ni la langue que l'appareil y ajoute :
/// « Audrey (Enhanced) », « Eddy (français (France)) ».
String voiceFirstName(String name) {
  final bracket = name.indexOf('(');
  return (bracket == -1 ? name : name.substring(0, bracket)).trim();
}

/// Naturel d'une voix d'après son nom, là où l'appareil ne le dit pas.
VoiceQuality qualityFromName(String name) {
  final text = name.toLowerCase();
  if (_roboticNames.contains(voiceFirstName(text))) return VoiceQuality.robotic;
  if (text.contains('premium') ||
      text.contains('neural') ||
      text.contains('natural')) {
    return VoiceQuality.premium;
  }
  if (text.contains('enhanced') || text.contains('amélior')) {
    return VoiceQuality.natural;
  }
  return VoiceQuality.basic;
}
