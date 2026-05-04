/// `ScpiTransport` over a VXI-11 RPC socket.
///
/// Wires:
///   1. dart:io TCP `Socket` → ONC RPC record-marking framer
///   2. RPC call envelope → VXI-11 procedure encoders/decoders
///   3. Procedure results → text lines for `ScpiTransport.send` /
///      `receiveLine`
///
/// Lifecycle: `open()` connects, sends `create_link("inst0")`,
/// stores the link id; `send(...)` calls `device_write` with the
/// command + END indicator; `receiveLine()` calls `device_read`
/// repeatedly until the read response signals end (END indicator
/// or term-char). `close()` issues `destroy_link` and tears down
/// the socket.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../scpi_transport.dart';
import 'oncrpc.dart';
import 'vxi11_procedures.dart';

class Vxi11ScpiTransport implements ScpiTransport {
  /// Hostname or IPv4/IPv6 literal of the instrument.
  final String host;

  /// VXI-11 standard port — 111 for portmapper-managed (use that
  /// only when discovering), 1024+ when connecting directly. Most
  /// modern instruments expose VXI-11 on a known port supplied via
  /// the constructor (typically 1024 or 4912).
  final int port;

  /// Logical instrument name. `inst0` is the default for nearly
  /// every off-the-shelf instrument; other channels are vendor-
  /// specific.
  final String device;

  /// Optional dial timeout. `null` falls back to the OS default.
  final Duration? connectTimeout;

  /// Per-call IO timeout (ms) sent in `device_write` /
  /// `device_read` requests.
  final int ioTimeoutMs;

  Socket? _socket;
  StreamSubscription<List<int>>? _rxSub;
  Uint8List _buf = Uint8List(0);
  final List<Completer<Uint8List>> _pendingReplies = [];

  int _xid = 1;
  int _linkId = -1;
  String _line = '';
  final List<String> _queue = [];

  bool _opened = false;
  bool _closed = false;

  Vxi11ScpiTransport({
    required this.host,
    required this.port,
    this.device = 'inst0',
    this.connectTimeout,
    this.ioTimeoutMs = 5000,
  });

  /// Currently-bound link id (-1 before [open] succeeds).
  int get linkId => _linkId;

  Future<void> open() async {
    if (_closed) {
      throw StateError('Vxi11ScpiTransport already closed');
    }
    if (_opened) return;
    final fut = Socket.connect(host, port);
    final socket = await (connectTimeout == null
        ? fut
        : fut.timeout(connectTimeout!));
    socket.setOption(SocketOption.tcpNoDelay, true);
    _socket = socket;
    _rxSub = socket.listen(_onBytes, onError: _onError, onDone: _onDone);
    _opened = true;

    // Issue create_link("inst0").
    final reply = await _call(
      Vxi11Procedure.createLink,
      Vxi11CreateLinkRequest(
        clientId: 1, device: device,
      ).encode(),
    );
    final resp = Vxi11CreateLinkResponse.decode(reply);
    if (resp.errorCode != 0) {
      await close();
      throw StateError(
        'VXI-11 create_link rejected with error ${resp.errorCode}',
      );
    }
    _linkId = resp.linkId;
  }

  @override
  Future<void> send(String command) async {
    if (!_opened || _closed) {
      throw StateError('Vxi11ScpiTransport not open');
    }
    final bytes = utf8.encode(command);
    final reply = await _call(
      Vxi11Procedure.deviceWrite,
      Vxi11WriteRequest(
        linkId: _linkId, data: bytes,
        ioTimeoutMs: ioTimeoutMs,
      ).encode(),
    );
    final resp = Vxi11WriteResponse.decode(reply);
    if (resp.errorCode != 0) {
      throw StateError(
        'VXI-11 device_write rejected with error ${resp.errorCode}',
      );
    }
  }

