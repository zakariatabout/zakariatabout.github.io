import 'dart:typed_data';
import 'dart:ui';

import 'city_tile.dart';
import 'ribbon_mesh.dart';
import 'route_path.dart';
import 'scene_camera.dart';
import 'scene_palette.dart';
import 'sun.dart';

/// Tuile de la ville, et l'heure où elle est arrivée : ses immeubles sortent
/// alors du sol.
typedef SceneTile = ({CityTile tile, double appearedAt});

/// Tout ce que montre une image de la scène.
class SceneFrame {
  const SceneFrame({
    required this.camera,
    required this.palette,
    required this.sun,
    this.tiles = const [],
    this.seconds = 0,
    this.rise = 1,
    this.reach = 620,
    this.clearsView = false,
    this.landmark,
    this.visible,
    this.shown,
    this.opacity = 1,
    this.fontFamily,
    this.ribbons = const [],
    this.dots = const [],
    this.beacons = const [],
    this.stems = const [],
    this.obstacles = const [],
    this.drawn = 1,
    this.pulse = 1,
    this.route,
    this.car,
  });

  final SceneCamera camera;
  final ScenePalette palette;
  final SunPosition sun;
  final Iterable<SceneTile> tiles;

  /// Horloge des animations continues.
  final double seconds;

  /// Hauteur des immeubles : 0 à plat, 1 entière.
  final double rise;

  /// Distance jusqu'où l'on dessine les immeubles, en mètres.
  final double reach;

  /// Abaisse les immeubles qui cacheraient le point visé.
  final bool clearsView;

  /// Immeuble à mettre en couleur : celui de la destination.
  final (double x, double y)? landmark;

  /// Partie de l'écran que rien ne recouvre ; tout l'écran si null.
  final Rect? visible;

  /// Partie de l'écran où la ville se voit ; [visible] si null.
  final Rect? shown;

  /// Opacité de toute la scène, au-dessus de la carte à plat.
  final double opacity;

  final String? fontFamily;

  final List<SceneRibbon> ribbons;
  final List<SceneDot> dots;
  final List<SceneBeacon> beacons;
  final List<SceneStem> stems;

  /// Parties de l'écran où aucun nom ne doit s'écrire : repères et boutons.
  final List<Rect> obstacles;

  /// Part déjà dessinée des lignes et des pastilles, de 0 à 1.
  final double drawn;

  /// Vigueur des ondes : 0 quand elles se sont tues.
  final double pulse;

  final SceneRoute? route;
  final SceneCar? car;
}

/// Ligne colorée posée au sol : trottoir, rue du tour.
class SceneRibbon {
  SceneRibbon._(
    this.mesh,
    this.line,
    this.color,
    this.width,
    this.least,
    this.curtain,
    this.through,
  );

  /// Null si [line] n'a pas de longueur.
  static SceneRibbon? tryCreate(
    Float32List line, {
    required Color color,
    required double width,
    double leastPixels = 2,
    bool isDashed = false,
    double curtain = 0,
    double through = 0,
  }) {
    final mesh = isDashed
        ? RibbonMesh.dashed(line, 5, 3.5)
        : RibbonMesh.along(line);
    if (mesh == null) return null;
    return SceneRibbon._(
      mesh,
      line,
      color.toARGB32(),
      width,
      leastPixels,
      curtain,
      through,
    );
  }

  final RibbonMesh mesh;
  final Float32List line;
  final int color;

  /// Largeur, en mètres.
  final double width;

  /// Largeur en deçà de laquelle la ligne ne rétrécit plus, en pixels.
  final double least;

  /// Hauteur du rideau de lumière qui s'en élève, en mètres : vu de loin et de
  /// biais, un trait au sol ne se voit pas.
  final double curtain;

  /// Part de sa couleur qui se voit à travers les immeubles.
  final double through;
}

/// Pastille posée au sol : une place suivie.
class SceneDot {
  const SceneDot(this.x, this.y, this.color, this.radius);

  final double x;
  final double y;
  final int color;

  /// Rayon, en mètres.
  final double radius;
}

/// Onde qui s'élargit au sol autour d'un point.
class SceneBeacon {
  const SceneBeacon(this.x, this.y, this.color, {this.radius = 16});

  final double x;
  final double y;
  final int color;
  final double radius;
}

/// Tige qui porte un repère au-dessus du sol.
class SceneStem {
  const SceneStem(this.x, this.y, this.height);

  final double x;
  final double y;
  final double height;
}

/// Itinéraire à suivre.
class SceneRoute {
  const SceneRoute({
    required this.path,
    this.from = 0,
    this.flow = 0,
    this.reveal = 1,
    this.turn,
  });

  final RoutePath path;

  /// Distance déjà faite, en mètres : la suite seule est dessinée.
  final double from;

  /// Avancée des chevrons, en mètres.
  final double flow;

  /// Part du tracé déjà apparue, de 0 à 1.
  final double reveal;

  final SceneTurn? turn;
}

/// Flèche posée sur la chaussée, le long du virage à prendre.
class SceneTurn {
  const SceneTurn({
    required this.from,
    required this.to,
    required this.opacity,
  });

  final double from;
  final double to;
  final double opacity;
}

/// Côté où clignote la voiture.
enum Blinker { none, left, right }

class SceneCar {
  const SceneCar({
    required this.x,
    required this.y,
    required this.bearing,
    this.isBraking = false,
    this.blinker = Blinker.none,
    this.opacity = 1,
  });

  final double x;
  final double y;
  final double bearing;
  final bool isBraking;
  final Blinker blinker;
  final double opacity;
}
