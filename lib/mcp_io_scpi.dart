/// SCPI / IEEE 488.2 adapter for mcp_io.
library;

// Transport + adapter.
export 'src/scpi_adapter.dart';
export 'src/scpi_protocol.dart';
export 'src/scpi_transport.dart';
export 'src/telnet_scpi_transport.dart';

// IEEE 488.2 mandatory commands.
export 'src/protocol/ieee488.dart';

// Response parsers (NR1/2/3, Boolean, String, List, Definite/Indefinite block).
export 'src/parser/block_parser.dart';
export 'src/parser/boolean_parser.dart';
export 'src/parser/list_parser.dart';
export 'src/parser/nr_parser.dart';
export 'src/parser/response_parser.dart';
export 'src/parser/string_parser.dart';

// Status / SRQ / OPC / error queue.
export 'src/status/error_queue.dart';
export 'src/status/event_status_register.dart';
export 'src/status/opc_sync.dart';
export 'src/status/status_byte.dart';

// Subscribe (polling + waveform streaming).
export 'src/subscribe/measure_polling.dart';
export 'src/subscribe/waveform_stream.dart';

// Error mapping.
export 'src/mapping/scpi_status_to_ioerror.dart';

// Vendor profile catalog (Keysight / Tektronix / R&S / Yokogawa / Keithley).
export 'src/profiles/vendor_profile.dart';
export 'src/profiles/vendor_catalog.dart';
