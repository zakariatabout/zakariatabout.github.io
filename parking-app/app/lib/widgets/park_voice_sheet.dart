import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../design_system/design_system.dart';
import '../l10n/l10n.dart';
import '../services/app_settings_store.dart';
import '../services/speech_voice.dart';

/// Choix de la voix du guidage et de son débit.
///
/// Toucher une ligne la règle et la fait entendre : une voix se choisit à
/// l'oreille, sans bouton « Essayer » ni « Enregistrer ».
class ParkVoiceSheet extends StatefulWidget {
  const ParkVoiceSheet({
    super.key,
    required this.settings,
    required this.voices,
    required this.onChanged,
  });

  final AppSettings settings;

  /// Voix de la langue de l'app : la sienne s'il y en a une, puis celles de
  /// l'appareil, la plus naturelle d'abord.
  final Future<List<SpeechVoice>> voices;

  /// Appelé à chaque choix : c'est l'appelant qui fait parler la voix.
  final ValueChanged<AppSettings> onChanged;

  @override
  State<ParkVoiceSheet> createState() => _ParkVoiceSheetState();
}

class _ParkVoiceSheetState extends State<ParkVoiceSheet> {
  /// Valeur de la ligne « Automatique ».
  static const _automatic = '';

  static bool get _isAndroidApp =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get _isAppleApp =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  late AppSettings _settings = widget.settings;

  void _update(AppSettings next) {
    setState(() => _settings = next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: SingleChildScrollView(
          key: const Key('voice-sheet'),
          padding: const EdgeInsets.fromLTRB(
            ParkRadarSpacing.md,
            0,
            ParkRadarSpacing.md,
            ParkRadarSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('Voix du guidage'), style: theme.textTheme.titleLarge),
              const SizedBox(height: ParkRadarSpacing.xxs),
              Text(tr('Touchez un choix pour l’entendre.'), style: muted),
              const SizedBox(height: ParkRadarSpacing.md),
              SegmentedButton<SpeechPace>(
                showSelectedIcon: false,
                segments: [
                  for (final pace in SpeechPace.values)
                    ButtonSegment(value: pace, label: Text(pace.label)),
                ],
                selected: {_settings.voicePace},
                onSelectionChanged: (choice) =>
                    _update(_settings.copyWith(voicePace: choice.single)),
              ),
              const SizedBox(height: ParkRadarSpacing.xs),
              FutureBuilder(
                future: widget.voices,
                builder: (context, snapshot) {
                  final voices = snapshot.data;
                  if (voices == null) {
                    return const Padding(
                      padding: EdgeInsets.all(ParkRadarSpacing.lg),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  return _choices(voices, muted);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _choices(List<SpeechVoice> voices, TextStyle? muted) {
    final isKnown = voices.any((voice) => voice.id == _settings.voiceId);
    final ofDevice = [
      for (final voice in voices)
        if (!voice.isRecorded) voice,
    ];
    final hint = _hint(ofDevice);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RadioGroup<String>(
          groupValue: isKnown ? _settings.voiceId : _automatic,
          onChanged: (id) => _update(
            _settings.copyWith(voiceId: () => id == _automatic ? null : id),
          ),
          child: Column(
            children: [
              RadioListTile<String>(
                value: _automatic,
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Automatique')),
                subtitle: Text(
                  ofDevice.isEmpty || _isAndroidApp
                      ? tr('La voix réglée sur cet appareil')
                      : tr(
                          'La plus naturelle de l’appareil\u00A0: '
                          '{name}',
                          {'name': ofDevice.first.name},
                        ),
                ),
              ),
              for (final voice in voices)
                RadioListTile<String>(
                  value: voice.id,
                  contentPadding: EdgeInsets.zero,
                  title: Text(voice.name),
                  subtitle: Text(voice.description),
                ),
            ],
          ),
        ),
        if (hint != null) ...[
          const SizedBox(height: ParkRadarSpacing.xs),
          Text(hint, style: muted),
        ],
      ],
    );
  }

  /// Où trouver une voix plus naturelle, quand l'appareil n'en a pas.
  String? _hint(List<SpeechVoice> voices) {
    if (voices.any((voice) => voice.quality.index > VoiceQuality.basic.index)) {
      return null;
    }
    if (_isAppleApp) {
      return tr(
        'Cet appareil n’a que sa voix de base. Vous pouvez en télécharger '
        'une plus naturelle\u00A0: Réglages › Accessibilité › Lire et énoncer '
        '(ou Contenu énoncé) › Voix › {language}.',
        {'language': appLanguage.label},
      );
    }
    if (_isAndroidApp) {
      return tr(
        'Pour en ajouter\u00A0: Paramètres › Accessibilité › Sortie de la '
        'synthèse vocale.',
      );
    }
    return tr(
      'Les autres voix sont celles de votre appareil. Celles qui passent par '
      'Internet ne sont pas proposées.',
    );
  }
}
