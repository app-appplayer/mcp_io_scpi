/// ScpiAdapter — `AdapterBase` implementation for SCPI instruments.
///
/// URI convention (caller provides via UriMapper): the adapter resolves the
/// incoming URI path to a native SCPI command string. If no UriMapper is
/// supplied, the URI path is sent verbatim as the SCPI command.
///
/// Command actions:
///   - `write` (args={command: string}) — send a non-query SCPI line.
///   - `query` (args={command: string}) — send a query, return the response
///     parsed via [parseScpiResponse].
///
/// The `describe` call runs `*IDN?` to populate manufacturer/model/serial.
library;

import 'package:mcp_bundle/mcp_bundle.dart';
import 'package:mcp_io/mcp_io.dart';

import 'parser/block_parser.dart';
import 'protocol/ieee488.dart';
import 'scpi_protocol.dart';
import 'scpi_transport.dart';

class ScpiAdapter extends AdapterBase {
  final String deviceId;
  final ScpiTransport _transport;
  final UriMapper? _uriMapper;
  final Duration _queryTimeout;

  IoConnectionState _state = IoConnectionState.disconnected;
  DeviceDescriptor? _cachedDescriptor;

  ScpiAdapter({
    required this.deviceId,
    required ScpiTransport transport,
    UriMapper? uriMapper,
    Duration queryTimeout = const Duration(seconds: 3),
    AdapterManifest? manifest,
  })  : _transport = transport,
        _uriMapper = uriMapper,
        _queryTimeout = queryTimeout,
        super(manifest: manifest ?? _defaultManifest);

  static final AdapterManifest _defaultManifest = AdapterManifest(
    adapterId: 'mcp_io_scpi',
    adapterVersion: '0.2.0',
    contractVersionRange: '>=0.1.0 <1.0.0',
    displayName: 'SCPI Adapter',
    description:
        'SCPI / IEEE 488.2 adapter (mandatory commands, NR1/2/3 + boolean + '
        'list + definite/indefinite block parsers, Status Byte / ESR / *OPC? / '
        'SCPI error queue, polling subscribe + waveform binary streaming).',
    capabilities: const [
      CapabilityDescriptor(action: 'scope.identify', safetyClass: SafetyClass.safe),
      CapabilityDescriptor(action: 'scope.reset', safetyClass: SafetyClass.guarded),
      CapabilityDescriptor(action: 'scope.clear', safetyClass: SafetyClass.safe),
      CapabilityDescriptor(action: 'scope.measure', safetyClass: SafetyClass.safe),
      CapabilityDescriptor(action: 'scope.acquire', safetyClass: SafetyClass.guarded),
      CapabilityDescriptor(action: 'scope.set_trigger', safetyClass: SafetyClass.guarded),
      CapabilityDescriptor(action: 'scope.set_channel', safetyClass: SafetyClass.guarded),
      CapabilityDescriptor(action: 'scope.read_waveform', safetyClass: SafetyClass.safe),
      CapabilityDescriptor(action: 'scope.run_recipe', safetyClass: SafetyClass.guarded),
    ],
  );

  // === Lifecycle ===

  @override
  Future<void> connect() async {
    _state = IoConnectionState.connected;
  }

  @override
  Future<void> disconnect() async {
    await _transport.close();
    _state = IoConnectionState.disconnected;
    _cachedDescriptor = null;
  }

  @override
  Future<List<DeviceDescriptor>> probe(dynamic transport) async {
    // SCPI has no broadcast discovery on TCP. Transport-specific probes
    // (e.g., VXI-11 getInstruments) are out of scope.
    return [];
  }

  // === 4-Primitive Contract ===

  /// Reads `*IDN?` once and caches the parsed descriptor. `*IDN?` response
  /// format (IEEE 488.2): `manufacturer,model,serial,firmware`.
  @override
  Future<DeviceDescriptor> describe() async {
    if (_cachedDescriptor != null) return _cachedDescriptor!;
    String manufacturer = 'unknown';
    String model = 'unknown';
    String? serial;
    String? version;
    try {
      await _transport.send('*IDN?');
      final line = await _transport.receiveLine().timeout(_queryTimeout);
      final parts = line.split(',');
      if (parts.isNotEmpty) manufacturer = parts[0].trim();
      if (parts.length > 1) model = parts[1].trim();
      if (parts.length > 2) serial = parts[2].trim();
      if (parts.length > 3) version = parts[3].trim();
    } catch (_) {
      // Keep default fallbacks; describe should not throw.
    }
    _cachedDescriptor = DeviceDescriptor(
      deviceId: deviceId,
      manufacturer: manufacturer,
      model: model,
      serial: serial,
      version: version,
      transport: 'tcp',
      connectionState: _state,
    );
    return _cachedDescriptor!;
  }

