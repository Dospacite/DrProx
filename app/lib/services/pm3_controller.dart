import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:xterm/xterm.dart';

import '../domain/link.dart';
import 'bridge.dart';
import 'terminal_session.dart';
import 'tool_command_runner.dart';

/// The sole writer of application connection state.
///
/// Every asynchronous operation carries an identity. Completions from a
/// cancelled scan, connection, or client process are harmless because they can
/// no longer match the current generation.
class Pm3Controller extends ChangeNotifier implements ToolCommandRunner {
  Pm3Controller({Pm3BridgeApi? bridge, Pm3ClientApi? client})
    : _bridge = bridge ?? Pm3Bridge.instance,
      _client = client ?? Pm3Session() {
    _bridgeEvents = _bridge.events.listen(_onBridgeEvent);
    _clientEvents = _client.events.listen(_onClientEvent);
  }

  final Pm3BridgeApi _bridge;
  final Pm3ClientApi _client;
  final shell = ShellSession();
  late final StreamSubscription<BridgeEvent> _bridgeEvents;
  late final StreamSubscription<Pm3ClientEvent> _clientEvents;

  Pm3State _state = Pm3State(phase: const SessionChecking());
  Pm3State get state => _state;
  Pm3Phase get phase => _state.phase;
  List<Pm3Device> get devices => _state.devices;
  Terminal get pm3Terminal => _client.terminal;

  int _nextId = 0;
  int _generation = 0;
  bool _disposed = false;
  Future<void>? _disconnecting;
  ProcessId? _offlineProcess;
  Future<ProcessId>? _startingOffline;

  Future<void> initialize() => reconcile();

  Future<void> reconcile() async {
    if (_disposed) return;
    try {
      final availability = await _bridge.adapterAvailability();
      if (_disposed) return;
      switch (availability) {
        case AdapterAvailability.unsupported:
          await _teardownActive();
          _setPhase(const SessionUnsupported());
        case AdapterAvailability.permissionRequired:
          await _teardownActive();
          _setPhase(const SessionPermissionRequired());
        case AdapterAvailability.radioOff:
          await _teardownActive();
          _setPhase(const SessionRadioOff());
        case AdapterAvailability.ready:
          final bonded = await _bridge.bondedDevices();
          if (_disposed) return;
          for (final device in bonded) {
            _upsert(device);
          }
          if (_state.phase
              case SessionChecking() ||
                  SessionUnsupported() ||
                  SessionPermissionRequired() ||
                  SessionRadioOff()) {
            _setPhase(const SessionIdle());
          } else {
            _notify();
          }
      }
    } catch (error) {
      if (!_disposed) {
        _setPhase(
          SessionFailed(
            reason: _reason(error),
            stage: SessionFailureStage.permission,
          ),
        );
      }
    }
  }

  Future<bool> requestPermissions() async {
    try {
      final granted = await _bridge.requestPermissions();
      await reconcile();
      return granted;
    } catch (error) {
      _setPhase(
        SessionFailed(
          reason: _reason(error),
          stage: SessionFailureStage.permission,
        ),
      );
      return false;
    }
  }

  Future<void> startScan() async {
    if (_state.phase is SessionPermissionRequired) {
      if (!await requestPermissions()) return;
    }
    if (_state.phase is! SessionIdle && _state.phase is! SessionFailed) return;

    final id = ScanId(++_nextId);
    _state = Pm3State(
      phase: SessionScanning(id),
      devices: _state.devices.where((device) => device.bonded).toList(),
    );
    _notify();
    try {
      await _bridge.startScan(id);
    } catch (error) {
      if (_state.phase case SessionScanning(
        id: final current,
      ) when current == id) {
        _setPhase(
          SessionFailed(
            reason: _reason(error),
            stage: SessionFailureStage.scan,
          ),
        );
      }
    }
  }

  Future<void> stopScan() async {
    final current = _state.phase;
    if (current is! SessionScanning) return;
    try {
      await _bridge.stopScan(current.id);
    } finally {
      if (_state.phase case SessionScanning(
        id: final id,
      ) when id == current.id) {
        _setPhase(const SessionIdle());
      }
    }
  }

  Future<void> pair(Pm3Device device) async {
    final scan = _state.phase;
    if (scan is SessionScanning) await stopScan();
    final generation = ++_generation;
    final id = PairingId(++_nextId);
    _setPhase(SessionPairing(id, device));
    try {
      final paired = await _bridge.pair(id, device);
      if (!_isCurrent(generation)) return;
      _upsert(paired);
      _setPhase(const SessionIdle());
    } catch (error) {
      if (_isCurrent(generation)) {
        _setPhase(
          SessionFailed(
            reason: _reason(error),
            stage: SessionFailureStage.pair,
            device: device,
          ),
        );
      }
    }
  }

