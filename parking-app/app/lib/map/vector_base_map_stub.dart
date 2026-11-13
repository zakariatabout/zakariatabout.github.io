import 'package:flutter/widgets.dart';

/// Web : pas de moteur vectoriel GPU. L'app garde le fond raster.
const bool vectorRendererCompiled = false;

Future<void> ensureVectorStylesLoaded() => Future<void>.value();

bool get vectorStylesReady => false;

Color? vectorBackgroundColor({required bool dark}) => null;

Widget? buildVectorBaseLayer({required bool dark}) => null;
