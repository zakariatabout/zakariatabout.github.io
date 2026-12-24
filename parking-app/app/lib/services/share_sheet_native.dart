import 'package:flutter/services.dart';

import 'share_sheet.dart';

ShareSheet createShareSheet() => const NativeShareSheet();

/// Feuille de partage d'iOS (`ios/Runner/ShareSheet.swift`) ou d'Android
/// (`MainActivity.kt`).
class NativeShareSheet implements ShareSheet {
  const NativeShareSheet();

  static const _channel = MethodChannel('parkradar/share');

  @override
  Future<ShareOutcome> share(
    String text, {
    required String title,
    Rect? from,
  }) async {
    try {
      final isShown = await _channel.invokeMethod<bool>('share', {
        'text': text,
        'title': title,
        if (from != null)
          'from': [from.left, from.top, from.width, from.height],
      });
      return isShown ?? false ? ShareOutcome.shown : ShareOutcome.failed;
    } on MissingPluginException {
      return ShareOutcome.failed;
    } on PlatformException {
      return ShareOutcome.failed;
    }
  }
}
