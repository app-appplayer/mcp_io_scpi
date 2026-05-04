/// Minimal XDR (External Data Representation) primitives — RFC 1014.
///
/// Covers only the subset used by VXI-11 (RFC 1014 §3.1–3.3):
///   * 32-bit signed/unsigned integers (big-endian)
///   * variable-length opaque + string (length prefix + 4-byte
///     boundary padding)
///   * void (zero bytes)
///
/// 64-bit hyper integer / float / fixed arrays are not exercised by
/// any VXI-11 procedure used here, so they are intentionally
/// omitted.
library;

import 'dart:convert';
import 'dart:typed_data';

class XdrError implements Exception {
  final String message;
  const XdrError(this.message);
  @override
  String toString() => 'XdrError: $message';
}

class XdrWriter {
  final BytesBuilder _b = BytesBuilder(copy: false);

  Uint8List takeBytes() => _b.toBytes();

  void writeInt32(int v) {
    final view = ByteData(4)..setInt32(0, v, Endian.big);
    _b.add(view.buffer.asUint8List());
  }

  void writeUint32(int v) {
    final view = ByteData(4)..setUint32(0, v, Endian.big);
    _b.add(view.buffer.asUint8List());
  }

  /// XDR `bool` is encoded as a 32-bit integer (0/1).
  void writeBool(bool v) => writeUint32(v ? 1 : 0);

  /// Variable-length opaque — length(uint32 BE) + bytes + 0..3 bytes
  /// of zero padding to align to 4-byte boundary.
  void writeOpaque(List<int> bytes) {
    writeUint32(bytes.length);
    _b.add(bytes);
    final pad = (4 - bytes.length % 4) % 4;
    if (pad > 0) _b.add(List<int>.filled(pad, 0));
  }

  /// XDR `string` — same wire form as opaque, defined separately for
  /// readability.
  void writeString(String s) => writeOpaque(utf8.encode(s));
}

class XdrReader {
  XdrReader(List<int> bytes)
      : _bytes = bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
        _view = ByteData.sublistView(
            bytes is Uint8List ? bytes : Uint8List.fromList(bytes));

  final Uint8List _bytes;
  final ByteData _view;
  int _offset = 0;

  int get offset => _offset;
  int get remaining => _bytes.length - _offset;

  void _need(int n) {
    if (_offset + n > _bytes.length) {
      throw XdrError(
        'XdrReader: out of bounds (need $n at $_offset, have ${_bytes.length})',
      );
    }
  }

  int readInt32() {
    _need(4);
    final v = _view.getInt32(_offset, Endian.big);
    _offset += 4;
    return v;
  }

  int readUint32() {
    _need(4);
    final v = _view.getUint32(_offset, Endian.big);
    _offset += 4;
    return v;
  }

  bool readBool() => readUint32() != 0;

  Uint8List readOpaque() {
    final len = readUint32();
    _need(len);
    final out = Uint8List.fromList(_bytes.sublist(_offset, _offset + len));
    _offset += len;
    final pad = (4 - len % 4) % 4;
    _offset += pad;
    return out;
  }

  String readString() => utf8.decode(readOpaque());
}
