import 'dart:ui';

import 'city_tile.dart';

/// Couleurs de la scène, du plein jour à la nuit.
class ScenePalette {
  const ScenePalette({
    required this.sky,
    required this.haze,
    required this.ground,
    required this.green,
    required this.water,
    required this.sand,
    required this.pitch,
    required this.roadEdge,
    required this.minor,
    required this.medium,
    required this.major,
    required this.motorway,
    required this.path,
    required this.rail,
    required this.wallLit,
    required this.wallDark,
    required this.roof,
    required this.roofAlt,
    required this.shadow,
    required this.label,
    required this.labelHalo,
    required this.window,
    required this.glass,
    required this.leafLit,
    required this.leafDark,
    required this.trunk,
    required this.landmark,
  });

  static const day = ScenePalette(
    sky: Color(0xFF6DB3F2),
    haze: Color(0xFFDCEBF8),
    ground: Color(0xFFE9EDF2),
    green: Color(0xFFA3DC8C),
    water: Color(0xFF6BBCF5),
    sand: Color(0xFFF2E2B4),
    pitch: Color(0xFF8FD084),
    roadEdge: Color(0xFFFFFFFF),
    minor: Color(0xFFB4BFD0),
    medium: Color(0xFFA8B5C9),
    major: Color(0xFF9AA9C1),
    motorway: Color(0xFF8A9BB8),
    path: Color(0xFFDDD6C6),
    rail: Color(0xFFBCB7B4),
    wallLit: Color(0xFFF7E0C2),
    wallDark: Color(0xFFA8AFC8),
    roof: Color(0xFFFFFAF0),
    roofAlt: Color(0xFFE6EBF4),
    shadow: Color(0x4A1B2A4A),
    label: Color(0xFF26324A),
    labelHalo: Color(0xFFFFFFFF),
    window: Color(0x00FFFFFF),
    glass: Color(0x4D5F7DAE),
    leafLit: Color(0xFF93D276),
    leafDark: Color(0xFF4C9A58),
    trunk: Color(0xFF9A7B5C),
    landmark: Color(0xFFFF8A5B),
  );

  static const dusk = ScenePalette(
    sky: Color(0xFF4B4E9E),
    haze: Color(0xFFF6B08A),
    ground: Color(0xFFA9A0B8),
    green: Color(0xFF7C9A7A),
    water: Color(0xFF6E8CC4),
    sand: Color(0xFFC4AE98),
    pitch: Color(0xFF6E9374),
    roadEdge: Color(0xFFE6D5DC),
    minor: Color(0xFF7D769A),
    medium: Color(0xFF746D92),
    major: Color(0xFF6B648A),
    motorway: Color(0xFF625B82),
    path: Color(0xFF978DA6),
    rail: Color(0xFF8A8199),
    wallLit: Color(0xFFF0A97E),
    wallDark: Color(0xFF5A557F),
    roof: Color(0xFFC8B3BE),
    roofAlt: Color(0xFFA99DB6),
    shadow: Color(0x4A1A1438),
    label: Color(0xFFFFFFFF),
    labelHalo: Color(0xFF453F63),
    window: Color(0xCCFFD58A),
    glass: Color(0x33403A66),
    leafLit: Color(0xFF8FA37C),
    leafDark: Color(0xFF4F6A62),
    trunk: Color(0xFF5E4C57),
    landmark: Color(0xFFFF7A4D),
  );

