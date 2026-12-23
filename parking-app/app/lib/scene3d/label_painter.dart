import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'city_tile.dart';
import 'scene_brush.dart';

/// Écrit les noms de rues, debout et toujours à l'endroit.
///
/// Un nom choisi reste où il est tant qu'il s'y lit : une étiquette qui saute
/// d'un carrefour à l'autre attire l'œil pour rien.
class LabelPainter {
  LabelPainter(this._brush);

  final SceneBrush _brush;

  /// Délai entre deux choix, en secondes.
  static const choosePeriod = 0.2;
  static const _fadeSeconds = 0.28;
  static const _margin = 7.0;
  static const _mostTexts = 160;

  /// Au-delà, un nom passe sur deux lignes.
  static const _lineWidth = 190.0;

  /// Places essayées à chaque choix : les suivantes sont loin de tout.
  static const _mostTried = 120;

  final Map<String, _Label> _labels = {};
  final Map<String, _LabelText> _texts = {};
  double _chosenAt = double.negativeInfinity;
  double _paintedAt = 0;
  Color? _color;

  /// Vrai tant qu'un nom apparaît, s'efface ou attend de changer de place.
  bool get isFading =>
      _isWaiting ||
      _labels.values.any(
        (label) => label.isWanted ? label.opacity < 1 : label.opacity > 0,
      );
  bool _isWaiting = false;

  void paint() {
    final frame = _brush.frame;
    final palette = _brush.palette;
    if (_color != palette.label) {
      _color = palette.label;
      _texts.clear();
    }
    final elapsed = (frame.seconds - _paintedAt).clamp(0.0, 0.1);
    _paintedAt = frame.seconds;
    if (frame.seconds - _chosenAt >= choosePeriod ||
        frame.seconds < _chosenAt) {
      _chosenAt = frame.seconds;
      _choose();
    }
    _labels.removeWhere((_, label) => !label.isWanted && label.opacity <= 0);
    for (final MapEntry(key: name, value: label) in _labels.entries) {
      final step = elapsed / _fadeSeconds;
      label.opacity = (label.opacity + (label.isWanted ? step : -step)).clamp(
        0.0,
        1.0,
      );
      final place = _brush.projection.toScreen(label.x, label.y, 1.5);
      if (place == null || label.opacity == 0) continue;
      final text = _textOf(name, label.kind);
      final scale = _scaleAt(label.x, label.y);
      final canvas = _brush.canvas
        ..save()
        ..translate(place.dx, place.dy)
        ..scale(scale);
      final corner = Offset(-text.size.width / 2, -text.size.height / 2);
      if (label.opacity < 1) {
        canvas.saveLayer(
          (corner & text.size).inflate(4),
          Paint()
            ..color = Color.from(
              alpha: label.opacity,
              red: 0,
              green: 0,
              blue: 0,
            ),
        );
      }
      text.halo.paint(canvas, corner);
      text.fill.paint(canvas, corner);
      if (label.opacity < 1) canvas.restore();
      canvas.restore();
    }
  }

  double _scaleAt(double x, double y) {
    final p = _brush.projection;
    final ratio = p.depthAt(x, y) / _brush.frame.camera.distance;
    return (1.16 - 0.16 * ratio).clamp(0.78, 1.0);
  }

  // ── Choix ───────────────────────────────────────────────────────────────

