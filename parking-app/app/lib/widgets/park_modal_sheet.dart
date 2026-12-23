import 'package:flutter/material.dart';

/// Ouvre une fiche par-dessus la carte : elle se tire, défile, et se ferme d'un
/// toucher à côté.
Future<T?> showParkSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  barrierLabel: 'Fermer la fiche',
  builder: builder,
);