  static const night = ScenePalette(
    sky: Color(0xFF070C1C),
    haze: Color(0xFF1C2A4C),
    ground: Color(0xFF111A2E),
    green: Color(0xFF14352F),
    water: Color(0xFF0D2B55),
    sand: Color(0xFF2B2C33),
    pitch: Color(0xFF173B34),
    roadEdge: Color(0xFF55658C),
    minor: Color(0xFF3F4E72),
    medium: Color(0xFF4A5A81),
    major: Color(0xFF5E6E96),
    motorway: Color(0xFF7D7A90),
    path: Color(0xFF232E48),
    rail: Color(0xFF2C3755),
    wallLit: Color(0xFF475890),
    wallDark: Color(0xFF1B2542),
    roof: Color(0xFF3B4B7C),
    roofAlt: Color(0xFF314069),
    shadow: Color(0x00000000),
    label: Color(0xFFDCE6FA),
    labelHalo: Color(0xFF0B1222),
    window: Color(0xFFFFD27A),
    glass: Color(0x00FFFFFF),
    leafLit: Color(0xFF235447),
    leafDark: Color(0xFF122F2C),
    trunk: Color(0xFF1C2436),
    landmark: Color(0xFFE8694A),
  );

  final Color sky;

  /// Couleur vers laquelle tout se fond à l'horizon.
  final Color haze;
  final Color ground;
  final Color green;
  final Color water;
  final Color sand;
  final Color pitch;
  final Color roadEdge;
  final Color minor;
  final Color medium;
  final Color major;
  final Color motorway;
  final Color path;
  final Color rail;

  /// Mur face au soleil, et mur à l'ombre.
  final Color wallLit;
  final Color wallDark;
  final Color roof;
  final Color roofAlt;
  final Color shadow;
  final Color label;
  final Color labelHalo;

  /// Fenêtres allumées, la nuit.
  final Color window;

  /// Vitrages, le jour.
  final Color glass;

  /// Feuillage au soleil, à l'ombre, et tronc.
  final Color leafLit;
  final Color leafDark;
  final Color trunk;

  /// Immeuble de la destination.
  final Color landmark;

  Color surface(GroundKind kind) => switch (kind) {
    GroundKind.green => green,
    GroundKind.water => water,
    GroundKind.sand => sand,
    GroundKind.pitch => pitch,
    GroundKind.plaza => path,
  };

  Color road(RoadKind kind) => switch (kind) {
    RoadKind.path => path,
    RoadKind.rail => rail,
    RoadKind.service => minor,
    RoadKind.minor => minor,
    RoadKind.medium => medium,
    RoadKind.major => major,
    RoadKind.motorway => motorway,
  };

  /// Couleurs pour un soleil à [degrees] au-dessus de l'horizon.
  static ScenePalette forSun(double degrees) {
    if (degrees >= 9) return day;
    if (degrees >= 0) return lerp(dusk, day, degrees / 9);
    if (degrees >= -7) return lerp(night, dusk, (degrees + 7) / 7);
    return night;
  }

  static ScenePalette lerp(ScenePalette a, ScenePalette b, double t) {
    Color mix(Color Function(ScenePalette palette) of) =>
        Color.lerp(of(a), of(b), t)!;
    return ScenePalette(
      sky: mix((p) => p.sky),
      haze: mix((p) => p.haze),
      ground: mix((p) => p.ground),
      green: mix((p) => p.green),
      water: mix((p) => p.water),
      sand: mix((p) => p.sand),
      pitch: mix((p) => p.pitch),
      roadEdge: mix((p) => p.roadEdge),
      minor: mix((p) => p.minor),
      medium: mix((p) => p.medium),
      major: mix((p) => p.major),
      motorway: mix((p) => p.motorway),
      path: mix((p) => p.path),
      rail: mix((p) => p.rail),
      wallLit: mix((p) => p.wallLit),
      wallDark: mix((p) => p.wallDark),
      roof: mix((p) => p.roof),
      roofAlt: mix((p) => p.roofAlt),
      shadow: mix((p) => p.shadow),
      // Ni l'un ni l'autre : entre deux, un nom ne se lirait plus.
      label: (t < 0.5 ? a : b).label,
      labelHalo: (t < 0.5 ? a : b).labelHalo,
      window: mix((p) => p.window),
      glass: mix((p) => p.glass),
      leafLit: mix((p) => p.leafLit),
      leafDark: mix((p) => p.leafDark),
      trunk: mix((p) => p.trunk),
      landmark: mix((p) => p.landmark),
    );
  }
}
