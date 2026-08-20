import 'dart:async';

import 'package:drprox/domain/link.dart';
import 'package:drprox/services/bridge.dart';
import 'package:drprox/services/pm3_controller.dart';
import 'package:drprox/services/terminal_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/xterm.dart';

void main() {
  const deviceA = Pm3Device(
    address: 'AA',
    name: 'PM3 A',
    bonded: true,
    bonding: false,
  );
  const deviceB = Pm3Device(
    address: 'BB',
    name: 'PM3 B',
    bonded: true,
    bonding: false,
  );

  late FakeBridge bridge;
  late FakeClient client;
  late Pm3Controller controller;

  setUp(() async {
    bridge = FakeBridge();
    client = FakeClient();
    controller = Pm3Controller(bridge: bridge, client: client);
    await controller.initialize();
  });

  tearDown(() => controller.dispose());

  test('disconnect invalidates an in-flight connect', () async {
    final connecting = controller.connect(deviceA);
    final id = bridge.connects.single;

    await controller.disconnect();
    bridge.completeConnect(id, port: 4101);
    await connecting;

    expect(controller.state.phase, isA<SessionIdle>());
    expect(client.started, isEmpty);
    expect(bridge.disconnected, contains(id));
  });

  test('a replacement connect ignores the old native completion', () async {
    final first = controller.connect(deviceA);
    final firstId = bridge.connects.single;
    final second = controller.connect(deviceB);
    final secondId = bridge.connects.last;

    bridge.completeConnect(firstId, port: 4101);
    bridge.completeConnect(secondId, port: 4102);
    await Future.wait([first, second]);

    final ready = controller.state.phase as SessionReady;
    expect(ready.session.device, deviceB);
    expect(ready.session.native.port, 4102);
    expect(client.started, [secondId]);
  });

  test('transport alone never enables tools', () async {
    client.startGate = Completer<ProcessId>();
    final connecting = controller.connect(deviceA);
    final id = bridge.connects.single;
    bridge.completeConnect(id, port: 4101);
    await pumpEventQueue();

    expect(controller.state.phase, isA<SessionClientStarting>());
    expect(controller.state.toolsEnabled, isFalse);

    client.startGate!.complete(const ProcessId(8));
    await connecting;
    expect(controller.state.phase, isA<SessionReady>());
    expect(controller.state.toolsEnabled, isTrue);
  });

  test('flow telemetry does not publish presentation changes', () async {
    final connecting = controller.connect(deviceA);
    final id = bridge.connects.single;
    bridge.completeConnect(id, port: 4101);
    await connecting;
    var notifications = 0;
    controller.addListener(() => notifications++);

    bridge.eventsController.add(
      const FlowChanged(SessionId(1), LinkFlow(up: 1, down: 2)),
    );
    await pumpEventQueue();

    expect(notifications, 0);
  });

  test('an old process exit cannot tear down the current session', () async {
    client.processIds.addAll([const ProcessId(1), const ProcessId(2)]);

    final first = controller.connect(deviceA);
    bridge.completeConnect(bridge.connects.single, port: 4101);
    await first;

    final second = controller.connect(deviceB);
    bridge.completeConnect(bridge.connects.last, port: 4102);
    await second;

    client.eventsController.add(const ClientExited(ProcessId(1), -15));
    await pumpEventQueue();

    final ready = controller.state.phase as SessionReady;
    expect(ready.session.device, deviceB);
    expect(ready.session.process, const ProcessId(2));
  });

  test('an old bridge close cannot tear down the current session', () async {
    final first = controller.connect(deviceA);
    final firstId = bridge.connects.single;
    bridge.completeConnect(firstId, port: 4101);
    await first;

    final second = controller.connect(deviceB);
    bridge.completeConnect(bridge.connects.last, port: 4102);
    await second;
    bridge.eventsController.add(const LinkClosed(SessionId(1), 'old link'));
    await pumpEventQueue();

    final ready = controller.state.phase as SessionReady;
    expect(ready.session.device, deviceB);
  });

  test('radio loss tears down a verified session', () async {
    final connecting = controller.connect(deviceA);
    final id = bridge.connects.single;
    bridge.completeConnect(id, port: 4101);
    await connecting;

    bridge.availability = AdapterAvailability.radioOff;
    bridge.eventsController.add(
      const AdapterChanged(AdapterAvailability.radioOff),
    );
    await pumpEventQueue();

    expect(controller.state.phase, isA<SessionRadioOff>());
    expect(bridge.disconnected, contains(id));
  });

  test('offline commands start a client without a device', () async {
    final result = await controller.runCommand(
      'data num -d 10',
      allowOffline: true,
    );

    expect(client.offlineStarts, 1);
    expect(result.output, contains('Device'));
  });
}

final class FakeBridge implements Pm3BridgeApi {
  final eventsController = StreamController<BridgeEvent>.broadcast();
  final connects = <SessionId>[];
  final disconnected = <SessionId>[];
  final pendingConnects = <SessionId, Completer<NativeSession>>{};
  var availability = AdapterAvailability.ready;

  @override
  Stream<BridgeEvent> get events => eventsController.stream;

  @override
  Future<AdapterAvailability> adapterAvailability() async => availability;

  @override
  Future<List<Pm3Device>> bondedDevices() async => const [];

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<void> startScan(ScanId id) async {}

  @override
  Future<void> stopScan(ScanId id) async {}

  @override
  Future<Pm3Device> pair(PairingId id, Pm3Device device) async => device;

  @override
  Future<NativeSession> connect(SessionId id, Pm3Device device) {
    connects.add(id);
    final pending = Completer<NativeSession>();
    pendingConnects[id] = pending;
    return pending.future;
  }

  void completeConnect(SessionId id, {required int port}) {
    pendingConnects[id]!.complete(
      NativeSession(id: id, port: port, describe: 'fake'),
    );
  }

  @override
  Future<void> disconnect(SessionId id) async {
    disconnected.add(id);
  }
}

final class FakeClient implements Pm3ClientApi {
  @override
  final terminal = Terminal();
  final eventsController = StreamController<Pm3ClientEvent>.broadcast();
  final started = <SessionId>[];
  final processIds = <ProcessId>[];
  Completer<ProcessId>? startGate;
  var nextProcess = 1;
  var offlineStarts = 0;

  @override
  Stream<Pm3ClientEvent> get events => eventsController.stream;

  @override
  Future<ProcessId> startOnline(SessionId session, int port) async {
    started.add(session);
    final gate = startGate;
    if (gate != null) {
      return gate.future;
    }
    if (processIds.isNotEmpty) return processIds.removeAt(0);
    return ProcessId(nextProcess++);
  }

  @override
  Future<ProcessId> startOffline() async {
    offlineStarts++;
    return ProcessId(nextProcess++);
  }

  @override
  Future<void> stop(ProcessId? process) async {}

  @override
  Future<Pm3Result> run(
    ProcessId process,
    String command, {
    required Duration timeout,
  }) async => Pm3Result(command: command, output: _hwVersion);

  @override
  TerminalInputResult send(ProcessId process, String data) =>
      TerminalInputResult.accepted;

  @override
  void dispose() {
    eventsController.close();
  }
}

const _hwVersion = '''
 Device.................. RDV4
 Firmware................ RDV4
 Bootrom................. Iceman
 OS...................... Iceman
[!] ARM firmware does not match the source at the time the client was compiled
''';
