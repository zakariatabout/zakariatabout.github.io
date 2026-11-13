import 'dart:convert';

/// Extrait le gabarit d'URL des tuiles d'un document TileJSON.
///
/// Retourne `null` si le document est invalide, si le gabarit n'est pas en
/// HTTPS ou s'il ne contient pas les trois jetons {z} {x} {y} : dans tous ces
/// cas l'app garde son fond raster plutôt que d'afficher une carte vide.
String? parseTileJsonTemplate(String body) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException {
    return null;
  }
  if (decoded is! Map) return null;
  final tiles = decoded['tiles'];
  if (tiles is! List) return null;
  for (final candidate in tiles) {
    if (candidate is! String) continue;
    final template = candidate.trim();
    final uri = Uri.tryParse(
      template
          .replaceAll('{z}', '0')
          .replaceAll('{x}', '0')
          .replaceAll('{y}', '0'),
    );
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) continue;
    if (template.contains('{z}') &&
        template.contains('{x}') &&
        template.contains('{y}')) {
      return template;
    }
  }
  return null;
}
