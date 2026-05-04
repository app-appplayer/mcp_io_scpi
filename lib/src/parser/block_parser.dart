import 'dart:typed_data';

/// IEEE 488.2 binary block parser.
///
/// Two encodings:
///
/// **Definite length**:
/// ```
/// '#' <n> <length...> <data bytes>
///   |   |             |
///   |   |             └ data (length bytes)
///   |   └ length digits (n digit, ASCII)
///   └ n: digit count of length (1~9)
/// ```
/// Example: `#800010000<10000 bytes>` (n=8, length=00010000=10000).
///
/// **Indefinite length**:
/// ```
/// '#' '0' <data...> <NL+EOI>
/// ```
/// Length not declared; data ends at terminator (typically `\n` plus
/// EOI on GPIB / VXI-11). Over TCP the caller supplies a terminator.
class BlockParserError implements Exception {
  const BlockParserError(this.message);
  final String message;
  @override
  String toString() => 'BlockParserError: $message';
}

class BinaryBlock {
  const BinaryBlock({
    required this.data,
    required this.indefinite,
  });

  /// Raw payload bytes (terminator already stripped for indefinite form).
  final Uint8List data;

  /// `true` when parsed via the indefinite-length form (`#0...EOI`).
  final bool indefinite;

  int get length => data.length;
}

class BlockParser {
  BlockParser._();

  /// Parse a definite-length block from [bytes] starting at [offset].
  ///
  /// Returns the parsed block and the index just past the last data
  /// byte so callers can chain further parsing (e.g. trailing `\n`).
  static ({BinaryBlock block, int next}) parseDefinite(
    List<int> bytes, {
    int offset = 0,
  }) {
    if (offset >= bytes.length || bytes[offset] != 0x23 /* '#' */) {
      throw const BlockParserError('expected leading "#"');
    }
    if (offset + 1 >= bytes.length) {
      throw const BlockParserError('truncated digit-count byte');
    }
    final n = bytes[offset + 1] - 0x30;
    if (n < 1 || n > 9) {
      throw BlockParserError('invalid digit count: $n');
    }
    final lenStart = offset + 2;
    final lenEnd = lenStart + n;
    if (lenEnd > bytes.length) {
      throw const BlockParserError('truncated length field');
    }
    final lenStr = String.fromCharCodes(bytes.sublist(lenStart, lenEnd));
    final dataLen = int.tryParse(lenStr);
    if (dataLen == null || dataLen < 0) {
      throw BlockParserError('invalid length: $lenStr');
    }
    final dataEnd = lenEnd + dataLen;
    if (dataEnd > bytes.length) {
      throw BlockParserError(
          'declared length=$dataLen exceeds available bytes');
    }
    final data = Uint8List.fromList(bytes.sublist(lenEnd, dataEnd));
    return (
      block: BinaryBlock(data: data, indefinite: false),
      next: dataEnd,
    );
  }

  /// Parse an indefinite-length block. The caller is responsible for
  /// supplying the bytes received before the terminator (`\n` + EOI).
  ///
  /// Returns the block (without terminator) when the input starts with
  /// `#0`. The trailing newline (if present) is stripped.
  static BinaryBlock parseIndefinite(List<int> bytes) {
    if (bytes.length < 2 || bytes[0] != 0x23 || bytes[1] != 0x30) {
      throw const BlockParserError('expected leading "#0"');
    }
    var end = bytes.length;
    if (end > 2 && bytes[end - 1] == 0x0A /* \n */) end--;
    final data = Uint8List.fromList(bytes.sublist(2, end));
    return BinaryBlock(data: data, indefinite: true);
  }

  /// Auto-detect: returns either a definite or indefinite block.
  ///
  /// For chunked decoding callers should prefer the explicit
  /// [parseDefinite] / [parseIndefinite] entries.
  static BinaryBlock parseAuto(List<int> bytes) {
    if (bytes.length < 2 || bytes[0] != 0x23) {
      throw const BlockParserError('not a binary block (no leading "#")');
    }
    if (bytes[1] == 0x30) return parseIndefinite(bytes);
    return parseDefinite(bytes).block;
  }
}
