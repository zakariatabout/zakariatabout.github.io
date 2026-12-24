import 'package:flutter/widgets.dart';
import 'package:parking_app/services/share_sheet.dart';

typedef ShareOutcomeOf = ShareOutcome Function();

ShareOutcome shareShown() => ShareOutcome.shown;
ShareOutcome shareCopied() => ShareOutcome.copied;
ShareOutcome shareFailed() => ShareOutcome.failed;

/// Retient ce qu'on partage, sans rien envoyer.
class RecordingShareSheet implements ShareSheet {
  RecordingShareSheet([this.outcome = shareShown]);

  final ShareOutcomeOf outcome;
  final shared = <({String text, String title, Rect? from})>[];

  @override
  Future<ShareOutcome> share(
    String text, {
    required String title,
    Rect? from,
  }) async {
    shared.add((text: text, title: title, from: from));
    return outcome();
  }
}
