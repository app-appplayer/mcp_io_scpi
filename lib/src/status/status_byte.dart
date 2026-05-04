/// IEEE 488.2 Status Byte Register (read by `*STB?`, also surfaced as
/// the GPIB status byte over SRQ).
///
/// ```
/// bit 7: OPER  Operation Status Summary
/// bit 6: RQS / MSS  Master Summary Status
/// bit 5: ESB  Event Summary Bit
/// bit 4: MAV  Message Available
/// bit 3: QUES Questionable Status Summary
/// bit 0..2: instrument-specific
/// ```
class StatusByte {
  const StatusByte(this.value);

  factory StatusByte.empty() => const StatusByte(0);

  final int value;

  bool get hasOperationSummary => (value & 0x80) != 0;
  bool get hasRequestService => (value & 0x40) != 0; // alias of MSS
  bool get hasMasterSummary => (value & 0x40) != 0;
  bool get hasEventSummary => (value & 0x20) != 0;
  bool get hasMessageAvailable => (value & 0x10) != 0;
  bool get hasQuestionableSummary => (value & 0x08) != 0;
}
