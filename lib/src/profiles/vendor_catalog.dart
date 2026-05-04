/// Pre-built [ScpiVendorProfile]s for the most common test instruments.
///
/// All profiles use IEEE 488.2 mandatory commands directly when
/// applicable (`*IDN?`, `*RST`, `*CLS`, `*OPC?`, `*TST?`) — those
/// are universal. Vendor-specific entries cover the SCPI subsystem
/// commands that diverge between manufacturers.
///
/// Models cited per family are spot-checks — the command surface is
/// stable across the named family but the integrator should always
/// verify against the specific firmware revision.
library;

import 'vendor_profile.dart';

/// Catalog accessor — `ScpiVendorProfiles.keysightDsoX()` etc.
class ScpiVendorProfiles {
  ScpiVendorProfiles._();

  // === Oscilloscopes ===

  /// Keysight (Agilent) InfiniiVision X-series — DSO-X 1000/2000/3000/4000.
  static final ScpiVendorProfile keysightDsoX = ScpiVendorProfile(
    vendor: 'Keysight',
    family: 'InfiniiVision X',
    commands: {
      ScpiCommandKey.identify: '*IDN?',
      ScpiCommandKey.reset: '*RST',
      ScpiCommandKey.clearStatus: '*CLS',
      ScpiCommandKey.operationComplete: '*OPC?',
      ScpiCommandKey.selfTest: '*TST?',
      ScpiCommandKey.singleAcquire: ':SINGle',
      ScpiCommandKey.runAcquire: ':RUN',
      ScpiCommandKey.stopAcquire: ':STOP',
      ScpiCommandKey.waveformData: ':WAVeform:DATA?',
      ScpiCommandKey.waveformPreamble: ':WAVeform:PREamble?',
    },
    builders: {
      ScpiCommandKey.channelScaleSet: (args) {
        final ch = args['channel'] as int;
        final scale = args['scale'] as num;
        return ':CHANnel$ch:SCALe $scale';
      },
      ScpiCommandKey.channelScaleGet: (args) =>
          ':CHANnel${args['channel']}:SCALe?',
      ScpiCommandKey.channelOffsetSet: (args) =>
          ':CHANnel${args['channel']}:OFFSet ${args['offset']}',
      ScpiCommandKey.channelOffsetGet: (args) =>
          ':CHANnel${args['channel']}:OFFSet?',
      ScpiCommandKey.triggerLevelSet: (args) =>
          ':TRIGger:LEVel ${args['level']}',
      ScpiCommandKey.triggerLevelGet: (_) => ':TRIGger:LEVel?',
      ScpiCommandKey.triggerSourceSet: (args) =>
          ':TRIGger:SOURce CHANnel${args['channel']}',
    },
  );

  /// Tektronix DPO/MSO 2000/3000/4000/5/6 series.
  static final ScpiVendorProfile tektronixDpo = ScpiVendorProfile(
    vendor: 'Tektronix',
    family: 'DPO/MSO',
    commands: {
      ScpiCommandKey.identify: '*IDN?',
      ScpiCommandKey.reset: '*RST',
      ScpiCommandKey.clearStatus: '*CLS',
      ScpiCommandKey.operationComplete: '*OPC?',
      ScpiCommandKey.selfTest: '*TST?',
      // Tek uses ACQUIRE:STOPAfter SEQUENCE + RUN for single-shot.
      ScpiCommandKey.singleAcquire: 'ACQuire:STOPAfter SEQuence;:ACQuire:STATE RUN',
      ScpiCommandKey.runAcquire: 'ACQuire:STATE RUN',
      ScpiCommandKey.stopAcquire: 'ACQuire:STATE STOP',
      ScpiCommandKey.waveformData: 'CURVE?',
      ScpiCommandKey.waveformPreamble: 'WFMPRE?',
    },
    builders: {
      ScpiCommandKey.channelScaleSet: (args) =>
          'CH${args['channel']}:SCAle ${args['scale']}',
      ScpiCommandKey.channelScaleGet: (args) => 'CH${args['channel']}:SCAle?',
      ScpiCommandKey.channelOffsetSet: (args) =>
          'CH${args['channel']}:OFFSet ${args['offset']}',
      ScpiCommandKey.channelOffsetGet: (args) =>
          'CH${args['channel']}:OFFSet?',
      ScpiCommandKey.triggerLevelSet: (args) =>
          'TRIGger:A:LEVel ${args['level']}',
      ScpiCommandKey.triggerLevelGet: (_) => 'TRIGger:A:LEVel?',
      ScpiCommandKey.triggerSourceSet: (args) =>
          'TRIGger:A:EDGE:SOURce CH${args['channel']}',
    },
  );