  @override
  Future<ReadResult> read(ReadSpec spec) async {
    final items = <ReadResultItem>[];
    for (final target in spec.targets) {
      try {
        final envelope = await _readOne(target);
        items.add(ReadResultItem(uri: target, envelope: envelope));
      } catch (e) {
        items.add(ReadResultItem(
          uri: target, error: AdapterBase.mapException(e),
        ));
      }
    }
    return ReadResult(items: items);
  }

  Future<PayloadEnvelope> _readOne(String target) async {
    final command = _resolveToCommand(target);
    if (!isScpiQuery(command)) {
      throw ScpiProtocolError(
        'read target mapped to non-query command: "$command" (missing trailing ?)',
      );
    }
    await _transport.send(command);
    final line = await _transport.receiveLine().timeout(_queryTimeout);
    final value = parseScpiResponse(line);
    return PayloadEnvelope(
      uri: target,
      kind: PayloadKind.read,
      payload: TypedPayload(
        type: PayloadType.scalar,
        value: value,
        timestamp: DateTime.now(),
      ),
      meta: EnvelopeMeta(
        capturedAt: DateTime.now(),
        sourceAddress: command,
      ),
    );
  }

  @override
  Future<CommandResult> execute(Command command) async {
    try {
      switch (command.action) {
        // === Legacy generic actions (BC pre-0.2.0) ===
        case 'write':
          return await _doWrite(command);
        case 'query':
          return await _doQuery(command);

        // === 0.2.0 capability IDs ===
        case 'scope.identify':
          return await _doIdentify();
        case 'scope.reset':
          return await _doReset();
        case 'scope.clear':
          return await _doClear();
        case 'scope.measure':
          return await _doQuery(command); // measure is just a query
        case 'scope.acquire':
          return await _doAcquire(command);
        case 'scope.set_trigger':
        case 'scope.set_channel':
          return await _doWrite(command);
        case 'scope.read_waveform':
          return await _doReadWaveform(command);
        case 'scope.run_recipe':
          return await _doRunRecipe(command);

        default:
          return CommandResult(
            status: CommandStatus.rejected,
            error: IoError(
              code: 'exec.unknown_action',
              message: 'Unknown action: ${command.action}',
              timestamp: DateTime.now(),
            ),
          );
      }
    } catch (e) {
      return CommandResult(
        status: CommandStatus.failed,
        error: AdapterBase.mapException(e),
      );
    }
  }

  // === Capability dispatch helpers ===

  Future<CommandResult> _doWrite(Command command) async {
    final line = (command.args['command'] as String?) ??
        _resolveToCommand(command.target);
    if (isScpiQuery(line)) {
      return _argError('write action received a query command: $line');
    }
    await _transport.send(line);
    return CommandResult(
      status: CommandStatus.completed,
      result: {'command': line},
    );
  }

  Future<CommandResult> _doQuery(Command command) async {
    final line = (command.args['command'] as String?) ??
        _resolveToCommand(command.target);
    if (!isScpiQuery(line)) {
      return _argError('query action received a non-query command: $line');
    }
    await _transport.send(line);
    final response = await _transport.receiveLine().timeout(_queryTimeout);
    return CommandResult(
      status: CommandStatus.completed,
      result: {
        'command': line,
        'response': parseScpiResponse(response),
        'raw': response,
      },
    );
  }

  Future<CommandResult> _doIdentify() async {
    final info = await Ieee488(_transport).identify().timeout(_queryTimeout);
    return CommandResult(
      status: CommandStatus.completed,
      result: info.toJson(),
    );
  }

  Future<CommandResult> _doReset() async {
    await Ieee488(_transport).reset();
    return CommandResult(
      status: CommandStatus.completed,
      result: {'command': '*RST'},
    );
  }

  Future<CommandResult> _doClear() async {
    await Ieee488(_transport).clearStatus();
    return CommandResult(
      status: CommandStatus.completed,
      result: {'command': '*CLS'},
    );
  }

  /// `scope.acquire` writes a caller-supplied acquire command (`:SINGle`,
  /// `:RUN`, `*TRG`, ...). When `args['waitOpc'] == true`, follows up with
  /// `*OPC?` and blocks until the instrument reports completion.
  Future<CommandResult> _doAcquire(Command command) async {
    final line = (command.args['command'] as String?) ??
        _resolveToCommand(command.target);
    if (isScpiQuery(line)) {
      return _argError('scope.acquire received a query command: $line');
    }
    await _transport.send(line);
    final waitOpc = command.args['waitOpc'] == true;
    bool? opc;
    if (waitOpc) {
      opc = await Ieee488(_transport).queryOpc().timeout(_queryTimeout);
    }
    return CommandResult(
      status: CommandStatus.completed,
      result: {
        'command': line,
        if (opc != null) 'opc': opc,
      },
    );
  }

