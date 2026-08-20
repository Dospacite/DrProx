import 'dart:async';
import 'dart:io';

import 'package:drprox/design/theme.dart';
import 'package:drprox/domain/link.dart';
import 'package:drprox/services/bridge.dart';
import 'package:drprox/services/pm3_controller.dart';
import 'package:drprox/services/terminal_session.dart';
import 'package:drprox/services/tool_command_runner.dart';
import 'package:drprox/services/tool_workspace.dart';
import 'package:drprox/ui/device_screen.dart';
import 'package:drprox/ui/terminal_screen.dart';
import 'package:drprox/ui/tools_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xterm/xterm.dart';

void main() {
  testWidgets(
    'device report header contains long device names on a narrow screen',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(280, 200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: drLightTheme(),
          home: const Scaffold(
            body: DeviceReportHeader(
              deviceLabel: 'PM3_RDV4.0 with a very long Bluetooth device name',
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'explicit terminal transcript never autofocuses or opens input on a flick',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final terminal = Terminal(maxLines: 1000);
      for (var i = 0; i < 200; i++) {
        terminal.write('line $i\r\n');
      }

      await tester.pumpWidget(
        MaterialApp(
          theme: drLightTheme(),
          home: Scaffold(
            body: TerminalScreen(
              terminal: terminal,
              onSend: (_) {},
              explicitInput: true,
            ),
          ),
        ),
      );

      final view = tester.widget<TerminalView>(find.byType(TerminalView));
      expect(view.autofocus, isFalse);
      expect(view.readOnly, isTrue);
      expect(view.hardwareKeyboardOnly, isTrue);

      await tester.fling(
        find.byType(TerminalView),
        const Offset(0, -300),
        2000,
      );
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);
    },
  );

  testWidgets('system back unwinds tool and category routes', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final resources = await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp(
        'drprox-tools-ui-',
      );
      final result = await ToolWorkspace.create(
        _IdleRunner(),
        homeDir: directory.path,
      );
      return (directory, result);
    });
    final (home, workspace) = resources!;
    final controller = Pm3Controller(
      bridge: _IdleBridge(),
      client: _IdleClient(),
    );
    addTearDown(() async {
      controller.dispose();
      await tester.runAsync(() => home.delete(recursive: true));
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: drLightTheme(),
        home: ToolsScreen(
          controller: controller,
          workspace: workspace,
          active: true,
        ),
      ),
    );
    await tester.tap(find.text('High frequency'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(TextField)).height, 42);
    await tester.enterText(find.byType(TextField), 'HF Search');
    await tester.pump();
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == 'HF Search',
      ),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'MIFARE');
    await tester.pump();
    final mifareGroup = find.byWidgetPredicate(
      (widget) => widget is Text && widget.data == 'MIFARE',
    );
    expect(mifareGroup, findsOneWidget);
    expect(find.text('ISO 14443-A'), findsNothing);
    await tester.tap(mifareGroup.hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('MIFARE Classic'));
    await tester.pumpAndSettle();
    final toolName = workspace.catalog.toolsIn('hf-mf').first.name;
    expect(tester.getSize(find.byType(TextField)).height, 42);
    await tester.enterText(find.byType(TextField), toolName);
    await tester.pump();
    final toolTile = find.byWidgetPredicate(
      (widget) => widget is Text && widget.data == toolName,
    );
    await tester.tap(toolTile);
    await tester.pumpAndSettle();

    expect(find.text(toolName), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('MIFARE Classic'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('MIFARE'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('High frequency'), findsOneWidget);
  });
}

final class _IdleBridge implements Pm3BridgeApi {
  @override
  Stream<BridgeEvent> get events => const Stream.empty();

  @override
  Future<AdapterAvailability> adapterAvailability() async =>
      AdapterAvailability.ready;

  @override
  Future<List<Pm3Device>> bondedDevices() async => const [];

  @override
  Future<NativeSession> connect(SessionId id, Pm3Device device) =>
      Completer<NativeSession>().future;

  @override
  Future<void> disconnect(SessionId id) async {}

  @override
  Future<Pm3Device> pair(PairingId id, Pm3Device device) async => device;

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<void> startScan(ScanId id) async {}

  @override
  Future<void> stopScan(ScanId id) async {}
}

final class _IdleClient implements Pm3ClientApi {
  @override
  final Terminal terminal = Terminal();

  @override
  Stream<Pm3ClientEvent> get events => const Stream.empty();

  @override
  void dispose() {}

  @override
  Future<Pm3Result> run(
    ProcessId process,
    String command, {
    required Duration timeout,
  }) => Completer<Pm3Result>().future;

  @override
  TerminalInputResult send(ProcessId process, String data) =>
      TerminalInputResult.accepted;

  @override
  Future<ProcessId> startOffline() => Completer<ProcessId>().future;

  @override
  Future<ProcessId> startOnline(SessionId session, int port) =>
      Completer<ProcessId>().future;

  @override
  Future<void> stop(ProcessId? process) async {}
}

final class _IdleRunner implements ToolCommandRunner {
  @override
  Future<Pm3Result> runCommand(
    String command, {
    Duration timeout = const Duration(seconds: 30),
    bool allowOffline = false,
  }) => Completer<Pm3Result>().future;
}
