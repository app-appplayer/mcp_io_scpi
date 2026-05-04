/// XDR / ONC RPC / VXI-11 procedure codec tests.
@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:mcp_io_scpi/io.dart';
import 'package:test/test.dart';

void main() {
  group('XDR primitives', () {
    test('TC-XDR-001 int32 / uint32 BE roundtrip', () {
      final w = XdrWriter()
        ..writeInt32(-1)
        ..writeUint32(0xCAFEBABE);
      final r = XdrReader(w.takeBytes());
      expect(r.readInt32(), -1);
      expect(r.readUint32(), 0xCAFEBABE);
    });

    test('TC-XDR-002 bool encodes as int32 (0/1)', () {
      final w = XdrWriter()..writeBool(true);
      final bytes = w.takeBytes();
      expect(bytes, [0, 0, 0, 1]);
      expect(XdrReader(bytes).readBool(), isTrue);
    });

    test('TC-XDR-003 string + opaque pad to 4-byte boundary', () {
      final w = XdrWriter()..writeString('abc');
      // Length(4) + 'abc'(3) + pad(1) = 8 bytes total.
      final bytes = w.takeBytes();
      expect(bytes.length, 8);
      expect(XdrReader(bytes).readString(), 'abc');
    });

    test('TC-XDR-004 opaque length-0 emits only the 4-byte length', () {
      final w = XdrWriter()..writeOpaque(const []);
      final bytes = w.takeBytes();
      expect(bytes, [0, 0, 0, 0]);
      expect(XdrReader(bytes).readOpaque(), isEmpty);
    });

    test('TC-XDR-005 reader OOB throws XdrError', () {
      expect(
        () => XdrReader(const [0, 0, 0]).readInt32(),
        throwsA(isA<XdrError>()),
      );
    });
  });

  group('ONC RPC framing', () {
    test('TC-RPC-001 wrapRecord prefixes a 4-byte last-fragment header', () {
      final framed = wrapRecord(const [0xAA, 0xBB, 0xCC]);
      expect(framed.length, 7);
      expect(framed[0], 0x80);
      expect(framed[1], 0);
      expect(framed[2], 0);
      expect(framed[3], 3);
      expect(framed.sublist(4), [0xAA, 0xBB, 0xCC]);
    });

    test('TC-RPC-002 parseRecord returns null on incomplete header', () {
      expect(parseRecord(Uint8List.fromList([0x80, 0x00, 0x00])), isNull);
    });

    test('TC-RPC-003 parseRecord returns null when payload bytes missing',
        () {
      expect(
        parseRecord(Uint8List.fromList([0x80, 0x00, 0x00, 0x05, 0x01, 0x02])),
        isNull,
      );
    });

    test('TC-RPC-004 parseRecord extracts a complete record', () {
      final framed = wrapRecord(const [1, 2, 3]);
      final rec = parseRecord(framed)!;
      expect(rec.last, isTrue);
      expect(rec.payload, [1, 2, 3]);
      expect(rec.totalBytes, 7);
    });

    test('TC-RPC-005 encodeCall + decodeReply roundtrip', () {
      final call = encodeCall(
        xid: 7, program: 100, version: 1, procedure: 5,
        args: const [0xAA, 0xBB, 0xCC, 0xDD],
      );
      final reply = Uint8List.fromList([
        // xid
        0, 0, 0, 7,
        // msg_type = REPLY (1)
        0, 0, 0, 1,
        // reply_stat = MSG_ACCEPTED (0)
        0, 0, 0, 0,
        // verf flavour
        0, 0, 0, 0,
        // verf body length
        0, 0, 0, 0,
        // accept_stat = SUCCESS
        0, 0, 0, 0,
        // result bytes
        0xDE, 0xAD,
      ]);
      // Sanity: program field at offset 12 of the CALL.
      expect(
        (call[12] << 24) | (call[13] << 16) | (call[14] << 8) | call[15],
        100,
      );
      final decoded = decodeReply(reply);
      expect(decoded.xid, 7);
      expect(decoded.isSuccess, isTrue);
      expect(decoded.resultBytes, [0xDE, 0xAD]);
    });
  });

  group('VXI-11 procedure encoders', () {
    test('TC-V11-001 create_link request structure', () {
      final bytes = const Vxi11CreateLinkRequest(
        clientId: 1, device: 'inst0',
      ).encode();
      expect(bytes[3], 1); // clientId low byte
      expect(bytes[7], 0); // lockDevice false
      expect(bytes[11], 0); // lockTimeout 0
      expect(bytes.sublist(12, 16), [0, 0, 0, 5]); // string length
      expect(String.fromCharCodes(bytes.sublist(16, 21)), 'inst0');
    });

    test('TC-V11-002 device_write request encodes data + END flag', () {
      final bytes = Vxi11WriteRequest(
        linkId: 7, data: const [0x2A, 0x49, 0x44, 0x4E, 0x3F],
      ).encode();
      expect((bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3],
          7);
      // Flags at offset 12..15.
      expect(bytes[15], Vxi11Flag.endIndicator);
      // Opaque length at 16..19 = 5.
      expect(bytes[19], 5);
    });

    test('TC-V11-003 create_link response decoder', () {
      final bytes = Uint8List.fromList([
        0, 0, 0, 0,
        0, 0, 0, 42,
        0, 0, 0x13, 0x30,
        0, 0, 0x10, 0x00,
      ]);
      final resp = Vxi11CreateLinkResponse.decode(bytes);
      expect(resp.errorCode, 0);
      expect(resp.linkId, 42);
      expect(resp.abortPort, 0x1330);
      expect(resp.maxRecvSize, 0x1000);
    });

    test('TC-V11-004 device_read response decoder unwraps payload', () {
      final bytes = Uint8List.fromList([
        0, 0, 0, 0,
        0, 0, 0, 4,
        0, 0, 0, 4,
        0x31, 0x2E, 0x30, 0x0A,
      ]);
      final resp = Vxi11ReadResponse.decode(bytes);
      expect(resp.errorCode, 0);
      expect(resp.reason, Vxi11ReadReason.end);
      expect(resp.data, [0x31, 0x2E, 0x30, 0x0A]);
    });

    test('TC-V11-005 destroy_link request + response', () {
      final reqBytes = const Vxi11DestroyLinkRequest(linkId: 7).encode();
      expect(reqBytes.length, 4);
      expect(reqBytes[3], 7);
      final resp = Vxi11DestroyLinkResponse.decode(
        Uint8List.fromList([0, 0, 0, 0]),
      );
      expect(resp.errorCode, 0);
    });

    test('TC-V11-006 procedure / program constants match VPP-4.3', () {
      expect(Vxi11Procedure.createLink, 10);
      expect(Vxi11Procedure.deviceWrite, 11);
      expect(Vxi11Procedure.deviceRead, 12);
      expect(Vxi11Procedure.destroyLink, 23);
      expect(kVxi11ProgramCore, 395183);
      expect(kVxi11VersionCore, 1);
    });
  });

  group('Vxi11Flag / Vxi11ReadReason bitmasks', () {
    test('TC-V11-007 Vxi11Flag bits', () {
      expect(Vxi11Flag.waitlock, 0x01);
      expect(Vxi11Flag.endIndicator, 0x08);
      expect(Vxi11Flag.termCharSet, 0x80);
    });

    test('TC-V11-008 Vxi11ReadReason bits', () {
      expect(Vxi11ReadReason.reqcnt, 0x01);
      expect(Vxi11ReadReason.chr, 0x02);
      expect(Vxi11ReadReason.end, 0x04);
    });
  });
}
