import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_pty/flutter_pty.dart';
import 'package:xterm/xterm.dart';

import '../domain/link.dart';
import 'pm3_runtime.dart';

/// A single pseudo-terminal process with an awaited, idempotent lifecycle.
class PtySession {
  PtySession({required this.title, int scrollback = 10000})
    : terminal = Terminal(maxLines: scrollback);

  final String title;
  final Terminal terminal;

  Pty? _pty;
  StreamSubscription<Uint8List>? _output;
  Future<int>? _exit;
  int _generation = 0;

  bool get running => _pty != null;

  Future<void> start({
    required String executable,
    List<String> arguments = const [],
    Map<String, String>? environment,
    String? workingDirectory,
  }) async {
    await stopProcess();
    final generation = ++_generation;
    final runtime = Pm3Runtime.instance;
    final pty = Pty.start(
      executable,
      arguments: arguments,
      environment: {...runtime.environment, ...?environment},
      workingDirectory: workingDirectory ?? runtime.homeDir,
      columns: terminal.viewWidth,
      rows: terminal.viewHeight,
    );
    _pty = pty;
    _exit = pty.exitCode;
    _output = pty.output.listen((bytes) {
      if (generation != _generation || !identical(_pty, pty)) return;
      final chunk = const Utf8Decoder(allowMalformed: true).convert(bytes);
      terminal.write(chunk);
      onData(chunk);
    });

    terminal.onOutput = (data) {
      if (generation == _generation && identical(_pty, pty)) {
        pty.write(const Utf8Encoder().convert(data));
      }
    };
    terminal.onResize = (w, h, pw, ph) {
      if (generation == _generation && identical(_pty, pty)) pty.resize(h, w);
    };

    unawaited(
      pty.exitCode.then((code) async {
        if (generation != _generation || !identical(_pty, pty)) return;
        await _output?.cancel();
        _output = null;
        _pty = null;
        _exit = null;
        terminal.write(
          '\r\n\x1b[2m[process exited with code $code]\x1b[0m\r\n',
        );
        onExit(code);
      }),
    );
  }

  @protected
  void onData(String chunk) {}

  @protected
  void onExit(int code) {}

  void writeInput(String text) =>
      _pty?.write(const Utf8Encoder().convert(text));

  /// Stops the exact process that is current when this method begins.
  Future<void> stopProcess() async {
    final pty = _pty;
    final exit = _exit;
    if (pty == null || exit == null) return;

    ++_generation;
    _pty = null;
    _exit = null;
    terminal.onOutput = null;
    terminal.onResize = null;
    await _output?.cancel();
    _output = null;

    runZonedGuarded(() => pty.kill(ProcessSignal.sigterm), (_, __) {});
    try {
      await exit.timeout(const Duration(seconds: 2));
    } on TimeoutException {
      runZonedGuarded(() => pty.kill(ProcessSignal.sigkill), (_, __) {});
      try {
        await exit.timeout(const Duration(seconds: 2));
      } on TimeoutException {
        terminal.write('\r\n\x1b[31m[process did not stop]\x1b[0m\r\n');
      }
    }
  }

  void dispose() => unawaited(stopProcess());
}

class ShellSession extends PtySession {
  ShellSession() : super(title: 'Shell');

  Future<void> launch() =>
      start(executable: '/system/bin/sh', arguments: const ['-l']);

  void send(String text) => writeInput(text);
}

enum TerminalInputResult { accepted, busy, notConnected }

sealed class Pm3ClientEvent {
  const Pm3ClientEvent(this.process);
  final ProcessId process;
}

final class ClientExited extends Pm3ClientEvent {
  const ClientExited(super.process, this.code);
  final int code;
}

final class ClientPromptChanged extends Pm3ClientEvent {
  const ClientPromptChanged(super.process, this.atPrompt);
  final bool atPrompt;
}

final class Pm3ClientLost extends Pm3ClientEvent {
  const Pm3ClientLost(super.process, this.reason);
  final String reason;
}

abstract interface class Pm3ClientApi {
  Terminal get terminal;
  Stream<Pm3ClientEvent> get events;
  Future<ProcessId> startOnline(SessionId session, int port);
  Future<ProcessId> startOffline();
  Future<void> stop(ProcessId? process);
  Future<Pm3Result> run(
    ProcessId process,
    String command, {
    required Duration timeout,
  });
  TerminalInputResult send(ProcessId process, String data);
  void dispose();
}

/// Owns the only proxmark3 client process and serialises every command source.
class Pm3Session extends PtySession implements Pm3ClientApi {
  Pm3Session() : super(title: 'Proxmark3', scrollback: 20000);

  static final _prompt = RegExp(r'\[[^\]\n]*\]\s*pm3\s*-->\s*$');
  static final _ansi = RegExp(r'\x1b\[[0-9;?]*[a-zA-Z]');

  final _events = StreamController<Pm3ClientEvent>.broadcast();
  final _capture = StringBuffer();
  Completer<void>? _promptWaiter;
  Completer<String>? _commandWaiter;
  Future<void> _queue = Future.value();
  ProcessId? _process;
  int _nextProcess = 0;
  String _tail = '';
  bool _atPrompt = false;

