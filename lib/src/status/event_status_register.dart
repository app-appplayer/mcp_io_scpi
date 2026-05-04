/// IEEE 488.2 Event Status Register (read by `*ESR?`, read-and-clear).
///
/// ```
/// bit 7: PON  Power On
/// bit 6: URQ  User Request
/// bit 5: CME  Command Error      ← invalid SCPI command
/// bit 4: EXE  Execution Error    ← parsed but not executable
/// bit 3: DDE  Device Dependent Error
/// bit 2: QYE  Query Error        ← no response when expected
/// bit 1: RQC  Request Control
/// bit 0: OPC  Operation Complete
/// ```
class EventStatusRegister {
  const EventStatusRegister(this.value);

  factory EventStatusRegister.empty() => const EventStatusRegister(0);

  final int value;

  bool get powerOn => (value & 0x80) != 0;
  bool get userRequest => (value & 0x40) != 0;
  bool get commandError => (value & 0x20) != 0;
  bool get executionError => (value & 0x10) != 0;
  bool get deviceDependentError => (value & 0x08) != 0;
  bool get queryError => (value & 0x04) != 0;
  bool get requestControl => (value & 0x02) != 0;
  bool get operationComplete => (value & 0x01) != 0;

  /// True when any error bit (CME/EXE/DDE/QYE) is set. The instrument
  /// then has at least one entry in `:SYST:ERR?` queue.
  bool get hasError =>
      commandError ||
      executionError ||
      deviceDependentError ||
      queryError;
}
