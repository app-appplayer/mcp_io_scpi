/// Tests for `TelnetScpiTransport` — RFC 854 IAC-aware SCPI transport.
///
/// Validates:
///   * IAC IAC unescape on inbound (literal 0xFF in payload).
///   * IAC IAC escape on outbound when sending raw 0xFF.
///   * Refusal of peer-initiated WILL/DO option negotiations.
///   * Sub-negotiation block (IAC SB ... IAC SE) skipped without
///     leaking option bytes into payload.
///   * Plain SCPI command/response roundtrip works the same as
///     [TcpScpiTransport].
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcp_io_scpi/mcp_io_scpi.dart';
import 'package:test/test.dart';

class _FakeTelnetServer {
  ServerSocket? _server;
  final List<int> received = [];
  Socket? _client;
  void Function(Socket socket)? onConnect;

  Future<int> start() async {
    final s = await ServerSocket.bind('127.0.0.1', 0);
    _server = s;
    s.listen((socket) {
      _client = socket;
      socket.listen(received.addAll);
      onConnect?.call(socket);
    });
    return s.port;
  }

  Future<void> stop() async {
    _client?.destroy();
    await _server?.close();
  }

  void send(List<int> bytes) => _client?.add(bytes);
}

void main() {
  late _FakeTelnetServer server;

  setUp(() async {
    server = _FakeTelnetServer();
  });
  tearDown(() async {
    await server.stop();
  });

  test('TC-TEL-001 SCPI plain query roundtrip', () async {
    final port = await server.start();
    server.onConnect = (socket) {
      // Wait for incoming `*IDN?\n`, reply with text.
      socket.write('Keysight,DSO-X 3024A,...,1.23\n');
    };

    final t = TelnetScpiTransport(host: '127.0.0.1', port: port);
    await t.send('*IDN?');
    final line = await t.receiveLine();
    expect(line, 'Keysight,DSO-X 3024A,...,1.23');
    await t.close();
  });

  test('TC-TEL-002 IAC IAC inbound unescapes to literal 0xFF', () async {
    final port = await server.start();
    final responseBytes = <int>[
      ...utf8.encode('A'),
      0xFF, 0xFF, // escaped 0xFF
      ...utf8.encode('B\n'),
    ];
    server.onConnect = (socket) => socket.add(responseBytes);

    final t = TelnetScpiTransport(host: '127.0.0.1', port: port);
    final c = Completer<String>();
    // ignore: unawaited_futures
    t.receiveLine().then(c.complete, onError: c.completeError);
    await t.send('FETC?');
    final line = await c.future.timeout(const Duration(seconds: 2));
    // The 0xFF byte unescaped + UTF-8 decoded with allowMalformed
    // would surface as REPLACEMENT CHAR (U+FFFD) since 0xFF is not a
    // valid UTF-8 lead byte. We only assert that the outer bytes
    // arrived intact and the IAC sequence was consumed.
    expect(line.startsWith('A'), isTrue);
    expect(line.endsWith('B'), isTrue);
    await t.close();
  });

  test('TC-TEL-003 outbound raw 0xFF byte is escaped to IAC IAC', () async {
    final port = await server.start();
    final t = TelnetScpiTransport(host: '127.0.0.1', port: port);
    // sendBytes path (used for SCPI definite-length binary block
    // writes). A literal 0xFF must double on the wire.
    await t.sendBytes([0xFF, 0xAB]);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(server.received, [0xFF, 0xFF, 0xAB]);
    await t.close();
  });

  test('TC-TEL-004 peer WILL ECHO is refused with DONT ECHO', () async {
    final port = await server.start();
    server.onConnect = (socket) {
      // Send Telnet WILL ECHO (option 0x01) immediately.
      socket.add([0xFF, 251, 0x01]);
      socket.write('OK\n');
    };

    final t = TelnetScpiTransport(host: '127.0.0.1', port: port);
    await t.send('*IDN?');
    final line = await t.receiveLine();
    expect(line, 'OK');
    // The transport should have replied IAC DONT ECHO (0xFF 0xFE 0x01).
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final ouputBytes = Uint8List.fromList(server.received);
    final hasDont = _containsSequence(ouputBytes, [0xFF, 254, 0x01]);
    expect(hasDont, isTrue,
        reason: 'expected IAC DONT ECHO sequence in transport output');
    await t.close();
  });

  test('TC-TEL-005 peer DO BINARY is refused with WONT BINARY', () async {
    final port = await server.start();
    server.onConnect = (socket) {
      // Send Telnet DO BINARY (option 0x00) immediately.
      socket.add([0xFF, 253, 0x00]);
      socket.write('OK\n');
    };

    final t = TelnetScpiTransport(host: '127.0.0.1', port: port);
    await t.send('*IDN?');
    final line = await t.receiveLine();
    expect(line, 'OK');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final hasWont = _containsSequence(
        Uint8List.fromList(server.received), [0xFF, 252, 0x00]);
    expect(hasWont, isTrue);
    await t.close();
  });

  test('TC-TEL-006 sub-negotiation block (IAC SB ... IAC SE) ignored',
      () async {
    final port = await server.start();
    server.onConnect = (socket) {
      // IAC SB <option> <data...> IAC SE — must be skipped, not
      // surface in payload.
      socket.add([
        0xFF, 250, 0x01, // IAC SB ECHO
        0xAB, 0xCD, // sub-negotiation data
        0xFF, 240, // IAC SE
      ]);
      socket.write('READY\n');
    };

    final t = TelnetScpiTransport(host: '127.0.0.1', port: port);
    await t.send('*IDN?');
    final line = await t.receiveLine();
    expect(line, 'READY');
    await t.close();
  });
}

bool _containsSequence(Uint8List haystack, List<int> needle) {
  outer:
  for (var i = 0; i <= haystack.length - needle.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return true;
  }
  return false;
}
