import 'dart:io';

/// Phrases que le code demande à traduire : le texte de chaque `tr` et les
/// deux formes de chaque `trCount`, avec les fichiers où elles se trouvent.
Map<String, Set<String>> textsInCode([String directory = 'lib']) {
  final found = <String, Set<String>>{};
  for (final file in Directory(directory).listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    for (final text in _textsOf(file.readAsStringSync())) {
      found.putIfAbsent(text, () => {}).add(file.path);
    }
  }
  return found;
}

/// Trous d'une phrase : « {count} rues » → `count`.
Set<String> holesOf(String text) => {
  for (final hole in RegExp(r'\{(\w+)\}').allMatches(text)) hole[1]!,
};

final _call = RegExp(r'(?<![\w.$])(tr|trCount)\(');
final _definition = RegExp(r'String\s+$');

Iterable<String> _textsOf(String source) sync* {
  final code = _Code(source);
  for (final call in _call.allMatches(source)) {
    if (code.isInert(call.start)) continue;
    if (_definition.hasMatch(source.substring(0, call.start))) continue;
    final wanted = call[1] == 'tr' ? const {0} : const {1, 2};
    yield* code.literals(call.end, wanted);
  }
}

/// Assez de Dart pour lire les textes d'un appel.
class _Code {
  _Code(this.source) {
    _scan(0, source.length);
  }

  final String source;

  /// Commentaires et textes : ce qui s'y trouve n'est pas du code.
  final List<(int, int)> _inert = [];

  bool isInert(int index) =>
      _inert.any((range) => range.$1 <= index && index < range.$2);

  void _scan(int from, int to) {
    var at = from;
    while (at < to) {
      if (_string(at) case final string?) {
        // Une expression glissée dans une chaîne reste du code.
        var start = at;
        for (final (open, close) in string.expressions) {
          _inert.add((start, open));
          _scan(open, close);
          start = close;
        }
        _inert.add((start, string.end));
        at = string.end;
      } else if (_skip(at) case final end?) {
        _inert.add((at, end));
        at = end;
      } else {
        at++;
      }
    }
  }

  /// Fin du commentaire ou de la chaîne qui commence à [at], sinon `null`.
  int? _skip(int at) {
    if (source.startsWith('//', at)) {
      final end = source.indexOf('\n', at);
      return end < 0 ? source.length : end;
    }
    if (source.startsWith('/*', at)) return source.indexOf('*/', at) + 2;
    return _string(at)?.end;
  }

  ({int end, String? text, List<(int, int)> expressions})? _string(int at) {
    final isRaw = source.startsWith('r', at) && !_isWord(at - 1);
    final open = isRaw ? at + 1 : at;
    if (open >= source.length) return null;
    final quote = source[open];
    if (quote != "'" && quote != '"') return null;
    final mark = source.startsWith(quote * 3, open) ? quote * 3 : quote;
    final text = StringBuffer();
    final expressions = <(int, int)>[];
    var index = open + mark.length;
    while (!source.startsWith(mark, index)) {
      final char = source[index];
      if (char == r'\' && !isRaw) {
        final (value, next) = _escape(index + 1);
        text.write(value);
        index = next;
      } else if (char == r'$' && !isRaw) {
        final end = source[index + 1] == '{' ? _braces(index + 1) : index + 1;
        expressions.add((index + 1, end));
        index = end;
      } else {
        text.write(char);
        index++;
      }
    }
    return (
      end: index + mark.length,
      text: expressions.isEmpty ? text.toString() : null,
      expressions: expressions,
    );
  }

  (String, int) _escape(int at) {
    if (source[at] == 'u') {
      final isLong = source[at + 1] == '{';
      final end = isLong ? source.indexOf('}', at) : at + 5;
      final code = source.substring(at + (isLong ? 2 : 1), end);
      return (
        String.fromCharCode(int.parse(code, radix: 16)),
        isLong ? end + 1 : end,
      );
    }
    return (source[at] == 'n' ? '\n' : source[at], at + 1);
  }

  /// Fin des accolades ouvertes en [at], chaînes comprises.
  int _braces(int at) {
    var depth = 0;
    var index = at;
    while (true) {
      if (_skip(index) case final end?) {
        index = end;
        continue;
      }
      if (source[index] == '{') depth++;
      if (source[index] == '}' && --depth == 0) return index + 1;
      index++;
    }
  }

  bool _isWord(int index) =>
      index >= 0 && RegExp(r'\w').hasMatch(source[index]);

  /// Textes des arguments [wanted] de l'appel dont la parenthèse vient de
  /// s'ouvrir. Deux chaînes qui se suivent n'en font qu'une.
  Iterable<String> literals(int at, Set<int> wanted) sync* {
    var depth = 0;
    var argument = 0;
    StringBuffer? pending;
    var index = at;
    while (true) {
      if (_string(index) case final string?) {
        if (depth == 0 && wanted.contains(argument)) {
          (pending ??= StringBuffer()).write(string.text ?? '⟨expression⟩');
        }
        index = string.end;
        continue;
      }
      if (_skip(index) case final end?) {
        index = end;
        continue;
      }
      final char = source[index++];
      if (char.trim().isEmpty) continue;
      if (pending != null) {
        yield '$pending';
        pending = null;
      }
      if ('([{'.contains(char)) depth++;
      if (')]}'.contains(char) && depth-- == 0) return;
      if (char == ',' && depth == 0) argument++;
    }
  }
}
