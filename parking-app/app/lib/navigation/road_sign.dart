import 'package:flutter/foundation.dart';

import '../services/readable_name.dart';

/// Ce qu'on lit sur le panneau d'une sortie, d'une bretelle ou d'une fourche.
@immutable
class RoadSign {
  const RoadSign({this.exit, this.roads = const [], this.towards = const []});

  /// Numéro de la sortie : « 3 », « 25b ».
  final String? exit;

  /// Routes qu'on rejoint : « A 1 ».
  final List<String> roads;

  /// Directions, dans l'ordre du panneau.
  final List<String> towards;

  /// Les deux premières directions : on n'en lit pas plus en roulant.
  String? get headline => towards.isEmpty ? null : towards.take(2).join(', ');

  static final _road = RegExp(r'^[A-Z]{1,3}[ -]?\d+[A-Z]?$');

  /// Panneau d'une étape OSRM (`exits`, `destinations`), ou `null`.
  static RoadSign? of(Map<String, dynamic> rawStep) {
    final exits = _text(rawStep['exits'])?.replaceAll(';', ', ');
    final written = _text(rawStep['destinations']) ?? '';
    // « A 1: Lille, Charles de Gaulle », « Lille » ou « A 1 ».
    final colon = written.indexOf(': ');
    final all = [
      for (final part in [
        if (colon != -1) written.substring(0, colon),
        written.substring(colon == -1 ? 0 : colon + 2),
      ])
        ...part.split(', '),
    ].map((name) => name.trim()).where((name) => name.isNotEmpty);
    final sign = RoadSign(
      exit: exits != null && exits.length <= 6 ? exits : null,
      roads: [...all.where(_road.hasMatch)],
      towards: [
        for (final name in all)
          if (!_road.hasMatch(name))
            if (latinPart(name) case final readable?)
              // « Saint-Denis - Centre »
              readable.replaceAll(' - ', ' '),
      ],
    );
    return sign.exit == null && sign.roads.isEmpty && sign.towards.isEmpty
        ? null
        : sign;
  }

  /// Numéro de route d'une étape (`ref`), le premier s'il y en a plusieurs.
  static String? numberOf(Object? ref) {
    final first = _text(ref)?.split(RegExp('[;,]')).first.trim();
    return first != null && _road.hasMatch(first) ? first : null;
  }

  static String? _text(Object? raw) =>
      raw is String && raw.trim().isNotEmpty ? raw.trim() : null;

  @override
  bool operator ==(Object other) =>
      other is RoadSign &&
      other.exit == exit &&
      listEquals(other.roads, roads) &&
      listEquals(other.towards, towards);

  @override
  int get hashCode =>
      Object.hash(exit, Object.hashAll(roads), Object.hashAll(towards));
}

/// « A 1 » → « l’A 1 », « D 940 » → « la D 940 » : une route sans nom se dit
/// par son numéro.
String roadWithArticle(String road) =>
    RegExp('^[AEIO]').hasMatch(road) ? 'l’$road' : 'la $road';