  @override
  Stream<Pm3ClientEvent> get events => _events.stream;

  @override
  Future<ProcessId> startOnline(SessionId session, int port) async {
    return _startClient(['-p', 'tcp:127.0.0.1:$port']);
  }

  @override
  Future<ProcessId> startOffline() => _startClient(const []);

  Future<ProcessId> _startClient(List<String> arguments) async {
    await stop(_process);
    final process = ProcessId(++_nextProcess);
    _process = process;
    _setPrompt(process, false);
    _promptWaiter = Completer<void>();
    await start(
      executable: Pm3Runtime.instance.clientPath,
      arguments: arguments,
    );
    try {
      await _promptWaiter!.future.timeout(const Duration(seconds: 15));
      return process;
    } on TimeoutException {
      await stop(process);
      throw TimeoutException('proxmark3 client did not reach a prompt');
    }
  }

  @override
  void onData(String chunk) {
    final process = _process;
    if (process == null) return;
    final plain = chunk.replaceAll(_ansi, '');
    if (_commandWaiter != null) _capture.write(plain);
    _tail = '$_tail$plain';
    if (_tail.length > 1024) _tail = _tail.substring(_tail.length - 1024);

    if (!_prompt.hasMatch(_tail.trimRight()) && !_prompt.hasMatch(_tail)) {
      return;
    }
    _tail = '';
    _setPrompt(process, true);
    final prompt = _promptWaiter;
    _promptWaiter = null;
    if (prompt != null && !prompt.isCompleted) prompt.complete();
    final command = _commandWaiter;
    _commandWaiter = null;
    if (command != null && !command.isCompleted) {
      command.complete(_capture.toString());
      _capture.clear();
    }
  }

  @override
  void onExit(int code) {
    final process = _process;
    if (process == null) return;
    _process = null;
    _failWaiters(StateError('proxmark3 client exited with code $code'));
    if (!_events.isClosed) _events.add(ClientExited(process, code));
  }

  @override
  Future<void> stop(ProcessId? process) async {
    final current = _process;
    if (current == null || (process != null && process != current)) return;
    _process = null;
    _failWaiters(StateError('proxmark3 client stopped'));
    await super.stopProcess();
  }

  @override
  Future<Pm3Result> run(
    ProcessId process,
    String command, {
    required Duration timeout,
  }) {
    final result = _queue.then((_) => _run(process, command, timeout));
    _queue = result.then<void>((_) {}, onError: (_, __) {});
    return result;
  }

  Future<Pm3Result> _run(
    ProcessId process,
    String command,
    Duration timeout,
  ) async {
    if (_process != process || !running) {
      return Pm3Result(
        command: command,
        output: '[!] Proxmark3 is not connected',
      );
    }
    if (!_atPrompt) {
      return Pm3Result(
        command: command,
        output: '[!] Another command is running',
      );
    }

    _setPrompt(process, false);
    _tail = '';
    _capture.clear();
    final waiter = Completer<String>();
    _commandWaiter = waiter;
    super.writeInput('$command\r');
    try {
      final output = await waiter.future.timeout(timeout);
      return Pm3Result(command: command, output: _stripEcho(output, command));
    } on TimeoutException {
      if (_process != process) {
        return Pm3Result(command: command, output: '[!] Connection lost');
      }
      _commandWaiter = null;
      _capture.clear();
      final recovery = Completer<void>();
      _promptWaiter = recovery;
      super.writeInput('\x03');
      try {
        await recovery.future.timeout(const Duration(seconds: 3));
      } on TimeoutException {
        await stop(process);
        if (!_events.isClosed) {
          _events.add(
            Pm3ClientLost(
              process,
              'Connection did not recover after the command timed out.',
            ),
          );
        }
      }
      return Pm3Result(
        command: command,
        output: '[!] Command timed out and was cancelled',
      );
    }
  }

  @override
  TerminalInputResult send(ProcessId process, String data) {
    if (_process != process || !running) {
      return TerminalInputResult.notConnected;
    }
    if (_commandWaiter != null && data != '\x03') {
      return TerminalInputResult.busy;
    }
    // Ctrl-C is allowed while a managed command owns the client, but ownership
    // stays with that command until a fresh prompt or process exit resolves it.
    _setPrompt(process, false);
    super.writeInput(data);
    return TerminalInputResult.accepted;
  }

  void _setPrompt(ProcessId process, bool value) {
    if (_atPrompt == value) return;
    _atPrompt = value;
    if (!_events.isClosed) _events.add(ClientPromptChanged(process, value));
  }

  void _failWaiters(Object error) {
    final prompt = _promptWaiter;
    _promptWaiter = null;
    if (prompt != null && !prompt.isCompleted) prompt.completeError(error);
    final command = _commandWaiter;
    _commandWaiter = null;
    if (command != null && !command.isCompleted) command.completeError(error);
    _capture.clear();
  }

  static String _stripEcho(String output, String command) {
    final lines = const LineSplitter().convert(output);
    if (lines.isNotEmpty && lines.first.trim().endsWith(command.trim())) {
      lines.removeAt(0);
    }
    return lines.join('\n').trim();
  }

  @override
  void dispose() {
    super.dispose();
    unawaited(_events.close());
  }
}
