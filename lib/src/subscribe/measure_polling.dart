import 'dart:async';

import 'package:mcp_bundle/mcp_bundle.dart';

/// Periodically reads a SCPI query and emits each parsed scalar.
///
class MeasurePolling {
  MeasurePolling({
    required this.uri,
    required this.interval,
    required Future<PayloadEnvelope?> Function() poll,
    this.changeOfValueOnly = false,
  }) : _poll = poll;

  final String uri;
  final Duration interval;
  final Future<PayloadEnvelope?> Function() _poll;
  final bool changeOfValueOnly;

  Timer? _timer;
  Object? _last;

  // ignore: close_sinks
  // Closed in stop().
  final StreamController<PayloadEnvelope> _ctrl =
      StreamController<PayloadEnvelope>.broadcast();

  Stream<PayloadEnvelope> get stream => _ctrl.stream;

  bool get isRunning => _timer != null;

  void start() {
    if (_timer != null) return;
    _timer = Timer.periodic(interval, (_) async {
      try {
        final envelope = await _poll();
        if (envelope == null) return;
        if (changeOfValueOnly && envelope.payload.value == _last) return;
        _last = envelope.payload.value;
        if (!_ctrl.isClosed) _ctrl.add(envelope);
      } on Object catch (e, st) {
        if (!_ctrl.isClosed) _ctrl.addError(e, st);
      }
    });
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    if (!_ctrl.isClosed) await _ctrl.close();
  }
}
