import 'dart:math' as math;
import 'dart:typed_data';

/// Son mono compressé en IMA ADPCM : quatre fois moins lourd que l'original,
/// et chaque bloc se décode seul. Une phrase se lit sans décoder le reste.
class ImaAdpcm {
  ImaAdpcm._(this._data, this._blockBytes, this.sampleRate);

  /// Lit un fichier WAV codé ainsi (format 0x11, mono).
  factory ImaAdpcm.fromWav(Uint8List file) {
    final bytes = ByteData.sublistView(file);
    String tag(int at) => String.fromCharCodes(file, at, at + 4);
    if (file.length < 12 || tag(0) != 'RIFF' || tag(8) != 'WAVE') {
      throw const FormatException('Fichier WAV attendu');
    }
    int? blockBytes;
    var rate = 0;
    for (var at = 12; at + 8 <= file.length;) {
      final size = bytes.getUint32(at + 4, Endian.little);
      final start = at + 8;
      switch (tag(at)) {
        case 'fmt ':
          if (bytes.getUint16(start, Endian.little) != 0x11 ||
              bytes.getUint16(start + 2, Endian.little) != 1) {
            throw const FormatException('IMA ADPCM mono attendu');
          }
          rate = bytes.getUint32(start + 4, Endian.little);
          blockBytes = bytes.getUint16(start + 12, Endian.little);
        case 'data' when blockBytes != null:
          final end = math.min(start + size, file.length);
          return ImaAdpcm._(
            Uint8List.sublistView(file, start, end),
            blockBytes,
            rate,
          );
      }
      at = start + size + size % 2;
    }
    throw const FormatException('Son absent du fichier WAV');
  }

  final Uint8List _data;
  final int _blockBytes;
  final int sampleRate;

  int get _blockSamples => (_blockBytes - 4) * 2 + 1;

  /// [length] échantillons à partir de [start].
  Int16List decode(int start, int length) {
    final result = Int16List(length);
    final skipped = start % _blockSamples;
    var written = -skipped;
    for (
      var block = start ~/ _blockSamples * _blockBytes;
      written < length && block + 4 <= _data.length;
      block += _blockBytes
    ) {
      var sample = (_data[block] | _data[block + 1] << 8).toSigned(16);
      var index = math.min(_data[block + 2], _steps.length - 1);
      void write() {
        if (written >= 0 && written < length) result[written] = sample;
        written++;
      }

      write();
      final end = math.min(block + _blockBytes, _data.length);
      for (var at = block + 4; at < end && written < length; at++) {
        for (final code in [_data[at] & 15, _data[at] >> 4]) {
          final step = _steps[index];
          var change = step >> 3;
          if (code & 1 != 0) change += step >> 2;
          if (code & 2 != 0) change += step >> 1;
          if (code & 4 != 0) change += step;
          sample = (code & 8 == 0 ? sample + change : sample - change).clamp(
            -32768,
            32767,
          );
          index = (index + _indexShift[code & 7]).clamp(0, _steps.length - 1);
          write();
        }
      }
    }
    return result;
  }

  static const _indexShift = [-1, -1, -1, -1, 2, 4, 6, 8];

  static const _steps = [
    7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, //
    45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190,
    209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796,
    876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749,
    3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630,
    9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623,
    27086, 29794, 32767,
  ];
}

/// Fichier WAV (mono, 16 bits) qui enchaîne [parts].
Uint8List wavOf(List<Int16List> parts, {required int sampleRate}) {
  final samples = parts.fold(0, (sum, part) => sum + part.length);
  final file = ByteData(44 + samples * 2);
  void tag(int at, String text) {
    for (final (index, code) in text.codeUnits.indexed) {
      file.setUint8(at + index, code);
    }
  }

  tag(0, 'RIFF');
  file.setUint32(4, 36 + samples * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  file
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, sampleRate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  tag(36, 'data');
  file.setUint32(40, samples * 2, Endian.little);
  var at = 44;
  for (final part in parts) {
    for (final sample in part) {
      file.setInt16(at, sample, Endian.little);
      at += 2;
    }
  }
  return file.buffer.asUint8List();
}
