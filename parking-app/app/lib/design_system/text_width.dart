import 'package:flutter/widgets.dart';

/// Largeur de [text] sur une ligne, au réglage de taille du téléphone : de
/// quoi partager une rangée selon la longueur des mots de chaque langue.
double textWidth(BuildContext context, String text, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: TextDirection.ltr,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}
