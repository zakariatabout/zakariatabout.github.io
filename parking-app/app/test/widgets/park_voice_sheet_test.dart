import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_app/design_system/design_system.dart';
import 'package:parking_app/services/app_settings_store.dart';
import 'package:parking_app/services/speech_voice.dart';
import 'package:parking_app/widgets/park_voice_sheet.dart';

const _audrey = SpeechVoice(
  id: 'audrey',
  name: 'Audrey',
  locale: 'fr-FR',
  quality: VoiceQuality.premium,
);
const _thomas = SpeechVoice(id: 'thomas', name: 'Thomas', locale: 'fr-FR');

void main() {
  late List<AppSettings> changes;

  Future<void> pump(
    WidgetTester tester, {
    List<SpeechVoice> voices = const [_audrey, _thomas],
    AppSettings settings = const AppSettings(),
    TargetPlatform platform = TargetPlatform.iOS,
    double textScale = 1,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    changes = [];
    await tester.pumpWidget(
      MaterialApp(
        theme: ParkRadarTheme.light,
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          child: Scaffold(
            body: ParkVoiceSheet(
              settings: settings,
              voices: Future.value(voices),
              onChanged: changes.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    debugDefaultTargetPlatformOverride = null;
  }

  String? selected(WidgetTester tester) => tester
      .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
      .groupValue;

  testWidgets('chaque choix est réglé tout de suite', (tester) async {
    await pump(tester);
    expect(selected(tester), '');
    expect(
      find.text('La plus naturelle de l’appareil\u00A0: Audrey'),
      findsOneWidget,
    );
    expect(find.text('France · très naturelle'), findsOneWidget);

    await tester.tap(find.text('Thomas'));
    await tester.pump();
    expect(changes.last.voiceId, 'thomas');
    expect(selected(tester), 'thomas');

    await tester.tap(find.text('Posé'));
    await tester.pump();
    expect(changes.last.voicePace, SpeechPace.calm);
    expect(changes.last.voiceId, 'thomas', reason: 'le débit garde la voix');

    await tester.tap(find.text('Automatique'));
    await tester.pump();
    expect(changes.last.voiceId, isNull);
    expect(changes.last.voicePace, SpeechPace.calm);
  });

  testWidgets('une voix retirée du téléphone redevient automatique', (
    tester,
  ) async {
    await pump(
      tester,
      voices: const [_thomas],
      settings: const AppSettings().withVoice('audrey'),
    );
    expect(selected(tester), '');
  });

  testWidgets('dit où trouver mieux quand il n’y a que la voix de base', (
    tester,
  ) async {
    await pump(tester);
    expect(find.textContaining('Accessibilité'), findsNothing);

    await pump(tester, voices: const [_thomas]);
    expect(
      find.textContaining('Réglages › Accessibilité › Lire et énoncer'),
      findsOneWidget,
    );

    await pump(tester, voices: const [], platform: TargetPlatform.android);
    expect(find.text('La voix réglée sur cet appareil'), findsOneWidget);
    expect(find.textContaining('Sortie de la synthèse vocale'), findsOneWidget);
  });

  testWidgets('tient en très grands caractères', (tester) async {
    await pump(tester, voices: const [_thomas], textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.drag(
      find.byKey(const Key('voice-sheet')),
      const Offset(0, -900),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