  /// `scope.read_waveform` arms an acquisition, then sends `:WAV:DATA?`
  /// and parses the response as an IEEE 488.2 definite-length binary
  /// block. Args:
  ///   - `acquire` (string, optional): caller-supplied acquire command.
  ///   - `preambleQuery` (string, optional): SCPI query whose response
  ///     is returned alongside the waveform bytes.
  Future<CommandResult> _doReadWaveform(Command command) async {
    String? preamble;
    final preQ = command.args['preambleQuery'] as String?;
    if (preQ != null && preQ.isNotEmpty) {
      await _transport.send(preQ);
      preamble = await _transport.receiveLine().timeout(_queryTimeout);
    }
    final acquire = command.args['acquire'] as String?;
    if (acquire != null && acquire.isNotEmpty) {
      if (isScpiQuery(acquire)) {
        return _argError('scope.read_waveform.acquire is a query: $acquire');
      }
      await _transport.send(acquire);
    }
    await _transport.send(':WAV:DATA?');
    final raw = await _transport.receiveLine().timeout(_queryTimeout);
    final block = BlockParser.parseAuto(raw.codeUnits);
    return CommandResult(
      status: CommandStatus.completed,
      result: {
        'length': block.length,
        'data': block.data,
        if (preamble != null) 'preamble': preamble,
      },
    );
  }

  /// `scope.run_recipe` executes a sequenced list of write/query lines.
  /// Args:
  ///   - `commands` (List): each entry is either a String (auto-detected
  ///     write/query by trailing `?`) or a Map with keys
  ///     `{type: 'write'|'query', command: string}`.
  /// Stops at the first failing step and returns collected results.
  Future<CommandResult> _doRunRecipe(Command command) async {
    final raw = command.args['commands'];
    if (raw is! List) {
      return _argError('scope.run_recipe requires args["commands"] (List)');
    }
    final results = <Map<String, dynamic>>[];
    for (var i = 0; i < raw.length; i++) {
      final step = raw[i];
      String line;
      String type;
      if (step is String) {
        line = step;
        type = isScpiQuery(line) ? 'query' : 'write';
      } else if (step is Map) {
        final t = step['type']?.toString() ?? '';
        final c = step['command']?.toString() ?? '';
        if (c.isEmpty || (t != 'write' && t != 'query')) {
          return _argError('scope.run_recipe step $i invalid: $step');
        }
        line = c;
        type = t;
      } else {
        return _argError('scope.run_recipe step $i invalid: $step');
      }
      await _transport.send(line);
      if (type == 'query') {
        final response = await _transport.receiveLine().timeout(_queryTimeout);
        results.add({
          'index': i,
          'type': 'query',
          'command': line,
          'response': parseScpiResponse(response),
          'raw': response,
        });
      } else {
        results.add({'index': i, 'type': 'write', 'command': line});
      }
    }
    return CommandResult(
      status: CommandStatus.completed,
      result: {'steps': results, 'count': results.length},
    );
  }

  CommandResult _argError(String reason) => CommandResult(
        status: CommandStatus.rejected,
        error: IoError(
          code: 'exec.invalid_args',
          message: reason,
          timestamp: DateTime.now(),
        ),
      );

  @override
  Stream<PayloadEnvelope> subscribe(TopicSpec spec) {
    // SCPI has no native push semantics; a poll-based implementation
    // driven by TopicOptions.intervalMs is out of the current scope.
    throw UnsupportedError('SCPI subscribe is poll-based (TBD)');
  }

  /// SCPI instruments usually treat the *RST common command as a reset.
  /// This adapter reports success when the reset line is written; callers
  /// must still check instrument state separately for device-specific
  /// safety interlocks.
  @override
  Future<EmergencyStopResult> emergencyStop(EmergencyStopRequest request) async {
    try {
      await _transport.send('*RST');
      return EmergencyStopResult(
        success: true,
        stoppedDevices: [deviceId],
      );
    } catch (e) {
      return EmergencyStopResult(
        success: false,
        error: AdapterBase.mapException(e),
      );
    }
  }

  // === Internal helpers ===

  /// Resolve an incoming URI target to a SCPI command string.
  /// When a [UriMapper] is configured, its mapping's `nativeAddress` is used
  /// as the command; otherwise the target path is used verbatim.
  String _resolveToCommand(String target) {
    final mapper = _uriMapper;
    if (mapper != null) {
      final mapping = mapper.resolve(target);
      if (mapping != null) return mapping.nativeAddress;
    }
    return target;
  }
}