  /// Rohde & Schwarz RTM/RTB/RTO scopes.
  static final ScpiVendorProfile rohdeSchwarzRt = ScpiVendorProfile(
    vendor: 'Rohde & Schwarz',
    family: 'RTM/RTB/RTO',
    commands: {
      ScpiCommandKey.identify: '*IDN?',
      ScpiCommandKey.reset: '*RST',
      ScpiCommandKey.clearStatus: '*CLS',
      ScpiCommandKey.operationComplete: '*OPC?',
      ScpiCommandKey.singleAcquire: 'SINGle',
      ScpiCommandKey.runAcquire: 'RUN',
      ScpiCommandKey.stopAcquire: 'STOP',
      ScpiCommandKey.waveformData: 'CHANnel1:DATA?',
      ScpiCommandKey.waveformPreamble: 'CHANnel1:DATA:HEADer?',
    },
    builders: {
      ScpiCommandKey.channelScaleSet: (args) =>
          'CHANnel${args['channel']}:SCALe ${args['scale']}',
      ScpiCommandKey.channelScaleGet: (args) =>
          'CHANnel${args['channel']}:SCALe?',
      ScpiCommandKey.channelOffsetSet: (args) =>
          'CHANnel${args['channel']}:OFFSet ${args['offset']}',
      ScpiCommandKey.channelOffsetGet: (args) =>
          'CHANnel${args['channel']}:OFFSet?',
      ScpiCommandKey.triggerLevelSet: (args) =>
          'TRIGger:A:LEVel ${args['level']}',
      ScpiCommandKey.triggerLevelGet: (_) => 'TRIGger:A:LEVel?',
      ScpiCommandKey.triggerSourceSet: (args) =>
          'TRIGger:A:SOURce CH${args['channel']}',
    },
  );

  /// Yokogawa DLM/DL series (DLM2000/DLM3000, DL850).
  static final ScpiVendorProfile yokogawaDl = ScpiVendorProfile(
    vendor: 'Yokogawa',
    family: 'DLM/DL',
    commands: {
      ScpiCommandKey.identify: '*IDN?',
      ScpiCommandKey.reset: '*RST',
      ScpiCommandKey.clearStatus: '*CLS',
      ScpiCommandKey.operationComplete: '*OPC?',
      ScpiCommandKey.singleAcquire: ':STARt',
      ScpiCommandKey.runAcquire: ':STARt',
      ScpiCommandKey.stopAcquire: ':STOP',
      ScpiCommandKey.waveformData: ':WAVeform:SEND?',
    },
    builders: {
      ScpiCommandKey.channelScaleSet: (args) =>
          ':CHANnel${args['channel']}:VOLTage:VDIV ${args['scale']}',
      ScpiCommandKey.channelScaleGet: (args) =>
          ':CHANnel${args['channel']}:VOLTage:VDIV?',
      ScpiCommandKey.triggerLevelSet: (args) =>
          ':TRIGger:LEVel ${args['level']}',
      ScpiCommandKey.triggerLevelGet: (_) => ':TRIGger:LEVel?',
    },
  );

  // === Digital multimeters ===

  /// Keysight 34461A / 34465A / 34470A digital multimeters.
  static final ScpiVendorProfile keysightDmm = ScpiVendorProfile(
    vendor: 'Keysight',
    family: '3446xA DMM',
    commands: {
      ScpiCommandKey.identify: '*IDN?',
      ScpiCommandKey.reset: '*RST',
      ScpiCommandKey.clearStatus: '*CLS',
      ScpiCommandKey.operationComplete: '*OPC?',
      ScpiCommandKey.measureVoltageDc: 'MEASure:VOLTage:DC?',
      ScpiCommandKey.measureVoltageAc: 'MEASure:VOLTage:AC?',
      ScpiCommandKey.measureCurrentDc: 'MEASure:CURRent:DC?',
      ScpiCommandKey.measureCurrentAc: 'MEASure:CURRent:AC?',
      ScpiCommandKey.measureResistance: 'MEASure:RESistance?',
    },
    builders: {
      ScpiCommandKey.configureRange: (args) =>
          'CONFigure:VOLTage:DC ${args['range']}',
    },
  );

  /// Keithley DMM7510 / Model 2110 / 2000-series.
  static final ScpiVendorProfile keithleyDmm = ScpiVendorProfile(
    vendor: 'Keithley',
    family: 'DMM 7510 / 2110 / 2000',
    commands: {
      ScpiCommandKey.identify: '*IDN?',
      ScpiCommandKey.reset: '*RST',
      ScpiCommandKey.clearStatus: '*CLS',
      ScpiCommandKey.operationComplete: '*OPC?',
      ScpiCommandKey.measureVoltageDc: ':MEASure:VOLTage:DC?',
      ScpiCommandKey.measureVoltageAc: ':MEASure:VOLTage:AC?',
      ScpiCommandKey.measureCurrentDc: ':MEASure:CURRent:DC?',
      ScpiCommandKey.measureCurrentAc: ':MEASure:CURRent:AC?',
      ScpiCommandKey.measureResistance: ':MEASure:RESistance?',
    },
    builders: {
      ScpiCommandKey.configureRange: (args) =>
          ':SENSe:VOLTage:DC:RANGe ${args['range']}',
    },
  );

  /// Heuristic — pick a profile from a `*IDN?` response prefix.
  /// Falls back to `null` when no rule matches.
  static ScpiVendorProfile? fromIdn(String idnResponse) {
    final s = idnResponse.toUpperCase();
    if (s.startsWith('KEYSIGHT') || s.startsWith('AGILENT') || s.startsWith('HEWLETT')) {
      // Heuristic: "DSO-X" / "MSO-X" → scope; "3446" → DMM.
      if (s.contains('DSO-X') || s.contains('MSO-X') ||
          s.contains('INFINIIVISION')) {
        return keysightDsoX;
      }
      if (s.contains('3446') || s.contains('34461') ||
          s.contains('34465') || s.contains('34470')) {
        return keysightDmm;
      }
      return keysightDsoX; // best-effort
    }
    if (s.startsWith('TEKTRONIX')) return tektronixDpo;
    if (s.contains('ROHDE') || s.contains('R&S')) return rohdeSchwarzRt;
    if (s.startsWith('YOKOGAWA')) return yokogawaDl;
    if (s.startsWith('KEITHLEY')) return keithleyDmm;
    return null;
  }
}
