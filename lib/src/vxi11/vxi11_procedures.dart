/// VXI-11 procedure definitions (TCP/IP Instrument Protocol Spec
/// VPP-4.3, "Network Instrument Host" core channel — program 395183
/// version 1).
///
/// Covers the subset every modern instrument exposes:
///   * `create_link` (proc 10) — establish device link
///   * `device_write` (proc 11) — send SCPI command
///   * `device_read` (proc 12) — read response
///   * `destroy_link` (proc 23) — tear down link
///
/// Lock / async / SRQ procedures are out of scope for the basic
/// SCPI bridge — production deployments that need them can layer
/// on top of [Vxi11Client] once it ships.
library;

import 'dart:typed_data';

import 'xdr.dart';

/// `Device Core` program number.
const int kVxi11ProgramCore = 395183;

/// Core channel version.
const int kVxi11VersionCore = 1;

class Vxi11Procedure {
  static const int createLink = 10;
  static const int deviceWrite = 11;
  static const int deviceRead = 12;
  static const int destroyLink = 23;
  Vxi11Procedure._();
}

/// Operation flag bits (VPP-4.3 §B.4).
class Vxi11Flag {
  static const int waitlock = 0x01;
  static const int endIndicator = 0x08;
  static const int termCharSet = 0x80;
  Vxi11Flag._();
}

/// Read termination reason bitfield (VPP-4.3 §B.6).
class Vxi11ReadReason {
  static const int reqcnt = 0x01; // requested count met
  static const int chr = 0x02; // term char seen
  static const int end = 0x04; // END indicator seen
  Vxi11ReadReason._();
}

// === Create Link ===

class Vxi11CreateLinkRequest {
  final int clientId;
  final bool lockDevice;
  final int lockTimeoutMs;
  final String device;

  const Vxi11CreateLinkRequest({
    required this.clientId,
    this.lockDevice = false,
    this.lockTimeoutMs = 0,
    required this.device,
  });

  Uint8List encode() {
    final w = XdrWriter()
      ..writeInt32(clientId)
      ..writeBool(lockDevice)
      ..writeUint32(lockTimeoutMs)
      ..writeString(device);
    return w.takeBytes();
  }
}

class Vxi11CreateLinkResponse {
  final int errorCode;
  final int linkId;
  final int abortPort;
  final int maxRecvSize;

  const Vxi11CreateLinkResponse({
    required this.errorCode,
    required this.linkId,
    required this.abortPort,
    required this.maxRecvSize,
  });

  factory Vxi11CreateLinkResponse.decode(List<int> bytes) {
    final r = XdrReader(bytes);
    return Vxi11CreateLinkResponse(
      errorCode: r.readInt32(),
      linkId: r.readInt32(),
      abortPort: r.readUint32(),
      maxRecvSize: r.readUint32(),
    );
  }
}

// === Device Write ===

class Vxi11WriteRequest {
  final int linkId;
  final int ioTimeoutMs;
  final int lockTimeoutMs;
  final int flags;
  final List<int> data;

  const Vxi11WriteRequest({
    required this.linkId,
    this.ioTimeoutMs = 5000,
    this.lockTimeoutMs = 0,
    this.flags = Vxi11Flag.endIndicator,
    required this.data,
  });

  Uint8List encode() {
    final w = XdrWriter()
      ..writeInt32(linkId)
      ..writeUint32(ioTimeoutMs)
      ..writeUint32(lockTimeoutMs)
      ..writeInt32(flags)
      ..writeOpaque(data);
    return w.takeBytes();
  }
}

class Vxi11WriteResponse {
  final int errorCode;
  final int bytesWritten;

  const Vxi11WriteResponse({
    required this.errorCode,
    required this.bytesWritten,
  });

  factory Vxi11WriteResponse.decode(List<int> bytes) {
    final r = XdrReader(bytes);
    return Vxi11WriteResponse(
      errorCode: r.readInt32(),
      bytesWritten: r.readUint32(),
    );
  }
}

// === Device Read ===

class Vxi11ReadRequest {
  final int linkId;
  final int requestSize;
  final int ioTimeoutMs;
  final int lockTimeoutMs;
  final int flags;
  final int termChar;

  const Vxi11ReadRequest({
    required this.linkId,
    this.requestSize = 1024,
    this.ioTimeoutMs = 5000,
    this.lockTimeoutMs = 0,
    this.flags = 0,
    this.termChar = 0x0A, // '\n'
  });

  Uint8List encode() {
    final w = XdrWriter()
      ..writeInt32(linkId)
      ..writeUint32(requestSize)
      ..writeUint32(ioTimeoutMs)
      ..writeUint32(lockTimeoutMs)
      ..writeInt32(flags)
      ..writeInt32(termChar & 0xFF);
    return w.takeBytes();
  }
}

class Vxi11ReadResponse {
  final int errorCode;
  final int reason;
  final Uint8List data;

  const Vxi11ReadResponse({
    required this.errorCode,
    required this.reason,
    required this.data,
  });

  factory Vxi11ReadResponse.decode(List<int> bytes) {
    final r = XdrReader(bytes);
    return Vxi11ReadResponse(
      errorCode: r.readInt32(),
      reason: r.readInt32(),
      data: r.readOpaque(),
    );
  }
}

// === Destroy Link ===

class Vxi11DestroyLinkRequest {
  final int linkId;

  const Vxi11DestroyLinkRequest({required this.linkId});

  Uint8List encode() {
    final w = XdrWriter()..writeInt32(linkId);
    return w.takeBytes();
  }
}

class Vxi11DestroyLinkResponse {
  final int errorCode;

  const Vxi11DestroyLinkResponse({required this.errorCode});

  factory Vxi11DestroyLinkResponse.decode(List<int> bytes) {
    final r = XdrReader(bytes);
    return Vxi11DestroyLinkResponse(errorCode: r.readInt32());
  }
}
