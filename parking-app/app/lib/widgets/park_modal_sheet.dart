import 'package:flutter/material.dart';

/// Ouvre une fiche par-dessus la carte : elle se tire, défile, et se ferme d'un
/// toucher à côté.
Future<T?> showParkSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  // Sinon le clavier de la recherche revient quand la fiche se ferme.
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    barrierLabel: 'Fermer la fiche',
    builder: builder,
  );
}
