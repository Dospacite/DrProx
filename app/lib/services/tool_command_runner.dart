import '../domain/link.dart';

abstract interface class ToolCommandRunner {
  Future<Pm3Result> runCommand(
    String command, {
    Duration timeout = const Duration(seconds: 30),
    bool allowOffline = false,
  });
}