  Future<void> connect(Pm3Device device) async {
    final scan = _state.phase;
    if (scan is SessionScanning) await stopScan();

    final oldSession = _sessionId(_state.phase);
    final oldProcess = _processId(_state.phase);
    final generation = ++_generation;
    final id = SessionId(++_nextId);
    _setPhase(SessionConnecting(id, device));

    // Start native replacement synchronously. The native coordinator owns the
    // ordering and cancels its previous pending socket before dialing this one.
    final nativeFuture = _bridge.connect(id, device);
    final cleanup = <Future<void>>[
      if (oldProcess != null) _client.stop(oldProcess),
      if (_offlineProcess case final offline?) _client.stop(offline),
      if (oldSession != null) _bridge.disconnect(oldSession),
    ];
    _offlineProcess = null;
    _startingOffline = null;

    NativeSession? native;
    ProcessId? process;
    try {
      if (cleanup.isNotEmpty) await Future.wait(cleanup);
      native = await nativeFuture;
      if (!_isCurrent(generation)) {
        await _bridge.disconnect(id);
        return;
      }

      _setPhase(SessionClientStarting(native, device));
      process = await _client.startOnline(id, native.port);
      if (!_isCurrent(generation)) {
        await Future.wait([_client.stop(process), _bridge.disconnect(id)]);
        return;
      }

      _setPhase(SessionHandshaking(native, process, device));
      final version = await _client.run(
        process,
        'hw version',
        timeout: const Duration(seconds: 20),
      );
      final identity = DeviceIdentity.parse(version.output);
      if (identity == null) {
        throw StateError('connected client did not return a valid hw version');
      }
      if (!_isCurrent(generation)) {
        await Future.wait([_client.stop(process), _bridge.disconnect(id)]);
        return;
      }

      _setPhase(
        SessionReady(
          session: VerifiedSession(
            native: native,
            process: process,
            device: device,
            identity: identity,
          ),
        ),
      );
    } catch (error) {
      if (!_isCurrent(generation)) {
        if (native != null) await _bridge.disconnect(id);
        if (process != null) await _client.stop(process);
        return;
      }
      await Future.wait([
        if (process != null) _client.stop(process),
        _bridge.disconnect(id),
      ]);
      _setPhase(
        SessionFailed(
          reason: _reason(error),
          stage: native == null
              ? SessionFailureStage.transport
              : process == null
              ? SessionFailureStage.client
              : SessionFailureStage.handshake,
          device: device,
        ),
      );
    }
  }

  Future<void> disconnect() {
    final current = _disconnecting;
    if (current != null) return current;
    final operation = _disconnect();
    _disconnecting = operation;
    return operation.whenComplete(() {
      if (identical(_disconnecting, operation)) _disconnecting = null;
    });
  }

  Future<void> _disconnect() async {
    final previous = _state.phase;
    final session = _sessionId(previous);
    final process = _processId(previous);
    final generation = ++_generation;
    _setPhase(SessionDisconnecting(previous.device));
    await Future.wait([
      if (process != null) _client.stop(process),
      if (session != null) _bridge.disconnect(session),
    ]);
    if (_isCurrent(generation)) _setPhase(const SessionIdle());
  }

  @override
  Future<Pm3Result> runCommand(
    String command, {
    Duration timeout = const Duration(seconds: 30),
    bool allowOffline = false,
  }) async {
    final current = _state.phase;
    if (current is SessionReady) {
      return _client.run(current.session.process, command, timeout: timeout);
    }
    if (!allowOffline) {
      return Pm3Result(command: command, output: '[!] no device connected');
    }
    final process = await _ensureOfflineClient();
    return _client.run(process, command, timeout: timeout);
  }

  Future<ProcessId> _ensureOfflineClient() async {
    final current = _offlineProcess;
    if (current != null) return current;
    final starting = _startingOffline;
    if (starting != null) return starting;
    final operation = _client.startOffline();
    _startingOffline = operation;
    try {
      final process = await operation;
      _offlineProcess = process;
      return process;
    } finally {
      if (identical(_startingOffline, operation)) _startingOffline = null;
    }
  }

  TerminalInputResult sendTerminalInput(String data) {
    final current = _state.phase;
    if (current is! SessionReady) return TerminalInputResult.notConnected;
    return _client.send(current.session.process, data);
  }

