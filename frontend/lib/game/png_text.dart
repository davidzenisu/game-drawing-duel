import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;

/// Text fields in PNG files: the image's details, which image viewers and
/// tools such as exiftool show (PNG specification, "Textual information").
abstract final class PngText {
  static const _signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

  /// [png] with [fields] as text chunks before its end, one per field:
  /// `tEXt` for plain ASCII values, `iTXt` (UTF-8) for others. Keywords are
  /// 1 to 79 printable ASCII characters; empty values are left out.
  static Uint8List write(Uint8List png, Map<String, String> fields) {
    final end = _chunks(png).lastWhere(
      (c) => c.type == 'IEND',
      orElse: () => throw const FormatException('No IEND chunk.'),
    );
    final out = BytesBuilder(copy: false)..add(Uint8List.sublistView(png, 0, end.start));
    for (final MapEntry(:key, :value) in fields.entries) {
      if (value.isEmpty) continue;
      if (key.isEmpty ||
          key.length > 79 ||
          key.codeUnits.any((c) => c < 0x20 || c > 0x7E) ||
          key.trim() != key) {
        throw ArgumentError.value(key, 'fields', 'Not a PNG keyword');
      }
      final ascii = value.codeUnits.every((c) => c == 0x0A || (c >= 0x20 && c <= 0x7E));
      out.add(
        ascii
            ? _chunk('tEXt', [...latin1.encode(key), 0, ...latin1.encode(value)])
            // Uncompressed, without a language tag or translated keyword.
            : _chunk('iTXt', [...latin1.encode(key), 0, 0, 0, 0, 0, ...utf8.encode(value)]),
      );
    }
    out.add(Uint8List.sublistView(png, end.start));
    return out.takeBytes();
  }

  /// The text fields of [png], `tEXt` and uncompressed `iTXt` ones, in order.
  static Map<String, String> read(Uint8List png) => {
    for (final chunk in _chunks(png))
      if (_text(png, chunk) case (final key, final value)) key: value,
  };

  static (String, String)? _text(Uint8List png, _Chunk chunk) {
    final data = Uint8List.sublistView(png, chunk.start + 8, chunk.start + 8 + chunk.length);
    final keyEnd = data.indexOf(0);
    if (keyEnd < 0) return null;
    final key = latin1.decode(data.sublist(0, keyEnd));
    switch (chunk.type) {
      case 'tEXt':
        return (key, latin1.decode(data.sublist(keyEnd + 1)));
      case 'iTXt' when data.length > keyEnd + 2 && data[keyEnd + 1] == 0:
        final languageEnd = data.indexOf(0, keyEnd + 3);
        final translatedEnd = languageEnd < 0 ? -1 : data.indexOf(0, languageEnd + 1);
        if (translatedEnd < 0) return null;
        return (key, utf8.decode(data.sublist(translatedEnd + 1)));
    }
    return null;
  }

  static List<_Chunk> _chunks(Uint8List png) {
    for (var i = 0; i < _signature.length; i++) {
      if (png.length <= i || png[i] != _signature[i]) {
        throw const FormatException('Not a PNG file.');
      }
    }
    final view = ByteData.sublistView(png);
    final chunks = <_Chunk>[];
    var at = _signature.length;
    while (at + 12 <= png.length) {
      final length = view.getUint32(at);
      chunks.add(_Chunk(at, length, ascii.decode(png.sublist(at + 4, at + 8))));
      at += 12 + length;
    }
    return chunks;
  }

  static Uint8List _chunk(String type, List<int> data) {
    final typed = [...ascii.encode(type), ...data];
    return (BytesBuilder()
          ..add((ByteData(4)..setUint32(0, data.length)).buffer.asUint8List())
          ..add(typed)
          ..add((ByteData(4)..setUint32(0, getCrc32(typed))).buffer.asUint8List()))
        .takeBytes();
  }
}

/// A chunk starting at [start]: its length, type, data and CRC.
class _Chunk {
  const _Chunk(this.start, this.length, this.type);

  final int start;
  final int length;
  final String type;
}
