/// SCPI protocol helpers (pure logic, no I/O).
///
/// Rules:
/// - A SCPI command is a *query* when its header (mnemonic portion before
///   any whitespace-separated parameters) ends with `?`.
/// - Non-query commands are fire-and-forget; the instrument has no response
///   unless another query follows.
/// - A response line ends with the transport's terminator (default LF).
library;

/// Returns `true` when [command] is a query (expects a response line).
///
/// A SCPI query is identified by `?` at the end of the command *header*
/// (the mnemonic portion before any whitespace-separated parameters).
/// Examples that are queries:
///   `*IDN?`, `:MEAS:VPP?`, `:MEAS:VPP? (@1)`, `:CHAN1:DISP?`.
/// Examples that are not:
///   `:CHAN1:DISP ON`, `*RST`, `*CLS`.
bool isScpiQuery(String command) {
  final trimmed = command.trimRight();
  if (trimmed.isEmpty) return false;
  final firstSpace = trimmed.indexOf(RegExp(r'\s'));
  final header = firstSpace < 0 ? trimmed : trimmed.substring(0, firstSpace);
  return header.endsWith('?');
}

/// Parse a typed scalar out of a SCPI response line.
///
/// SCPI responses are text. Common encodings handled here:
///   - Integer literal (`1`, `+42`, `-17`)
///   - Float literal (`1.23`, `1.2E3`, `+INF`, `-INF`, `NAN`)
///   - Enumerated (`ON`, `OFF`, `YES`, `NO`, `0`, `1`)
///   - Quoted string (`"foo,bar"`) — quotes stripped, commas preserved.
///
/// Returns the most specific matching Dart type. Raw string is returned as a
/// fallback when no scalar form matches.
Object parseScpiResponse(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return s;

  // Quoted string: return the unquoted content.
  if ((s.startsWith('"') && s.endsWith('"') && s.length >= 2) ||
      (s.startsWith("'") && s.endsWith("'") && s.length >= 2)) {
    return s.substring(1, s.length - 1);
  }

  // Enumerated boolean literals.
  switch (s.toUpperCase()) {
    case 'ON':
    case 'YES':
      return true;
    case 'OFF':
    case 'NO':
      return false;
    case 'NAN':
      return double.nan;
    case 'INF':
    case '+INF':
      return double.infinity;
    case '-INF':
      return double.negativeInfinity;
  }

  // Integer before float (avoids losing precision on 32-bit counts).
  final asInt = int.tryParse(s);
  if (asInt != null) return asInt;

  final asDouble = double.tryParse(s);
  if (asDouble != null) return asDouble;

  return s;
}

/// Split a compound SCPI line on the colon separator of its root, preserving
/// subcommand colons. Useful for lightweight command validation.
///
/// Example: `:MEAS:VPP? (@1)` → [':MEAS', ':VPP?', ' (@1)'] (naive split).
List<String> splitScpiHeader(String command) {
  final parts = <String>[];
  final buf = StringBuffer();
  for (var i = 0; i < command.length; i++) {
    final c = command[i];
    if (c == ':' && buf.isNotEmpty) {
      parts.add(buf.toString());
      buf.clear();
    }
    buf.write(c);
  }
  if (buf.isNotEmpty) parts.add(buf.toString());
  return parts;
}

class ScpiProtocolError implements Exception {
  final String message;
  const ScpiProtocolError(this.message);
  @override
  String toString() => 'ScpiProtocolError: $message';
}
