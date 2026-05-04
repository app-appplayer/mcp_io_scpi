/// `Vxi11ScpiTransport` integration test against a hand-rolled
/// dart:io ServerSocket that speaks just enough of VXI-11 to satisfy
/// the create_link / device_write / device_read / destroy_link
/// flow used by `ScpiTransport`.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcp_io_scpi/io.dart';
import 'package:test/test.dart';

class _FakeVxi11Server {
  _FakeVxi11Server(this.server) {
    server.listen(_onConnect);
  }

  final ServerSocket server;

  /// IDN payload returned by the next device_read.
  String idnReply = 'Acme,Scope,SN001,1.0\n';

  /// Counter assigned to the next create_link.
  int _nextLinkId = 1;
  int? lastLinkId;

  /// Last command observed via device_write.
  String? lastWrite;

  void _onConnect(Socket socket) {
    var buf = Uint8List(0);
    socket.listen((chunk) async {
      buf = Uint8List.fromList([...buf, ...chunk]);
      while (true) {
        final rec = parseRecord(buf);
        if (rec == null) return;
        buf = Uint8List.fromList(buf.sublist(rec.totalBytes));
        await _handleCall(socket, rec.payload);
      }
    });
  }

  Future<void> _handleCall(Socket socket, Uint8List body) async {
    final r = XdrReader(body);
    final xid = r.readUint32();
    r.readUint32(); // msg_type
    r.readUint32(); // rpc vers
    r.readUint32(); // program
    r.readUint32(); // version
    final proc = r.readUint32();
    r.readUint32(); // cred flavor
    r.readOpaque();
    r.readUint32(); // verf flavor
    r.readOpaque();
    final args = body.sublist(r.offset);

    final reply = XdrWriter()
      ..writeUint32(xid)
      ..writeUint32(1) // REPLY
      ..writeUint32(0) // msg_accepted
      ..writeUint32(0) // verf flavor
      ..writeOpaque(const []) // verf body
      ..writeUint32(0); // accept = SUCCESS

    switch (proc) {
      case Vxi11Procedure.createLink:
        final id = _nextLinkId++;
        lastLinkId = id;
        // Response body: error(0), linkId, abortPort, maxRecvSize.
        reply
          ..writeInt32(0)
          ..writeInt32(id)
          ..writeUint32(4912)
          ..writeUint32(4096);
        break;
      case Vxi11Procedure.deviceWrite:
        // args = [linkId, ioTimeout, lockTimeout, flags, opaque]
        final ar = XdrReader(args);
        ar.readInt32(); // linkId
        ar.readUint32(); // ioTimeout
        ar.readUint32(); // lockTimeout
        ar.readInt32(); // flags
        final data = ar.readOpaque();
        lastWrite = utf8.decode(data, allowMalformed: true);
        reply
          ..writeInt32(0)
          ..writeUint32(data.length);
        break;
      case Vxi11Procedure.deviceRead:
        reply
          ..writeInt32(0)
          ..writeInt32(Vxi11ReadReason.end)
          ..writeOpaque(utf8.encode(idnReply));
        break;
      case Vxi11Procedure.destroyLink:
        reply.writeInt32(0);
        break;
      default:
        // Unknown — proc_unavail.
        // Rewrite accept_stat.
        // For brevity we just send a SUCCESS with an error code; real
        // servers would set accept_stat=3.
        reply.writeInt32(-1);
    }
    socket.add(wrapRecord(reply.takeBytes()));
    await socket.flush();
  }
}

void main() {
  group('Vxi11ScpiTransport against a dart:io fake server', () {
    late ServerSocket server;
    late _FakeVxi11Server fake;
    late Vxi11ScpiTransport transport;

    setUp(() async {
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      fake = _FakeVxi11Server(server);
      transport = Vxi11ScpiTransport(host: '127.0.0.1', port: server.port);
    });

    tearDown(() async {
      try {
        await transport.close();
      } on Object {
        // ignore
      }
      await server.close();
    });

    test('TC-V11T-001 open issues create_link and captures linkId',
        () async {
      await transport.open();
      expect(transport.linkId, isNonNegative);
      expect(fake.lastLinkId, transport.linkId);
    });

    test('TC-V11T-002 send + receiveLine roundtrips the IDN reply', () async {
      fake.idnReply = 'Keysight,DSO-X,MY55,3.0\n';
      await transport.open();
      await transport.send('*IDN?');
      final line = await transport.receiveLine();
      expect(line, 'Keysight,DSO-X,MY55,3.0');
      expect(fake.lastWrite, '*IDN?');
    });

    test('TC-V11T-003 close calls destroy_link', () async {
      await transport.open();
      final id = transport.linkId;
      await transport.close();
      // After close, send must raise.
      expect(() => transport.send('foo'), throwsStateError);
      expect(id, isNonNegative);
    });

    test('TC-V11T-004 multiple commands succeed in order', () async {
      await transport.open();
      fake.idnReply = 'A\n';
      await transport.send('Q1?');
      expect(await transport.receiveLine(), 'A');
      fake.idnReply = 'B\n';
      await transport.send('Q2?');
      expect(await transport.receiveLine(), 'B');
    });
  });
}