  @override
  Future<String> receiveLine() async {
    while (true) {
      // If a queued line is ready, return it.
      if (_queue.isNotEmpty) return _queue.removeAt(0);
      // Otherwise pull one read response from the device.
      final reply = await _call(
        Vxi11Procedure.deviceRead,
        Vxi11ReadRequest(
          linkId: _linkId, ioTimeoutMs: ioTimeoutMs,
        ).encode(),
      );
      final resp = Vxi11ReadResponse.decode(reply);
      if (resp.errorCode != 0) {
        throw StateError(
          'VXI-11 device_read rejected with error ${resp.errorCode}',
        );
      }
      _line += utf8.decode(resp.data, allowMalformed: true);
      // Split on '\n' or '\r\n'. A line is complete when an end-of-line
      // is seen *or* the read response indicated END.
      while (_line.contains('\n')) {
        final idx = _line.indexOf('\n');
        var line = _line.substring(0, idx);
        if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
        _queue.add(line);
        _line = _line.substring(idx + 1);
      }
      final endSeen = (resp.reason &
              (Vxi11ReadReason.end | Vxi11ReadReason.chr)) !=
          0;
      if (_queue.isEmpty && endSeen && _line.isNotEmpty) {
        _queue.add(_line);
        _line = '';
      }
      if (_queue.isNotEmpty) return _queue.removeAt(0);
      if (!endSeen) {
        // Loop and pull another chunk.
        continue;
      }
      // End reported with no buffered line — return empty.
      return '';
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (_linkId >= 0 && _opened) {
      try {
        await _call(
          Vxi11Procedure.destroyLink,
          Vxi11DestroyLinkRequest(linkId: _linkId).encode(),
        );
      } on Object {
        // Best-effort.
      }
    }
    await _rxSub?.cancel();
    _rxSub = null;
    final s = _socket;
    _socket = null;
    if (s != null) {
      try {
        await s.close();
      } on Object {
        // ignore
      }
      s.destroy();
    }
  }

  // === Internal RPC plumbing ===

  Future<Uint8List> _call(int procedure, List<int> args) async {
    final s = _socket;
    if (s == null) {
      throw StateError('Vxi11ScpiTransport not open');
    }
    final xid = _xid++;
    final body = encodeCall(
      xid: xid,
      program: kVxi11ProgramCore,
      version: kVxi11VersionCore,
      procedure: procedure,
      args: args,
    );
    final completer = Completer<Uint8List>();
    _pendingReplies.add(completer);
    s.add(wrapRecord(body));
    await s.flush();
    return completer.future;
  }

  void _onBytes(List<int> chunk) {
    if (_buf.isEmpty) {
      _buf = Uint8List.fromList(chunk);
    } else {
      final next = Uint8List(_buf.length + chunk.length);
      next.setRange(0, _buf.length, _buf);
      next.setRange(_buf.length, _buf.length + chunk.length, chunk);
      _buf = next;
    }
    _drain();
  }

  void _drain() {
    while (true) {
      final rec = parseRecord(_buf);
      if (rec == null) return;
      _buf = Uint8List.fromList(_buf.sublist(rec.totalBytes));
      // Decode the reply and hand it to the next pending completer
      // (RPC over a single TCP socket preserves call order).
      final reply = decodeReply(rec.payload);
      final pending =
          _pendingReplies.isNotEmpty ? _pendingReplies.removeAt(0) : null;
      if (pending == null || pending.isCompleted) continue;
      if (!reply.isSuccess) {
        pending.completeError(StateError(
          'ONC RPC reply not accepted '
          '(denied=${reply.denied}, accept_stat=${reply.acceptStat})',
        ));
        continue;
      }
      pending.complete(reply.resultBytes);
    }
  }

  void _onError(Object e, StackTrace st) {
    for (final c in _pendingReplies) {
      if (!c.isCompleted) c.completeError(e, st);
    }
    _pendingReplies.clear();
  }

  void _onDone() {
    _onError(StateError('VXI-11 socket closed'), StackTrace.current);
  }
}
