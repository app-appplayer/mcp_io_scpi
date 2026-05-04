/// SCPI string parser.
///
/// IEEE 488.2 strings come quoted with `"..."` or `'...'`. Internal
/// quotes are doubled (e.g. `"foo""bar"` → `foo"bar`). Unquoted
/// responses are returned verbatim.
class StringParser {
  StringParser._();

  /// Parse a quoted SCPI string. Strips outer quotes and unescapes
  /// doubled quotes. When [s] is not quoted it is returned trimmed.
  static String parse(String s) {
    final t = s.trim();
    if (t.length < 2) return t;

    final first = t[0];
    if (first != '"' && first != "'") return t;
    if (!t.endsWith(first)) return t;

    final inner = t.substring(1, t.length - 1);
    return inner.replaceAll(first * 2, first);
  }

  /// Whether [s] is a quoted SCPI string.
  static bool isQuoted(String s) {
    final t = s.trim();
    if (t.length < 2) return false;
    return (t.startsWith('"') && t.endsWith('"')) ||
        (t.startsWith("'") && t.endsWith("'"));
  }
}
