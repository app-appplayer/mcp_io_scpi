import 'package:mcp_io_scpi/src/scpi_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('isScpiQuery', () {
    test('query header is detected even with parameter suffix', () {
      expect(isScpiQuery('*IDN?'), isTrue);
      expect(isScpiQuery(':MEAS:VPP?'), isTrue);
      expect(isScpiQuery(':MEAS:VPP? (@1)'), isTrue,
        reason: 'header ":MEAS:VPP?" ends with ? before the parameter list');
    });

    test('trimmed trailing whitespace still matches', () {
      expect(isScpiQuery('*IDN?   '), isTrue);
      expect(isScpiQuery('*IDN?\n'), isTrue);
    });

    test('plain set-commands are not queries', () {
      expect(isScpiQuery(':CHANnel1:DISPlay ON'), isFalse);
      expect(isScpiQuery('*RST'), isFalse);
    });
  });

  group('parseScpiResponse', () {
    test('integer literal', () {
      expect(parseScpiResponse('42'), 42);
      expect(parseScpiResponse('-17'), -17);
      expect(parseScpiResponse('+3'), 3);
    });

    test('float literal', () {
      expect(parseScpiResponse('1.23'), 1.23);
      expect(parseScpiResponse('1.2E3'), 1200.0);
    });

    test('special floats — INF / -INF / NAN', () {
      expect(parseScpiResponse('INF'), double.infinity);
      expect(parseScpiResponse('+INF'), double.infinity);
      expect(parseScpiResponse('-INF'), double.negativeInfinity);
      expect((parseScpiResponse('NAN') as double).isNaN, isTrue);
    });

    test('enumerated booleans', () {
      expect(parseScpiResponse('ON'), true);
      expect(parseScpiResponse('OFF'), false);
      expect(parseScpiResponse('Yes'), true);
      expect(parseScpiResponse('no'), false);
    });

    test('quoted string — quotes stripped, content preserved', () {
      expect(parseScpiResponse('"hello, world"'), 'hello, world');
      expect(parseScpiResponse("'other'"), 'other');
    });

    test('unparseable text falls back to raw string', () {
      expect(parseScpiResponse('AGILENT TECHNOLOGIES'), 'AGILENT TECHNOLOGIES');
    });

    test('empty input returns empty string', () {
      expect(parseScpiResponse(''), '');
      expect(parseScpiResponse('   '), '');
    });
  });

  group('splitScpiHeader', () {
    test('single root + subcommands', () {
      expect(splitScpiHeader(':MEAS:VPP?'),
        [':MEAS', ':VPP?']);
    });

    test('leading part without colon stays intact', () {
      expect(splitScpiHeader('*IDN?'), ['*IDN?']);
    });
  });
}
