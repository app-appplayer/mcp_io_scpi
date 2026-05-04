/// Tests for `ScpiReconnectPolicy` + `TcpScpiTransport` retry behaviour
/// — `FR-SCPI-001-07`.
///
/// Verifies:
///   * Exponential delay schedule (`initialDelay`, `maxDelay`,
///     `maxAttempts`) — wall-clock measurement with generous slack.
///   * Eventual connection success after the server appears mid-retry.
///   * `noRetry` constant fails fast on the first attempt.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:mcp_io_scpi/mcp_io_scpi.dart';
import 'package:test/test.dart';

void main() {
  group('ScpiReconnectPolicy constants', () {
    test('TC-RC-001 default policy', () {
      const p = ScpiReconnectPolicy();
      expect(p.initialDelay, const Duration(milliseconds: 500));
      expect(p.maxDelay, const Duration(seconds: 8));
      expect(p.maxAttempts, 5);
    });

    test('TC-RC-002 noRetry constant disables retry', () {
      expect(ScpiReconnectPolicy.noRetry.maxAttempts, 1);
      expect(ScpiReconnectPolicy.noRetry.initialDelay, Duration.zero);
    });
  });

  group('TcpScpiTransport reconnect behaviour', () {
    test('TC-RC-003 noRetry: failure on first attempt surfaces', () async {
      final t = TcpScpiTransport(
        host: '127.0.0.1',
        port: 1, // closed port — connect refused
        reconnect: ScpiReconnectPolicy.noRetry,
        connectTimeout: const Duration(milliseconds: 200),
      );
      final start = DateTime.now();
      await expectLater(t.send('*IDN?'), throwsA(anything));
      final elapsed = DateTime.now().difference(start);
      // Single attempt — no back-off delay added.
      expect(elapsed, lessThan(const Duration(seconds: 2)));
      await t.close();
    });

    test('TC-RC-004 backoff retries until maxAttempts then fails',
        () async {
      // Server never appears.
      final t = TcpScpiTransport(
        host: '127.0.0.1',
        port: 1,
        reconnect: const ScpiReconnectPolicy(
          initialDelay: Duration(milliseconds: 50),
          maxDelay: Duration(milliseconds: 100),
          maxAttempts: 3,
        ),
        connectTimeout: const Duration(milliseconds: 100),
      );
      final start = DateTime.now();
      await expectLater(t.send('*IDN?'), throwsA(anything));
      final elapsed = DateTime.now().difference(start);
      // 2 sleeps between 3 attempts: 50ms + 100ms = 150ms minimum.
      expect(elapsed, greaterThan(const Duration(milliseconds: 100)));
      await t.close();
    });

    test('TC-RC-005 reconnects when server appears mid-retry', () async {
      // Pick a free port without binding yet.
      final probe = await ServerSocket.bind('127.0.0.1', 0);
      final port = probe.port;
      await probe.close();

      ServerSocket? server;
      // Bind the real listener after a delay so the first 1-2 connect
      // attempts fail and the back-off path is exercised.
      Timer(const Duration(milliseconds: 200), () async {
        server = await ServerSocket.bind('127.0.0.1', port);
        server!.listen((socket) {
          socket.write('Keysight,DSO-X 3024A,...,1.23\n');
        });
      });

      final t = TcpScpiTransport(
        host: '127.0.0.1',
        port: port,
        reconnect: const ScpiReconnectPolicy(
          initialDelay: Duration(milliseconds: 100),
          maxDelay: Duration(milliseconds: 200),
          maxAttempts: 5,
        ),
        connectTimeout: const Duration(milliseconds: 150),
      );

      try {
        await t.send('*IDN?');
        final response = await t.receiveLine();
        expect(response, 'Keysight,DSO-X 3024A,...,1.23');
      } finally {
        await t.close();
        await server?.close();
      }
    });
  });
}