  Future<void> _teardownActive() async {
    final session = _sessionId(_state.phase);
    final process = _processId(_state.phase);
    if (session == null && process == null) return;
    ++_generation;
    await Future.wait([
      if (process != null) _client.stop(process),
      if (session != null) _bridge.disconnect(session),
    ]);
  }

  void _onBridgeEvent(BridgeEvent event) {
    if (_disposed) return;
    switch (event) {
      case DeviceFound(:final scan, :final device):
        if (_state.phase case SessionScanning(id: final id) when id == scan) {
          _upsert(device);
          _notify();
        }
      case BondChanged(:final device):
        _upsert(device);
        _notify();
      case ScanFinished(:final scan):
        if (_state.phase case SessionScanning(id: final id) when id == scan) {
          _setPhase(const SessionIdle());
        }
      // Flow telemetry is useful to the native transport, but it is not app
      // presentation state. Publishing it here rebuilt every controller
      // listener about five times a second while a device was connected.
      case FlowChanged():
        break;
      case LinkClosed(:final session, :final reason):
        if (_sessionId(_state.phase) == session) {
          unawaited(
            _loseSession(
              session,
              reason ?? 'Bluetooth link closed',
              SessionFailureStage.disconnected,
            ),
          );
        }
      case AdapterChanged():
        unawaited(reconcile());
    }
  }

  void _onClientEvent(Pm3ClientEvent event) {
    if (_disposed) return;
    if (_offlineProcess == event.process) {
      if (event is ClientExited || event is Pm3ClientLost) {
        _offlineProcess = null;
      }
      return;
    }
    if (_processId(_state.phase) != event.process) return;
    switch (event) {
      case ClientPromptChanged(:final atPrompt):
        final current = _state.phase;
        if (current is SessionReady) _setPhase(current.withPrompt(atPrompt));
      case ClientExited():
        final session = _sessionId(_state.phase);
        if (session != null) {
          unawaited(
            _loseSession(
              session,
              'Connection ended unexpectedly.',
              SessionFailureStage.client,
            ),
          );
        }
      case Pm3ClientLost(:final reason):
        final session = _sessionId(_state.phase);
        if (session != null) {
          unawaited(_loseSession(session, reason, SessionFailureStage.command));
        }
    }
  }

  Future<void> _loseSession(
    SessionId session,
    String reason,
    SessionFailureStage stage,
  ) async {
    if (_sessionId(_state.phase) != session) return;
    final device = _state.phase.device;
    final process = _processId(_state.phase);
    ++_generation;
    await Future.wait([
      if (process != null) _client.stop(process),
      _bridge.disconnect(session),
    ]);
    if (!_disposed && _sessionId(_state.phase) == session) {
      _setPhase(SessionFailed(reason: reason, stage: stage, device: device));
    }
  }

  void _upsert(Pm3Device device) {
    final devices = _state.devices.toList();
    final index = devices.indexOf(device);
    if (index >= 0) {
      final previous = devices[index];
      devices[index] = device.rssi == null && previous.rssi != null
          ? Pm3Device(
              address: device.address,
              name: device.name.isEmpty ? previous.name : device.name,
              bonded: device.bonded,
              bonding: device.bonding,
              rssi: previous.rssi,
            )
          : device;
    } else {
      devices.add(device);
    }
    devices.sort((a, b) {
      if (a.looksLikeProxmark != b.looksLikeProxmark) {
        return a.looksLikeProxmark ? -1 : 1;
      }
      if (a.bonded != b.bonded) return a.bonded ? -1 : 1;
      return (b.rssi ?? -999).compareTo(a.rssi ?? -999);
    });
    _state = _state.withDevices(devices);
  }

  SessionId? _sessionId(Pm3Phase phase) => switch (phase) {
    SessionConnecting(:final id) => id,
    SessionClientStarting(:final native) => native.id,
    SessionHandshaking(:final native) => native.id,
    SessionReady(:final session) => session.native.id,
    _ => null,
  };

  ProcessId? _processId(Pm3Phase phase) => switch (phase) {
    SessionHandshaking(:final process) => process,
    SessionReady(:final session) => session.process,
    _ => null,
  };

  bool _isCurrent(int generation) => !_disposed && generation == _generation;

  static String _reason(Object error) => error is PlatformException
      ? (error.message ?? error.code)
      : error is TimeoutException
      ? (error.message ?? 'operation timed out')
      : '$error';

  void _setPhase(Pm3Phase phase) {
    _state = _state.withPhase(phase);
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_generation;
    unawaited(_bridgeEvents.cancel());
    unawaited(_clientEvents.cancel());
    _client.dispose();
    shell.dispose();
    super.dispose();
  }
}
