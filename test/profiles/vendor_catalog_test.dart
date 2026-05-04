import 'package:mcp_io_scpi/mcp_io_scpi.dart';
import 'package:test/test.dart';

void main() {
  group('Keysight InfiniiVision X', () {
    final p = ScpiVendorProfiles.keysightDsoX;

    test('TC-VC-K1 mandatory IEEE 488.2 commands present', () {
      expect(p.command(ScpiCommandKey.identify), '*IDN?');
      expect(p.command(ScpiCommandKey.reset), '*RST');
      expect(p.command(ScpiCommandKey.clearStatus), '*CLS');
      expect(p.command(ScpiCommandKey.operationComplete), '*OPC?');
    });

    test('TC-VC-K2 acquisition + waveform commands match Keysight syntax',
        () {
      expect(p.command(ScpiCommandKey.singleAcquire), ':SINGle');
      expect(p.command(ScpiCommandKey.runAcquire), ':RUN');
      expect(p.command(ScpiCommandKey.stopAcquire), ':STOP');
      expect(p.command(ScpiCommandKey.waveformData), ':WAVeform:DATA?');
      expect(p.command(ScpiCommandKey.waveformPreamble),
          ':WAVeform:PREamble?');
    });

    test('TC-VC-K3 channel scale set/get is parameterised', () {
      final set = p.commandWith(
        ScpiCommandKey.channelScaleSet,
        const {'channel': 1, 'scale': 0.1},
      );
      expect(set, ':CHANnel1:SCALe 0.1');
      final get = p.commandWith(
        ScpiCommandKey.channelScaleGet,
        const {'channel': 2},
      );
      expect(get, ':CHANnel2:SCALe?');
    });

    test('TC-VC-K4 trigger source picks CHANnel{n}', () {
      final s = p.commandWith(
        ScpiCommandKey.triggerSourceSet,
        const {'channel': 3},
      );
      expect(s, ':TRIGger:SOURce CHANnel3');
    });
  });

  group('Tektronix DPO/MSO', () {
    final p = ScpiVendorProfiles.tektronixDpo;

    test('TC-VC-T1 single acquisition uses STOPAfter SEQUENCE', () {
      expect(p.command(ScpiCommandKey.singleAcquire),
          'ACQuire:STOPAfter SEQuence;:ACQuire:STATE RUN');
      expect(p.command(ScpiCommandKey.stopAcquire), 'ACQuire:STATE STOP');
    });

    test('TC-VC-T2 waveform commands use CURVE? + WFMPRE?', () {
      expect(p.command(ScpiCommandKey.waveformData), 'CURVE?');
      expect(p.command(ScpiCommandKey.waveformPreamble), 'WFMPRE?');
    });

    test('TC-VC-T3 channel scale uses CH{n}:SCAle', () {
      final s = p.commandWith(
        ScpiCommandKey.channelScaleSet,
        const {'channel': 1, 'scale': 0.5},
      );
      expect(s, 'CH1:SCAle 0.5');
    });

    test('TC-VC-T4 trigger level uses TRIGger:A:LEVel', () {
      expect(
        p.commandWith(ScpiCommandKey.triggerLevelSet, const {'level': 1.2}),
        'TRIGger:A:LEVel 1.2',
      );
      expect(p.commandWith(ScpiCommandKey.triggerLevelGet, const {}),
          'TRIGger:A:LEVel?');
    });
  });

  group('Rohde & Schwarz RT-series', () {
    final p = ScpiVendorProfiles.rohdeSchwarzRt;

    test('TC-VC-R1 SINGle / RUN / STOP', () {
      expect(p.command(ScpiCommandKey.singleAcquire), 'SINGle');
      expect(p.command(ScpiCommandKey.runAcquire), 'RUN');
    });

    test('TC-VC-R2 channel scale uses CHANnel{n}:SCALe', () {
      final s = p.commandWith(
        ScpiCommandKey.channelScaleSet,
        const {'channel': 4, 'scale': 0.2},
      );
      expect(s, 'CHANnel4:SCALe 0.2');
    });
  });

  group('Yokogawa DLM/DL', () {
    final p = ScpiVendorProfiles.yokogawaDl;

    test('TC-VC-Y1 channel scale uses VOLTage:VDIV', () {
      final s = p.commandWith(
        ScpiCommandKey.channelScaleSet,
        const {'channel': 1, 'scale': 0.05},
      );
      expect(s, ':CHANnel1:VOLTage:VDIV 0.05');
    });
  });

  group('DMM profiles', () {
    test('TC-VC-D1 Keysight 34461A measure DC volts', () {
      expect(
        ScpiVendorProfiles.keysightDmm
            .command(ScpiCommandKey.measureVoltageDc),
        'MEASure:VOLTage:DC?',
      );
    });

    test('TC-VC-D2 Keithley DMM7510 uses leading colon', () {
      expect(
        ScpiVendorProfiles.keithleyDmm
            .command(ScpiCommandKey.measureCurrentDc),
        ':MEASure:CURRent:DC?',
      );
    });

    test('TC-VC-D3 configureRange parameterised', () {
      final s = ScpiVendorProfiles.keysightDmm.commandWith(
        ScpiCommandKey.configureRange,
        const {'range': 10},
      );
      expect(s, 'CONFigure:VOLTage:DC 10');
    });
  });

  group('fromIdn heuristic', () {
    test('TC-VC-IDN-001 Keysight DSO-X 2024A', () {
      final p = ScpiVendorProfiles.fromIdn(
        'KEYSIGHT TECHNOLOGIES,DSO-X 2024A,MY55014321,02.65',
      );
      expect(p?.vendor, 'Keysight');
      expect(p?.family, 'InfiniiVision X');
    });

    test('TC-VC-IDN-002 Keysight 34461A → DMM profile', () {
      final p = ScpiVendorProfiles.fromIdn(
        'Keysight Technologies,34461A,MY12345678,A.03.00',
      );
      expect(p?.family, '3446xA DMM');
    });

    test('TC-VC-IDN-003 Tektronix DPO4054 → Tektronix DPO/MSO', () {
      final p = ScpiVendorProfiles.fromIdn(
        'TEKTRONIX,DPO4054,C012345,CF:91.1CT FV:v2.27',
      );
      expect(p?.vendor, 'Tektronix');
    });

    test('TC-VC-IDN-004 Rohde & Schwarz RTM3004', () {
      final p = ScpiVendorProfiles.fromIdn(
        'Rohde&Schwarz,RTM3004,1335.8794K04/100123,1.502.1.1',
      );
      expect(p?.vendor, 'Rohde & Schwarz');
    });

    test('TC-VC-IDN-005 Yokogawa DLM3034', () {
      final p = ScpiVendorProfiles.fromIdn(
        'YOKOGAWA,DLM3034,12345,1.05',
      );
      expect(p?.vendor, 'Yokogawa');
    });

    test('TC-VC-IDN-006 Keithley DMM7510', () {
      final p = ScpiVendorProfiles.fromIdn(
        'KEITHLEY INSTRUMENTS,MODEL DMM7510,01234567,1.7.5b',
      );
      expect(p?.vendor, 'Keithley');
    });

    test('TC-VC-IDN-007 unknown vendor returns null', () {
      expect(ScpiVendorProfiles.fromIdn('Acme,Foo,123,1.0'), isNull);
    });
  });

  group('ScpiVendorProfile.copyWith', () {
    test('TC-VC-CP-001 override one command, keep the rest', () {
      final base = ScpiVendorProfiles.keysightDsoX;
      final custom = ScpiVendorProfile.copyWith(
        base,
        overrides: const {ScpiCommandKey.singleAcquire: ':MY:CUSTOM'},
      );
      expect(custom.command(ScpiCommandKey.singleAcquire), ':MY:CUSTOM');
      expect(custom.command(ScpiCommandKey.reset), '*RST');
      expect(
        custom.commandWith(
          ScpiCommandKey.channelScaleSet,
          const {'channel': 1, 'scale': 0.1},
        ),
        ':CHANnel1:SCALe 0.1',
      );
    });

    test('TC-VC-CP-002 keys() reports the union', () {
      final p = ScpiVendorProfiles.keysightDsoX;
      expect(p.keys, contains(ScpiCommandKey.identify));
      expect(p.keys, contains(ScpiCommandKey.channelScaleSet));
    });

    test('TC-VC-CP-003 has() reports membership across both maps', () {
      final p = ScpiVendorProfiles.keysightDsoX;
      expect(p.has(ScpiCommandKey.identify), isTrue);
      expect(p.has(ScpiCommandKey.channelScaleSet), isTrue);
      expect(p.has('not_a_key'), isFalse);
    });
  });
}
