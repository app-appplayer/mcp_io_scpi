# MCP IO SCPI

SCPI (Standard Commands for Programmable Instruments) adapter for [`mcp_io`](https://pub.dev/packages/mcp_io). Text command/response protocol over TCP.

```dart
import 'package:mcp_io_scpi/mcp_io_scpi.dart';

final adapter = ScpiIoAdapter(ScpiTcpTransport(host: 'instrument.local', port: 5025));
registry.register('scope', adapter);
```

## License

MIT — see [LICENSE](LICENSE).
