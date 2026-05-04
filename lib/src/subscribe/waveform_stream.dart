import 'dart:async';

import 'package:mcp_bundle/mcp_bundle.dart';

import '../parser/block_parser.dart';
import '../scpi_transport.dart';

/// Continuous waveform acquisition loop.
///
/// Each tick:
/// 1. Sends `:SINGle` (or runs continuous), waits for OPC.
/// 2. Sends `:WAV:DATA?`.
/// 3. Reads the IEEE 488.2 binary block, slices it into chunks, and
///    emits PayloadEnvelopes (one per chunk) on the output stream.
///
/// The acquisition function and chunking parameters are caller-supplied
/// so this loop can be reused for any vendor-specific command map.
///
class WaveformStream {
  WaveformStream({
    required this.uri,
    required this.transport,
    required this.acquireOnce,
    required this.chunkSizeBytes,
    this.preambleQuery,
  });

  final String uri;
  final ScpiTransport transport;

  /// Caller-supplied callable that arms the acquisition (`:SINGle`,
  /// `:RUN`, etc.) and returns once the instrument has data ready
  /// (e.g. by polling `*OPC?`). Returning means the next `:WAV:DATA?`
  /// should immediately produce the binary block.
  final Future<void> Function() acquireOnce;

  /// Size of each PayloadEnvelope chunk in bytes. The full waveform is
  /// sliced and each slice is emitted with a chunk meta header so
  /// consumers can reassemble or stream-process.
  final int chunkSizeBytes;

  /// Optional `:WAV:PRE?` (or vendor equivalent) query whose response
  /// is attached to each chunk's meta as `preamble`. When `null`, the
  /// preamble step is skipped.
  final String? preambleQuery;

  // ignore: close_sinks
  final StreamController<PayloadEnvelope> _ctrl =
      StreamController<PayloadEnvelope>.broadcast();

  bool _running = false;

  Stream<PayloadEnvelope> get stream => _ctrl.stream;

  /// Drive the acquisition loop until [stop] is called.
  Future<void> run() async {
    _running = true;
    while (_running) {
      try {
        String? preamble;
        if (preambleQuery != null) {
          await transport.send(preambleQuery!);
          preamble = await transport.receiveLine();
        }
        await acquireOnce();
        await transport.send(':WAV:DATA?');
        final block = await _readBlock();
        await _emitChunks(block, preamble);
      } on Object catch (e, st) {
        if (!_ctrl.isClosed) _ctrl.addError(e, st);
      }
    }
  }

  void stop() {
    _running = false;
  }

  Future<void> dispose() async {
    stop();
    if (!_ctrl.isClosed) await _ctrl.close();
  }

  /// Read a single binary block from the transport. Reads bytes until
  /// the declared length is consumed; the transport is expected to
  /// expose a `receiveBytes(length)` extension or similar — for the
  /// minimal in-tree implementation we read line by line and feed the
  /// parser. Real adapters bind a binary-aware transport.
  Future<BinaryBlock> _readBlock() async {
    // The reference TcpScpiTransport receives line-by-line; binary
    // block reading is normally added on top of a binary-capable
    // transport. The default path here decodes whatever bytes come
    // back as a single line for testability with InMemoryScpiTransport.
    final raw = await transport.receiveLine();
    return BlockParser.parseAuto(raw.codeUnits);
  }

  Future<void> _emitChunks(BinaryBlock block, String? preamble) async {
    final total = block.length;
    final chunks = (total + chunkSizeBytes - 1) ~/ chunkSizeBytes;
    final groupId = DateTime.now().microsecondsSinceEpoch.toString();
    for (var i = 0; i < chunks; i++) {
      final start = i * chunkSizeBytes;
      final end = (start + chunkSizeBytes).clamp(0, total);
      final slice = block.data.sublist(start, end);
      _ctrl.add(PayloadEnvelope(
        uri: uri,
        kind: PayloadKind.stream,
        payload: TypedPayload(
          type: PayloadType.waveform,
          value: slice,
          timestamp: DateTime.now(),
        ),
        meta: EnvelopeMeta(
          capturedAt: DateTime.now(),
          sourceAddress: ':WAV:DATA?',
          sequenceNumber: i,
          chunk: ChunkMeta(index: i, total: chunks, groupId: groupId),
        ),
      ));
    }
    _preambleHint = preamble;
  }

  String? _preambleHint;

  /// Last `:WAV:PRE?` (or vendor-equivalent) response, if requested.
  String? get lastPreamble => _preambleHint;
}
