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

/// Reconnect tuning for [TcpScpiTransport]. Dropped sockets reconnect
/// with exponential back-off rather than tight-loop reconnect attempts
/// on every send. The defaults align with typical bench-instrument
/// warm-up windows (~30 s).
class ScpiReconnectPolicy {
  /// First retry waits this long after the failure.
  final Duration initialDelay;

  /// Each subsequent retry doubles the previous delay, capped at
  /// [maxDelay].
  final Duration maxDelay;

  /// Maximum reconnect attempts per `_ensureConnected` call. After
  /// exhaustion the failure surfaces to the caller.
  final int maxAttempts;

  const ScpiReconnectPolicy({
    this.initialDelay = const Duration(milliseconds: 500),
    this.maxDelay = const Duration(seconds: 8),
    this.maxAttempts = 5,
  });

  /// No retry — fail on the first connection error.
  static const noRetry = ScpiReconnectPolicy(
    initialDelay: Duration.zero,
    maxDelay: Duration.zero,
    maxAttempts: 1,
  );
}

/// Production transport using dart:io TCP socket.
class TcpScpiTransport implements ScpiTransport {
  final String host;
  final int port;
  final String terminator;
  final Duration readTimeout;
  final Duration connectTimeout;
  final ScpiReconnectPolicy reconnect;

  Socket? _socket;
  final List<int> _buffer = [];
  final List<Completer<String>> _waiters = [];

  TcpScpiTransport({
    required this.host,
    required this.port,
    this.terminator = '\n',
    this.readTimeout = const Duration(seconds: 3),
    this.connectTimeout = const Duration(seconds: 3),
    this.reconnect = const ScpiReconnectPolicy(),
  });

  Future<void> _ensureConnected() async {
    if (_socket != null) return;

    var attempt = 0;
    var delay = reconnect.initialDelay;
    Object? lastError;
    StackTrace? lastStack;
    while (attempt < reconnect.maxAttempts) {
      try {
        _socket = await Socket.connect(
          host,
          port,
          timeout: connectTimeout,
        );
        _socket!.listen(
          _onData,
          onError: (e) {
            for (final w in _waiters) {
              if (!w.isCompleted) w.completeError(e);
            }
            _waiters.clear();
          },
          onDone: () {
            // Mark the socket dead so the next call reconnects.
            _socket = null;
            for (final w in _waiters) {
              if (!w.isCompleted) {
                w.completeError(StateError('scpi socket closed'));
              }
            }
            _waiters.clear();
          },
        );
        return;
      } catch (e, st) {
        lastError = e;
        lastStack = st;
        attempt++;
        if (attempt >= reconnect.maxAttempts) break;
        if (delay > Duration.zero) {
          await Future<void>.delayed(delay);
        }
        // Exponential back-off, capped.
        final next = delay * 2;
        delay = next > reconnect.maxDelay ? reconnect.maxDelay : next;
      }
    }
    Error.throwWithStackTrace(
      lastError ?? StateError('SCPI connect failed'),
      lastStack ?? StackTrace.current,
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
