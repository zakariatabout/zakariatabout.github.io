import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/services/speech_voice.dart';

SpeechVoice _voice(
  String name, {
  String locale = 'fr-FR',
  VoiceQuality quality = VoiceQuality.basic,
  bool isOnline = false,
}) => SpeechVoice(
  id: '$locale.$name',
  name: name,
  locale: locale,
  quality: quality,
  isOnline: isOnline,
);

List<String> _names(Iterable<SpeechVoice> voices) => [
  for (final voice in frenchVoices(voices)) voice.name,
];

void main() {
  test('la plus naturelle d’abord, puis l’accent de France', () {
    expect(
      _names([
        _voice('Thomas'),
        _voice('Chantal', locale: 'fr-CA'),
        _voice('Amélie', locale: 'fr-CA', quality: VoiceQuality.premium),
        _voice('Aude', locale: 'fr-BE', quality: VoiceQuality.natural),
        _voice('Audrey', quality: VoiceQuality.natural),
        _voice('Samantha', locale: 'en-US', quality: VoiceQuality.premium),
      ]),
      ['Amélie', 'Audrey', 'Aude', 'Thomas', 'Chantal'],
    );
  });

  test('une voix en ligne n’est jamais proposée', () {
    expect(
      _names([
        _voice('Google français', isOnline: true),
        _voice('Thomas', locale: 'fr_FR'),
      ]),
      ['Thomas'],
    );
  });

  test('une voix robotique seulement s’il n’y a rien d’autre', () {
    final jacques = _voice('Jacques', quality: VoiceQuality.robotic);
    expect(_names([jacques, _voice('Thomas')]), ['Thomas']);
    expect(_names([jacques]), ['Jacques']);
  });

  test('une voix sans nom lisible reçoit un numéro', () {
    expect(
      frenchVoices([
        const SpeechVoice(id: 'a', name: '', locale: 'fr-FR'),
        const SpeechVoice(id: 'b', name: '', locale: 'fr-CA'),
      ]).map((voice) => '${voice.name}, ${voice.description}'),
      ['Voix 1, France · voix de base', 'Voix 2, Canada · voix de base'],
    );
  });

  test('le nom dit la qualité, là où l’appareil se tait', () {
    expect(qualityFromName('Audrey (Enhanced)'), VoiceQuality.natural);
    expect(qualityFromName('Audrey (améliorée)'), VoiceQuality.natural);
    expect(
      qualityFromName('Microsoft Denise Online (Natural) - French (France)'),
      VoiceQuality.premium,
    );
    expect(
      qualityFromName('Grand-mère (français (France))'),
      VoiceQuality.robotic,
    );
    expect(qualityFromName('Thomas'), VoiceQuality.basic);
    // Un prénom qui commence comme une voix robotique n'en est pas une.
    expect(qualityFromName('Florence'), VoiceQuality.basic);
    expect(voiceFirstName('Eddy (français (France))'), 'Eddy');
  });
}
