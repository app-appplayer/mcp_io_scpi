import '../parser/string_parser.dart';
import '../scpi_transport.dart';
import '../status/event_status_register.dart';
import '../status/status_byte.dart';

/// Parsed `*IDN?` response.
class ScpiInstrumentInfo {
  const ScpiInstrumentInfo({
    required this.manufacturer,
    required this.model,
    required this.serial,
    required this.firmware,
  });

  final String manufacturer;
  final String model;
  final String serial;
  final String firmware;

  /// Parse the standard `<manufacturer>,<model>,<serial>,<firmware>`
  /// shape. Falls back to empty strings for missing fields so callers
  /// can still surface partial info from non-conformant instruments.
  factory ScpiInstrumentInfo.parse(String raw) {
    final parts = raw.trim().split(',');
    return ScpiInstrumentInfo(
      manufacturer: parts.isNotEmpty ? parts[0].trim() : '',
      model: parts.length > 1 ? parts[1].trim() : '',
      serial: parts.length > 2 ? parts[2].trim() : '',
      firmware: parts.length > 3 ? parts.sublist(3).join(',').trim() : '',
    );
  }

  Map<String, dynamic> toJson() => {
        'manufacturer': manufacturer,
        'model': model,
        'serial': serial,
        'firmware': firmware,
      };
}

/// IEEE 488.2 mandatory-command helpers.
///
/// Each method sends one command, receives a response (when the form
/// is a query), and returns a parsed dart value. Callers may use these
/// directly or via the higher-level `ScpiAdapter`.
class Ieee488 {
  Ieee488(this._transport);

  final ScpiTransport _transport;

  // ----- Identification / lifecycle -----

  Future<ScpiInstrumentInfo> identify() async {
    await _transport.send('*IDN?');
    final raw = await _transport.receiveLine();
    return ScpiInstrumentInfo.parse(raw);
  }

  Future<void> reset() => _transport.send('*RST');

  Future<void> clearStatus() => _transport.send('*CLS');

  Future<bool> selfTest() async {
    await _transport.send('*TST?');
    final reply = (await _transport.receiveLine()).trim();
    // Spec: 0 = passed, non-zero = failed.
    return int.tryParse(reply) == 0;
  }

  // ----- Operation Complete -----

  Future<void> setOpcBit() => _transport.send('*OPC');

  Future<bool> queryOpc() async {
    await _transport.send('*OPC?');
    return (await _transport.receiveLine()).trim() == '1';
  }

  Future<void> waitOperations() => _transport.send('*WAI');

  // ----- Status registers -----

  Future<int> querySre() async {
    await _transport.send('*SRE?');
    return int.parse((await _transport.receiveLine()).trim());
  }

  Future<void> setSre(int mask) => _transport.send('*SRE $mask');

  Future<StatusByte> queryStb() async {
    await _transport.send('*STB?');
    return StatusByte(int.parse((await _transport.receiveLine()).trim()));
  }

  Future<int> queryEse() async {
    await _transport.send('*ESE?');
    return int.parse((await _transport.receiveLine()).trim());
  }

  Future<void> setEse(int mask) => _transport.send('*ESE $mask');

  /// Read-and-clear the Event Status Register.
  Future<EventStatusRegister> queryEsr() async {
    await _transport.send('*ESR?');
    return EventStatusRegister(
        int.parse((await _transport.receiveLine()).trim()));
  }

  // ----- SCPI common -----

  Future<String?> popError() async {
    await _transport.send(':SYST:ERR?');
    final raw = (await _transport.receiveLine()).trim();
    if (raw.isEmpty) return null;
    return raw;
  }

  /// Drain the SCPI error queue. Returns the parsed entries (excluding
  /// the terminating `0,"No error"`).
  Future<List<({int code, String message})>> drainErrors({
    int maxEntries = 32,
  }) async {
    final out = <({int code, String message})>[];
    for (var i = 0; i < maxEntries; i++) {
      final raw = await popError();
      if (raw == null) break;
      final commaIdx = raw.indexOf(',');
      if (commaIdx < 0) break;
      final code = int.tryParse(raw.substring(0, commaIdx));
      if (code == null) break;
      if (code == 0) break;
      final msg = StringParser.parse(raw.substring(commaIdx + 1));
      out.add((code: code, message: msg));
    }
    return out;
  }
}
