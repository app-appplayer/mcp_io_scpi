import 'dart:async';

import '../scpi_transport.dart';
import 'event_status_register.dart';

/// Helper for SCPI operation-complete synchronization.
///
/// Two strategies are exposed:
///
/// 1. `*OPC?` polling — send `*OPC?` and wait until the instrument
///    responds with `1`. Simple and works on every transport. Default.
/// 2. `*OPC + *ESR?` polling — send `*OPC` (no query) and then poll
///    `*ESR?` until the OPC bit (bit 0) is set. Useful when the caller
///    will be reading other queries during the wait window.
class OpcSync {
  OpcSync(this._transport);

  final ScpiTransport _transport;

  /// Wait for `*OPC?` to return 1.
  ///
  /// Throws [TimeoutException] when the instrument hasn't completed
  /// before [timeout].
  Future<void> waitOpcQuery({
    Duration interval = const Duration(milliseconds: 100),
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      await _transport.send('*OPC?');
      final reply = (await _transport.receiveLine()).trim();
      if (reply == '1') return;
      await Future<void>.delayed(interval);
    }
    throw TimeoutException(
        '*OPC? did not return 1 within ${timeout.inMilliseconds}ms');
  }

  /// Set `*OPC` then poll `*ESR?` until the OPC bit is set.
  ///
  /// Other queries may be issued by the caller in between; this method
  /// only consumes its own `*ESR?` responses.
  Future<EventStatusRegister> waitOpcEsr({
    Duration interval = const Duration(milliseconds: 100),
    Duration timeout = const Duration(seconds: 30),
  }) async {
    await _transport.send('*OPC');
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      await _transport.send('*ESR?');
      final reply = (await _transport.receiveLine()).trim();
      final esr = EventStatusRegister(int.parse(reply));
      if (esr.operationComplete) return esr;
      await Future<void>.delayed(interval);
    }
    throw TimeoutException(
        'OPC bit did not assert within ${timeout.inMilliseconds}ms');
  }
}
