# mcp_io_scpi

SCPI / IEEE 488.2 adapter for [`mcp_io`](https://pub.dev/packages/mcp_io) —
oscilloscopes, DMMs, signal generators and any other test instrument
that speaks SCPI over a byte transport.

## Capability matrix

| Area | Support |
|---|---|
| Transport | TCP raw (5024), Telnet (5025), VXI-11 (`Vxi11ScpiTransport`), pluggable `ScpiTransport` (USB-TMC via integrator) |
| IEEE 488.2 mandatory | `*IDN?`, `*RST`, `*CLS`, `*OPC[?]`, `*WAI`, `*SRE[?]`, `*STB?`, `*ESE[?]`, `*ESR?`, `*TST?` |
| Response parsers | NR1 / NR2 / NR3 numeric, boolean, string, comma list, IEEE 488.2 definite-length binary block (`#<n><len>`), indefinite block |
| Status | Status Byte (STB), Event Status Register (ESR), `*OPC?` sync, SCPI error queue (`:SYST:ERR?`) |
| Subscribe | Building blocks `MeasurePolling` and `WaveformStream`; `ScpiAdapter.subscribe` itself is not implemented |
| Terminator | `terminator` of the transport (default `\n`) |
| Vendor catalog | Keysight DSO-X / DMM, Tektronix DPO/MSO, Rohde & Schwarz RT, Yokogawa DLM/DL, Keithley DMM |

## Quick start

```dart
import 'package:mcp_bundle/mcp_bundle.dart';
import 'package:mcp_io_scpi/mcp_io_scpi.dart';

Future<void> main() async {
  // Use any ScpiTransport — `InMemoryScpiTransport` for tests, a TCP
  // transport for production hardware.
  final transport = InMemoryScpiTransport((cmd) {
    if (cmd == '*IDN?') return 'Acme,DSO,SN001,1.0';
    return null;
  });
  final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
  await adapter.connect();

  final r = await adapter.execute(const Command(
    action: 'scope.identify', target: '',
  ));
  // r.result: manufacturer, model, serial, firmware
}
```

## Vendor profiles

Pre-built command catalogs decouple application-level intent (a
*command key*, e.g. `singleAcquire`, `channelScaleSet`) from the
vendor-specific SCPI line:

```dart
import 'package:mcp_io_scpi/mcp_io_scpi.dart';

Future<void> pickProfile(ScpiTransport transport) async {
  // 1) Auto-pick a profile from `*IDN?`.
  final idn = await Ieee488(transport).identify();
  final profile = ScpiVendorProfiles.fromIdn(
    '${idn.manufacturer},${idn.model},${idn.serial}',
  )!;

  // 2) Issue commands by stable key — no vendor branching at the call
  // site.
  await transport.send(profile.command(ScpiCommandKey.singleAcquire)!);
  await transport.send(
    profile.commandWith(
      ScpiCommandKey.channelScaleSet, {'channel': 1, 'scale': 0.1},
    )!,
  );
}
```

`ScpiAdapter` does not apply a profile itself: the caller sends the profile's lines (through the transport, `args['command']` or `scope.run_recipe`). Profiles can be cloned and tweaked with
`ScpiVendorProfile.copyWith(base, overrides: {...})`.

## Capabilities exposed via `execute`

`scope.identify` · `scope.reset` · `scope.clear` · `scope.measure` ·
`scope.acquire` · `scope.set_trigger` · `scope.set_channel` ·
`scope.read_waveform` · `scope.run_recipe`.

## Learn more

- **Samples** — runnable examples: [github.com/makemind-academy](https://github.com/makemind-academy)
- **Lessons** — step-by-step courses: [academy.makemind.dev](https://academy.makemind.dev)
- **Magazine** — articles and case studies: [makemind.dev](https://makemind.dev)

## License

MIT — see [LICENSE](LICENSE).
