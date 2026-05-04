/// Vendor-specific SCPI command catalog.
///
/// Most operations on test instruments are conceptually identical
/// across vendors — `identify`, `reset`, `single trigger`, `read
/// waveform`, `set channel scale`, etc. — but the actual SCPI
/// command string differs subtly (`*RST` is universal but
/// `:SINGle` vs `:ACQuire:STATE STOP` are not).
///
/// `ScpiVendorProfile` decouples application-level intent (the
/// **command key**) from the wire-level command string. The catalog
/// in this file ships sensible defaults for the most common
/// instrument families; consumers may build their own profile or
/// override individual commands by copying one of the bundled
/// profiles and tweaking entries.
library;

/// Stable vocabulary of command keys recognised across profiles.
///
/// Profiles do not have to support every key — a missing key returns
/// `null`. Higher-level code is expected to feature-detect.
class ScpiCommandKey {
  /// IEEE 488.2 mandatory commands (universal across SCPI instruments
  /// — included here so consumers can route everything through one
  /// surface even when they don't want vendor-specific overrides).
  static const String identify = 'identify'; // *IDN?
  static const String reset = 'reset'; // *RST
  static const String clearStatus = 'clear_status'; // *CLS
  static const String operationComplete = 'op_complete'; // *OPC?
  static const String selfTest = 'self_test'; // *TST?

  // Acquisition control.
  static const String singleAcquire = 'single_acquire';
  static const String runAcquire = 'run_acquire';
  static const String stopAcquire = 'stop_acquire';

  // Waveform retrieval.
  static const String waveformData = 'waveform_data';
  static const String waveformPreamble = 'waveform_preamble';

  // Channel control (parameterised — see [ScpiVendorProfile.commandWith]).
  static const String channelScaleSet = 'channel_scale_set';
  static const String channelScaleGet = 'channel_scale_get';
  static const String channelOffsetSet = 'channel_offset_set';
  static const String channelOffsetGet = 'channel_offset_get';

  // Trigger control.
  static const String triggerLevelSet = 'trigger_level_set';
  static const String triggerLevelGet = 'trigger_level_get';
  static const String triggerSourceSet = 'trigger_source_set';

  // DMM operations.
  static const String measureVoltageDc = 'measure_voltage_dc';
  static const String measureVoltageAc = 'measure_voltage_ac';
  static const String measureCurrentDc = 'measure_current_dc';
  static const String measureCurrentAc = 'measure_current_ac';
  static const String measureResistance = 'measure_resistance';
  static const String configureRange = 'configure_range';
}

/// Pluggable, vendor-specific catalog.
class ScpiVendorProfile {
  final String vendor;
  final String family;

  /// Parameter-less commands: key → SCPI line.
  final Map<String, String> _commands;

  /// Parameterised commands: key → builder taking the named arg map.
  final Map<String, String Function(Map<String, Object?> args)> _builders;

  const ScpiVendorProfile({
    required this.vendor,
    required this.family,
    Map<String, String> commands = const {},
    Map<String, String Function(Map<String, Object?> args)> builders =
        const {},
  })  : _commands = commands,
        _builders = builders;

  /// Lookup a parameter-less SCPI command. Returns `null` when the
  /// profile does not define one for [key].
  String? command(String key) => _commands[key];

  /// Build a parameterised SCPI command. Returns `null` when [key]
  /// is unknown to this profile.
  String? commandWith(String key, Map<String, Object?> args) {
    final fn = _builders[key];
    return fn?.call(args);
  }

  /// True when the profile defines a command for [key] (param or not).
  bool has(String key) =>
      _commands.containsKey(key) || _builders.containsKey(key);

  /// All known keys.
  Set<String> get keys => {..._commands.keys, ..._builders.keys};

  /// Returns a new profile that copies [base] and merges in
  /// [overrides] / [overrideBuilders] (latter wins on collisions).
  factory ScpiVendorProfile.copyWith(
    ScpiVendorProfile base, {
    String? vendor,
    String? family,
    Map<String, String> overrides = const {},
    Map<String, String Function(Map<String, Object?> args)>
        overrideBuilders = const {},
  }) {
    return ScpiVendorProfile(
      vendor: vendor ?? base.vendor,
      family: family ?? base.family,
      commands: {...base._commands, ...overrides},
      builders: {...base._builders, ...overrideBuilders},
    );
  }
}
