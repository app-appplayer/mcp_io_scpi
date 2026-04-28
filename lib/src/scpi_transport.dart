/// SCPI transport abstraction.
///
/// A SCPI session sends text commands and, for queries, reads a single
/// terminator-delimited response line. Production transport is TCP-based;
/// tests use the in-memory fake.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

abstract class ScpiTransport {
  /// Send a command line (terminator will be appended by the transport).
  Future<void> send(String command);

  /// Read one response line (terminator stripped).
  ///
  /// Must only be called after sending a query command (ends with '?').
  /// Implementations may throw [TimeoutException] when no data arrives
  /// within the configured timeout.
  Future<String> receiveLine();

  /// Close the transport and release resources.
  Future<void> close();
}

/// Production transport using dart:io TCP socket.
class TcpScpiTransport implements ScpiTransport {
  final String host;
  final int port;
  final String terminator;
  final Duration readTimeout;
  final Duration connectTimeout;

  Socket? _socket;
  final List<int> _buffer = [];
  final List<Completer<String>> _waiters = [];

  TcpScpiTransport({
    required this.host,
    required this.port,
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
            w.completeError(StateError('scpi socket closed'));
          }
        }
        _waiters.clear();
      },
    );
  }

  void _onData(List<int> data) {
    _buffer.addAll(data);
    _drainBuffer();
  }

  void _drainBuffer() {
    final termBytes = utf8.encode(terminator);
    while (_waiters.isNotEmpty) {
      final endIdx = _indexOfTerminator(_buffer, termBytes);
      if (endIdx < 0) return;
      final line = utf8.decode(_buffer.sublist(0, endIdx));
      _buffer.removeRange(0, endIdx + termBytes.length);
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

  @override
  Future<void> send(String command) async {
    await _ensureConnected();
    _socket!.add(utf8.encode('$command$terminator'));
  }

  @override
  Future<String> receiveLine() async {
    await _ensureConnected();
    final c = Completer<String>();
    _waiters.add(c);
    // In case the response is already buffered.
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

/// In-memory SCPI transport for tests.
///
/// The caller registers a handler that maps each received command to a
/// response string. Returning `null` indicates no response (non-query);
/// returning a string queues it for the next [receiveLine] call.
class InMemoryScpiTransport implements ScpiTransport {
  String? Function(String command) handler;

  final List<String> _sentCommands = [];
  final List<String> _pendingResponses = [];
  bool isClosed = false;

  InMemoryScpiTransport(this.handler);

  List<String> get sentCommands => List.unmodifiable(_sentCommands);

  @override
  Future<void> send(String command) async {
    if (isClosed) {
      throw StateError('transport closed');
    }
    _sentCommands.add(command);
    final response = handler(command);
    if (response != null) {
      _pendingResponses.add(response);
    }
  }

  @override
  Future<String> receiveLine() async {
    if (isClosed) {
      throw StateError('transport closed');
    }
    if (_pendingResponses.isEmpty) {
      throw StateError('no pending SCPI response');
    }
    return _pendingResponses.removeAt(0);
  }

  @override
  Future<void> close() async {
    isClosed = true;
  }
}
