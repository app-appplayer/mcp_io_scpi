import 'package:mcp_bundle/mcp_bundle.dart';
import 'package:mcp_io/mcp_io.dart';
import 'package:mcp_io_scpi/mcp_io_scpi.dart';
import 'package:test/test.dart';

/// Build an in-memory transport whose handler routes commands to canned
/// responses. The handler sees the raw command line (no terminator).
InMemoryScpiTransport _fakeTransport(Map<String, String> responses) {
  return InMemoryScpiTransport((command) => responses[command]);
}

void main() {
  group('ScpiAdapter — describe (*IDN?)', () {
    test('parses manufacturer/model/serial/firmware', () async {
      final transport = _fakeTransport({
        '*IDN?': 'Agilent Technologies,DSO7104B,MY12345678,A.03.01',
      });
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final d = await adapter.describe();
      expect(d.manufacturer, 'Agilent Technologies');
      expect(d.model, 'DSO7104B');
      expect(d.serial, 'MY12345678');
      expect(d.version, 'A.03.01');
      expect(d.transport, 'tcp');
    });

    test('describe result is cached — second call does not resend *IDN?', () async {
      final transport = _fakeTransport({
        '*IDN?': 'Acme,ScopeX,001,v1',
      });
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      await adapter.describe();
      await adapter.describe();
      expect(
        transport.sentCommands.where((c) => c == '*IDN?').length,
        1,
      );
    });

    test('missing response — describe returns unknowns without throwing', () async {
      final transport = _fakeTransport({});   // no handler for *IDN?
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final d = await adapter.describe();
      expect(d.manufacturer, 'unknown');
      expect(d.model, 'unknown');
    });
  });

  group('ScpiAdapter — read', () {
    test('reads single query target, parses scalar', () async {
      final transport = _fakeTransport({':MEAS:VPP? (@1)': '3.14'});
      final adapter = ScpiAdapter(
        deviceId: 'scope-1',
        transport: transport,
        uriMapper: UriMapper([
          const ResourceMapping(
            uriTemplate: 'ch/{ch}/measure/{m}',
            addressTemplate: ':MEAS:{m}? (@{ch})',
          ),
        ]),
      );
      final result = await adapter.read(
        const ReadSpec(targets: ['ch/1/measure/VPP']),
      );
      expect(result.items, hasLength(1));
      final item = result.items.first;
      expect(item.error, isNull);
      expect(item.envelope?.payload.value, 3.14);
    });

    test('verbatim path used when UriMapper absent', () async {
      final transport = _fakeTransport({'*IDN?': 'a,b,c,d'});
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final result = await adapter.read(
        const ReadSpec(targets: ['*IDN?']),
      );
      expect(result.items.first.envelope?.payload.value, 'a,b,c,d');
    });

    test('read of non-query mapped command → per-target error', () async {
      final transport = _fakeTransport({':CHAN1:DISP ON': 'unused'});
      final adapter = ScpiAdapter(
        deviceId: 'scope-1',
        transport: transport,
        uriMapper: UriMapper([
          const ResourceMapping(
            uriTemplate: 'ch/{ch}/display/state',
            addressTemplate: ':CHAN{ch}:DISP ON',
          ),
        ]),
      );
      final result = await adapter.read(
        const ReadSpec(targets: ['ch/1/display/state']),
      );
      expect(result.items.first.error, isNotNull);
      expect(result.items.first.envelope, isNull);
    });
  });

  group('ScpiAdapter — execute', () {
    test('write: sends command, no response expected', () async {
      final transport = InMemoryScpiTransport((_) => null);
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final res = await adapter.execute(const Command(
        action: 'write', target: 'dummy',
        args: {'command': ':CHAN1:DISP ON'},
      ));
      expect(res.status, CommandStatus.completed);
      expect(transport.sentCommands, [':CHAN1:DISP ON']);
    });

    test('write: rejects a query command', () async {
      final transport = InMemoryScpiTransport((_) => null);
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final res = await adapter.execute(const Command(
        action: 'write', target: 'dummy',
        args: {'command': '*IDN?'},
      ));
      expect(res.status, CommandStatus.rejected);
      expect(res.error?.code, 'exec.invalid_args');
    });

    test('query: returns parsed response + raw', () async {
      final transport = _fakeTransport({
        ':MEAS:VPP? (@1)': '1.5',
      });
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final res = await adapter.execute(const Command(
        action: 'query', target: 'dummy',
        args: {'command': ':MEAS:VPP? (@1)'},
      ));
      expect(res.status, CommandStatus.completed);
      final resultMap = res.result as Map;
      expect(resultMap['response'], 1.5);
      expect(resultMap['raw'], '1.5');
    });

    test('query: rejects a non-query command', () async {
      final transport = InMemoryScpiTransport((_) => null);
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final res = await adapter.execute(const Command(
        action: 'query', target: 'dummy',
        args: {'command': '*RST'},
      ));
      expect(res.status, CommandStatus.rejected);
    });

    test('unknown action → rejected', () async {
      final transport = InMemoryScpiTransport((_) => null);
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final res = await adapter.execute(const Command(
        action: 'nope', target: 'dummy',
      ));
      expect(res.status, CommandStatus.rejected);
      expect(res.error?.code, 'exec.unknown_action');
    });

    test('action uses UriMapper when args.command is absent', () async {
      final transport = _fakeTransport({':CHAN1:DISP OFF': ''});
      final adapter = ScpiAdapter(
        deviceId: 'scope-1',
        transport: transport,
        uriMapper: UriMapper([
          const ResourceMapping(
            uriTemplate: 'ch/{ch}/display/off',
            addressTemplate: ':CHAN{ch}:DISP OFF',
          ),
        ]),
      );
      final res = await adapter.execute(const Command(
        action: 'write', target: 'ch/1/display/off',
      ));
      expect(res.status, CommandStatus.completed);
      expect(transport.sentCommands, [':CHAN1:DISP OFF']);
    });
  });

  group('ScpiAdapter — lifecycle + emergency', () {
    test('connect / disconnect toggles state; disconnect closes transport', () async {
      final transport = InMemoryScpiTransport((_) => null);
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      await adapter.connect();
      final d = await adapter.describe();
      expect(d.connectionState, IoConnectionState.connected);
      await adapter.disconnect();
      expect(transport.isClosed, isTrue);
    });

    test('emergencyStop sends *RST and returns success', () async {
      final transport = InMemoryScpiTransport((_) => null);
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final r = await adapter.emergencyStop(const EmergencyStopRequest(
        reason: 'test', actorId: 'tester',
      ));
      expect(r.success, isTrue);
      expect(r.stoppedDevices, ['scope-1']);
      expect(transport.sentCommands, ['*RST']);
    });

    test('subscribe throws UnsupportedError (poll-based TBD)', () {
      final transport = InMemoryScpiTransport((_) => null);
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      expect(
        () => adapter.subscribe(const TopicSpec(
          uri: 'ch/1', mode: TopicMode.poll,
        )),
        throwsUnsupportedError,
      );
    });

    test('probe returns empty (no broadcast discovery)', () async {
      final adapter = ScpiAdapter(
        deviceId: 'scope-1',
        transport: InMemoryScpiTransport((_) => null),
      );
      expect(await adapter.probe(null), isEmpty);
    });
  });

  group('ScpiAdapter — capability dispatch (0.2.0)', () {
    test('scope.identify returns parsed *IDN? info', () async {
      final transport = _fakeTransport({
        '*IDN?': 'Acme,ScopeX,SN001,v1.0',
      });
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final r = await adapter.execute(const Command(
        action: 'scope.identify', target: '',
      ));
      expect(r.status, CommandStatus.completed);
      expect(r.result, {
        'manufacturer': 'Acme',
        'model': 'ScopeX',
        'serial': 'SN001',
        'firmware': 'v1.0',
      });
    });

    test('scope.reset writes *RST', () async {
      final transport = InMemoryScpiTransport((_) => null);
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final r = await adapter.execute(const Command(
        action: 'scope.reset', target: '',
      ));
      expect(r.status, CommandStatus.completed);
      expect(transport.sentCommands, ['*RST']);
    });

    test('scope.clear writes *CLS', () async {
      final transport = InMemoryScpiTransport((_) => null);
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final r = await adapter.execute(const Command(
        action: 'scope.clear', target: '',
      ));
      expect(r.status, CommandStatus.completed);
      expect(transport.sentCommands, ['*CLS']);
    });

    test('scope.measure routes to query path', () async {
      final transport = _fakeTransport({':MEAS:VOLT:DC?': '1.234'});
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final r = await adapter.execute(const Command(
        action: 'scope.measure',
        target: '',
        args: {'command': ':MEAS:VOLT:DC?'},
      ));
      expect(r.status, CommandStatus.completed);
      expect(r.result?['response'], 1.234);
    });

    test('scope.acquire writes acquire command + waitOpc queries *OPC?',
        () async {
      final transport = _fakeTransport({'*OPC?': '1'});
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final r = await adapter.execute(const Command(
        action: 'scope.acquire', target: '',
        args: {'command': ':SINGle', 'waitOpc': true},
      ));
      expect(r.status, CommandStatus.completed);
      expect(transport.sentCommands, [':SINGle', '*OPC?']);
      expect(r.result?['opc'], isTrue);
    });

    test('scope.acquire rejects a query command', () async {
      final transport = InMemoryScpiTransport((_) => null);
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final r = await adapter.execute(const Command(
        action: 'scope.acquire', target: '',
        args: {'command': ':MEAS?'},
      ));
      expect(r.status, CommandStatus.rejected);
      expect(r.error?.code, 'exec.invalid_args');
    });

    test('scope.set_trigger / scope.set_channel route to write path',
        () async {
      final transport = InMemoryScpiTransport((_) => null);
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final t = await adapter.execute(const Command(
        action: 'scope.set_trigger', target: '',
        args: {'command': ':TRIG:LEV 1.0'},
      ));
      final c = await adapter.execute(const Command(
        action: 'scope.set_channel', target: '',
        args: {'command': ':CHAN1:SCAL 0.1'},
      ));
      expect(t.status, CommandStatus.completed);
      expect(c.status, CommandStatus.completed);
      expect(transport.sentCommands, [':TRIG:LEV 1.0', ':CHAN1:SCAL 0.1']);
    });

    test('scope.read_waveform parses a definite-length binary block',
        () async {
      // IEEE 488.2: "#14ABCD" = digit count 1, length 4, 4 ASCII payload bytes.
      final transport = _fakeTransport({':WAV:DATA?': '#14ABCD'});
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final r = await adapter.execute(const Command(
        action: 'scope.read_waveform', target: '',
      ));
      expect(r.status, CommandStatus.completed);
      expect(r.result?['length'], 4);
      expect(r.result?['data'], 'ABCD'.codeUnits);
    });

    test('scope.run_recipe sequences write+query steps', () async {
      final transport = _fakeTransport({':MEAS:VPP?': '0.5'});
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final r = await adapter.execute(const Command(
        action: 'scope.run_recipe', target: '',
        args: {'commands': [':SINGle', ':MEAS:VPP?']},
      ));
      expect(r.status, CommandStatus.completed);
      expect(r.result?['count'], 2);
      final steps = (r.result!['steps'] as List).cast<Map>();
      expect(steps[0]['type'], 'write');
      expect(steps[0]['command'], ':SINGle');
      expect(steps[1]['type'], 'query');
      expect(steps[1]['response'], 0.5);
    });

    test('scope.run_recipe rejects when commands missing', () async {
      final transport = InMemoryScpiTransport((_) => null);
      final adapter = ScpiAdapter(deviceId: 'scope-1', transport: transport);
      final r = await adapter.execute(const Command(
        action: 'scope.run_recipe', target: '',
      ));
      expect(r.status, CommandStatus.rejected);
      expect(r.error?.code, 'exec.invalid_args');
    });
  });
}
