import 'nr_parser.dart';

/// Comma-separated list parser.
///
/// SCPI commonly returns multiple measurements / settings as comma
/// separated text. This parser splits the line and applies a per-element
/// parser; the default is [NumericParser.parseAuto].
class ListParser {
  ListParser._();

  /// Split on commas (after trimming). Outer quotes are not respected
  /// here — callers needing string lists should split on commas after
  /// stripping quotes.
  static List<String> split(String s) {
    final t = s.trim();
    if (t.isEmpty) return const [];
    return t.split(',').map((e) => e.trim()).toList();
  }

  /// Parse a comma-separated list of numeric values.
  static List<num> parseNumeric(String s) {
    return split(s).map(NumericParser.parseAuto).toList();
  }

  /// Parse a comma-separated list using a caller-supplied transform.
  static List<T> parseEach<T>(String s, T Function(String) transform) {
    return split(s).map(transform).toList();
  }
}
