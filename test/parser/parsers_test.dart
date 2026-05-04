import 'dart:typed_data';

import 'package:mcp_io_scpi/mcp_io_scpi.dart';
import 'package:test/test.dart';

void main() {
  group('NumericParser', () {
    test('TC-NR-001 NR1 valid', () {
      expect(NumericParser.parseNR1('42'), 42);
      expect(NumericParser.parseNR1('-17'), -17);
      expect(NumericParser.parseNR1('+1'), 1);
    });

    test('TC-NR-002 NR1 invalid throws', () {
      expect(() => NumericParser.parseNR1('1.5'), throwsFormatException);
      expect(() => NumericParser.parseNR1('1e3'), throwsFormatException);
      expect(() => NumericParser.parseNR1('abc'), throwsFormatException);
    });

    test('TC-NR-003 NR2 valid', () {
      expect(NumericParser.parseNR2('1.23'), closeTo(1.23, 1e-9));
      expect(NumericParser.parseNR2('-0.5'), closeTo(-0.5, 1e-9));
    });

    test('TC-NR-004 NR3 valid', () {
      expect(NumericParser.parseNR3('1.5e3'), closeTo(1500.0, 1e-6));
      expect(NumericParser.parseNR3('-2E-3'), closeTo(-0.002, 1e-9));
    });

    test('TC-NR-010 parseAuto picks tightest', () {
      expect(NumericParser.parseAuto('42'), 42);
      expect(NumericParser.parseAuto('1.5'), closeTo(1.5, 1e-9));
      expect(NumericParser.parseAuto('-2.0e2'), closeTo(-200.0, 1e-9));
    });

    test('TC-NR-011 isNumeric', () {
      expect(NumericParser.isNumeric('42'), isTrue);
      expect(NumericParser.isNumeric('1.5'), isTrue);
      expect(NumericParser.isNumeric('1e3'), isTrue);
      expect(NumericParser.isNumeric('abc'), isFalse);
    });
  });

  group('BooleanParser', () {
    test('TC-BOOL-001 standard literals', () {
      expect(BooleanParser.parse('1'), isTrue);
      expect(BooleanParser.parse('0'), isFalse);
      expect(BooleanParser.parse('ON'), isTrue);
      expect(BooleanParser.parse('OFF'), isFalse);
      expect(BooleanParser.parse('TRUE'), isTrue);
      expect(BooleanParser.parse('FALSE'), isFalse);
    });

    test('TC-BOOL-002 case insensitive', () {
      expect(BooleanParser.parse('on'), isTrue);
      expect(BooleanParser.parse('Off'), isFalse);
    });

    test('TC-BOOL-003 invalid throws', () {
      expect(() => BooleanParser.parse('maybe'), throwsFormatException);
    });
  });

  group('StringParser', () {
    test('TC-STR-001 strip outer double quotes', () {
      expect(StringParser.parse('"hello"'), 'hello');
    });

    test('TC-STR-002 unescape doubled quotes', () {
      expect(StringParser.parse('"foo""bar"'), 'foo"bar');
    });

    test('TC-STR-003 single quoted', () {
      expect(StringParser.parse("'world'"), 'world');
    });

    test('TC-STR-004 unquoted returned trimmed', () {
      expect(StringParser.parse('  bare  '), 'bare');
    });
  });

  group('ListParser', () {
    test('TC-LIST-001 split commas', () {
      expect(ListParser.split('a,b,c'), ['a', 'b', 'c']);
    });

    test('TC-LIST-002 numeric list', () {
      expect(ListParser.parseNumeric('1,2.5,-3'), [1, 2.5, -3]);
    });

    test('TC-LIST-003 mixed types via transform', () {
      expect(
        ListParser.parseEach('ON,OFF,ON', BooleanParser.parse),
        [true, false, true],
      );
    });
  });

  group('BlockParser - definite', () {
    test('TC-BLK-001 #18<8 bytes>', () {
      // #1 8 <8 bytes>
      final bytes = <int>[
        0x23, // '#'
        0x31, // '1'
        0x38, // '8'
        1, 2, 3, 4, 5, 6, 7, 8,
      ];
      final res = BlockParser.parseDefinite(bytes);
      expect(res.block.indefinite, isFalse);
      expect(res.block.length, 8);
      expect(res.block.data, equals(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8])));
      expect(res.next, 11);
    });

    test('TC-BLK-002 large length 8-digit', () {
      // #800000010<10 bytes>
      final bytes = <int>[0x23, 0x38];
      bytes.addAll('00000010'.codeUnits);
      bytes.addAll(List<int>.filled(10, 0xAB));
      final res = BlockParser.parseDefinite(bytes);
      expect(res.block.length, 10);
    });

    test('TC-BLK-003 invalid digit count throws', () {
      final bytes = <int>[0x23, 0x30, 0x31, 0x00]; // #0... is indefinite
      // parseDefinite expects digit 1..9, '0' is treated as 0 → invalid.
      expect(() => BlockParser.parseDefinite(bytes), throwsA(isA<BlockParserError>()));
    });

    test('TC-BLK-004 truncated length throws', () {
      // n=2 but only 1 length char available
      final bytes = <int>[0x23, 0x32, 0x31];
      expect(() => BlockParser.parseDefinite(bytes), throwsA(isA<BlockParserError>()));
    });

    test('TC-BLK-005 declared length exceeds available', () {
      // #14<2 bytes only>
      final bytes = <int>[0x23, 0x31, 0x34, 1, 2];
      expect(() => BlockParser.parseDefinite(bytes), throwsA(isA<BlockParserError>()));
    });
  });

  group('BlockParser - indefinite', () {
    test('TC-BLK-010 #0<bytes>\\n', () {
      final bytes = <int>[0x23, 0x30, 1, 2, 3, 0x0A];
      final block = BlockParser.parseIndefinite(bytes);
      expect(block.indefinite, isTrue);
      expect(block.data, equals(Uint8List.fromList([1, 2, 3])));
    });
  });

  group('BlockParser - parseAuto', () {
    test('TC-BLK-020 picks definite', () {
      final bytes = <int>[0x23, 0x31, 0x32, 1, 2];
      final block = BlockParser.parseAuto(bytes);
      expect(block.indefinite, isFalse);
      expect(block.length, 2);
    });

    test('TC-BLK-021 picks indefinite when #0', () {
      final bytes = <int>[0x23, 0x30, 9, 8, 7, 0x0A];
      final block = BlockParser.parseAuto(bytes);
      expect(block.indefinite, isTrue);
    });
  });

  group('ResponseParser - parseAuto', () {
    test('TC-RP-001 quoted string', () {
      expect(ResponseParser.parseAuto('"hi"'), 'hi');
    });

    test('TC-RP-002 numeric', () {
      expect(ResponseParser.parseAuto('42'), 42);
      expect(ResponseParser.parseAuto('1.5'), closeTo(1.5, 1e-9));
    });

    test('TC-RP-003 boolean literal', () {
      expect(ResponseParser.parseAuto('ON'), isTrue);
    });

    test('TC-RP-004 numeric comma list', () {
      expect(ResponseParser.parseAuto('1,2,3'), [1, 2, 3]);
    });

    test('TC-RP-005 fallback to raw string', () {
      expect(ResponseParser.parseAuto('SOMETHING-ELSE'), 'SOMETHING-ELSE');
    });
  });
}
