import 'package:mcp_io_scpi/mcp_io_scpi.dart';
import 'package:test/test.dart';

void main() {
  group('StatusByte', () {
    test('TC-STB-001 bit decoding', () {
      // 0xB0 = 1011_0000 → OPER (bit 7) + ESB (bit 5) + MAV (bit 4)
      const stb = StatusByte(0xB0);
      expect(stb.hasOperationSummary, isTrue);
      expect(stb.hasMasterSummary, isFalse);
      expect(stb.hasEventSummary, isTrue);
      expect(stb.hasMessageAvailable, isTrue);
      expect(stb.hasQuestionableSummary, isFalse);
    });

    test('TC-STB-001b RQS + ESB only', () {
      // 0x60 = 0110_0000 → RQS (bit 6) + ESB (bit 5)
      const stb = StatusByte(0x60);
      expect(stb.hasMasterSummary, isTrue);
      expect(stb.hasRequestService, isTrue);
      expect(stb.hasEventSummary, isTrue);
      expect(stb.hasOperationSummary, isFalse);
    });

    test('TC-STB-002 empty byte', () {
      const stb = StatusByte(0);
      expect(stb.hasOperationSummary, isFalse);
      expect(stb.hasMessageAvailable, isFalse);
    });
  });

  group('EventStatusRegister', () {
    test('TC-ESR-001 OPC bit', () {
      const esr = EventStatusRegister(0x01);
      expect(esr.operationComplete, isTrue);
      expect(esr.hasError, isFalse);
    });

    test('TC-ESR-002 CME error', () {
      const esr = EventStatusRegister(0x20);
      expect(esr.commandError, isTrue);
      expect(esr.hasError, isTrue);
    });

    test('TC-ESR-003 multiple bits', () {
      // 0x3C = 0011_1100 → CME + EXE + DDE + QYE
      const esr = EventStatusRegister(0x3C);
      expect(esr.commandError, isTrue);
      expect(esr.executionError, isTrue);
      expect(esr.deviceDependentError, isTrue);
      expect(esr.queryError, isTrue);
      expect(esr.hasError, isTrue);
    });
  });

  group('ScpiErrorEntry', () {
    test('TC-ERR-001 ok entry', () {
      final e = ScpiErrorEntry.parse('0,"No error"');
      expect(e.code, 0);
      expect(e.message, 'No error');
      expect(e.isOk, isTrue);
    });

    test('TC-ERR-002 standard negative error', () {
      final e = ScpiErrorEntry.parse('-101,"Invalid character"');
      expect(e.code, -101);
      expect(e.message, 'Invalid character');
      expect(e.isStandardError, isTrue);
    });

    test('TC-ERR-003 vendor positive warning', () {
      final e = ScpiErrorEntry.parse('+1,"Warning: low battery"');
      expect(e.code, 1);
      expect(e.message, 'Warning: low battery');
      expect(e.isStandardError, isFalse);
    });

    test('TC-ERR-004 message with comma preserved', () {
      final e = ScpiErrorEntry.parse('-200,"Execution error, parameter out of range"');
      expect(e.code, -200);
      expect(e.message, contains('parameter out of range'));
    });

    test('TC-ERR-005 invalid format throws', () {
      expect(
        () => ScpiErrorEntry.parse('garbage'),
        throwsFormatException,
      );
    });
  });

  group('ScpiStatusToIoError', () {
    test('TC-MAP-001 -100 range → command_error', () {
      final err = ScpiStatusToIoError.fromScpiCode(-101, 'Invalid character');
      expect(err.code, 'protocol.command_error');
      expect(err.message, contains('-101'));
    });

    test('TC-MAP-002 -200 range → execution_error', () {
      final err = ScpiStatusToIoError.fromScpiCode(-222, 'Data out of range');
      expect(err.code, 'protocol.execution_error');
    });

    test('TC-MAP-003 -300 range → device.error', () {
      final err = ScpiStatusToIoError.fromScpiCode(-310, 'System error');
      expect(err.code, 'device.error');
    });

    test('TC-MAP-004 -400 range → query_error', () {
      final err = ScpiStatusToIoError.fromScpiCode(-410, 'Query INTERRUPTED');
      expect(err.code, 'protocol.query_error');
    });

    test('TC-MAP-005 positive → device.warning', () {
      final err = ScpiStatusToIoError.fromScpiCode(7, 'Vendor warning');
      expect(err.code, 'device.warning');
    });
  });
}