  void _choose() {
    final frame = _brush.frame;
    final p = _brush.projection;
    final region = p.visible.deflate(9);
    final ranked = <_Candidate>[];
    for (final (:tile, appearedAt: _) in frame.tiles) {
      for (final name in tile.names) {
        final farthest = switch (name.kind) {
          RoadKind.motorway || RoadKind.major => 6.0,
          RoadKind.medium => 4.6,
          _ => 3.4,
        };
        final weight = switch (name.kind) {
          RoadKind.motorway || RoadKind.major => 0.55,
          RoadKind.medium => 0.75,
          RoadKind.path => 1.3,
          _ => 1.0,
        };
        final kept = _labels[name.text];
        for (var index = 0; index < name.anchors.length; index += 2) {
          final x = name.anchors[index];
          final y = name.anchors[index + 1];
          final ratio = p.depthAt(x, y) / frame.camera.distance;
          if (ratio < 0.35 || ratio > farthest) continue;
          final place = p.toScreen(x, y, 1.5);
          if (place == null || !region.contains(place)) continue;
          final isKept = kept != null && kept.x == x && kept.y == y;
          // Le milieu de l'écran d'abord ; une étiquette en place y reste.
          final aside = (place.dx / p.size.width - 0.5).abs();
          final cost = ratio * weight + aside * 1.2 - (isKept ? 0.9 : 0);
          ranked.add(_Candidate(name, x, y, place, cost));
        }
      }
    }
    ranked.sort((a, b) => a.cost.compareTo(b.cost));
    final taken = <Rect>[
      ...frame.obstacles,
      ..._arrowBoxes(),
      if (frame.car case final car?)
        if (p.toScreen(car.x, car.y) case final place?)
          Rect.fromCenter(center: place, width: 96, height: 84),
    ];
    final chosen = <String>{};
    final waiting = <String>{};
    final most = p.size.width > 700 ? 14 : 8;
    for (final candidate in ranked.take(_mostTried)) {
      if (chosen.length == most) break;
      final name = candidate.name.text;
      if (chosen.contains(name)) continue;
      final label = _labels[name];
      final isElsewhere =
          label != null && (label.x != candidate.x || label.y != candidate.y);
      final text = _textOf(candidate.name.text, candidate.name.kind);
      final scale = _scaleAt(candidate.x, candidate.y);
      final box = Rect.fromCenter(
        center: candidate.place,
        width: text.size.width * scale + 2 * _margin,
        height: text.size.height * scale + 2 * _margin,
      );
      if (box.left < region.left || box.right > region.right) continue;
      if (taken.any(box.overlaps)) continue;
      // Il change de place : il s'efface d'abord là où il était.
      if (isElsewhere && label.opacity > 0.05) {
        waiting.add(name);
        continue;
      }
      taken.add(box);
      chosen.add(name);
      if (label == null) {
        _labels[name] = _Label(candidate.x, candidate.y, candidate.name.kind);
      } else if (isElsewhere) {
        label
          ..x = candidate.x
          ..y = candidate.y;
      }
    }
    _isWaiting = waiting.any((name) => !chosen.contains(name));
    for (final MapEntry(key: name, value: label) in _labels.entries) {
      label.isWanted = chosen.contains(name);
    }
  }

  /// Le virage à prendre se lit d'un coup d'œil : aucun nom sur sa flèche.
  Iterable<Rect> _arrowBoxes() sync* {
    final route = _brush.frame.route;
    final turn = route?.turn;
    if (route == null || turn == null) return;
    final p = _brush.projection;
    for (var along = turn.from; along <= turn.to; along += 6) {
      final (x, y) = route.path.at(along);
      final place = p.toScreen(x, y);
      if (place == null) continue;
      final width = 8 * p.focal / p.depthAt(x, y);
      yield Rect.fromCenter(center: place, width: width, height: width * 0.7);
    }
  }

  // ── Texte ───────────────────────────────────────────────────────────────

  _LabelText _textOf(String name, RoadKind kind) {
    final kept = _texts[name];
    if (kept != null) return kept;
    if (_texts.length >= _mostTexts) _texts.remove(_texts.keys.first);
    final isMajor = kind.index >= RoadKind.medium.index;
    final style = TextStyle(
      fontSize: isMajor ? 14 : 12.5,
      fontWeight: isMajor ? FontWeight.w700 : FontWeight.w600,
      fontFamily: _brush.frame.fontFamily,
      height: 1.1,
    );
    final text = _balanced(name, style);
    TextPainter layout(TextStyle style) => TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
      textWidthBasis: TextWidthBasis.longestLine,
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: _lineWidth);
    return _texts[name] = _LabelText(
      halo: layout(
        style.copyWith(
          foreground: Paint()
            ..style = ui.PaintingStyle.stroke
            ..strokeWidth = 3.4
            ..strokeJoin = ui.StrokeJoin.round
            ..color = _brush.palette.labelHalo,
        ),
      ),
      fill: layout(style.copyWith(color: _brush.palette.label)),
    );
  }

  /// [name], coupé en deux lignes de longueurs voisines s'il est trop long pour
  /// une seule : tronqué, il ne se reconnaîtrait pas sur la plaque.
  static String _balanced(String name, TextStyle style) {
    final line = TextPainter(
      text: TextSpan(text: name, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    var result = name;
    if (line.width > _lineWidth) {
      double at(int offset) =>
          line.getOffsetForCaret(TextPosition(offset: offset), Rect.zero).dx;
      var shortest = double.infinity;
      for (final space in ' '.allMatches(name)) {
        final longest = math.max(at(space.start), line.width - at(space.end));
        if (longest >= shortest) continue;
        shortest = longest;
        result = name.replaceRange(space.start, space.end, '\n');
      }
    }
    line.dispose();
    return result;
  }

  void dispose() => _texts.clear();
}

class _Label {
  _Label(this.x, this.y, this.kind);

  double x;
  double y;
  final RoadKind kind;
  double opacity = 0;
  bool isWanted = true;
}

class _Candidate {
  const _Candidate(this.name, this.x, this.y, this.place, this.cost);

  final StreetName name;
  final double x;
  final double y;
  final Offset place;
  final double cost;
}

class _LabelText {
  const _LabelText({required this.halo, required this.fill});

  final TextPainter halo;
  final TextPainter fill;

  Size get size => fill.size;
}
