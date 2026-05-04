/// SCPI boolean literal parser.
///
/// Accepts (case-insensitive): `1`, `0`, `ON`, `OFF`, `TRUE`, `FALSE`.
class BooleanParser {
  BooleanParser._();

  static bool parse(String s) {
    switch (s.trim().toUpperCase()) {
      case '1':
      case 'ON':
      case 'TRUE':
      case 'YES':
        return true;
      case '0':
      case 'OFF':
      case 'FALSE':
      case 'NO':
        return false;
      default:
        throw FormatException('not boolean: "$s"');
    }
  }

  /// Whether [s] is a recognised boolean literal.
  static bool isBoolean(String s) {
    final t = s.trim().toUpperCase();
    return t == '0' ||
        t == '1' ||
        t == 'ON' ||
        t == 'OFF' ||
        t == 'TRUE' ||
        t == 'FALSE' ||
        t == 'YES' ||
        t == 'NO';
  }
}
