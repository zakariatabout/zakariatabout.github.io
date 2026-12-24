import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
// N'exporte ni TileLayer ni Theme : zéro collision avec flutter_map ; le
// Theme vectoriel transite par MapVectorStyle.
import 'package:vector_map_tiles/vector_map_tiles.dart';

import '../config.dart';
import '../services/map_style_repository.dart';
import 'tilejson.dart';

/// Vrai là où le moteur vectoriel GPU peut dessiner : iPhone et iPad.
///
/// Pas Android. Sur un téléphone sans Vulkan utilisable (Huawei, MediaTek
/// d'avant Android 12, pilotes écartés par Flutter), le premier trait dessiné
/// ferme l'app : « Float uniform should have a float type » (Flutter 3.44.6,
/// `lib/gpu/shader_library.cc` ne dit jamais au moteur OpenGL la forme des
/// nombres qu'il lui passe). Android garde donc le fond en images, celui du
/// site.
bool get vectorRendererAvailable =>
    defaultTargetPlatform != TargetPlatform.android;

Future<void>? _loading;
TileProviders? _tileProviders;

/// Idempotent et n'échoue jamais : charge les styles embarqués et résout le
/// gabarit d'URL courant des tuiles. Tant que l'un des deux manque,
/// [vectorStylesReady] reste faux et l'app garde le fond raster ; un nouvel
/// appel retente alors la résolution (démarrage hors ligne, par exemple).
Future<void> ensureVectorStylesLoaded() {
  if (!vectorRendererAvailable) return Future<void>.value();
  final pending = _loading;
  if (pending != null) return pending;
  final attempt = _load();
  _loading = attempt;
  return attempt.whenComplete(() {
    if (_tileProviders == null && identical(_loading, attempt)) {
      _loading = null;
    }
  });
}

Future<void> _load() async {
  await Future.wait<void>([
    MapStyleRepository.instance.ensureLoaded(),
    _resolveTileProviders(),
  ]);
}

Future<void> _resolveTileProviders() async {
  if (_tileProviders != null) return;
  final template = AppConfig.vectorTileUrlTemplate.isNotEmpty
      ? AppConfig.vectorTileUrlTemplate
      : await _fetchTemplate();
  if (template == null) return;
  // Un seul jeu de providers pour toute la vie de l'app : objet stable pour
  // didUpdateWidget (vector_map_tiles) + cache disque pbf partagé.
  _tileProviders = TileProviders({
    // La clé DOIT égaler le champ "source" des layers du style.
    'openmaptiles': NetworkVectorTileProvider(
      urlTemplate: template,
      // maxzoom réel du tileset OpenFreeMap planet : au-delà le serveur
      // répond 404, transformé en tuile vide SILENCIEUSE (carte unie aux
      // zooms 15+). Avec 14, l'overzoom 15→20 est géré par le moteur.
      maximumZoom: 14,
      minimumZoom: 1,
      httpHeaders: kIdentity,
    ),
  });
}

Future<String?> _fetchTemplate() async {
  final uri = Uri.tryParse(AppConfig.vectorTileJsonUrl);
  if (uri == null || uri.scheme != 'https') return null;
  try {
    final response = await http
        .get(uri, headers: kIdentity)
        .timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) return null;
    return parseTileJsonTemplate(response.body);
  } catch (_) {
    // Hors ligne ou fournisseur indisponible : repli raster silencieux.
    return null;
  }
}

bool get vectorStylesReady =>
    vectorRendererAvailable &&
    MapStyleRepository.instance.isReady &&
    _tileProviders != null;

MapVectorStyle? _style({required bool dark}) =>
    dark ? MapStyleRepository.instance.dark : MapStyleRepository.instance.light;

/// EXACTEMENT le background-color du style actif : il transparaît pendant le
/// chargement et en cas d'erreur de tuile (pas de fade-in en GPU).
Color? vectorBackgroundColor({required bool dark}) =>
    _style(dark: dark)?.backgroundColor;

/// Couche vectorielle, ou `null` tant que styles et gabarit ne sont pas
/// prêts.
///
/// Enfant DIRECT de FlutterMap obligatoire (l'adaptateur lit
/// MapController.maybeOf(context)). Jamais de ColorFiltered/Opacity autour
/// (repaint du CustomPaint GPU entier). Clé stable : le switch dark/light
/// passe par didUpdateWidget qui reconstruit le renderer (rechargement
/// visible ~1 s : normal et assumé).
Widget? buildVectorBaseLayer({required bool dark}) {
  final style = _style(dark: dark);
  final providers = _tileProviders;
  if (style == null || providers == null) return null;
  return VectorTileLayer(
    key: const ValueKey('parkradar-vector-base'),
    theme: style.theme,
    tileProviders: providers,
    tileOffset: TileOffset.DEFAULT, // .mapbox est réservé à Mapbox
    concurrency: VectorTileLayer.defaultConcurrency,
    fileCacheTtl: const Duration(days: 14),
    fileCacheMaximumSizeInBytes: 60 * 1024 * 1024,
  );
}
