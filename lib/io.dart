/// `dart:io`-only additions for `mcp_io_scpi`.
///
/// Importing the main library keeps the package web-safe (`ScpiAdapter`
/// + `InMemoryScpiTransport` only). Importing this `io` library opts
/// in to TCP-based instrument transports — VXI-11 RPC today, raw
/// TCP/Telnet additions land here in future phases.
library;

export 'src/vxi11/xdr.dart';
export 'src/vxi11/oncrpc.dart';
export 'src/vxi11/vxi11_procedures.dart';
export 'src/vxi11/vxi11_transport.dart';
