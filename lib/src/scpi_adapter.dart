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
    adapterVersion: '0.1.0',
    contractVersionRange: '>=0.1.0 <1.0.0',
    displayName: 'SCPI Adapter',
    description: 'SCPI text protocol adapter (IEEE 488.2 mandatory subset).',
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
        case 'write': {
          final line = (command.args['command'] as String?) ??
              _resolveToCommand(command.target);
          if (isScpiQuery(line)) {
            return CommandResult(
              status: CommandStatus.rejected,
              error: IoError(
                code: 'exec.invalid_args',
                message: 'write action received a query command: $line',
                timestamp: DateTime.now(),
              ),
            );
          }
          await _transport.send(line);
          return CommandResult(
            status: CommandStatus.completed,
            result: {'command': line},
          );
        }
        case 'query': {
          final line = (command.args['command'] as String?) ??
              _resolveToCommand(command.target);
          if (!isScpiQuery(line)) {
            return CommandResult(
              status: CommandStatus.rejected,
              error: IoError(
                code: 'exec.invalid_args',
                message: 'query action received a non-query command: $line',
                timestamp: DateTime.now(),
              ),
            );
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
