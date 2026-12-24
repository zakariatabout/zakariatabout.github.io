import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:vector_tile_renderer/vector_tile_renderer.dart'
    as vtr
    show Logger, Theme, ThemeReader;

import '../l10n/l10n.dart';

/// Style vectoriel prêt à l'emploi : thème parsé + couleur du layer
/// "background" du style. Cette couleur DOIT être recopiée dans
/// MapOptions.backgroundColor : c'est elle qui transparaît pendant le
/// chargement des tuiles et en cas d'erreur réseau (pas de fade-in en GPU).
class MapVectorStyle {
  const MapVectorStyle({required this.theme, required this.backgroundColor});
  final vtr.Theme theme;
  final Color backgroundColor;
}

/// Charge les styles ParkRadar depuis les assets, et les parse UNE SEULE FOIS
/// par langue de l'app.
///
/// Identité stable obligatoire : MapLayerState (vector_map_tiles) compare le
/// Theme PAR IDENTITÉ dans didUpdateWidget et détruit/reconstruit tout le
/// renderer GPU quand l'objet change. Ne jamais parser dans un build().
class MapStyleRepository {
  MapStyleRepository._();
  static final MapStyleRepository instance = MapStyleRepository._();

  static const darkAsset = 'assets/map_styles/parkradar_dark.json';
  static const lightAsset = 'assets/map_styles/parkradar_light.json';

  Map<String, dynamic>? _darkJson;
  Map<String, dynamic>? _lightJson;
  Future<void>? _loading;

  /// Styles parsés, par `id` : un par langue, gardé d'un appel à l'autre.
  final Map<String, MapVectorStyle> _parsed = {};

  MapVectorStyle? get dark => _inAppLanguage(_darkJson);
  MapVectorStyle? get light => _inAppLanguage(_lightJson);
  bool get isReady => _darkJson != null && _lightJson != null;

  MapVectorStyle? _inAppLanguage(Map<String, dynamic>? style) {
    if (style == null) return null;
    final spoken = withLabelsIn(appLanguage, style);
    return _parsed.putIfAbsent(spoken['id'] as String, () => _parse(spoken));
  }

  /// Idempotent et n'échoue jamais : en cas d'asset manquant ou de JSON
  /// invalide, [isReady] reste false et l'app garde le fond raster CARTO.
  Future<void> ensureLoaded({AssetBundle? bundle}) =>
      _loading ??= _load(bundle ?? rootBundle);

