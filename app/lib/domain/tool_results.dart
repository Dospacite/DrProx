import 'package:flutter/foundation.dart';

enum ToolResultTone { success, warning, failure, neutral }

@immutable
class ResultField {
  const ResultField(this.label, this.value);
  final String label;
  final String value;
}

sealed class ToolResultSection {
  const ToolResultSection();
}

final class ResultMessage extends ToolResultSection {
  const ResultMessage(this.text, {this.tone = ToolResultTone.neutral});
  final String text;
  final ToolResultTone tone;
}

final class ResultFields extends ToolResultSection {
  const ResultFields(this.fields);
  final List<ResultField> fields;
}

final class ResultTable extends ToolResultSection {
  const ResultTable(this.rows);
  final List<List<String>> rows;
}

@immutable
class ParsedToolResult {
  const ParsedToolResult({
    required this.title,
    required this.sections,
    required this.rawOutput,
    required this.failed,
  });

  final String title;
  final List<ToolResultSection> sections;
  final String rawOutput;
  final bool failed;
}

sealed class ToolRunState {
  const ToolRunState();
}

final class ToolRunQueued extends ToolRunState {
  const ToolRunQueued();
}

final class ToolRunRunning extends ToolRunState {
  const ToolRunRunning(this.startedAt);
  final DateTime startedAt;
}

final class ToolRunCompleted extends ToolRunState {
  const ToolRunCompleted({
    required this.result,
    required this.finishedAt,
    required this.createdArtifactIds,
  });
  final ParsedToolResult result;
  final DateTime finishedAt;
  final List<String> createdArtifactIds;
}

final class ToolRunFailed extends ToolRunState {
  const ToolRunFailed(this.message, this.finishedAt);
  final String message;
  final DateTime finishedAt;
}

@immutable
class ToolRun {
  const ToolRun({
    required this.id,
    required this.toolId,
    required this.command,
    required this.state,
  });

  final String id;
  final String toolId;
  final String command;
  final ToolRunState state;

  ToolRun withState(ToolRunState next) =>
      ToolRun(id: id, toolId: toolId, command: command, state: next);
}
