/// ONC RPC v2 (RFC 1057) over TCP — record-marking framing + call /
/// reply message envelopes. Authentication is fixed to `AUTH_NONE`
/// since VXI-11 does not require anything stronger.
library;

import 'dart:typed_data';

import 'xdr.dart';

class OncRpcError implements Exception {
  final String message;
  const OncRpcError(this.message);
  @override
  String toString() => 'OncRpcError: $message';
}

/// Authentication flavours we recognise.
class AuthFlavor {
  static const int authNone = 0;
  AuthFlavor._();
}

/// Reply status (RFC 1057 §6.5.2).
class ReplyStatus {
  static const int msgAccepted = 0;
  static const int msgDenied = 1;
  ReplyStatus._();
}

/// `accept_stat` values when the message was accepted.
class AcceptStat {
  static const int success = 0;
  static const int progUnavail = 1;
  static const int progMismatch = 2;
  static const int procUnavail = 3;
  static const int garbageArgs = 4;
  AcceptStat._();
}

/// Build a complete ONC RPC CALL message (no record marker —
/// caller wraps via [wrapRecord]).
Uint8List encodeCall({
  required int xid,
  required int program,
  required int version,
  required int procedure,
  required List<int> args,
}) {
  final w = XdrWriter()
    ..writeUint32(xid)
    ..writeUint32(0) // msg_type = CALL
    ..writeUint32(2) // rpcvers = 2
    ..writeUint32(program)
    ..writeUint32(version)
    ..writeUint32(procedure)
    // cred = AUTH_NONE + zero-length opaque
    ..writeUint32(AuthFlavor.authNone)
    ..writeUint32(0)
    // verf = AUTH_NONE + zero-length opaque
    ..writeUint32(AuthFlavor.authNone)
    ..writeUint32(0);
  // Args encoded by the caller — already in `args`.
  final body = w.takeBytes();
  final out = Uint8List(body.length + args.length);
  out.setRange(0, body.length, body);
  out.setRange(body.length, body.length + args.length, args);
  return out;
}

/// Decoded ONC RPC reply.
class OncRpcReply {
  final int xid;

  /// `accept_stat` when the message was accepted (msg_accepted).
  /// -1 when the reply was denied — see [denied].
  final int acceptStat;

  /// True when `reply_stat` was MSG_DENIED.
  final bool denied;

  /// Procedure-specific result payload — only populated when
  /// `acceptStat == SUCCESS`.
  final Uint8List resultBytes;

  const OncRpcReply({
    required this.xid,
    required this.acceptStat,
    required this.denied,
    required this.resultBytes,
  });

  bool get isSuccess => !denied && acceptStat == AcceptStat.success;
}

/// Decode an ONC RPC reply message body (without the record marker).
OncRpcReply decodeReply(List<int> body) {
  final r = XdrReader(body);
  final xid = r.readUint32();
  final msgType = r.readUint32();
  if (msgType != 1) {
    throw OncRpcError('expected REPLY (msg_type=1), got $msgType');
  }
  final replyStat = r.readUint32();
  if (replyStat == ReplyStatus.msgDenied) {
    return OncRpcReply(
      xid: xid, acceptStat: -1, denied: true,
      resultBytes: Uint8List(0),
    );
  }
  // msg_accepted: read verf + accept_stat.
  r.readUint32(); // verf flavor
  r.readOpaque(); // verf body (always empty for AUTH_NONE)
  final acceptStat = r.readUint32();
  final result = body.sublist(r.offset);
  return OncRpcReply(
    xid: xid, acceptStat: acceptStat, denied: false,
    resultBytes: Uint8List.fromList(result),
  );
}

/// Wrap an RPC message body in an ONC RPC record marker (RFC 1057
/// §10) — last-fragment + length in a 4-byte big-endian header.
Uint8List wrapRecord(List<int> body) {
  final out = Uint8List(4 + body.length);
  final view = ByteData.sublistView(out);
  view.setUint32(0, 0x80000000 | body.length, Endian.big);
  out.setRange(4, 4 + body.length, body);
  return out;
}

/// Result of [parseRecord] on an incoming buffer.
class OncRpcRecord {
  final bool last;
  final Uint8List payload;
  final int totalBytes;

  const OncRpcRecord({
    required this.last,
    required this.payload,
    required this.totalBytes,
  });
}

/// Parse a single ONC RPC record from the head of [bytes]. Returns
/// `null` when fewer than 4 header bytes have arrived, or when the
/// declared payload length exceeds what's buffered.
OncRpcRecord? parseRecord(Uint8List bytes) {
  if (bytes.length < 4) return null;
  final view = ByteData.sublistView(bytes);
  final marker = view.getUint32(0, Endian.big);
  final last = (marker & 0x80000000) != 0;
  final length = marker & 0x7FFFFFFF;
  if (bytes.length < 4 + length) return null;
  return OncRpcRecord(
    last: last,
    payload: Uint8List.fromList(bytes.sublist(4, 4 + length)),
    totalBytes: 4 + length,
  );
}