  Future<void> _load(AssetBundle bundle) async {
    try {
      final [dark, light] = await Future.wait([
        _loadStyle(bundle, darkAsset),
        _loadStyle(bundle, lightAsset),
      ]);
      assert(
        dark['id'] != light['id'],
        'Styles dark et light : "id" DISTINCTS obligatoires — '
        'ThemeRepo.themeById (vector_map_tiles) est un index statique global.',
      );
      // Un style illisible doit échouer ici, pas à l'affichage.
      for (final style in [dark, light]) {
        final spoken = withLabelsIn(appLanguage, style);
        _parsed[spoken['id'] as String] = _parse(spoken);
      }
      _darkJson = dark;
      _lightJson = light;
    } catch (error, stack) {
      // Repli raster silencieux en release, visible en dev.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'MapStyleRepository',
          context: ErrorDescription('chargement des styles vectoriels'),
        ),
      );
    }
  }

  Future<Map<String, dynamic>> _loadStyle(
    AssetBundle bundle,
    String asset,
  ) async =>
      normalizeStyleJson(jsonDecode(await bundle.loadString(asset)))
          as Map<String, dynamic>;

  /// [style] avec ses noms dans [language], sous un `id` à elle.
  ///
  /// Une ville se dit dans la langue du conducteur, « Londres » ; une rue,
  /// comme sur sa plaque. Seul le français passe avant l'écriture locale : au
  /// Maghreb, la plaque le porte à côté de l'arabe.
  @visibleForTesting
  static Map<String, dynamic> withLabelsIn(
    AppLanguage language,
    Map<String, dynamic> style,
  ) {
    List<Object> named({required bool isRoad}) => [
      'coalesce',
      if (!isRoad || language == AppLanguage.french)
        ['get', 'name:${language.code}'],
      ['get', 'name:latin'],
      ['get', 'name'],
    ];
    return {
      ...style,
      'id': '${style['id']}-${language.code}',
      'layers': [
        for (final layer in style['layers'] as List)
          if (layer case {
            'layout': {'text-field': _} && final Map<String, dynamic> layout,
          })
            {
              ...layer as Map<String, dynamic>,
              'layout': {
                ...layout,
                'text-field': named(
                  isRoad: layer['source-layer'] == 'transportation_name',
                ),
              },
            }
          else
            layer,
      ],
    };
  }

  static MapVectorStyle _parse(Map<String, dynamic> style) {
    final theme = vtr.ThemeReader(
      // En dev, chaque propriété/expression non supportée émet un warn
      // explicite au lieu de faire disparaître le layer en silence.
      logger: kDebugMode ? const vtr.Logger.console() : const vtr.Logger.noop(),
    ).read(style);
    return MapVectorStyle(
      theme: theme,
      backgroundColor: backgroundColorOf(style),
    );
  }

  /// jsonDecode produit des listes dynamiques ; or paint_factory.dart (l.120
  /// de vector_tile_renderer) exige `is List<num>` pour line-dasharray, sinon
  /// les pointillés sont IGNORÉS en silence. On retype récursivement toute
  /// liste 100 % numérique (sans effet de bord : `List<num>` est un List).
  @visibleForTesting
  static Object? normalizeStyleJson(Object? node) {
    if (node is Map) {
      return <String, dynamic>{
        for (final entry in node.entries)
          entry.key as String: normalizeStyleJson(entry.value),
      };
    }
    if (node is List) {
      final items = node.map(normalizeStyleJson).toList(growable: false);
      if (items.isNotEmpty && items.every((item) => item is num)) {
        return List<num>.unmodifiable(items.cast<num>());
      }
      return items;
    }
    return node;
  }

  /// Couleur du layer "background" — source de vérité unique du fond.
  @visibleForTesting
  static Color backgroundColorOf(Map<String, dynamic> style) {
    final layers = style['layers'];
    if (layers is List) {
      for (final layer in layers) {
        if (layer is Map && layer['type'] == 'background') {
          final paint = layer['paint'];
          final color = parseStyleColor(
            paint is Map ? paint['background-color'] : null,
          );
          if (color != null) return color;
        }
      }
    }
    throw const FormatException(
      'style sans layer "background" à couleur constante',
    );
  }

  /// Sous-ensemble accepté par ColorParser (vector_tile_renderer) : #rgb,
  /// #rrggbb, rgb(), rgba(), hsl(), hsla(). PAS de #rrggbbaa ni de noms de
  /// couleur (ColorParser lèverait pendant le pré-rendu de tuile).
  @visibleForTesting
  static Color? parseStyleColor(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    if (text.startsWith('#')) {
      var hex = text.substring(1);
      if (hex.length == 3) {
        hex = hex.split('').map((c) => '$c$c').join();
      }
      if (hex.length != 6) return null;
      final rgb = int.tryParse(hex, radix: 16);
      return rgb == null ? null : Color(0xFF000000 | rgb);
    }
    final match = RegExp(r'^(rgba?|hsla?)\(([^)]+)\)$').firstMatch(text);
    if (match == null) return null;
    final parts = match
        .group(2)!
        .split(',')
        .map((p) => p.trim())
        .toList(growable: false);
    if (parts.length < 3) return null;
    final alpha = parts.length > 3 ? (double.tryParse(parts[3]) ?? 1.0) : 1.0;
    if (match.group(1)!.startsWith('rgb')) {
      final r = int.tryParse(parts[0]);
      final g = int.tryParse(parts[1]);
      final b = int.tryParse(parts[2]);
      if (r == null || g == null || b == null) return null;
      return Color.fromRGBO(r, g, b, alpha);
    }
    final h = double.tryParse(parts[0]);
    final s = double.tryParse(parts[1].replaceAll('%', ''));
    final l = double.tryParse(parts[2].replaceAll('%', ''));
    if (h == null || s == null || l == null) return null;
    return HSLColor.fromAHSL(
      alpha.clamp(0.0, 1.0),
      h % 360,
      s / 100,
      l / 100,
    ).toColor();
  }
}
