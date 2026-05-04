import 'boolean_parser.dart';
import 'list_parser.dart';
import 'nr_parser.dart';
import 'string_parser.dart';

/// Hint of the expected response shape.
enum ResponseHint {
  /// Caller knows the value is a single number.
  numeric,

  /// Caller knows the value is a single boolean enum.
  boolean,

  /// Caller knows the value is a quoted or unquoted string.
  string,

  /// Caller knows the value is a comma list of numbers.
  numericList,

  /// Caller doesn't know — let the parser detect.
  auto;
}

/// Auto-dispatching SCPI response parser.
///
/// Use [ResponseParser.parse] when the response shape is known; use
/// [ResponseParser.parseAuto] when it has to be detected from the
/// payload (typical for generic `read` calls before instrument-specific
/// command maps are wired).
class ResponseParser {
  ResponseParser._();

  /// Parse [response] using the shape [hint] for the expected return
  /// type. Returns one of `int` / `double` / `bool` / `String` /
  /// `List<num>` / raw `String`.
  static Object parse(String response, ResponseHint hint) {
    final s = response.trim();
    switch (hint) {
      case ResponseHint.numeric:
        return NumericParser.parseAuto(s);
      case ResponseHint.boolean:
        return BooleanParser.parse(s);
      case ResponseHint.string:
        return StringParser.parse(s);
      case ResponseHint.numericList:
        return ListParser.parseNumeric(s);
      case ResponseHint.auto:
        return parseAuto(s);
    }
  }

  /// Auto-detect the response shape and return the most specific
  /// matching dart value:
  ///   - quoted string → `String`
  ///   - boolean literal (ON/OFF/...) → `bool`
  ///   - numeric (NR1/2/3) → `num`
  ///   - comma-separated numerics → `List<num>`
  ///   - otherwise → trimmed raw `String`
  static Object parseAuto(String response) {
    final s = response.trim();
    if (s.isEmpty) return s;
    if (StringParser.isQuoted(s)) return StringParser.parse(s);
    if (s.contains(',')) {
      try {
        return ListParser.parseNumeric(s);
      } on FormatException {
        // Comma-separated but not all numeric — fall through to string.
      }
    }
    if (NumericParser.isNumeric(s)) return NumericParser.parseAuto(s);
    if (BooleanParser.isBoolean(s)) return BooleanParser.parse(s);
    return s;
  }
}
