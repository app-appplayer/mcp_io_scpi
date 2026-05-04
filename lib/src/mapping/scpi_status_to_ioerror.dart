import 'package:mcp_bundle/mcp_bundle.dart';

/// Converts SCPI / SYST:ERR codes to canonical [IoError] codes.
///
class ScpiStatusToIoError {
  ScpiStatusToIoError._();

  /// Map a SCPI error code (from `:SYST:ERR?`) to an [IoError].
  static IoError fromScpiCode(int code, String message,
      {DateTime? timestamp}) {
    final ts = timestamp ?? DateTime.now();
    final category = _category(code);
    return IoError(
      code: category,
      message: '[$code] $message',
      timestamp: ts,
    );
  }

  static String _category(int code) {
    if (code >= -199 && code <= -100) return 'protocol.command_error';
    if (code >= -299 && code <= -200) return 'protocol.execution_error';
    if (code >= -399 && code <= -300) return 'device.error';
    if (code >= -499 && code <= -400) return 'protocol.query_error';
    if (code >= -599 && code <= -500) return 'device.event';
    if (code > 0) return 'device.warning';
    return 'protocol.unknown';
  }
}
