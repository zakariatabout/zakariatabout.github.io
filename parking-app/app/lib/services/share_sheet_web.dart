import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui' show Rect;

import 'package:web/web.dart' as web;

import 'share_sheet.dart';

ShareSheet createShareSheet() => const BrowserShareSheet();

/// Feuille de partage du navigateur ; à défaut, le presse-papiers.
class BrowserShareSheet implements ShareSheet {
  const BrowserShareSheet();

  @override
  Future<ShareOutcome> share(
    String text, {
    required String title,
    Rect? from,
  }) async {
    final navigator = web.window.navigator;
    if (navigator.has('share')) {
      try {
        await navigator.share(web.ShareData(title: title, text: text)).toDart;
        return ShareOutcome.shown;
      } on Object catch (error) {
        // Refermée sans rien choisir : c'est une réponse.
        if (_nameOf(error) == 'AbortError') return ShareOutcome.shown;
      }
    }
    try {
      await navigator.clipboard.writeText(text).toDart;
      return ShareOutcome.copied;
    } on Object {
      return ShareOutcome.failed;
    }
  }

  static String? _nameOf(Object error) {
    final thrown = error as JSAny?;
    return thrown.isA<web.DOMException>()
        ? (thrown! as web.DOMException).name
        : null;
  }
}
