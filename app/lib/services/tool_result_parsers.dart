import '../domain/link.dart';
import '../domain/tool_results.dart';
import '../domain/tools.dart';

abstract final class ToolResultParsers {
  static final _ansi = RegExp(r'\x1b\[[0-9;?]*[a-zA-Z]');
  static final _aligned = RegExp(r'^\s*([^.|]{2,}?)\.{2,}\s*(.+?)\s*$');

  static ParsedToolResult parse(Pm3Tool tool, Pm3Result result) {
    final output = result.output.replaceAll(_ansi, '').trim();
    final lines = output.split('\n').map((line) => line.trimRight()).toList();
    final fields = <ResultField>[];
    final rows = <List<String>>[];
    final messages = <ToolResultSection>[];

    for (final line in lines) {
      final normalized = line.replaceFirst(RegExp(r'^\s*\[[+!#=*]+\]\s*'), '');
      final aligned = _aligned.firstMatch(normalized);
      if (aligned != null) {
        fields.add(
          ResultField(aligned.group(1)!.trim(), aligned.group(2)!.trim()),
        );
        continue;
      }
      if (normalized.contains('|')) {
        final cells = normalized
            .split('|')
            .map((cell) => cell.trim())
            .where((cell) => cell.isNotEmpty)
            .toList();
        if (cells.length > 1 &&
            !cells.every((cell) => RegExp(r'^[-+]+$').hasMatch(cell))) {
          rows.add(cells);
        }
        continue;
      }
      final clean = normalized.trim();
      if (clean.isEmpty) continue;
      if (line.contains('[!]') || line.toLowerCase().contains('error')) {
        messages.add(ResultMessage(clean, tone: ToolResultTone.failure));
      } else if (line.contains('[+]')) {
        messages.add(ResultMessage(clean, tone: ToolResultTone.success));
      }
    }

    final sections = <ToolResultSection>[
      if (fields.isNotEmpty) ResultFields(fields),
      if (rows.isNotEmpty) ResultTable(rows.take(80).toList()),
      ...messages.take(8),
    ];
    if (sections.isEmpty) {
      final useful = lines
          .map((line) => line.replaceFirst(RegExp(r'^\[[^]]+\]\s*'), '').trim())
          .where((line) => line.isNotEmpty)
          .take(8)
          .join('\n');
      sections.add(
        ResultMessage(useful.isEmpty ? 'No output was returned.' : useful),
      );
    }

    return ParsedToolResult(
      title: _title(tool.parser, result.failed),
      sections: sections,
      rawOutput: output,
      failed: result.failed,
    );
  }

  static String _title(ToolParserKind kind, bool failed) {
    if (failed) return 'Could not finish';
    return switch (kind) {
      ToolParserKind.identity => 'Tag found',
      ToolParserKind.details => 'Device report',
      ToolParserKind.recovery => 'Recovery result',
      ToolParserKind.trace => 'Trace ready',
      ToolParserKind.structured => 'Finished',
    };
  }
}
