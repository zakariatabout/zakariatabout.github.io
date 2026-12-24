import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

/// Tuiles vides, sans réseau ni disque : le fond de carte de `flutter test`.
class SilentTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(TileProvider.transparentImage);
}
