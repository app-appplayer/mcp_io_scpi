import '../parser/list_parser.dart';
import '../parser/string_parser.dart';

/// One entry from the SCPI error queue (`:SYST:ERR?`).
class ScpiErrorEntry {
  const ScpiErrorEntry({required this.code, required this.message});

  /// Numeric code. Negative = SCPI standard error, positive =
  /// vendor-specific warning, 0 = no error.
  final int code;

  /// Human-readable message (already stripped of surrounding quotes).
  final String message;

  /// True when [code] is 0 (`No error`).
  bool get isOk => code == 0;

  /// True when [code] is a SCPI standard negative error code.
  bool get isStandardError => code < 0;

  /// Parse a `:SYST:ERR?` response of the form `<code>,"<msg>"`.
  ///
  /// Throws [FormatException] when the input isn't `<int>,<string>`.
  static ScpiErrorEntry parse(String raw) {
    final parts = ListParser.split(raw);
    if (parts.length < 2) {
      throw FormatException('not a SCPI error entry: "$raw"');
    }
    final code = int.parse(parts[0]);
    final msg = StringParser.parse(parts.sublist(1).join(','));
    return ScpiErrorEntry(code: code, message: msg);
  }

  Map<String, dynamic> toJson() => {'code': code, 'message': message};
}
