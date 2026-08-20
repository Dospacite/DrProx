import 'dart:async';
import 'dart:io';

import 'package:drprox/domain/link.dart';
import 'package:drprox/domain/tool_results.dart';
import 'package:drprox/domain/tools.dart';
import 'package:drprox/services/tool_command_runner.dart';
import 'package:drprox/services/tool_workspace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory home;
  late _FakeRunner runner;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('drprox-workspace-');
    runner = _FakeRunner();
  });

  tearDown(() async => home.delete(recursive: true));

  test('favorites survive a new workspace instance', () async {
    final first = await ToolWorkspace.create(runner, homeDir: home.path);
    final id = first.catalog.tools.first.id;
    await first.toggleFavorite(id);

    final second = await ToolWorkspace.create(runner, homeDir: home.path);
    expect(second.favorites, contains(id));
  });

  test('a run lives in workspace state and records a new artifact', () async {
    final workspace = await ToolWorkspace.create(runner, homeDir: home.path);
    const tool = Pm3Tool(
      id: 'test-tool',
      groupId: 'device',
      name: 'test tool',
      blurb: 'Test',
      command: 'hw status',
      parser: ToolParserKind.details,
    );

    final pending = workspace.run(tool, const {});
    await pumpEventQueue();
    expect(workspace.latestRunFor(tool.id)!.state, isA<ToolRunRunning>());

    await File('${home.path}/card-dump.bin').writeAsBytes([1, 2, 3]);
    runner.complete(
      const Pm3Result(command: 'hw status', output: '[+] Device.... RDV4'),
    );
    await pending;

    final completed =
        workspace.latestRunFor(tool.id)!.state as ToolRunCompleted;
    expect(completed.createdArtifactIds, contains('card-dump.bin'));
    expect(workspace.artifacts.single.name, 'card-dump.bin');
  });

  test('tool runs stay queued behind the single command writer', () async {
    final workspace = await ToolWorkspace.create(runner, homeDir: home.path);
    const firstTool = Pm3Tool(
      id: 'first',
      groupId: 'device',
      name: 'first',
      blurb: 'First',
      command: 'hw status',
      parser: ToolParserKind.details,
    );
    const secondTool = Pm3Tool(
      id: 'second',
      groupId: 'device',
      name: 'second',
      blurb: 'Second',
      command: 'hw version',
      parser: ToolParserKind.details,
    );

    final first = workspace.run(firstTool, const {});
    final second = workspace.run(secondTool, const {});
    await pumpEventQueue();

    expect(workspace.latestRunFor(firstTool.id)!.state, isA<ToolRunRunning>());
    expect(workspace.latestRunFor(secondTool.id)!.state, isA<ToolRunQueued>());
    expect(runner.calls, 1);

    runner.complete(const Pm3Result(command: 'hw status', output: '[+] done'));
    await first;
    await pumpEventQueue();
    expect(workspace.latestRunFor(secondTool.id)!.state, isA<ToolRunRunning>());
    expect(runner.calls, 2);

    runner.complete(const Pm3Result(command: 'hw version', output: '[+] done'));
    await second;
  });
}

final class _FakeRunner implements ToolCommandRunner {
  Completer<Pm3Result> _pending = Completer<Pm3Result>();
  int calls = 0;

  @override
  Future<Pm3Result> runCommand(
    String command, {
    Duration timeout = const Duration(seconds: 30),
    bool allowOffline = false,
  }) {
    calls++;
    return _pending.future;
  }

  void complete(Pm3Result result) {
    _pending.complete(result);
    _pending = Completer<Pm3Result>();
  }
}
