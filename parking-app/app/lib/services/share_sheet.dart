import 'dart:ui' show Rect;

import 'share_sheet_native.dart'
    if (dart.library.js_interop) 'share_sheet_web.dart'
    as device;

enum ShareOutcome {
  /// La feuille de partage s'est ouverte : elle a tout dit.
  shown,

  /// Sans feuille de partage, le message attend d'être collé.
  copied,
  failed,
}

/// Envoie un message par l'app que l'utilisateur choisit.
abstract interface class ShareSheet {
  factory ShareSheet.device() => device.createShareSheet();

  /// À appeler pendant un appui : un navigateur ne partage rien sans cela.
  ///
  /// [title] : sujet d'un e-mail. [from] : ce qu'on a touché ; sur une
  /// tablette, la feuille en sort.
  Future<ShareOutcome> share(String text, {required String title, Rect? from});
}
