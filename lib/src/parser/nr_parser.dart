/// IEEE 488.2 numeric formats: NR1 (integer), NR2 (decimal), NR3
/// (exponential). Reference: IEEE 488.2 §8.7.
class NumericParser {
  NumericParser._();

  static final RegExp _nr1 = RegExp(r'^[+-]?\d+$');
  static final RegExp _nr2 = RegExp(r'^[+-]?\d+\.\d+$');
  static final RegExp _nr3 =
      RegExp(r'^[+-]?\d+(?:\.\d+)?[eE][+-]?\d+$');

  /// Parse NR1 (integer literal).
  ///
  /// Throws [FormatException] when the input is not a valid NR1.
  static int parseNR1(String s) {
    final t = s.trim();
    if (!_nr1.hasMatch(t)) {
      throw FormatException('not NR1: "$s"');
    }
    return int.parse(t);
  }

  /// Parse NR2 (decimal literal).
  static double parseNR2(String s) {
    final t = s.trim();
    if (!_nr2.hasMatch(t)) {
      throw FormatException('not NR2: "$s"');
    }
    return double.parse(t);
  }

  /// Parse NR3 (exponential literal).
  static double parseNR3(String s) {
    final t = s.trim();
    if (!_nr3.hasMatch(t)) {
      throw FormatException('not NR3: "$s"');
    }
    return double.parse(t);
  }

  /// Auto-detect the most specific numeric format and return either an
  /// int (NR1) or a double (NR2/NR3). Falls back to [num.parse] for
  /// strings that look numeric but don't match a strict regex (e.g.
  /// vendor-extended forms).
  ///
  /// Throws [FormatException] when the input is not a number.
  static num parseAuto(String s) {
    final t = s.trim();
    if (_nr1.hasMatch(t)) return int.parse(t);
    if (_nr2.hasMatch(t)) return double.parse(t);
    if (_nr3.hasMatch(t)) return double.parse(t);
    final asDouble = double.tryParse(t);
    if (asDouble != null) return asDouble;
    throw FormatException('not numeric: "$s"');
  }

  /// Whether [s] matches any of NR1/NR2/NR3.
  static bool isNumeric(String s) {
    final t = s.trim();
    return _nr1.hasMatch(t) || _nr2.hasMatch(t) || _nr3.hasMatch(t);
  }
}
