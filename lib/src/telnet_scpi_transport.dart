/// Telnet-based SCPI transport (RFC 854 IAC negotiation).
///
/// Many bench instruments expose a SCPI server on TCP port 5025 that
/// speaks Telnet rather than the raw byte stream of port 5024. The
/// Telnet layer prepends an option-negotiation handshake (`IAC` =
/// 0xFF + WILL/WONT/DO/DONT + option) and embeds a small in-band
/// escaping rule: every legitimate 0xFF data byte is doubled (`IAC
/// IAC`).
///
/// This transport stays *passive* — it refuses every option the peer
/// proposes (responding `IAC DONT option` to `IAC WILL` and `IAC WONT
/// option` to `IAC DO`) so SCPI traffic flows through unfiltered. That
/// is the conformant behaviour for SCPI/IEEE 488.2 instruments per
/// Keysight, Tektronix, R&S application notes — instruments do not
/// require any specific option to be negotiated.
///
/// Beyond IAC handling, the transport behaves identically to
/// [TcpScpiTransport]: send command + terminator, line-buffered read.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'scpi_transport.dart';

/// Telnet IAC (Interpret As Command) byte — RFC 854 §"Two-character
/// command sequences".
const int kTelnetIac = 0xFF;
const int kTelnetDont = 254;
const int kTelnetDo = 253;
const int kTelnetWont = 252;
const int kTelnetWill = 251;
const int kTelnetSb = 250;
const int kTelnetSe = 240;

class TelnetScpiTransport implements ScpiTransport {
  final String host;
  final int port;
  final String terminator;
  final Duration readTimeout;
  final Duration connectTimeout;

  Socket? _socket;
  final List<int> _rawBuffer = [];
  final List<int> _payloadBuffer = [];
  final List<Completer<String>> _waiters = [];

  TelnetScpiTransport({
    required this.host,
    this.port = 5025,
    this.terminator = '\n',
    this.readTimeout = const Duration(seconds: 3),
    this.connectTimeout = const Duration(seconds: 3),
  });

  Future<void> _ensureConnected() async {
    if (_socket != null) return;
    _socket = await Socket.connect(host, port, timeout: connectTimeout);
    _socket!.listen(
      _onData,
      onError: (e) {
        for (final w in _waiters) {
          if (!w.isCompleted) w.completeError(e);
        }
        _waiters.clear();
      },
      onDone: () {
        for (final w in _waiters) {
          if (!w.isCompleted) {
            w.completeError(StateError('telnet socket closed'));
          }
        }
        _waiters.clear();
      },
    );
  }

  void _onData(List<int> data) {
    _rawBuffer.addAll(data);
    _drainTelnet();
    _drainBuffer();
  }

  /// Walk [_rawBuffer], peeling off Telnet command sequences and
  /// pushing payload bytes into [_payloadBuffer]. Stops when the
  /// buffer ends mid-sequence (waits for more bytes).
  void _drainTelnet() {
    var i = 0;
    while (i < _rawBuffer.length) {
      final b = _rawBuffer[i];
      if (b != kTelnetIac) {
        _payloadBuffer.add(b);
        i++;
        continue;
      }
      // IAC seen — need at least the next byte.
      if (i + 1 >= _rawBuffer.length) break;
      final cmd = _rawBuffer[i + 1];
      if (cmd == kTelnetIac) {
        // IAC IAC = literal 0xFF in payload.
        _payloadBuffer.add(kTelnetIac);
        i += 2;
        continue;
      }
      if (cmd == kTelnetWill ||
          cmd == kTelnetWont ||
          cmd == kTelnetDo ||
          cmd == kTelnetDont) {
        if (i + 2 >= _rawBuffer.length) break;
        final option = _rawBuffer[i + 2];
        _refuseOption(cmd, option);
        i += 3;
        continue;
      }
      if (cmd == kTelnetSb) {
        // Sub-negotiation: skip until IAC SE.
        var j = i + 2;
        while (j + 1 < _rawBuffer.length) {
          if (_rawBuffer[j] == kTelnetIac &&
              _rawBuffer[j + 1] == kTelnetSe) {
            j += 2;
            break;
          }
          j++;
        }
        if (j > _rawBuffer.length) break;
        i = j;
        continue;
      }
      // Other 2-byte commands (NOP/DM/BRK/...) — drop.
      i += 2;
    }
    _rawBuffer.removeRange(0, i);
  }

  /// Reply to a peer-initiated option with refusal so the SCPI
  /// byte-stream stays untouched.
  void _refuseOption(int cmd, int option) {
    final socket = _socket;
    if (socket == null) return;
    final reply = cmd == kTelnetWill
        ? <int>[kTelnetIac, kTelnetDont, option]
        : cmd == kTelnetDo
            ? <int>[kTelnetIac, kTelnetWont, option]
            : null; // WONT / DONT — no further reply required.
    if (reply != null) socket.add(reply);
  }

  void _drainBuffer() {
    final termBytes = utf8.encode(terminator);
    while (_waiters.isNotEmpty) {
      final endIdx = _indexOfTerminator(_payloadBuffer, termBytes);
      if (endIdx < 0) return;
      // Allow malformed bytes (SCPI definite-length binary blocks may
      // pass through a Telnet line with 0xFF doubled and bytes that
      // are not valid UTF-8). The caller is responsible for parsing
      // such lines as bytes rather than text.
      final line = utf8.decode(
        _payloadBuffer.sublist(0, endIdx),
        allowMalformed: true,
      );
      _payloadBuffer.removeRange(0, endIdx + termBytes.length);
      final waiter = _waiters.removeAt(0);
      if (!waiter.isCompleted) waiter.complete(line);
    }
  }

  int _indexOfTerminator(List<int> haystack, List<int> needle) {
    outer:
    for (var i = 0; i <= haystack.length - needle.length; i++) {
      for (var j = 0; j < needle.length; j++) {
        if (haystack[i + j] != needle[j]) continue outer;
      }
      return i;
    }
    return -1;
  }

  /// Encode [bytes] applying the IAC-doubling rule (any literal 0xFF
  /// in payload becomes IAC IAC on the wire).
  List<int> _escape(List<int> bytes) {
    final out = <int>[];
    for (final b in bytes) {
      out.add(b);
      if (b == kTelnetIac) out.add(kTelnetIac);
    }
    return out;
  }

  @override
  Future<void> send(String command) async {
    await _ensureConnected();
    final raw = utf8.encode('$command$terminator');
    _socket!.add(_escape(raw));
  }

  /// Send raw bytes (no terminator appended, no UTF-8 round-trip) —
  /// for SCPI definite-length binary block writes (`:DATA #800000020`
  /// followed by raw byte payload) where the payload may legitimately
  /// contain 0xFF.
  /// Bytes are escaped per the IAC-doubling rule.
  Future<void> sendBytes(List<int> bytes) async {
    await _ensureConnected();
    _socket!.add(_escape(bytes));
  }

  @override
  Future<String> receiveLine() async {
    await _ensureConnected();
    final c = Completer<String>();
    _waiters.add(c);
    _drainBuffer();
    return c.future.timeout(readTimeout, onTimeout: () {
      _waiters.remove(c);
      throw TimeoutException('SCPI read timeout', readTimeout);
    });
  }

  @override
  Future<void> close() async {
    await _socket?.close();
    _socket?.destroy();
    _socket = null;
  }
}
